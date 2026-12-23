# Git mechanics: prototype results

Three time-boxed prototypes for the version-control feature: **A** staging part of
a hunk, **B** running git from Elixir, **C** bisect. Every command below was run;
outputs are copied, not paraphrased. Numbers marked **Measured** were timed on this
machine (32 cores, NVMe, ext4), git 2.43.0, Erlang/OTP 28. Anything not run is
marked **Not tested**.

Nothing here touched the real checkout. All experiments ran in throwaway
repositories and in a `git clone --local --no-hardlinks` of Quillex on branch
`clean-base` (483 commits, 518 tracked files). The prototype scripts are in the
appendix so they can be re-run anywhere.

## Summary of findings

| # | Finding | Consequence |
|---|---|---|
| 1 | A partial patch built by two small rules applies cleanly with `git apply --cached`, `--cached --reverse` and `--reverse` | The mechanism works; rules in A.2 |
| 2 | A naive partial patch around a last line with no newline is **accepted by git and corrupts the file** (`b` + `b\n` became `bb\n`) | An end-of-file rule is mandatory (A.3) |
| 3 | `-U0` patches with `--unidiff-zero` are placed **by line number alone**; on a shifted index a pure addition landed two lines too high, exit 0, no message | Always build apply patches from `-U3` |
| 4 | `git apply --cached` only checks the **index**. If the working file changed after the diff was read, it stages text that no longer exists, exit 0 | Quillex must check both blob ids itself before applying (A.7) |
| 5 | A hunk sent under a rename header un-renames the whole file in the index, silently | Hunk patches always carry a plain header (A.4) |
| 6 | Ports cannot close stdin, so `git commit -F -` and `git apply` reading stdin hang | Pass the message as `-F <file>` (or `-m`), the patch as a file |
| 7 | `GIT_OPTIONAL_LOCKS=0` made `git status` 6× slower (17.7 ms vs 2.9 ms) in a freshly cloned repo, because the stat cache can never be saved | Reads stay lock-free, plus one deliberate `update-index --refresh` in the write queue (B.5) |
| 8 | `-c diff.external=` makes `git diff` **fail** (exit 128); `--no-ext-diff` is the right switch. Clean/smudge filters cannot be switched off generically | Untrusted repositories need a trust gate, not just flags (B.6) |
| 9 | The port's child is already its own process group: `kill -TERM -- -<os_pid>` stops git **and** its hook or `bisect run` script. `Port.close/1` alone stops neither | Pattern in B.4 |
| 10 | Bisect in a worktree never moves the main checkout; state lives in `.git/worktrees/<name>/` | Worktree is the safe default (C.1) |
| 11 | In this repository 69 distinct `mix.lock` contents exist across 126 commits; only 2 commits build with the tip's `deps/` | A bisect step usually needs `mix deps.get` (network). Budget ≈ 10 s per step, not 3 s (C.2) |
| 12 | Bisecting in the real checkout **overwrites and then deletes an ignored file** that an older commit tracks, without a word | One more reason the real checkout is not the default (C.4) |

---

# A. Staging part of a hunk

## A.1 The three operations

One diff per file, one patch per action, three ways to apply it.

| Action | Diff the hunks come from | Apply command | Direction |
|---|---|---|---|
| Stage | `git diff -- <path>` (index → working file) | `git apply --cached <patch>` | forward |
| Unstage | `git diff --cached -- <path>` (HEAD → index) | `git apply --cached --reverse <patch>` | reverse |
| Discard | `git diff -- <path>` (index → working file) | `git apply --reverse <patch>` | reverse |

The full command lines the prototype uses:

```
git -c core.quotePath=false -c color.ui=false -c core.fsmonitor=false \
    diff --no-color --no-ext-diff --no-textconv --no-relative --full-index \
         --src-prefix=a/ --dst-prefix=b/ -M -U3 [--cached] -- <path> [<old path of a staged rename>]

git apply --whitespace=nowarn --no-ignore-whitespace --cached            -- <patchfile>   # stage
git apply --whitespace=nowarn --no-ignore-whitespace --cached --reverse  -- <patchfile>   # unstage
git apply --whitespace=nowarn --no-ignore-whitespace --reverse           -- <patchfile>   # discard
```

Why each flag is there is in B.6. The patch goes in a **file**: `git apply` with no
file argument reads stdin until end of file, and a port cannot send end of file
(A.10).

## A.2 The selection rule

A hunk's lines are context (` `), removed (`-`) and added (`+`). The user picks a
subset of the changed lines. A line that is not picked must be written as *what the
target already contains*.

**Forward (stage)**: the target is the old side.

- an unselected `-` line becomes a context line
- an unselected `+` line is dropped

**Reverse (unstage, discard)**: the patch is applied backwards, so the target is
the new side. The rule mirrors.

- an unselected `+` line becomes a context line
- an unselected `-` line is dropped

Then the header is recomputed: old count = context + `-` lines, new count =
context + `+` lines. Selection never changes the side the patch is matched
against (old side going forward, new side in reverse), so that side's start line is
kept; the other start is derived (a start with count 0 names the line *before*).
When several hunks of one file go in one patch, the derived start is shifted by the
running difference of the hunks before it.

Worked example. The working file changed lines 3, 5 and 6 of a 20-line file:

```
@@ -1,9 +1,10 @@
 line 1
 line 2
-line 3
+LINE three
 line 4
-line 5
-line 6
+line six
+extra a
+extra b
 line 7
 line 8
 line 9
```

Staging only `+LINE three` and `+extra b` (forward rule) produced, and git accepted:

```
diff --git a/f.txt b/f.txt
index c4352f8..828c271 100644
--- a/f.txt
+++ b/f.txt
@@ -1,9 +1,11 @@
 line 1
 line 2
 line 3
+LINE three
 line 4
 line 5
 line 6
+extra b
 line 7
 line 8
 line 9
$ git apply --whitespace=nowarn --cached -- /tmp/qlx-patch-9225.diff
exit=0
```

Unstaging only `+extra b` again from `git diff --cached` (reverse rule: the other
`+` line turns into context):

```
@@ -1,10 +1,11 @@
 line 1
 line 2
 line 3
 LINE three
 line 4
 line 5
 line 6
+extra b
 line 7
 line 8
 line 9
$ git apply --whitespace=nowarn --cached --reverse -- /tmp/qlx-patch-9220.diff
exit=0
```

Discarding one replaced line from the working file (reverse rule: unselected `-`
lines dropped, unselected `+` lines kept as context):

```
@@ -1,10 +1,10 @@
 line 1
 line 2
 LINE three
 line 4
-line 6
+line six
 extra a
 extra b
 line 7
 line 8
 line 9
$ git apply --whitespace=nowarn --reverse -- /tmp/qlx-patch-9218.diff
exit=0
```

**Order inside a replaced block.** A diff lists a replaced block as all removals,
then all additions (`-a -b +A +B`). Picking `-a` and `+A` only gives, by the rule,
` b` kept as context and `+A` after it: the index holds `b`, `A`, not `A`, `b`.
The result is exactly the lines chosen, but in an order neither version had. This
is inherent in line selection over a unified diff, not a defect of the builder.
The design should either pair lines for selection inside a replaced block or
accept this; the user sees the outcome in the staged diff at once.

A selection that keeps no changed line yields no hunk. Sending the bare header
fails with `error: patch with only garbage at line 5`, exit 128, so the builder
returns "nothing selected" instead.

## A.3 The end-of-file rule

`\ No newline at end of file` belongs to the line before it. The parser stores it as
a flag on that line, so it travels with the line when the line changes kind or is
dropped. That alone is **not enough**.

Old file `a\nb` (no final newline), new file `a\nb\nc\n`:

```
@@ -1,2 +1,3 @@
 a
-b
\ No newline at end of file
+b
+c
```

Selecting one `+` line with the plain rule gives a context line with no newline
followed by an addition:

```
@@ -1,2 +1,3 @@
 a
 b
\ No newline at end of file
+b
$ git apply --whitespace=nowarn --cached -- /tmp/qlx-patch-9220.diff
exit=0
index:  a \n b b \n
```

Git joined the two lines. No error, no warning. The same happened with
`x\ny` → `x\nY\nz` (index became `x\nyY\n`).

The rule that fixes it, with the patches it now produces:

- **Forward:** if a `-` line without a newline is *not* selected but a `+` line
  after it is kept, write it as `-x` (no newline) followed by `+x`. The old last
  line gains its newline, which it must, since something now follows it.
- **Reverse:** if a `-` line without a newline *is* selected and an unselected `+`
  line (now context) follows it, write it as `-x` with a newline.

| Case (old → new) | Selected | Patch body sent | Index after |
|---|---|---|---|
| `a\nb` → `a\nb\nc\n` | only `+c` | ` a` / `-b` `\` / `+b` / `+c` | `a\nb\nc\n` |
| same | only the newline fix (`-b`, `+b`) | ` a` / `-b` `\` / `+b` | `a\nb\n` |
| `x\ny` → `x\nY\nz` | only `+Y` | ` x` / `-y` `\` / `+y` / `+Y` | `x\ny\nY\n` |
| same | only `+z` | ` x` / `-y` `\` / `+y` / `+z` `\` | `x\ny\nz` |
| same | only `-y` | ` x` / `-y` `\` | `x\n` |
| same | everything | ` x` / `-y` `\` / `+Y` / `+z` `\` | `x\nY\nz` |
| `a\nb\nc` → `a\nB\nc` (last line is context) | whole hunk | ` a` / `-b` / `+B` / ` c` `\` | `a\nB\nc` |
| `a\nb\n` → `a\nb\nc` | whole hunk | ` a` / ` b` / `+c` `\` | `a\nb\nc` |
| `a\nb\n` → `a\nb` | whole hunk | ` a` / `-b` / `+b` `\` | `a\nb` |
| `p\nq\nr` → `P\nq\nr\ns` | only `-p`,`+P` | `-p` / `+P` / ` q` / ` r` `\` | `P\nq\nr` |
| unstage, HEAD `…z` → index `…z\nlast` | only `-z` | ` x` / ` Y` / `-z` / ` z` / ` last` `\` | `x\nY\nz\nz\nlast` |
| same | only `+last` | ` x` / ` Y` / ` z` / `+last` `\` | `x\nY\nz\n` |
| discard, index `…z` → file `…z\nlast` | only `+last` | ` x` / ` Y` / ` z` / `+last` `\` | file `x\nY\nz\n` |

(`\` stands for the `\ No newline at end of file` line. All rows exit 0 and were
checked byte for byte with `od -c`.)

The odd-looking rows are literal, not wrong: the user chose to keep one line of a
pair, and gets exactly those lines. The design may prefer to *couple* the lines
around a newline-only change so they select together; the patch layer supports
either.

## A.4 The file-header rule

The lines before the first `@@` describe the whole change to the file. Sent with
only part of the content they are wrong:

| Header on the diff | Partial patch sent as is | Result |
|---|---|---|
| `deleted file mode` | stage 2 of 6 removed lines | `error: deleted file gone.txt still has contents`, exit 128 |
| `new file mode` | unstage 1 of 3 added lines (`--reverse`) | `error: new file new.txt depends on old contents`, exit 128 |
| `rename from` / `rename to` | unstage one hunk (`--reverse`) | exit 0, and the index now has `old_name.txt` back and `new_name.txt` gone: `1 MD … old_name.txt`, `? new_name.txt` |
| `old mode` / `new mode` | stage a content hunk | exit 0, and the mode change is staged with it |

Rule implemented in `Patch.header/3`:

1. Rename, similarity and mode lines are **never** sent with a hunk. The patch is a
   plain modification of the path that exists in the target:
   `diff --git a/P b/P`, `--- a/P`, `+++ b/P`.
2. `new file mode` / `deleted file mode` are kept when the **whole** content is
   selected (that is what creates or removes the index entry) and where the target
   has no such file yet: staging part of a new file, unstaging part of a staged
   deletion.
3. Names are copied from the `---`/`+++` lines byte for byte (only `a/` ↔ `b/` is
   swapped), so quoting and the trailing tab git adds after a name with spaces
   survive, and no path is ever parsed out of a header.

Verified after the rule: partial stage of a deletion (index `1 4 5 6`), partial
unstage of a new file (index `one three`), partial unstage of a staged deletion
(index `2 3`, status `MD`), both hunks of a renamed file unstaged one at a time
(status stays `R`, `R100` at the end), content hunk staged without its mode change
(`100644` kept).

A mode change is its own unit. A header-only patch stages and unstages it:

```
diff --git a/mode.sh b/mode.sh
old mode 100644
new mode 100755
$ git apply --cached ../mode.diff            -> 100755 in the index
$ git apply --cached --reverse ../mode.diff  -> 100644 again
```

A staged rename only *appears* as a rename when both names are in the pathspec
(`git diff --cached -M -- new old`). With the new name alone it is reported as a new
file. Take the pair from `git status --porcelain=v2 -z` (record type `2`, new path,
NUL, old path).

## A.5 `--recount`, and `-U0`

**`--recount`.** With deliberately wrong counts (`@@ -1,99 +1,42 @@`):

```
$ git apply --cached --check ../p_bad.diff
error: corrupt patch at line 15                       [exit=128]
$ git apply --cached --check --recount ../p_bad.diff  [exit=0]
```

It works, and it is not needed: the builder knows every line it emits, so the
counts are exact. Recommendation: **compute the counts, do not pass `--recount`.**
`--recount` infers hunk ends from the text, so a body line that happens to look like
a header is a risk, and a count mismatch is a builder bug that should fail loudly
(`corrupt patch`) instead of being papered over.

**`-U0` and `--unidiff-zero`.** A `-U0` patch is refused without the flag
(`error: patch failed: f.txt:5`) and accepted with it. With it, a hunk that has no
`-` line has nothing to match and is placed by line number:

```
@@ -10,0 +11,1 @@ line 10
+NEW after ten

# the index gained two lines at the top after the diff was read
$ git apply --cached --unidiff-zero ../u0_add.diff     [exit=0]
10-line 8
11:NEW after ten        <- wrong place, silently
12-line 9

# the same change as a -U3 patch, same shifted index
$ git apply --cached ../u3_add.diff                     [exit=0]
12-line 10
13:NEW after ten        <- found by its context
14-line 11
```

Recommendation: **`-U0` is for display and gutter marks only. Patches that are
applied are always built from `-U3`.** (Two diff calls per file, about 3 ms each.)

## A.6 Case table

| Case | Command | Result |
|---|---|---|
| Whole hunk, stage | `git apply --cached` | Works |
| Whole hunk, unstage | `git apply --cached --reverse` | Works |
| Whole hunk, discard | `git apply --reverse` | Works |
| Selected lines, all three | same, patch built by A.2 | Works |
| No newline at end, last line selected or not | same, with A.3 | Works. Without A.3: silent corruption |
| Untracked file, whole | `git add -- <path>` | Simplest; applies clean filters and CRLF conversion |
| Untracked file, whole, by patch | `git diff --no-index -- /dev/null <path>` (exit 1 means "differs"), then `git apply --cached` | Works, read-only until applied. Under `core.autocrlf=true` its lines came out LF-converted, the same as the `add -N` route. Clean filters from `.gitattributes` were **not tested** on this route, so prefer the two rows around it |
| Untracked file, some lines | `git add -N -- <path>`, then the ordinary route | Works. `add -N` writes an empty index entry (status `.A`), after which `git diff` shows `new file mode` with `--- /dev/null` and converted content |
| Untracked file, some lines, hand-built `/dev/null` patch | `git apply --cached` | Works. A second "new file" patch for the same path fails: `error: new.txt: already exists in index` |
| Deleted file, whole | `git apply --cached` with `deleted file mode` | Works (`D.`) |
| Deleted file, some lines | plain header (A.4) | Works |
| Restore a deleted file (discard the deletion) | `git apply --reverse` | Works, file reappears |
| Renamed file, hunk | plain header on the new name (A.4) | Works, rename kept |
| Mode-only change | header-only patch | Works both ways |
| Mode + content, content hunk only | mode lines stripped | Works |
| CRLF file, `core.autocrlf=false` | all three | Works. Diff and patch lines carry `\r`; index keeps `\r\n` |
| CRLF file, `core.autocrlf=input` | all three | Works. Diff lines are LF, index LF. Discard rewrote the working file with LF |
| CRLF file, `core.autocrlf=true` | all three | Works. Diff lines LF, index LF, discard wrote the working file back with `\r\n` |
| LF in index, CRLF in file, no conversion | stage selected lines | Works. Every line shows as changed (`-a -b +a\r +b\r`). Staging `-a` and `+a\r` alone left the index as `b\n a\r\n`: see "order inside a replaced block" in A.2 |
| Non-UTF-8 bytes (`0xE9`, `0xFF 0xFE`, `0xC3 0x28`, `0x80`) | stage a line | Works; index bytes identical to the working file's (`od -tx1`) |
| Binary file (contains NUL) | `git diff` prints `Binary files a/x and b/x differ`, no hunks | Whole file only: `git add -- <path>`, or `git diff --binary` + `git apply --cached` (works). `--numstat` reports `-	-` |
| Path with spaces, leading space | path after `--`, one argv element | Works. Header: `--- a/dir with space/a b.txt<TAB>` |
| Path with leading dash | after `--` | Works. Without `--`: `error: invalid option: -dash.txt`, exit 129 |
| Path with newline, tab, quote, backslash | one argv element; names read with `-z` | Works. Header is C-quoted: `"a/new\nline.txt"`, `"a/quo\"te.txt"` |
| Path with non-ASCII bytes | same | Works. Default header `"a/caf\303\251.txt"`; with `core.quotePath=false` the raw bytes. Control characters, quotes and backslashes stay quoted either way |
| Path that looks like pathspec magic (`:(top)x`, `*.txt`) | `git --literal-pathspecs …` | Needed. Without it `git add -- ':(top)x'` fails and `-- '*.txt'` matches 9 files instead of 1 |
| Stale hunk, index changed in the region | `git apply --cached` | Refused, exit 1 (A.7) |
| Stale hunk, index changed elsewhere | `git apply --cached` | Applied at an offset, exit 0, silent (A.7) |
| Stale hunk, only the working file changed | `git apply --cached` | **Applied, exit 0: stages text that is gone** (A.7) |
| `index.lock` present | any index write | Refused, exit 128 (A.8) |

Binary safety. `Patch.parse/1` and `Patch.build/3` use only `:binary.split/3`,
binary pattern matching and iodata. A filename that is not valid UTF-8 passes
through `Port.open` `args:` untouched (B.2). It cannot be given on the `elixir`
command line: the VM dies while decoding `argv`
(`{function_clause, [{'Elixir.IO', chardata_to_string, …`). That affects the
prototype's command line only; inside Quillex the path arrives as a binary from
`git status -z`.

Hunk bodies are *counted* from the header, not scanned for the next `@@`, so a
source line that starts with `@@ -` cannot end a hunk early.

## A.7 Stale hunks

The patch was computed, then something else (an agent) changed the file.

**Index changed inside the hunk's region: refused.**

```
$ git apply --cached ../stale.diff
error: patch failed: f.txt:17
error: f.txt: patch does not apply
[exit=1]
```

Nothing is written. The signature for the UI: **exit status 1 and a stderr line
matching `^error: .*: patch does not apply$`** (C locale). `--check` gives the same
text without attempting the write. `-v` adds the text it looked for
(`error: while searching for:` followed by the hunk's old side). The same signature
comes from a stale *discard* (`git apply --reverse` on the working file).

**Index changed elsewhere (lines inserted above): applied at an offset, silently.**

```
$ git apply --cached ../stale.diff                 [exit=0]
$ git apply --cached --reverse -v ../stale.diff
Hunk #1 succeeded at 19 (offset -2 lines).
```

The context matched exactly, so the content is right; only the position moved.
That is acceptable for a unique context and wrong for a repeated block.

**Only the working file changed: applied, exit 0.**

```
$ git apply --cached ../stale.diff                 [exit=0]
staged:   +line twenty (mine)
worktree: line twenty (agent rewrote it)
```

`--cached` never reads the working file. Git cannot catch this.

**So Quillex checks before it applies.** The diff is taken with `--full-index`; its
header carries both blob ids:

```
index bab081fdb7372d4e471fcbb12b886e1a7cddcae2..5d91b986c91c34209dc851476eaf097c18538c08 100644
```

Immediately before applying, inside the single writer process:

| Action | Must still hold | Read with |
|---|---|---|
| Stage | index blob = left id, working file = right id | `git ls-files -s -z -- <path>`, `git hash-object -- <path>` |
| Unstage | index blob = right id | `git ls-files -s -z -- <path>` |
| Discard | working file = right id (and the index = left id) | `git hash-object -- <path>` |

In the run above: `index oid now: 5d91b98…`, `worktree oid now: c22e9a4…` against
an expected right id of `5d91b98…` for the working file: mismatch, so "this hunk is
out of date: the file changed, refreshing". With both ids equal there is no offset
case either. `git hash-object -- <path>` applies the same clean filter and CRLF
conversion as `git diff`, so the ids are comparable. A gap of a few milliseconds
remains between check and apply; git's own refusal covers the index side of it.

**Flags that must never be used** on these patches:

| Flag / config | What it did |
|---|---|
| `--3way` (`-3`) | On a stale hunk: `Applied patch to 'f.txt' with conflicts.` / `U f.txt`, exit 1, and the index is left **unmerged** (stages 1, 2, 3; status `u UU`). A staging click must never create a conflict |
| `-C<n>` | Matches with less context than the patch carries |
| `--unidiff-zero` | Places by line number (A.5) |
| `--recount` | Hides a builder bug (A.5) |
| `--reject` | Applies what it can and writes `.rej` files into the tree |
| `--ignore-space-change`, `--ignore-whitespace`, and `apply.ignoreWhitespace=change` from config | Approximate matching. Pass `--no-ignore-whitespace` so config cannot turn it on |
| `--whitespace=fix`, and `apply.whitespace=fix` from config | Rewrites what is staged: `warning: 2 lines applied after fixing whitespace errors.`, and the index held `p2` where the file has `p2···`. Pass `--whitespace=nowarn` (verified: bytes preserved) |
| `--inaccurate-eof`, `--allow-overlap` | Loosen exactly the checks A.3 relies on |

## A.8 `index.lock` held by another process

With `.git/index.lock` present:

```
$ git apply --cached ../ok.diff
fatal: Unable to create '/…/r6/.git/index.lock': File exists.

Another git process seems to be running in this repository, e.g.
an editor opened by 'git commit'. Please make sure all processes
are terminated then try again. If it still fails, a git process
may have crashed in this repository earlier:
remove the file manually to continue.
[exit=128]
```

`git add`, `git commit`, `git reset` and `git update-index --refresh` fail with the
identical text and exit 128. Signature: **exit 128 and stderr starting
`fatal: Unable to create '` … `index.lock': File exists.`**

Two exceptions worth knowing:

- `git stash create` under the lock exits **1 with nothing on stderr**.
- `git hash-object -w` and `git update-ref` do not need the index lock and succeed.

Reads are unaffected: `git status --porcelain=v2`, `git diff`, `git diff --cached`
all exit 0 with correct output while the lock is held. Plain `git status` *takes*
the lock when it can, to save refreshed stat data (the index file's mtime changed);
with `GIT_OPTIONAL_LOCKS=0` it does not. `git diff` never does.

Retry policy:

1. All of Quillex's own index writes go through one process, one at a time, so
   Quillex never races itself.
2. On the lock signature, retry the *same* action after 50, 100, 200, 400, 800 ms
   (about 1.5 s in total). An agent's `git add` or `git commit` holds the lock for
   milliseconds. Re-run the A.7 check before each retry: whoever held the lock
   probably changed the index.
3. Still locked: show "Another git process is using this repository" with Retry.
   Do not queue the action silently.
4. Never delete `index.lock` automatically. Git cannot tell a live holder from a
   crashed one and neither can Quillex. If the file is older than, say, a minute,
   the message can say so and offer "Remove stale lock…" behind a confirmation.

## A.9 Recovering a discard

Options tried, discarding in a repository with a modified tracked file, a staged
file and an untracked file:

| Scheme | Tracked edits | Untracked file | Touches stash list | Touches index / tree | Needs index lock | Cost (**Measured**, 207 KB file, 20 runs) |
|---|---|---|---|---|---|---|
| `git stash create` + `git update-ref refs/quillex/discarded/<ts> <oid>` | whole tree snapshot | **not captured** (`fatal: path 'untracked.txt' exists on disk, but not in '…'`) | no | no | **yes** (exit 1, silent, when locked) | 5.4 ms + 1.2 ms |
| `git stash push --include-untracked` | yes | yes | **yes** (`stash@{0}: On main: probe`) | **yes: reverts every change in the tree and removes untracked files** | yes | not timed; disqualified |
| Reverse patch saved under `.git/quillex/discards/` | exactly the discarded hunk | n/a | no | no | no | 3.2 ms (`git diff --binary`) |
| `git hash-object -w --no-filters -- <path>` + `git update-ref refs/quillex/discards/<id> <blob>` | whole file as it was | **yes** | no | no | **no** | 1.6 ms + 1.2 ms |
| Plain file copy into `.git/quillex/discards/` | whole file | yes | no | no | no | 1.1 ms |

Other observations:

- The `stash create` commit, once a ref points at it, appears in `git log --all`
  (`f90a2c6 WIP on main: …`, `a60296d index on main: …`). A ref that points at a
  **blob** does not appear in `git log --all` or `git branch -a`; it shows only in
  `git for-each-ref`. `git fsck` is clean with blob refs.
- A blob with no ref was gone after `git gc --prune=now`
  (`fatal: git cat-file: could not get object info`). The ref-anchored blob
  survived it. So the ref is what makes the copy durable.
- Restoring from the saved patch works while the region is untouched
  (`git apply <patch>`, exit 0) and is refused once the same lines changed again
  (`error: patch failed: f.txt:1` / `error: f.txt: patch does not apply`, exit 1).

**Recommendation: blob + ref + journal, with the patch kept as a convenience.**
Before any discard (hunk, lines, or whole file, tracked or untracked):

```
git hash-object -w --no-filters -- <path>                     -> <blob>
git update-ref refs/quillex/discards/<utc-timestamp>-<n> <blob>
```

and append one record to `$(git rev-parse --git-path quillex/discards.log)`:
timestamp, ref name, path (raw bytes), kind (`hunk`, `lines`, `file`,
`untracked`), and for hunk and line discards the exact patch that was reversed.
Then discard. The whole pre-discard file is saved even for a one-line discard: it
costs under 3 ms and it is the copy that always restores.

Restore commands:

```
# exact undo of a hunk/line discard, when the lines are still as the discard left them
git apply --whitespace=nowarn --no-ignore-whitespace -- <saved patch>

# the whole file as it was (always works; Quillex writes the bytes, no shell redirect)
git cat-file blob refs/quillex/discards/<id>          # stdout -> File.write!(path, bytes)

# look before restoring
git diff --no-index -- <path> <temp copy of the blob>   # or open the blob as a read-only buffer
```

If the patch route is refused, the UI offers the snapshot as a diff against the
current file instead of overwriting newer work. Prune refs older than 30 days or
beyond the newest 200 with `git update-ref -d`. `refs/quillex/*` is not pushed by
the default refspec. This scheme never calls `git stash`.

Why not the plain copy, which is as fast: the blob is deduplicated and compressed,
`refs/quillex/` is the same namespace idea the QA loop already used
(`refs/qa/*`), and a ref is visible to the user's own git tools when something goes
wrong. If the design prefers zero refs, the plain copy is a sound fallback with
the same journal.

## A.10 Commit

**The message and stdin.** A port has no way to close the child's stdin while
keeping the port open to read the exit status.

```
== 1. git commit -F - with the message written to the port's stdin
after 2s: {:timeout, ""}
git still alive? true   HEAD: 975bf28 init
-- Port.close/1 closes git's stdin (EOF). No exit status can be read after it:
git still alive? false   HEAD after close: c47aae4 Subject via port
```

So `-F -` hangs until the port is closed; closing it does let the commit happen,
but the exit status, hook output and any error are lost. Not usable.

| Route | Works | Measured (30 commits) | Notes |
|---|---|---|---|
| `git commit -F <tempfile>` | yes | **2.98 ms/commit** | Recommended. File under the git dir, mode 0600, removed afterwards |
| `git commit -m <message>` (one argv element) | yes | **2.90 ms/commit** | Newlines, quotes, `$HOME`, backticks, `#` lines all stored verbatim. Hard limit: one argument must be under 131,072 bytes; at exactly that size the spawn fails (port exit status 7, `E2BIG`). The message is visible in `ps` |
| fixed wrapper `sh -c 'head -c "$1" \| exec git commit -F -' sh <bytes>` | yes | **3.66 ms/commit** | Works with no temp file. The script text is constant. More moving parts for no gain |
| `git commit -F -` over a port | no | – | Hangs |

Recommendation: **`-F <tempfile>`**. No size limit, nothing in the process list,
and the same temp-file path already exists for patches. Pass `--cleanup=whitespace`
explicitly so a user's `commit.cleanup=strip` cannot delete lines that start with
`#` from a message typed in the editor. Set `GIT_EDITOR=false` on every call: if a
code path ever reaches git's editor, it fails at once instead of waiting:

```
$ GIT_EDITOR=false git commit
error: There was a problem with the editor 'false'.
Please supply the message using either -m or -F option.     [exit=1]
```

**Outcomes and their signatures** (stdout and stderr captured separately, stdin
`/dev/null`, `LC_ALL=C`):

| Situation | Exit | stdout | stderr |
|---|---|---|---|
| Success | 0 | `[main aa36698] subject` + stat lines | empty |
| Nothing staged | 1 | `On branch main` / `nothing to commit, working tree clean` | empty |
| Empty message | 1 | empty | `Aborting commit due to empty commit message.` |
| `pre-commit` hook exits 7 | **1** (not the hook's code) | empty | the hook's stdout **and** stderr, in order: `hook says: stdout line` / `hook says: stderr line` |
| `commit-msg` hook fails | 1 | empty | the hook's output |
| Hook file not executable | 0 | normal | `hint: The '.git/hooks/pre-commit' hook was ignored because it's not set as executable.` |
| No identity | 128 | empty | `Author identity unknown` … `fatal: unable to auto-detect email address (got '<user>@<host>.(none)')`; with `user.useConfigOnly=true`: `fatal: no email was given and auto-detection is disabled` |
| `commit.gpgsign=true`, no secret key | 128 | empty | `error: gpg failed to sign the data:` … `gpg: signing failed: No secret key` … `fatal: failed to write commit object` |
| `gpg.program` missing | 128 | empty | `fatal: cannot exec '/nonexistent/gpg': No such file or directory` / `error: gpg failed to sign the data:` |
| `gpg.format=ssh`, no key configured | 128 | empty | `fatal: either user.signingkey or gpg.ssh.defaultKeyCommand needs to be configured` |
| `gpg.format=ssh`, key file missing | 128 | empty | `error: Couldn't load public key …: No such file or directory?` / `fatal: failed to write commit object` |
| `--amend` with no commits | 128 | empty | `fatal: You have nothing to amend.` |

Details:

- **Hooks.** Hook output arrives on git's stderr, and a failing hook always yields
  exit 1. A hook's stdin is `/dev/null` (`stdin is not a tty: /dev/null`,
  `read` returns 1 at once), so a hook that asks a question cannot hang the editor
  on input. A hook can still run for a long time: the commit must be cancellable
  (B.4), and the UI shows stderr as it arrives. `--no-verify` and
  `-c core.hooksPath=/dev/null` both skipped the hook; neither should be a default
  for the user's own commit.
- **Identity.** Pre-flight without committing: `git var GIT_AUTHOR_IDENT` exits 0
  and prints `Name <email> <time> <zone>`, or exits 128 with the same message as the
  commit would. Use it to disable the Commit button with an explanation.
- **Signing.** With no key the failure is immediate (**Measured: 0.007 s**), not a
  hang, with stdin from `/dev/null` and no terminal. `--no-gpg-sign` commits
  unsigned. **Not tested:** a key *with a passphrase* and no cached agent entry.
  gpg then starts the configured pinentry; a graphical pinentry is a normal dialog
  the user answers, while a terminal pinentry with no terminal fails with
  `Inappropriate ioctl for device`. `GIT_TERMINAL_PROMPT=0` does not govern gpg.
  Quillex should not set `GPG_TTY`, should run commits under a generous timeout
  with a Cancel button, and should surface gpg's stderr unchanged.
- **Amend.** `git commit --amend --no-edit` (fold staged changes in, keep the
  message) and `git commit --amend -F <file>` (new message) both work; the commit id
  changes (`c588a1d` → `66d3599` → `2058046`) and the author date is kept. Git does
  not check whether the amended commit was already pushed; that warning is
  Quillex's job (suggested check, not run here: `git branch -r --contains HEAD`).
- **Attribution.** Git added nothing to any message in these runs. `--cleanup`,
  `prepare-commit-msg` hooks and `commit.template` are the only things that can
  alter the text; Quillex itself adds no trailer.

---

# B. Running git from Elixir

## B.1 What each runner gives

A command that prints one line to each stream and exits 3:

```
System.cmd (stderr inherited):    {"to-stdout\n", 3}                 # "to-stderr" went to the VM's own stderr
System.cmd stderr_to_stdout:      {"to-stdout\nto-stderr\n", 3}
Port (stderr inherited):          {3, "to-stdout\n"}                 # same leak to the VM's stderr
Port :stderr_to_stdout:           {3, "to-stdout\nto-stderr\n"}
Port + fixed sh wrapper:          {3, "to-stdout\n", "to-stderr\n"}
```

| | `System.cmd/3` | `Port.open({:spawn_executable, git}, …)` |
|---|---|---|
| Argument list, no shell | yes | yes (`args:`) |
| `cd`, `env` | yes | yes (`env` as charlists; `false` unsets) |
| Exit status | yes | yes (`:exit_status`) |
| Binary output | yes | yes (`:binary`) |
| stdin | none | writable, but cannot be closed alone |
| stderr | inherit or merge | inherit or merge (`:stderr_to_stdout`) |
| OS pid, for cancelling | no | `Port.info(port, :os_pid)` |
| Output as it arrives | only via `into:` | yes, as messages |
| Cancel | no | yes (B.4) |

`System.cmd/3` is a port underneath; it simply hides the pid. Quillex needs the
pid, so it uses a port directly.

## B.2 Arguments and bytes

Arguments reach git exactly as given. This call, through a port:

```
args: ["rev-parse", "--sq-quote", "$(touch /tmp/pwned); `id`", "a b", <<"lat", 0xE9, ".txt">>]
```

returned the three arguments quoted verbatim, including the raw `0xE9` byte.
Nothing was executed and `/tmp/pwned` was not created. Both
`Port.open` and `System.cmd` accept a non-UTF-8 binary in `args`. Output is a
binary and is never passed to `String` functions before it is split on NUL or on
`\n`.

Setting `LC_ALL=C` for the **VM** makes Elixir warn
(`the VM is running with native name encoding of latin1`). Set it only in the
port's `env`.

## B.3 Keeping stderr separate

Merging is not safe even for reads. A successful diff can write to stderr:

```
$ git -c core.autocrlf=input diff --no-color -- plain      exit=0
stderr: warning: in the working copy of 'plain', CRLF will be replaced by LF the next time Git touches it
```

Merged, that line would be parsed as diff text.

| Option | Verdict |
|---|---|
| `:stderr_to_stdout` and rely on quiet formats | Not safe in general (above). Usable only with `-c core.safecrlf=false` and only for commands known to be silent on success |
| Inherit (no option) | stderr is lost to the VM's stderr: the terminal that started Quillex |
| `2>file` | Needs a shell to interpret it |
| A dependency (erlexec, MuonTrap, Porcelain) | Each ships or needs a native helper program (C, C++ or Go); the project avoids that |
| **Fixed wrapper: `sh -c 'exec "$@" 2>"$0"' <errfile> git <args…>`** | **Recommended** |

The wrapper *is* a shell, but the script is a constant. The stderr file
is `$0` and git's arguments are `"$@"`: no path, ref or message is ever part of
text the shell parses, which is the property the "no shell" rule protects. `exec`
replaces the shell, so the port's OS pid **is** git's pid and the exit status is
git's. Output: `{3, "to-stdout\n", "to-stderr\n"}`.

For a command whose stderr should be shown live (a commit running hooks, a bisect
script), use `:stderr_to_stdout` for that call instead: there the output is for a
human, not a parser.

**Measured** spawn cost, 100 runs each, in the Quillex clone (mean / median / p95, ms):

| Command | `System.cmd` | Port, merged | Port + sh wrapper |
|---|---|---|---|
| `git rev-parse HEAD` | 1.07 / 1.07 / 1.21 | 1.05 / 1.06 / 1.15 | 1.55 / 1.54 / 1.76 |
| `git diff -U0 -- lib/gui/scenes/root/qlx_root_scene.ex` (5,358 lines, 3 hunks) | 2.83 / 2.77 / 3.33 | 2.85 / 2.84 / 3.21 | 3.45 / 3.45 / 3.87 |
| `git status --porcelain=v2 -z` (518 files) | 17.07 / 17.0 / 17.76 | 17.42 / 17.42 / 18.14 | 17.75 / 17.7 / 18.47 |
| baseline: `/bin/true` | – | 0.51 / 0.50 / 0.57 | – |

The wrapper costs about **0.5 ms** per call. Spawning anything costs 0.5 ms; git
itself adds 0.5 ms. The 17 ms `status` is explained in B.5; it is 2.9 ms once the
index is refreshed.

## B.4 Stopping a git that is no longer wanted

Reference: `git log --all -p -G zz_never_matches_zz` runs 437 ms in the clone and
prints nothing.

| What was done | Result |
|---|---|
| `Port.close/1` on that silent command | git ran to completion: `{:dead_after_ms, 340}` |
| `Port.close/1` on chatty `git log --all -p` | died in 10 ms: its next write hit a closed pipe (SIGPIPE) |
| `Port.close/1` + `kill -TERM <os_pid>` on the silent command | dead in 10 ms |
| git running a child (`alias.slow=!sleep 600`, standing in for a hook or bisect script): `Port.close/1` | git alive, `sleep` alive |
| the same: `kill -TERM <os_pid>` | git dead, **`sleep` still alive** |
| the same: `kill -TERM -- -<os_pid>` | git, `sh` and `sleep` all dead; the port reported `exit_status 143` (128 + SIGTERM) |

`Port.close/1` only closes the pipes. A computation that is not writing never
notices. The last row works because the VM starts each port program as its own
session and process-group leader:

```
    PID    PPID    PGID     SID COMMAND
 730653  730573  730653  730653 git
 730654  730653  730653  730653 sh
 730655  730654  730653  730653 sleep
```

Recommended pattern:

1. Each git call runs in a `Task` (under a `Task.Supervisor`) that owns the port.
2. The task records `Port.info(port, :os_pid)` where its owner can read it (reply
   message or ETS), tagged with what the result is for (path + generation number).
3. To cancel: `System.cmd("kill", ["-TERM", "--", "-<os_pid>"])`, then `Port.close/1`
   and drop the result. The `--` stops `kill` reading the negative pid as an option.
4. A result whose generation is no longer current is discarded even if it arrives.
5. Every call has a timeout that performs step 3. In the prototype a 300 ms
   timeout returned after 303 ms and left no process behind.

`kill` is one more spawn (about 0.5 ms). If the VM itself is killed, running git
children are not signalled; reads finish on their own and are harmless.

## B.5 `GIT_OPTIONAL_LOCKS=0` has a cost

**Measured**, `git status --porcelain=v2 -z`, 30 runs each, clone straight after
checkout:

```
status, GIT_OPTIONAL_LOCKS=0, index not yet refreshed: 17.67 ms
status, default (first run rewrites the index):         3.39 ms
status, GIT_OPTIONAL_LOCKS=0 after that refresh:         2.88 ms
```

After a clone, checkout or branch switch the index's stat data is not trusted, so
`status` re-reads file contents. Normally it saves the refreshed data; with optional
locks off it cannot, and pays again on every call. Recommendation: reads keep
`GIT_OPTIONAL_LOCKS=0` (they must never block an agent's git), and the writer
process runs `git update-index -q --refresh` once after opening a repository and
after any operation that rewrites many files (it takes the lock like any write, so
it goes through the same queue and retry policy as A.8).

## B.6 Environment and overrides, verified

Verified in a scratch repository whose local config set a hostile `diff.external`,
`core.fsmonitor`, `diff.<driver>.textconv` (with `.gitattributes`),
`core.pager`, `core.editor`, `gpg.program`, a clean/smudge filter, and eight hooks.
Each wrote a marker file when run. "Fired" lists the markers after the command.

| Command | Fired |
|---|---|
| `git diff` | external diff, fsmonitor, clean filter, smudge filter |
| `git diff --no-ext-diff` | fsmonitor, clean filter, **textconv** |
| `git -c diff.external= diff` | fsmonitor, clean filter, and **exit 128** |
| `git diff --no-ext-diff --no-textconv` | fsmonitor, clean filter |
| `git -c core.fsmonitor=false diff --no-ext-diff --no-textconv` | clean filter (only for the path with `filter=` set) |
| … same, limited to paths without a filter | nothing |
| … same, on the filtered path, plus `-c filter.evil.clean= -c filter.evil.smudge=` | nothing |
| `git -c core.fsmonitor=false diff --no-ext-diff --no-textconv --cached` | nothing |
| `git status --porcelain=v2` | fsmonitor, `post-index-change` hook |
| `git -c core.fsmonitor=false status --porcelain=v2` | `post-index-change` hook |
| `GIT_OPTIONAL_LOCKS=0 git -c core.fsmonitor=false status --porcelain=v2` | nothing |
| `git -c core.fsmonitor=false log -1 -p` | textconv |
| `git … log -1 -p --no-ext-diff --no-textconv --no-show-signature` | nothing |
| `git -c core.fsmonitor=false blame a.txt` | textconv |
| `git … blame --no-textconv --porcelain a.txt` | nothing |
| `git rev-parse`, `ls-files -s`, `cat-file blob` | nothing |
| `git hash-object -- <filtered path>` | clean filter |
| `git hash-object --no-filters -- <filtered path>` | nothing |
| `git update-ref refs/quillex/x HEAD` | `reference-transaction` hook |
| `git -c core.hooksPath=/dev/null update-ref …` | nothing |
| `git add -- plain`, `git apply --cached <patch>` | `post-index-change` hook |
| `git -c core.hooksPath=/dev/null apply --cached --reverse <patch>` | nothing |
| `git stash create` | clean filter, `post-index-change` hook |
| `git commit -m x -- plain` | `pre-commit`, `prepare-commit-msg`, `commit-msg`, `post-commit`, `post-index-change`, `reference-transaction` |
| `git -c core.hooksPath=/dev/null commit --allow-empty -m y` | nothing |
| `git commit --allow-empty` (no message, `core.editor` hostile, stdin `/dev/null`) | `pre-commit`, `prepare-commit-msg`, `commit-msg`; exit 1. The configured editor's marker did not appear in this run |
| `GIT_EDITOR=false git -c core.hooksPath=/dev/null commit --allow-empty` | nothing; exit 1 |
| `git worktree add --detach <dir> HEAD` | `post-checkout`, `post-index-change`, `reference-transaction`, smudge filter |
| `git -c core.hooksPath=/dev/null -c filter.evil.smudge= -c filter.evil.clean= worktree add …` | nothing |
| `git log -1` with stdout a terminal | pager |
| the same with `GIT_PAGER=cat`, or with `git --no-pager` | nothing |

What each recommended setting does, and whether the claim held:

| Setting | Claim | Verified |
|---|---|---|
| `GIT_OPTIONAL_LOCKS=0` | reads take no index lock | Yes: index mtime unchanged; also stops the `post-index-change` hook firing from `status`. Cost in B.5 |
| `GIT_TERMINAL_PROMPT=0` | no credential prompt on the terminal | Yes: `fatal: could not read Username for 'https://example.invalid': terminal prompts disabled`, exit 128. It does **not** stop `GIT_ASKPASS`/`SSH_ASKPASS` programs (the askpass marker fired) and does not govern gpg |
| `LC_ALL=C` | untranslated messages | Set and used throughout. **Not verifiable here:** this machine has no git translations installed (`LANG=de_DE.UTF-8` still printed English). Also unset `LANGUAGE`, which outranks `LC_ALL` for message catalogues on glibc when the locale is not `C` |
| `GIT_CONFIG_NOSYSTEM=1` | ignore `/etc/gitconfig` | Yes (4 system entries disappeared). **Not recommended:** here `/etc/gitconfig` holds the git-lfs filter with `required=true`; ignoring it would make an LFS repository misbehave |
| `-c core.fsmonitor=false` | fsmonitor hook not run | Yes |
| `--no-ext-diff` | `diff.external` / `GIT_EXTERNAL_DIFF` not run | Yes. `-c diff.external=` is **wrong**: exit 128 |
| `--no-textconv` | textconv filters not run | Yes, on `diff`, `log -p`, `show`, `blame` |
| `-c core.hooksPath=/dev/null` | no hook runs | Yes, for `status`, `add`, `apply --cached`, `update-ref`, `commit`, `worktree add` |
| `-c core.quotePath=false` | bytes ≥ 0x80 in names not escaped | Yes. Control characters, `"` and `\` are still quoted: use `-z` for names |
| `-c color.ui=false` / `--no-color` | no escape codes | Yes. A repository with `color.ui=always` colours piped output (`^[[1mdiff --git…`); either override cleared it |
| `GIT_PAGER=cat` / `--no-pager` | pager never runs | Yes. The pager only runs when stdout is a terminal, so a port is safe anyway; kept as a belt |
| `GIT_EDITOR=false` | editor never waits | Yes: immediate failure, exit 1 |
| `--src-prefix=a/ --dst-prefix=b/` | config cannot change patch prefixes | Yes. With `diff.noprefix=true` the diff reads `--- plain` and `git apply` fails: `error: git diff header lacks filename information when removing 1 leading pathname component`. `diff.mnemonicPrefix=true` gives `i/` `w/`, which `git apply` happens to accept |
| `--full-index` | full blob ids | Yes; `core.abbrev=4` otherwise gives `index 8d9d..fa88` |
| `-U<n>`, `--inter-hunk-context=<n>` given explicitly | `diff.context`, `diff.interHunkContext` cannot change hunk shape | Yes (`diff.context=0`: 0 context lines; with `-U3`: 6. `diff.interHunkContext=10` merged 2 hunks into 1; explicit `0` restored 2) |
| `--no-relative`, and running at the top level | `diff.relative` cannot shorten paths | Yes (`a/z` became `a/sub/z` again) |
| `--whitespace=nowarn`, `--no-ignore-whitespace` on `apply` | config cannot make apply rewrite or match loosely | Yes for `apply.whitespace=fix` (A.7). `--no-ignore-whitespace` is accepted; a loose match could not be provoked in the attempt made, so its effect is **not demonstrated** |
| `-c core.safecrlf=false` | no CRLF warning on stderr of a read | Yes |
| `--literal-pathspecs` / `GIT_LITERAL_PATHSPECS=1` | paths are literal | Yes (A.6) |
| `--no-show-signature` on `log`/`show` | `log.showSignature` cannot start gpg | Flag accepted; the hostile `gpg.program` never fired in these runs because the test commits were unsigned, so **not demonstrated** |
| `safe.directory` | a repository owned by someone else is refused | Yes, simulated with `GIT_TEST_ASSUME_DIFFERENT_OWNER=1`: `fatal: detected dubious ownership in repository at '…'`, exit 128, for `status` and even `rev-parse --git-dir`. `-c safe.directory=<path>` on the command line lifts it; `safe.directory=*` in the repository's **own** config is ignored, as it should be |

### Recommended sets

**Every call** (prefix flags, then environment):

```
git --no-pager --literal-pathspecs
    -c core.quotePath=false -c color.ui=false -c core.fsmonitor=false -c core.safecrlf=false
env: LC_ALL=C, LANGUAGE unset, GIT_TERMINAL_PROMPT=0, GIT_PAGER=cat, GIT_EDITOR=false,
     GIT_EXTERNAL_DIFF unset, GIT_DIR / GIT_WORK_TREE / GIT_INDEX_FILE unset
cwd: the worktree's top level (so paths are never relative to a subdirectory)
```

**(1) Read commands** (`status`, `diff`, `log`, `show`, `blame`, `ls-files`, `cat-file`, `rev-parse`, `for-each-ref`):

```
env: + GIT_OPTIONAL_LOCKS=0
     + -c core.hooksPath=/dev/null
diff/log -p/show:  --no-color --no-ext-diff --no-textconv --no-relative --full-index
                   --src-prefix=a/ --dst-prefix=b/ -U<n> --inter-hunk-context=<n>
log/show:          --no-show-signature, explicit --format, -z
blame:             --no-textconv --porcelain (or --incremental)
status:            --porcelain=v2 -z [--branch]
```

Respected on purpose: `diff.algorithm`, `diff.renames`, `core.autocrlf`,
`.gitattributes`, filters. They decide what the user would see in a terminal, and
the UI offers its own explicit algorithm option on top.

**(2) Index- and ref-writing commands issued by the editor itself**
(`apply --cached`, `apply`, `add`, `add -N`, `update-index --refresh`,
`hash-object -w`, `update-ref`, `worktree add/remove`, `bisect …`):

```
no GIT_OPTIONAL_LOCKS
+ -c core.hooksPath=/dev/null        # plumbing on the user's behalf should not fire post-index-change etc.
apply:  --whitespace=nowarn --no-ignore-whitespace, never -3 / -C / --recount / --unidiff-zero / --reject
one writer process, serialised, with the A.8 retry policy
```

Whether `post-index-change` and `reference-transaction` hooks *should* fire for
staging done in Quillex is a judgement call; a user who relies on them would expect
them. The safe default is off, with the question listed for the design.

**The user's own commit** is the one exception: hooks, signing, identity and
templates all apply. No `core.hooksPath` override, `-F <file>`,
`--cleanup=whitespace`, `GIT_EDITOR=false`, generous timeout, cancellable.

**(3) Untrusted repositories.** Flags alone are not enough:

- Clean/smudge **filters** run on `git diff`, `git status` (when content must be
  compared), `git add`, `git hash-object`, `git stash create` and `git worktree add`.
  They can only be neutralised by name (`-c filter.<name>.clean= -c filter.<name>.smudge=
  -c filter.<name>.process=`), which needs `git config --get-regexp '^filter\.'`
  first, and breaks legitimate filters such as LFS.
- Hooks, `core.fsmonitor`, `diff.external`, textconv, `core.sshCommand`,
  `credential.helper`, `gpg.program`, `core.editor`, `core.pager`,
  `core.alternateRefsCommand` are all repository-local config.

Recommendation: a per-repository **trust decision** stored by Quillex (as editors
with "workspace trust" do). Until the user trusts a repository, Quillex runs only
this subset, which fired nothing in the hostile repository:

```
git rev-parse, ls-files -s, cat-file, for-each-ref, config --get-regexp   (object and config reads)
git status --porcelain=v2 -z                with GIT_OPTIONAL_LOCKS=0, core.fsmonitor=false, core.hooksPath=/dev/null
git diff / log -p / show / blame            with --no-ext-diff --no-textconv, core.fsmonitor=false,
                                            and every configured filter name cleared with -c filter.<n>.*=
no writes of any kind, no worktree, no bisect, no commit
```

and shows a banner: "This repository configures programs for git to run. Trust it
to enable staging, commit and bisect." `safe.directory` is respected as is: Quillex
shows git's message and never passes `-c safe.directory=…` or edits global config
on its own.

Minimum git version: only **2.43** was run. **Guess:** nothing used here is newer
than about 2.36 (`--porcelain=v2`, `git restore`, the 126/127 handling in
`bisect run`), but that is from memory of release notes, not a test. State 2.43 as
the tested version and check `git --version` at start.

---

# C. Bisect

## C.1 Bisect in a worktree

In the clone, with one tracked file left modified in the main checkout on purpose:

```
$ git worktree add --detach …/bisect-wt b3891fe15d70c0d73264de011a1dfccb09482088
Preparing worktree (detached HEAD b3891fe)
HEAD is now at b3891fe Four spex that failed for their own reasons, and the list of known failures
Measured: worktree add 0.044 s; files: 518; size: 9.1M

$ cat bisect-wt/.git
gitdir: …/quillex-clone/.git/worktrees/bisect-wt

$ git bisect start
status: waiting for both good and bad commits
$ git bisect bad b3891fe1…
status: waiting for good commit(s), bad commit known
$ git bisect good 779713bc…
Bisecting: 62 revisions left to test after this (roughly 6 steps)
[6b88760d33ec603e3e9b47fc28d677ce9be249e5] Handover: where the search pane got to, and what is queued
Measured: one bisect checkout step 0.043 s
```

Where the state lives (`git rev-parse --git-dir` inside the worktree is
`…/.git/worktrees/bisect-wt`):

```
BISECT_ANCESTORS_OK BISECT_EXPECTED_REV BISECT_LOG BISECT_NAMES BISECT_START BISECT_TERMS
HEAD ORIG_HEAD commondir gitdir index logs refs
refs/bisect/bad
refs/bisect/good-779713bc4efeebea1855373ffefca1b8ee469fc4

BISECT_START: b3891fe15d70c0d73264de011a1dfccb09482088
BISECT_TERMS: bad good
BISECT_EXPECTED_REV: 6b88760d33ec603e3e9b47fc28d677ce9be249e5
git rev-parse --git-path BISECT_LOG -> …/.git/worktrees/bisect-wt/BISECT_LOG
```

`refs/bisect/*` are per-worktree refs: 2 visible inside the worktree, 0 from the
main checkout. Always locate state with `git rev-parse --git-path BISECT_LOG`,
never by joining `.git/`.

The main checkout, checked after the session started:

```
HEAD and branch: unchanged (refs/heads/clean-base)
status: unchanged (1 dirty file kept dirty)
every file's mtime and size: unchanged
main checkout's .git has BISECT files? 0
$ git bisect log          (in the main checkout)
error: We are not bisecting.                       [exit=1]
```

`git worktree list --porcelain` from the main checkout shows the bisect worktree as
`detached` at the current candidate, which is how Quillex finds sessions it did not
start in this run.

## C.2 How long until tests can run

Source of `deps/` (42 MB, 44 packages) and `_build/test` (21 MB): the real checkout,
read only, copied with `cp -a`. The filesystem is ext4, so `--reflink=auto` falls
back to a full copy. Tests were run with `MIX_ENV=test mix test --no-start`,
because the application's normal start opens the Scenic window; `--no-start` runs
the unit files without it. No GUI and no spex were started.

**Measured**, worktree at the branch tip:

| Step | Time | Result |
|---|---|---|
| `git worktree add --detach` | 0.04 s | 518 files |
| `cp -a deps` | 0.18 s | |
| `cp -a _build/test` | 0.03 s | |
| `mix compile` (copied deps + copied `_build/test`) | 4.33 s | `Compiling 83 files (.ex)`: the project recompiles (new path, new mtimes); dependencies do not |
| `mix compile` again, nothing changed | 2.71 s | this is Mix's floor for this project |
| `mix test --no-start test/buffers/buf_state_test.exs` | 2.77 s | `3 passed` |
| `mix test --no-start test/buffers` (9 files) | 3.33 s | `111/112 passed`; the failure is `call_buffer_gone_test.exs:11`, which waits for a process the application would have registered: a `--no-start` artefact |
| **First test result in a new worktree, total** | **≈ 7.3 s** | 0.04 + 0.21 + 4.33 + 2.77 |
| `mix compile`, cold (deps present, **no** `_build`) | 28.10 s | 31 dependencies compiled, then the project |
| `mix compile` with no `deps/` at all, offline | 0.50 s | fails: `the dependency is not available, run "mix deps.get"` … `** (Mix) Can't continue due to errors on dependencies` |
| `deps/` as a symlink to a shared copy | 2.70 s compile, 2.80 s test | works; 0 files in the shared directory were modified. But `git status` in the worktree then shows `? deps`: `.gitignore`'s `/deps/` matches a directory, not a symlink |

**Moving to an older commit** is the real cost, and it is not a compile cost:

```
Measured: git checkout --detach 6b88760 (63 commits back)        0.02 s
    files changed by that move: 483; lib/*.ex changed: 54; mix.lock changed: mix.exs mix.lock
Measured: mix compile after the move                              0.54 s  exit=1
    * scenic_widget_contrib (https://github.com/JediLuke/scenic-widget-contrib.git - 3f9bd3c…)
      lock mismatch: the dependency is out of date. To fetch locked version run "mix deps.get"
    ** (Mix) Can't continue due to errors on dependencies
```

In the 126 commits between the chosen good and bad:

```
commits touching mix.lock:                                   68
distinct mix.lock contents across the range:                 69
commits whose mix.lock equals the tip's:                      2
```

This repository re-pins its sibling forks by commit id very often, so nearly every
bisect step lands on a different lock. With the network available:

| Step at an older commit (63 back) | Time (**Measured**) |
|---|---|
| `mix deps.get` | 2.46 s |
| `mix compile` | 3.91 s (4 dependencies and the project recompiled) |
| `mix test --no-start test/buffers/buf_state_test.exs` | 1.76 s, `3 passed` |
| **Per step, lock changed** | **≈ 8.1 s** |
| Back at the tip: `mix deps.get` 2.33 s + `mix compile` 6.23 s | ≈ 8.6 s |
| Per step, lock unchanged (1 commit back): compile 2.83 s + test 2.75 s | ≈ 5.6 s |

So a six-step bisect of this range is about a minute of machine time for a small
test file, dominated by Mix start-up and `deps.get`, not by git (0.02 to 0.04 s per
move). The spex suite needs a window and is a separate, much larger cost.

**Not tested:** `mix deps.get` with the network cut off. `unshare -rn` is not
permitted on this machine (`unshare: write failed /proc/self/uid_map: Operation not
permitted`). `mix deps.get` for a git dependency runs `git fetch`, so offline
bisect across lock changes should be assumed **not** to work unless the forks are
used as sibling checkouts (`QUILLEX_LOCAL_DEPS=1`), which has its own problem: the
siblings would need to be at matching revisions for each candidate.

Consequences for the design:

- "Costs a full build per worktree" is too pessimistic when `_build/<env>` is
  copied (4 s, not 28 s) and too optimistic about steps (`deps.get` on most of
  them).
- Keep **one** long-lived bisect worktree per repository and reuse it, with its own
  real `deps/` and `_build/` directories (copies, not symlinks: `deps.get` rewrites
  them at each step, and a symlink would rewrite the user's).
- The prepare step (`cp -a deps _build/<env>`) is project-specific. Quillex should
  run a user-editable "prepare" command and a "test" command per repository, with
  the Mix pair offered as the default when `mix.exs` exists.
- A candidate that cannot build is `skip` (exit 125), not `bad`. The default test
  wrapper should map "prepare failed" to 125.

## C.3 Bisect mechanics

**`git bisect run <cmd>`: exit-code contract** (scratch repository, 16 commits, bug
introduced in `c11`):

| Script's exit code on a commit | Meaning | Observed |
|---|---|---|
| 0 | good | – |
| 1 … 124 | bad | codes 1 and 124: `214212998e… is the first bad commit` … `bisect found first bad commit`, run exits 0 |
| 125 | skip this commit | with `c10` and `c11` untestable: `There are only 'skip'ped commits left to test.` / `The first bad commit could be any of:` + 3 ids / `We cannot bisect more!` / `error: bisect run cannot continue any more`, **run exits 2** |
| 126, 127 | bad | found `c11`, run exits 0. If the *first* run returns 126/127, git re-tests the known good commit; a missing script gives `error: bogus exit code 127 for good revision`, run exits 1 |
| ≥ 128 | abort the run | `error: bisect run failed: exit code 128 from '…' is < 0 or >= 128`. The run's own exit status varied: 128 → 128, 129 → 127, 130 → 126, 255 → 1. Treat **any non-zero status that is not 2** as "aborted", and read stderr |

After an aborted run the session is still open (`git bisect log` exits 0): the user
can go on by hand. A successful run prints the culprit's `git show --stat` after
the `is the first bad commit` line and leaves the session open at that commit;
`refs/bisect/bad` names the culprit and `git bisect log` ends with
`# first bad commit: [<id>] <subject>`. Parse that line, not the prose.

**Log and replay.**

```
$ git bisect log
git bisect start
# status: waiting for both good and bad commits
# bad: [b3891fe1…] Four spex that failed for their own reasons, and the list of known failures
git bisect bad b3891fe15d70c0d73264de011a1dfccb09482088
# status: waiting for good commit(s), bad commit known
# good: [779713bc…] Bundle the full IBM Plex Mono family
git bisect good 779713bc4efeebea1855373ffefca1b8ee469fc4
```

Round trip: `git bisect log > f`, `git bisect reset`, `git bisect replay f` checked
out the same candidate (`1d600e9`) and `git bisect log | diff - f` was empty.

**Skip.** `git bisect skip` recorded `# skip: [7721d5d…] …` /
`git bisect skip 7721d5d…`, created `refs/bisect/skip-7721d5d…`, and chose a
neighbour: `Bisecting: 31 revisions left to test after this (roughly 5 steps)`.

**Undo a wrong answer.** There is no `git bisect undo`. Edit the log and replay:

```
$ git bisect bad                         # the wrong answer
Bisecting: 27 revisions left to test after this (roughly 5 steps)
[0f02174…] Merge the warnings cleanup from main into the product pass

$ git bisect log > bisect.log
$ head -n -2 bisect.log > bisect.fixed.log     # drop the last "# bad: …" comment and its "git bisect bad <id>" line
$ git bisect replay bisect.fixed.log
Previous HEAD position was 0f02174 …
HEAD is now at b3891fe …
status: waiting for both good and bad commits
Bisecting: 31 revisions left to test after this (roughly 5 steps)
[1d600e91fe18d8c6c90eb8cd031444108675748a] Format the two demo spex
```

Back on the commit that was answered wrongly, ready for the right answer. In
Quillex: keep the answers as a list, drop the last, write the log, replay. Replay
moves the working files twice (to the start, then to the candidate), which is one
more reason to do it in a worktree.

**How much is left, without `visualize`.**

```
$ git rev-list --bisect-vars refs/bisect/bad --not $(git for-each-ref --format='%(objectname)' 'refs/bisect/good-*')
bisect_rev='6b88760d33ec603e3e9b47fc28d677ce9be249e5'
bisect_nr=62          # revisions left to test after this one
bisect_good=62        # left if this one is good
bisect_bad=62         # left if this one is bad
bisect_all=126        # candidates in the range now
bisect_steps=6
```

`bisect_nr` and `bisect_steps` are the same numbers `git bisect` prints
(`62 revisions left to test after this (roughly 6 steps)`); after one more `good`
they read 31 / 5 with `bisect_all=63`. `git rev-list --count refs/bisect/bad --not
<goods>` gives `bisect_all` directly. Skipped commits are still counted; subtract
`refs/bisect/skip-*` that fall in the range for an honest "at most N left".

**Resuming a session found in progress.** Per worktree:

| Check | Bisecting | Not bisecting |
|---|---|---|
| `git bisect log` exit status | 0 | 1, `error: We are not bisecting.` |
| file at `git rev-parse --git-path BISECT_LOG` | exists | absent |
| `git rev-parse --git-path BISECT_START` content | the branch name or commit id to return to | absent |
| `git status` (human form) | `You are currently bisecting, started from branch '<x>'.` | – |

`git status --porcelain=v2 --branch` only says `# branch.head (detached)`: it does
not mention bisect, so use the file check. That covers a session started in a
terminal and one left by a crash; everything needed to rebuild the UI is in
`git bisect log`, `refs/bisect/*` and `BISECT_EXPECTED_REV`.

**`--first-parent`.** A bug introduced on a side branch (`s1`), merged with
`--no-ff`:

```
git bisect start HEAD c16                 -> ba6338a… is the first bad commit  -> s1
git bisect start --first-parent HEAD c16  -> adc06d2… is the first bad commit  -> merge side
```

A `BISECT_FIRST_PARENT` file marks the mode. Useful default for repositories merged
by pull request: it answers "which merge", and only whole merges need to build.

**`--no-checkout` and `BISECT_HEAD`.** With a tracked file modified:

```
$ git bisect start --no-checkout c16 c0
Bisecting: 7 revisions left to test after this (roughly 3 steps)
[c84b06b…] c8
worktree dirty file kept:  M stable.txt   BISECT_HEAD: c84b06b = c8
BISECT_ANCESTORS_OK BISECT_EXPECTED_REV BISECT_HEAD BISECT_LOG BISECT_NAMES BISECT_START BISECT_TERMS
```

The working files and `HEAD` do not move; the candidate is the `BISECT_HEAD` ref. A
test that reads it (`git show BISECT_HEAD:code.txt | grep …`) found the culprit
through `git bisect run`. This suits tests that can run from an exported tree
(`git archive BISECT_HEAD`, `git worktree add`), not a Mix project that must be
checked out to compile. The worktree approach gives the same safety with a real
tree.

**`git bisect reset` edge cases.**

| Situation | Result |
|---|---|
| Started on a branch; another process moved that branch meanwhile (`BISECT_START=main`) | Reset checks out `main` **at its new tip** (`now on: main at c12`). The files are not what the user left. Compare `git rev-parse <branch>` with the commit recorded at start and say so |
| Started from a detached HEAD (`BISECT_START=<full id>`) | Returns to that commit: `HEAD is now at 313a8ac c15` |
| Working file edited, and it differs between the candidate and the original | Refused, **session stays open**: `error: Your local changes to the following files would be overwritten by checkout:` / `data.txt` / `Please commit your changes or stash them before you switch branches.` / `Aborting` / `error: could not check out original HEAD 'main'. Try 'git bisect reset <commit>'.` exit 1 |
| The same, then `git bisect reset HEAD` | Session ends, HEAD stays detached on the candidate, the edit is kept (`M data.txt`) |
| Working file edited, identical in both commits | Reset succeeds and carries the edit along (`M stable.txt`) |
| `git bisect reset -q` | Not an option: `error: '-q' is not a valid commit` |

For a worktree session, leaving is `git bisect reset` followed by keeping the
worktree for next time, or `git worktree remove --force <dir>`; neither touches the
main checkout.

## C.4 Bisecting in the real checkout: what git refuses and what it carries

Scratch repository, 16 commits; `late.txt` is added in `c6`; `build.log` is tracked
from `c9` to `c12` and ignored from `c13`.

| Local state when bisect starts or steps | What git did |
|---|---|
| (a) Uncommitted edit to a file every candidate changes | **Refused.** `Bisecting: 7 revisions left to test after this (roughly 3 steps)` / `error: Your local changes to the following files would be overwritten by checkout:` / `data.txt` / `Please commit your changes or stash them before you switch branches.` / `Aborting`, exit 1. No session is left behind (`bisecting: no`), HEAD still on `main`, edit intact |
| (b) Uncommitted edit to a file no candidate changes | **Carried silently.** The session starts; `M stable.txt` is present at `c8`, at `c12`, and after reset. Every test runs against the candidate *plus the user's uncommitted edit* |
| (c) Untracked file that a candidate also contains | **Refused.** `error: The following untracked working tree files would be overwritten by checkout:` / `late.txt` / `Please move or remove them before you switch branches.` / `Aborting`, exit 1; no session; the file keeps the user's content |
| (d) Untracked file no candidate contains | **Carried silently**, present at every candidate |
| (e) **Ignored** file that an older candidate tracks | **Overwritten and then deleted, silently.** `build.log` held `precious local build output`; at candidate `c12` it reads `tracked log from c9`; after `git bisect reset`: `build.log is GONE`. Exit 0 throughout, no message. `-c checkout.overwriteIgnore=false` made no difference |
| (f) Edit made *during* the session that blocks the next move | The answer **is recorded**, the checkout is refused, exit 1, session open, HEAD on the old candidate. After removing the edit, repeating `git bisect good` moves on (and logs the answer a second time, harmlessly) |

Unsaved buffers are invisible to git in every row.

What Quillex must do itself if it ever bisects in the real checkout:

- Before starting: require all buffers saved; require `git status --porcelain=v2 -z`
  to show no tracked changes (rows a, b) or snapshot them first; list untracked
  files (rows c, d); and check ignored files against the range
  (`git ls-files -o -i --exclude-standard -z` intersected with
  `git log --name-only <good>..<bad>`), because row (e) loses data with no warning
  from git.
- At each step: reload or mark every open buffer whose file changed or vanished.
- On leaving: detect a moved branch.

In a worktree none of these rows can occur for the user's files.

## C.5 Recommendation for the open question

**Default location: a dedicated worktree, reused across sessions**, at
`$XDG_CACHE_HOME/quillex/bisect/<repo-name>-<short hash of the repository path>/`
(falling back to `~/.cache/quillex/bisect/…`), created with
`git -c core.hooksPath=/dev/null worktree add --detach <dir> <bad>`.

- Outside the repository directory, so it is never in the user's file tree, search
  results or sidebar, never needs a `.gitignore` entry, and is not swept up by
  tools that walk the project.
- On the same filesystem as home in the common case, so a reflink copy is used
  where the filesystem supports it (`cp -a --reflink=auto`); on ext4 the plain copy
  of `deps` + `_build/test` took 0.21 s.
- One per repository, kept between sessions: the first test result took ≈ 7.3 s in
  a fresh worktree and a kept one skips the copy and most of the compile.
- If a project has dependencies given by relative path (`../spex` under
  `QUILLEX_LOCAL_DEPS=1`), a worktree elsewhere breaks them. The prepare command is
  where that is handled; the default should use the pinned (git) dependencies.

The one sentence for the UI: **"Bisect runs in a separate copy of the project, so
your files and unsaved work stay exactly as they are."** The real checkout is an
explicit, second choice ("Bisect here instead: your files will change at every
step"), gated by the checks in C.4.

---

# Recommendations, in one place

1. **Patches:** build from `-U3`; apply with `git apply --whitespace=nowarn
   --no-ignore-whitespace [--cached] [--reverse] -- <file>`; rules A.2, A.3, A.4;
   exact counts, no `--recount`; never `--unidiff-zero`, `-3`, `-C`, `--reject`.
2. **Staleness:** compare both blob ids from the `--full-index` header with
   `git ls-files -s` and `git hash-object` before applying; treat exit 1 +
   `error: <path>: patch does not apply` as "out of date", refresh, do not retry.
3. **Lock:** exit 128 + `fatal: Unable to create '…index.lock': File exists.`;
   retry 50/100/200/400/800 ms through the single writer; then ask; never delete
   the lock unprompted.
4. **Discard:** `git hash-object -w --no-filters` + `git update-ref
   refs/quillex/discards/<id>` + a journal with the reversed patch; restore by
   `git apply <patch>` or `git cat-file blob <ref>`. Never `git stash`.
5. **Commit:** `git commit --cleanup=whitespace -F <tempfile>` with
   `GIT_EDITOR=false`; pre-flight identity with `git var GIT_AUTHOR_IDENT`; show
   stderr verbatim; hooks on; cancellable.
6. **Running git:** one module; `Port.open({:spawn_executable, sh}, args: ["-c",
   ~s(exec "$@" 2>"$0"), errfile, git | args])` inside a `Task`; cancel with
   `kill -TERM -- -<os_pid>`; the sets in B.6; a trust gate for repositories that
   configure programs.
7. **Bisect:** in a reused worktree under the user cache directory; per-repository
   prepare and test commands; unbuildable candidate = 125; expect ≈ 8 s per step
   here because `mix.lock` changes at most commits.

---

# Appendix: prototype scripts

Run with `elixir <script>`; no Mix project is needed. They were run with Elixir
1.18.4 on OTP 28 (the version active outside the project directory; the project
itself uses 1.20.2). They are prototypes: the command-line wrapper in the first one exists
only to drive the experiments.

## `gitpatch.exs`: parse a diff, build a partial patch, apply it

```elixir
# gitpatch.exs — prototype: stage / unstage / discard a hunk or selected lines.
# Run:  elixir gitpatch.exs <repo> show|patch|apply <stage|unstage|discard> <path> [hunk_no] [all|i,j,k]
# Environment: CTX=3 (default) or CTX=0 for -U0 patches (adds --unidiff-zero on apply).
#              OLDPATH=<old name> when <path> is the new name of a staged rename.
# Everything is binary-safe: no String.* function that assumes UTF-8 touches file content.

defmodule GitProto.Git do
  @base_env [
    {~c"LC_ALL", ~c"C"},
    {~c"GIT_TERMINAL_PROMPT", ~c"0"},
    {~c"GIT_PAGER", ~c"cat"}
  ]

  # Runs git with an argument list. Returns {exit_status, output}. stderr is merged:
  # the commands used here print nothing on stderr when they succeed.
  def run(repo, args, env \\ []) do
    git = System.find_executable("git")

    full = [
      "-c", "core.quotePath=false",
      "-c", "color.ui=false",
      "-c", "core.fsmonitor=false"
      | args
    ]

    port =
      Port.open({:spawn_executable, git}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        :hide,
        args: full,
        cd: repo,
        env: @base_env ++ env
      ])

    collect(port, [])
  end

  defp collect(port, acc) do
    receive do
      {^port, {:data, d}} -> collect(port, [d | acc])
      {^port, {:exit_status, s}} -> {s, IO.iodata_to_binary(Enum.reverse(acc))}
    end
  end
end

defmodule GitProto.Patch do
  # parse/1 returns %{header: [binary], hunks: [hunk]}
  # hunk: %{old_start, old_count, new_start, new_count, section, lines}
  # line: {kind, text, eol?} with kind in [:ctx, :del, :add]; eol? is false when the
  # line is followed by "\ No newline at end of file".

  def parse(diff) when is_binary(diff) do
    lines = :binary.split(diff, "\n", [:global])
    lines = if List.last(lines) == "", do: Enum.drop(lines, -1), else: lines
    {header, rest} = Enum.split_while(lines, &(not match?(<<"@@ -", _::binary>>, &1)))
    %{header: header, hunks: parse_hunks(rest, [])}
  end

  defp parse_hunks([], acc), do: Enum.reverse(acc)

  defp parse_hunks([<<"@@ -", after_minus::binary>> | rest], acc) do
    [old, after_old] = :binary.split(after_minus, " +")
    [new, section] = :binary.split(after_old, " @@")
    {os, oc} = range(old)
    {ns, nc} = range(new)
    {body, rest} = take_body(rest, oc, nc, [])

    hunk = %{
      old_start: os,
      old_count: oc,
      new_start: ns,
      new_count: nc,
      section: section,
      lines: body_lines(body, [])
    }

    parse_hunks(rest, [hunk | acc])
  end

  # The body is counted, not scanned for "@@": a removed line whose text starts
  # with "@ -" would otherwise look like "-@ -..." — and one starting "@@ -" as a
  # context line cannot be confused either, because counting never looks at it.
  defp take_body([<<"\\", _::binary>> = l | rest], oc, nc, acc), do: take_body(rest, oc, nc, [l | acc])
  defp take_body(rest, 0, 0, acc), do: {Enum.reverse(acc), rest}
  defp take_body([<<" ", _::binary>> = l | rest], oc, nc, acc), do: take_body(rest, oc - 1, nc - 1, [l | acc])
  defp take_body([<<"-", _::binary>> = l | rest], oc, nc, acc), do: take_body(rest, oc - 1, nc, [l | acc])
  defp take_body([<<"+", _::binary>> = l | rest], oc, nc, acc), do: take_body(rest, oc, nc - 1, [l | acc])

  defp range(r) do
    case :binary.split(r, ",") do
      [s] -> {String.to_integer(s), 1}
      [s, c] -> {String.to_integer(s), String.to_integer(c)}
    end
  end

  defp body_lines([], acc), do: Enum.reverse(acc)
  defp body_lines([<<"\\", _::binary>> | rest], [{k, t, _} | acc]), do: body_lines(rest, [{k, t, false} | acc])
  defp body_lines([<<" ", t::binary>> | rest], acc), do: body_lines(rest, [{:ctx, t, true} | acc])
  defp body_lines([<<"-", t::binary>> | rest], acc), do: body_lines(rest, [{:del, t, true} | acc])
  defp body_lines([<<"+", t::binary>> | rest], acc), do: body_lines(rest, [{:add, t, true} | acc])

  # direction :forward -> the patch is applied as written  (stage: git apply --cached)
  # direction :reverse -> the patch is applied with --reverse
  #                       (unstage: --cached --reverse; discard: --reverse)
  # selections: [{hunk, :all | MapSet of indexes into hunk.lines}], in file order.
  def build(header, selections, direction) do
    {hunks, _delta} =
      Enum.map_reduce(selections, 0, fn {hunk, sel}, delta ->
        lines = select(hunk.lines, sel, direction)
        old_count = Enum.count(lines, fn {k, _, _} -> k in [:ctx, :del] end)
        new_count = Enum.count(lines, fn {k, _, _} -> k in [:ctx, :add] end)

        # forward: selection never alters the old side, so old_start is authoritative.
        # reverse: selection never alters the new side, so new_start is authoritative.
        # The other side's start is derived (a start with count 0 names the line before).
        {old_start, new_start} =
          case direction do
            :forward ->
              first = if hunk.old_count == 0, do: hunk.old_start + 1, else: hunk.old_start
              {hunk.old_start, if(new_count == 0, do: first - 1, else: first) + delta}

            :reverse ->
              first = if hunk.new_count == 0, do: hunk.new_start + 1, else: hunk.new_start
              {if(old_count == 0, do: first - 1, else: first) + delta, hunk.new_start}
          end

        if Enum.any?(lines, fn {k, _, _} -> k != :ctx end) do
          d = if direction == :forward, do: new_count - old_count, else: old_count - new_count
          {render(old_start, old_count, new_start, new_count, hunk.section, lines), delta + d}
        else
          {[], delta}
        end
      end)

    IO.iodata_to_binary([Enum.map(header, &[&1, "\n"]), hunks])
  end

  # File header for a hunk-level patch.
  # A "new file", "deleted file", rename or mode header describes the whole change to
  # the file. Sent with only some hunks or lines it is wrong, and git says so
  # ("deleted file x still has contents", "new file x depends on old contents") or,
  # for a rename, silently moves the whole file back to its old name. So:
  #   - rename and mode lines are never sent with a hunk: the patch is a plain
  #     modification of the path that exists in the target;
  #   - "new file" / "deleted file" are kept when the whole content is selected
  #     (that is what creates or removes the index entry), and where the target has
  #     no such file yet (staging part of a new file; unstaging part of a deletion).
  # Names are copied from the ---/+++ lines byte for byte, quoting and trailing tab
  # included, so no path is ever parsed or re-quoted here.
  def header(header, direction, whole?) do
    new_file? = Enum.any?(header, &match?(<<"new file mode ", _::binary>>, &1))
    deleted? = Enum.any?(header, &match?(<<"deleted file mode ", _::binary>>, &1))

    cond do
      whole? and (new_file? or deleted?) -> header
      direction == :forward and new_file? -> header
      direction == :reverse and deleted? -> header
      true -> plain_header(header, direction)
    end
  end

  defp plain_header(header, direction) do
    <<"--- ", old::binary>> = Enum.find(header, &match?(<<"--- ", _::binary>>, &1))
    <<"+++ ", new::binary>> = Enum.find(header, &match?(<<"+++ ", _::binary>>, &1))

    # the path present in the target: the old side when applying forward, the new
    # side when applying in reverse; fall back to the other when it is /dev/null
    {a, b} =
      case {direction, old, new} do
        {_, "/dev/null", _} -> {swap(new, "b/", "a/"), new}
        {_, _, "/dev/null"} -> {old, swap(old, "a/", "b/")}
        {:forward, _, _} -> {old, swap(old, "a/", "b/")}
        {:reverse, _, _} -> {swap(new, "b/", "a/"), new}
      end

    ["diff --git " <> strip_tab(a) <> " " <> strip_tab(b), "--- " <> a, "+++ " <> b]
  end

  defp swap(<<?", from::binary-size(2), rest::binary>>, from, to), do: <<?", to::binary, rest::binary>>
  defp swap(<<from::binary-size(2), rest::binary>>, from, to), do: <<to::binary, rest::binary>>

  defp strip_tab(name) do
    case :binary.split(name, "\t") do
      [n, ""] -> n
      _ -> name
    end
  end

  defp select(lines, :all, _), do: lines

  defp select(lines, sel, direction) do
    lines
    |> Enum.with_index()
    |> Enum.flat_map(fn {{kind, text, eol} = line, i} ->
      cond do
        kind == :ctx -> [line]
        MapSet.member?(sel, i) -> [{:picked, line}]
        direction == :forward and kind == :del -> [{:ctx, text, eol}]
        direction == :forward and kind == :add -> []
        direction == :reverse and kind == :add -> [{:ctx, text, eol}]
        direction == :reverse and kind == :del -> []
      end
    end)
    |> fix_eof(direction)
    |> Enum.map(fn
      {:picked, line} -> line
      line -> line
    end)
  end

  # End-of-file rule. A line without a trailing newline can only be the last line of
  # its side. Selection can leave such a line with lines after it, and git apply then
  # joins the two lines silently ("b" + "b\n" became "bb\n" in the index). So:
  #   forward: an unselected "-x<no eol>" (now context) followed by a kept "+" line
  #            becomes "-x<no eol>" then "+x": the old last line gains its newline.
  #   reverse: a selected "-x<no eol>" followed by an unselected "+" line (now context)
  #            is written as "-x" with a newline.
  defp fix_eof(lines, direction) do
    case Enum.split_while(lines, &(not no_eol_old?(&1, direction))) do
      {_, []} ->
        lines

      {before, [d | rest]} ->
        follows? = Enum.any?(rest, &follower?(&1, direction))

        case {direction, d, follows?} do
          {:forward, {:ctx, text, false}, true} -> before ++ [{:del, text, false}, {:add, text, true} | rest]
          {:reverse, {:picked, {:del, text, false}}, true} -> before ++ [{:del, text, true} | rest]
          _ -> lines
        end
    end
  end

  # Only a line that was "-" in the original hunk can be an old-side last line that
  # has "+" lines after it; a context line without newline is last on both sides.
  defp no_eol_old?({:ctx, _, false}, :forward), do: true
  defp no_eol_old?({:picked, {:del, _, false}}, :reverse), do: true
  defp no_eol_old?(_, _), do: false

  defp follower?({:picked, {:add, _, _}}, :forward), do: true
  defp follower?({:ctx, _, _}, :reverse), do: true
  defp follower?(_, _), do: false

  defp render(os, oc, ns, nc, section, lines) do
    [
      "@@ -#{os},#{oc} +#{ns},#{nc} @@",
      section,
      "\n",
      Enum.map(lines, fn {k, t, eol} ->
        [prefix(k), t, "\n", if(eol, do: [], else: "\\ No newline at end of file\n")]
      end)
    ]
  end

  defp prefix(:ctx), do: " "
  defp prefix(:del), do: "-"
  defp prefix(:add), do: "+"
end

defmodule GitProto.CLI do
  alias GitProto.{Git, Patch}

  def main([repo, cmd, op, path | rest]) do
    ctx = System.get_env("CTX", "3")
    # A staged rename only shows as a rename when both names are in the pathspec.
    old_path = if p = System.get_env("OLDPATH"), do: [p], else: []

    diff_args =
      ["diff", "--no-color", "--no-ext-diff", "--no-textconv", "--no-relative", "--full-index",
       "--src-prefix=a/", "--dst-prefix=b/", "-M", "-U" <> ctx] ++
        if(op == "unstage", do: ["--cached"], else: []) ++ ["--", path] ++ old_path

    {0, diff} = Git.run(repo, diff_args)
    parsed = Patch.parse(diff)

    case cmd do
      "show" ->
        IO.binwrite(Enum.map(parsed.header, &[&1, "\n"]))

        for {h, n} <- Enum.with_index(parsed.hunks) do
          IO.binwrite("hunk #{n}: -#{h.old_start},#{h.old_count} +#{h.new_start},#{h.new_count}\n")

          for {{k, t, eol}, i} <- Enum.with_index(h.lines) do
            IO.binwrite(["  [#{i}] ", Atom.to_string(k), " ", t, if(eol, do: "", else: "  <no-eol>"), "\n"])
          end
        end

      _ ->
        [hunk_no, sel] = rest

        if parsed.hunks == [] do
          IO.binwrite("no text hunks for this path (unchanged, binary, or mode-only)\n")
          System.halt(3)
        end

        hunk = Enum.at(parsed.hunks, String.to_integer(hunk_no))

        sel =
          if sel == "all",
            do: :all,
            else: sel |> String.split(",") |> Enum.map(&String.to_integer/1) |> MapSet.new()

        direction = if op == "stage", do: :forward, else: :reverse
        whole? = sel == :all and length(parsed.hunks) == 1
        patch = Patch.build(Patch.header(parsed.header, direction, whole?), [{hunk, sel}], direction)

        if :binary.match(patch, "\n@@ -") == :nomatch do
          IO.binwrite("nothing selected: no patch\n")
          System.halt(3)
        end

        if cmd == "patch" do
          IO.binwrite(patch)
        else
          flags =
            case op do
              "stage" -> ["--cached"]
              "unstage" -> ["--cached", "--reverse"]
              "discard" -> ["--reverse"]
            end

          flags = flags ++ if(ctx == "0", do: ["--unidiff-zero"], else: [])
          file = Path.join(System.tmp_dir!(), "qlx-patch-#{System.unique_integer([:positive])}.diff")
          File.write!(file, patch)
          args = ["apply", "--whitespace=nowarn", "--no-ignore-whitespace"] ++ flags ++ ["--", file]
          {status, out} = Git.run(repo, args)
          File.rm!(file)
          IO.binwrite(["--- patch ---\n", patch, "--- end ---\n"])
          IO.binwrite(["$ git ", Enum.join(args, " "), "\nexit=#{status}\n", out])
          System.halt(status)
        end
    end
  end
end

GitProto.CLI.main(System.argv())
```

## `git_runner.exs`: the one function that runs git

Output of its self-test in the Quillex clone:

```
ok: {:ok, "b3891fe15d70c0d73264de011a1dfccb09482088\n"}
failure: {:error, {:exit, 128, "", "fatal: Needed a single revision\n"}}
status bytes: 151
timeout after 303 ms: {:error, :timeout}
leftover sleep processes: ""
task: {:ok, ""}
```

```elixir
# git_runner.exs — prototype of the one function that runs git.
#   elixir git_runner.exs <repo>
defmodule GitProto.Runner do
  @moduledoc false

  # Flags that go before the subcommand on every call.
  @always [
    "--no-pager",
    "--literal-pathspecs",
    "-c", "core.quotePath=false",
    "-c", "color.ui=false",
    "-c", "core.fsmonitor=false",
    "-c", "core.safecrlf=false"
  ]

  @env_always [
    {~c"LC_ALL", ~c"C"},
    {~c"LANGUAGE", false},
    {~c"GIT_TERMINAL_PROMPT", ~c"0"},
    {~c"GIT_PAGER", ~c"cat"},
    {~c"GIT_EDITOR", ~c"false"},
    {~c"GIT_EXTERNAL_DIFF", false},
    {~c"GIT_DIR", false},
    {~c"GIT_WORK_TREE", false},
    {~c"GIT_INDEX_FILE", false}
  ]

  # :read    never takes index.lock, runs no hook
  # :write   index/ref plumbing issued by the editor itself: locks, but no hook
  # :commit  the user's own commit: hooks, signing and identity all apply
  defp profile(:read), do: {[{~c"GIT_OPTIONAL_LOCKS", ~c"0"}], ["-c", "core.hooksPath=/dev/null"]}
  defp profile(:write), do: {[], ["-c", "core.hooksPath=/dev/null"]}
  defp profile(:commit), do: {[], []}

  @doc """
  Runs `git <args>` in `repo`. Returns {:ok, stdout} | {:error, {:exit, status, stdout, stderr}}
  | {:error, :timeout}. stdout and stderr are separate binaries; nothing is decoded.
  """
  def run(repo, args, opts \\ []) do
    {env, pre} = profile(Keyword.get(opts, :profile, :read))
    timeout = Keyword.get(opts, :timeout, 10_000)
    git = System.find_executable("git")
    sh = System.find_executable("sh")
    err = Path.join(System.tmp_dir!(), "qlx-git-#{System.unique_integer([:positive])}.err")

    # The script text is a constant. The stderr file is $0 and git's argv is "$@":
    # no user data is ever parsed by the shell.
    port =
      Port.open({:spawn_executable, sh}, [
        :binary, :exit_status, :hide,
        args: ["-c", ~s(exec "$@" 2>"$0"), err, git] ++ @always ++ pre ++ args,
        cd: repo,
        env: @env_always ++ env
      ])

    {:os_pid, os_pid} = Port.info(port, :os_pid)
    result = collect(port, os_pid, [], timeout)
    stderr = File.read!(err)
    File.rm!(err)

    case result do
      {0, out} -> {:ok, out}
      {status, out} when is_integer(status) -> {:error, {:exit, status, out, stderr}}
      :timeout -> {:error, :timeout}
    end
  end

  defp collect(port, os_pid, acc, timeout) do
    receive do
      {^port, {:data, d}} -> collect(port, os_pid, [d | acc], timeout)
      {^port, {:exit_status, s}} -> {s, IO.iodata_to_binary(Enum.reverse(acc))}
    after
      timeout ->
        kill(port, os_pid)
        :timeout
    end
  end

  @doc """
  Stops a git that is no longer wanted. The port's child is its own session and
  process-group leader, so signalling the negative pid reaches git and everything it
  started (hooks, a `bisect run` script). Closing the port alone only closes the pipes.
  """
  def kill(port, os_pid) do
    Port.close(port)
    System.cmd("kill", ["-TERM", "--", "-#{os_pid}"], stderr_to_stdout: true)

    receive do
      {^port, _} -> :ok
    after
      0 -> :ok
    end
  end
end

[repo] = System.argv()
alias GitProto.Runner
IO.inspect(Runner.run(repo, ["rev-parse", "HEAD"]), label: "ok")
IO.inspect(Runner.run(repo, ["rev-parse", "--verify", "nope^{commit}"]), label: "failure")
IO.inspect(Runner.run(repo, ["status", "--porcelain=v2", "-z"]) |> elem(1) |> byte_size(), label: "status bytes")
{us, r} = :timer.tc(fn -> Runner.run(repo, ["-c", "alias.slow=!sleep 600", "slow"], timeout: 300) end)
IO.inspect(r, label: "timeout after #{div(us, 1000)} ms")
Process.sleep(200)
{out, _} = System.cmd("pgrep", ["-f", "sleep 600"])
IO.inspect(out, label: "leftover sleep processes")

# The same thing as a cancellable task: the caller keeps the pid and kills it.
task = Task.async(fn -> Runner.run(repo, ["log", "--all", "-p", "-G", "zz_never"], timeout: 60_000) end)
IO.inspect(Task.await(task), label: "task", limit: 3)
```

## `commit_port.exs`: how a port can hand git a commit message

```elixir
# commit_port.exs <repo> — how can an Elixir port give `git commit` its message?
[repo] = System.argv()
git = System.find_executable("git")
env = [{~c"LC_ALL", ~c"C"}, {~c"GIT_TERMINAL_PROMPT", ~c"0"}, {~c"GIT_EDITOR", ~c"false"}]

open = fn exe, args ->
  Port.open({:spawn_executable, exe}, [:binary, :exit_status, :stderr_to_stdout, :hide, args: args, cd: repo, env: env])
end

collect = fn collect, port, acc, timeout ->
  receive do
    {^port, {:data, d}} -> collect.(collect, port, [d | acc], timeout)
    {^port, {:exit_status, s}} -> {s, IO.iodata_to_binary(Enum.reverse(acc))}
  after
    timeout -> {:timeout, IO.iodata_to_binary(Enum.reverse(acc))}
  end
end

head = fn ->
  {out, 0} = System.cmd(git, ["log", "-1", "--format=%h %s"], cd: repo)
  String.trim(out)
end

msg = "Subject via port\n\nBody line with \"quotes\", $HOME, `ticks`, 'single' and # hash.\n# a comment-looking line\n"

IO.puts("== 1. git commit -F - with the message written to the port's stdin")
p = open.(git, ["commit", "--allow-empty", "-F", "-"])
Port.command(p, msg)
r = collect.(collect, p, [], 2_000)
IO.inspect(r, label: "after 2s")
{:os_pid, os_pid} = Port.info(p, :os_pid)
IO.puts("git still alive? #{File.exists?("/proc/#{os_pid}")}   HEAD: #{head.()}")
IO.puts("-- Port.close/1 closes git's stdin (EOF). No exit status can be read after it:")
Port.close(p)
Process.sleep(300)
IO.puts("git still alive? #{File.exists?("/proc/#{os_pid}")}   HEAD after close: #{head.()}")

IO.puts("\n== 2. git commit -F <tempfile>")
file = Path.join(repo, ".git/quillex-commit-msg-#{System.unique_integer([:positive])}")
File.write!(file, msg)
IO.inspect(collect.(collect, open.(git, ["commit", "--allow-empty", "-F", file]), [], 5_000))
File.rm!(file)
IO.puts("HEAD: #{head.()}")

IO.puts("\n== 3. git commit -m <message as one argv element>")
IO.inspect(collect.(collect, open.(git, ["commit", "--allow-empty", "-m", String.replace(msg, "via port", "via argv")]), [], 5_000))
{body, 0} = System.cmd(git, ["log", "-1", "--format=%B"], cd: repo)
IO.inspect(body, label: "stored message")

IO.puts("\n== 4. fixed sh wrapper: sh -c 'head -c \"$1\" | git commit -F -' sh <byte_size>  (no user text in the script)")
sh = System.find_executable("sh")
m4 = String.replace(msg, "via port", "via head")
p = open.(sh, ["-c", ~s(head -c "$1" | exec git commit --allow-empty -F -), "sh", Integer.to_string(byte_size(m4))])
Port.command(p, m4)
IO.inspect(collect.(collect, p, [], 5_000))
IO.puts("HEAD: #{head.()}")

IO.puts("\n== 5. large message through -m (limit is MAX_ARG_STRLEN = 131072 bytes on Linux)")
for size <- [100_000, 131_071, 131_072] do
  big = "Subject\n\n" <> :binary.copy("x", size - 9)
  r =
    try do
      {s, out} = collect.(collect, open.(git, ["commit", "--allow-empty", "-m", big]), [], 5_000)
      {s, binary_part(out, 0, min(byte_size(out), 60))}
    rescue
      e -> {:raised, Exception.message(e)}
    catch
      kind, e -> {kind, e}
    end
  IO.inspect(r, label: "size #{size}")
end

IO.puts("\n== 6. Measured: 30 commits each")
time = fn fun ->
  {us, _} = :timer.tc(fn -> for _ <- 1..30, do: fun.() end)
  Float.round(us / 30 / 1000, 2)
end

t_file = time.(fn ->
  f = Path.join(repo, ".git/quillex-commit-msg-#{System.unique_integer([:positive])}")
  File.write!(f, msg)
  {0, _} = collect.(collect, open.(git, ["commit", "--allow-empty", "-q", "-F", f]), [], 5_000)
  File.rm!(f)
end)

t_m = time.(fn -> {0, _} = collect.(collect, open.(git, ["commit", "--allow-empty", "-q", "-m", msg]), [], 5_000) end)

t_sh = time.(fn ->
  p = open.(sh, ["-c", ~s(head -c "$1" | exec git commit --allow-empty -q -F -), "sh", Integer.to_string(byte_size(msg))])
  Port.command(p, msg)
  {0, _} = collect.(collect, p, [], 5_000)
end)

IO.puts("-F tempfile: #{t_file} ms/commit   -m argv: #{t_m} ms/commit   sh+head wrapper: #{t_sh} ms/commit")
```
