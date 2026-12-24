# Diffing in Quillex: what there is to choose, and what we choose

*The explainer for section 7 of `docs/VERSION_CONTROL_BRIEF.md`. Written 2026-12-23
on branch `version-control` (`a4465ae`).*

**How to read the evidence.** **Measured** means it was run that day on this machine
(Linux, 32 cores, git 2.43.0, Elixir 1.20.2 on OTP 28) and the command is given.
**Lead** means it comes from documentation, a mailing list or memory and was not
verified here. **Guess** means a judgement nobody has tested. Timings are medians;
"n=40" is the number of runs. Shell timings come from a small Python loop around
`subprocess.run` (`bench.py`); Elixir timings from `:timer.tc` around `System.cmd`
or a port, so they include starting the process.

**The running example.** Most examples compare two real commits of this repository:

```sh
A=fa356b7                       # origin/main as the brief was written
B=origin/local-work-2026-12     # ab0317b
F=lib/gui/scenes/root/qlx_root_scene.ex    # 4,218 lines at A, 5,358 at B
```

`A..B` is 531 files, +94,677 −2,200. All scratch scripts and their output are in
`/tmp/claude-1000/s/329395125491/scratchpad/diffing/` (`ast.exs`, `patience.exs`,
`feed.exs`, `intra.exs`, `awkward.sh`, `awkward.out`); they are throwaway, and the
numbers below are copied from their output.

## The short version

| Question | Answer | Evidence |
|---|---|---|
| Default line algorithm | **Patience**, with histogram, Myers and minimal one click away | On `F`, patience is +1,948 −808, two lines from the true minimum; histogram is +2,385 −1,245; Myers +2,739 −1,599. All take 4–5ms. 7.1 |
| Who computes line hunks | **git**, always, including for the unsaved buffer | 4.2ms per file from Elixir; 2.6ms for an unsaved 5,360-line buffer through a temp file. 7.7 |
| Who computes detail inside a line | **Elixir**, on the hunks git returns | 77ms for all 272 two-sided hunks in `lib/`; under 8ms for the worst hunk. 7.3 |
| How the unsaved buffer reaches git | A file in a private directory, then `git diff --no-index` | 2.6ms. A port through `head -c` is as fast (2.7ms) and writes nothing. 7.7 |
| `--color-moved` | Exists only as colour. It can be parsed reliably, but says only *that* a line moved, never *where to* | 7.2 |
| Structural diff | Not for the first release; two cheap checks from Elixir's own parser are worth having later | "Only formatting changed" takes 32ms on 5,359 lines. 7.4 |

One finding changes how every command must be written: **this machine's
`~/.gitconfig` sets `diff.algorithm = patience`.** A bare `git diff` here is not
git's default. **Measured:** `git diff --no-index --shortstat old.ex new.ex` reports
+1,948 −808; with `GIT_CONFIG_GLOBAL=/dev/null` it reports +2,739 −1,599. Quillex
must pass every option it cares about explicitly (see "Flags Quillex always passes"
at the end of 7.2) or two users will see different diffs of the same commits.

---

## 7.1 Line algorithms

A diff algorithm answers one question: *which lines of the old file are the same
lines in the new file?* Everything else is deleted or added. There is rarely one
right answer. Source code is full of lines that repeat (`end`, blank lines,
`{:noreply, scene}`), and an algorithm is free to decide that the `end` of one
function "is" the `end` of an unrelated one. The algorithms differ in how they
resist that temptation.

### Myers (git's default)

**Plainly.** Find the fewest lines to delete and add. It does not care which lines
it keeps, only that it keeps as many as possible.

**Technically.** Myers' 1986 O(ND) algorithm: a shortest path through the edit
graph, where N is the total length and D the size of the difference. Fast when
the files are similar, quadratic when they are not. git's version (xdiff) searches
from both ends and **gives up on optimality when the search gets expensive**
(**Lead**: cost cut-offs in `xdiffi.c`), so its result is not always the minimum.

**Shines** on small edits to similar files, which is most diffs.
**Embarrasses itself** when code is inserted or moved: it keeps short common lines
from unrelated functions and shreds the functions around them.

**Measured, on `F`:** `git diff --diff-algorithm=myers -U0 $A $B -- $F` produces 326
change runs. One reads:

```
@@ -1252 +1231,450 @@ defmodule Quillex.RootScene do
-  def handle_cast({:search_next, _id}, scene) do
+  ... 450 unrelated new lines ...
@@ -1257,2 +1685,250 @@ defmodule Quillex.RootScene do
-  def handle_cast({:search_prev, _id}, scene) do
-    Scenic.Scene.put_child(scene, :buffer_pane, {:action, :find_prev})
+  ... 250 unrelated new lines ...
```

`handle_cast({:search_next, …})` was not touched. It is at line 1252 in the old file
and line 1680 in the new one, identical. Myers reports its first line as replaced by
450 lines, because it preferred to keep the `{:noreply, scene}`, `end` and blank line
that follow as matches for those same lines elsewhere. Patience and histogram both
show the function as unchanged.

### Minimal (`--minimal`)

**Plainly.** Myers without the shortcuts: really the fewest changed lines.

**Technically.** The same search with the cost cut-offs disabled.

**Shines** when you want the smallest patch. **Embarrasses itself** in theory on
huge dissimilar files, where it can be slow, and in practice it has Myers' taste:
smallest is not the same as clearest.

**Measured, on `F`:** +1,946 −806, against Myers' +2,739 −1,599. The shortcuts cost
Myers 793 needless lines on each side here. Time was the same (5.4ms against 5.5ms).

### Patience (`--patience`)

**Plainly.** First find the lines that appear *exactly once* in each file, such as
`def handle_cast({:search_next, _id}, scene) do`. Those are almost certainly the same
line. Pin them, then diff the gaps between pins the same way. Lines like `end`, which
repeat, never get to decide anything.

**Technically.** Take lines unique in both sides; find the longest subsequence of
them that is in the same order in both (patience sorting, O(n log n)); recurse into
each gap; where a gap has no unique common lines, fall back to Myers.

**Shines** when functions are inserted, reordered or grow: signature lines are
unique and hold everything in place.
**Embarrasses itself** when the unique line is a poor anchor. A blank line or a
lone `end` that happens to be unique inside a gap gets pinned and splits one edit
in two.

**Measured, on `F`:** +1,948 −808, 190 change runs: two lines from minimal.

### Histogram (`--histogram`)

**Plainly.** Patience, relaxed: if no line is unique, use the *rarest* lines as
pins instead.

**Technically.** From JGit. Count how often each line occurs in the old side; scan
the new side for the common run that contains the lowest-count line; split there
and recurse. **Lead:** it falls back to Myers when every candidate occurs more than
64 times.

**Shines** in files where nothing is unique, and in the published evidence (below).
**Embarrasses itself** in two ways we can show here.

*It can pick the wrong side of a swap.* Between `A` and `B`, two large blocks of `F`
changed places: the "Go to Line" section (old lines 1808–2565, 758 lines) and the
block starting `# NOTE: SearchBar communicates` (old 2566 onward). A line diff must
call one of them moved. **Measured:**

```
patience    @@ -1807,0 +2195,614 @@      keeps "Go to Line" in place; +1,948 −808
histogram   @@ -1808,758 +2194,0 @@      deletes all 758 lines of it, re-adds it
                                          inside a 1,236-line addition; +2,385 −1,245
```

*It anchors on `end` and lumps unrelated functions.* In
`test/support/test_helpers/oracle.ex`, four `apply_action` clauses were each
rewritten. Myers pairs each old clause with its replacement:

```
-  defp apply_action(document, {:move_cursor, :left, count}),
-    do: %{document | col: max(1, document.col - count)}
+  defp apply_action(document, {:move_cursor, :left, count}) do
+    if document.col == 1 and document.line > 1,
   ...
+  end
 
-  defp apply_action(document, {:move_cursor, :right, count}),
-    do: %{document | col: min(String.length(current_line(document)) + 1, …)}
+  defp apply_action(document, {:move_cursor, :right, count}) do
```

Histogram deletes `:left`, `:right` and `:up` in one nine-line block, then adds the
new `:left` beneath it, with one old `end` kept in the middle as the anchor. The
reader has to pair the clauses by eye.

*The same file shows the blank-line anchor being useful.* Patience and histogram
keep the blank line between `defstruct` and `@type`, so each is shown as its own
change; Myers deletes `defstruct`, the blank and `@type` as one block.

### Anchored (`--anchored=<text>`)

**Plainly.** "Whatever else you do, treat *this* line as unmoved." A manual
override for when the algorithm chose the wrong side of a swap.

**Technically.** Patience, with any line that starts with the given text, and is
unique in both sides, forced to match.

**Measured, on `F`:** it flips the swap above on demand.

```
--anchored='  # ── Go to Line'                 +1,948 −808   190 runs  (as patience)
--anchored='  # NOTE: SearchBar communicates'  +2,340 −1,200 149 runs  (the other side)
--anchored='  end'                             +1,948 −808   (not unique: ignored, silently)
```

**Shines** as a right-click action ("keep this line in place") on one file.
**Embarrasses itself** as a setting: the text is specific to one file, and a
non-unique anchor is ignored without a word.

### Cost

**Measured:** `git diff --no-color -U0 --diff-algorithm=X $A $B -- $F`, n=40.

| Algorithm | One file (`F`) | All 531 files as one patch | Lines on `F` | Runs on `F` |
|---|---|---|---|---|
| myers | 5.4ms | 46.5ms | +2,739 −1,599 | 326 |
| minimal | 5.5ms | 46.1ms | +1,946 −806 | 196 |
| patience | 3.7ms | 43.3ms | +1,948 −808 | 190 |
| histogram | 4.0ms | 42.3ms | +2,385 −1,245 | 142 |

Cost does not separate them. Changing the algorithm can re-run everything at once.

### How often does it matter?

**Measured:** of the 126 Elixir files modified between `A` and `B`, the four
algorithms disagree on **8** (`git diff --numstat` per file per algorithm). Seven
differ by one to four lines. `F` is the eighth, and differs by hundreds. The choice
is invisible on most files and decisive on the big, heavily reorganised one, which
is exactly the file a person most needs help reading.

### What others found

- **Lead** ([Nugroho, Hata, Matsumoto 2019](https://arxiv.org/abs/1902.02467v4),
  abstract only, checked 2026-12-23): diff algorithms gave different code-churn
  figures in 1.7% to 8.2% of commits across 14 Java projects; from manual
  analysis they "strongly recommend using the Histogram algorithm" over Myers
  for code changes. Patience was not the comparison.
- **Lead** (Elijah Newren, git list, 2023-02-14, read on the public-inbox mirror
  because lore.kernel.org refuses automated readers): citing that study, 92.4% to
  98.6% of diffs were identical between Myers and histogram; in a sample of 377
  that differed, for code histogram was better in 62.6%, Myers in 16.9%, equal in
  20.6%. "I agree histogram is not always a win over myers. I just feel it is the
  majority of the time."
- **Lead** (Jeff King, same thread, 2023-02-10): "patience and histogram are very
  eager to use blank lines as anchor points", with an example where Myers reads
  better; "it is not clear to me that patience/histogram is always a win over
  myers." The message is an opinion with one example; it has no counts.

### Recommendation: patience by default

1. On the one file here where the choice matters, patience is within two lines of
   the minimum, and histogram and Myers are not close.
2. Over the whole range patience adds 94,677 lines, histogram 95,117, Myers 95,464
   (brief, section 6).
3. It costs nothing extra.
4. It is the one algorithm simple enough to reimplement: a 100-line pure-Elixir
   patience (`patience.exs`) reports +1,947 −807 on `F`, one line from git's
   +1,948 −808. If we ever compute a diff in-process, it can agree with git's.

This is a judgement from one repository with eight differing files. The published
evidence says "histogram beats Myers", which supports moving off Myers and says
nothing against patience. Histogram stays in the menu as the second choice, and the
algorithm is a per-comparison choice that takes 4ms to change.

---

## 7.2 Every option, sorted

**The table lists every option in `git help diff` (git 2.43).** "Menu" is the
Version Control menu; "Advanced" is advanced settings; "Not offered" means Quillex
either always passes a fixed value or never uses it. The default column is
Quillex's default, not git's.

### Options a user can change

| git flag | Plain label | Tooltip | Default | Where | Reason |
|---|---|---|---|---|---|
| `--diff-algorithm=patience` | Matching: Careful | Lines up functions by their unique lines; best when code was moved or inserted. | **on** | Menu (radio) | 7.1 |
| `--diff-algorithm=histogram` | Matching: Rarest lines | Like Careful, but also uses rarely repeated lines; sometimes groups unrelated changes. | off | Menu (radio) | Second choice in 7.1 |
| `--diff-algorithm=myers` | Matching: Classic | Git's standard method; fast and compact, but can match unrelated `end` lines. | off | Menu (radio) | What `git diff` shows elsewhere |
| `--diff-algorithm=minimal` | Matching: Smallest | Finds the fewest changed lines, even if that is harder to read. | off | Advanced | Same taste as Classic; rarely the one wanted |
| `--anchored=<text>` | Keep this line in place | Forces the diff to treat the chosen line as unmoved and work around it. | none | Menu (right-click on a line, per file) | Fixes a wrong swap (7.1); useless as a global setting |
| `-w` | Ignore all spacing | Hides changes that only add, remove or re-indent spaces and tabs. | off | Menu (radio "Spacing") | The common one after a reformat |
| `-b` | Ignore spacing amount | Treats any run of spaces as one space, but still shows spacing added where there was none. | off | Menu (radio "Spacing") | Safer than `-w` in indentation-sensitive files |
| `--ignore-space-at-eol` | Ignore trailing spaces | Hides changes that only touch spaces at the ends of lines. | off | Menu (radio "Spacing") | |
| `--ignore-cr-at-eol` | Ignore Windows line endings | Hides changes that only switch between Windows and Unix line endings. | **on when the buffer's `line_ending` differs from the base** | Advanced | Without it a CRLF file shows every line changed (7.8) |
| `--ignore-blank-lines` | Ignore blank lines | Hides changes that only add or remove empty lines. | off | Menu (toggle) | **Measured:** changed nothing on `lib/` in `A..B`; cheap to offer |
| `-I<regex>` | Ignore lines matching… | Hides a change when every line in it matches this pattern, for example comments. | none | Advanced | Powerful but needs a regex; see below |
| `-U<n>` | Lines of context | How many unchanged lines to show around each change (inline view only). | 3 | Menu (stepper) | Side by side shows the whole file and always asks git for `-U0` |
| `--inter-hunk-context=<n>` | Join nearby changes | Shows changes as one block when at most this many unchanged lines separate them. | 0 | Advanced | **Measured** on `F`, `-U3`: 77 hunks, 73 at 3, 57 at 10 |
| `-W` | Show whole function | Expands each change to the whole function it is in (inline view only). | off | Menu (toggle) | Only works with the Elixir driver; see below |
| `--indent-heuristic` / `--no-indent-heuristic` | Tidy change boundaries | Shifts a change so it starts and ends at natural breaks instead of mid-block. | **on** | Advanced | See below; no reason to turn it off except to match another tool |
| `-M<n>` | Detect renames | Shows a moved or renamed file as one file, not a deletion and an addition; the slider is how similar they must be. | on, 50% | Menu (toggle); threshold in Advanced | **Measured:** 2 of 531 files; no time cost |
| `--no-renames` | (Detect renames off) | | | Menu (same toggle) | |
| `-C<n>` | Detect copies | Also notices when a new file began as a copy of a changed one. | off | Advanced | **Measured:** 38ms against 1.7ms; finds 1 |
| `--find-copies-harder` | Detect copies from any file | Looks for the original among every file, not only changed ones; slower. | off | Advanced | **Measured:** 90.6ms; finds 2 |
| `-l<num>` | Rename search limit | Stops looking for renames when more files than this were added and deleted. | git's default | Advanced | Only matters on huge diffs; git prints a warning we must surface |
| `-B` | Treat rewrites as new files | Shows a completely rewritten file as old-deleted, new-added instead of a line-by-line mess. | off | Advanced | Niche, harmless |
| `--color-moved=<mode>` | Mark moved lines | Shows lines that were moved, not written, in a different colour. | off | Advanced, later phase | See below |
| `--color-moved-ws=<modes>` | Moved lines: ignore re-indenting | Still counts a block as moved if only its indentation changed. | on with the above | Advanced, later phase | A moved Elixir block usually changes depth |
| `--ignore-submodules=<when>` | Submodules: ignore local edits | Shows a submodule as changed only when its commit changed. | `dirty` | Advanced | 7.8 |
| `--submodule=log` | Submodules: list commits | Shows which commits a submodule gained or lost, not two commit ids. | on | Not offered (fixed) | The two-hash form is unreadable |
| `-a`, `--text` | Show as text anyway | Displays a file git thinks is binary as text. | off | Menu (button on a binary file's placeholder) | Per file, on demand |
| `--textconv` / `--no-textconv` | Use the repository's converters | Shows converted text for files the repository says need it (for example a document format). | on for read-only panes, **off for an editable pane** | Advanced | Converted text is not the file's text; line numbers would lie (7.8) |
| `--merge-base` / `A...B` | Compare: what this branch changed | Shows only what the right side did since the two diverged. | on | Menu ("Compare" section) | 7.6. The UI must name the base |
| `--cached` | Compare: staged | Shows what is staged for the next commit. | | Menu ("Compare" section) | 7.6 |
| `-R` | Swap sides | Shows the comparison the other way round. | off | Menu | Trivial to offer |
| `--diff-filter=…` | Show: added / changed / deleted | Narrows the file list to one kind of change. | all | Menu (sidebar filter) | 500+ files need narrowing; we can also filter our own list |
| `-S<string>`, `-G<regex>`, `--pickaxe-all`, `--pickaxe-regex` | Find changes containing… | Lists only the files (or commits) where this text was added or removed. | | Later phase (history search) | Belongs to log search, not to a two-sided diff |

### Options Quillex fixes or never uses

| git flag | Value | Where | Reason |
|---|---|---|---|
| `-p`, `-u`, `--patch` | on | Not offered | The format we parse |
| `-s`, `--no-patch` | off | Not offered | |
| `--raw`, `--patch-with-raw`, `--patch-with-stat`, `--stat`, `--compact-summary`, `--shortstat`, `--dirstat`, `-X`, `--cumulative`, `--dirstat-by-file`, `--summary` | never | Not offered | Human formats. We use `--name-status -z` and `--numstat -z` and draw our own |
| `--numstat`, `--name-status`, `--name-only`, `-z` | always for lists | Not offered | Machine formats; `-z` is the only safe way to read paths (7.8) |
| `--no-color`, `--color` | `--no-color`, except the moved-lines pass | Not offered | |
| `--word-diff`, `--word-diff-regex`, `--color-words` | never | Not offered | We mark words ourselves (7.3) |
| `--ws-error-highlight`, `--check` | never | Not offered | Trailing-space warnings are an editor feature, not a diff one |
| `--output`, `--output-indicator-*`, `--line-prefix` | never | Not offered | We read stdout; changing `+`/`-` only breaks the parser |
| `--src-prefix=a/ --dst-prefix=b/` (`--default-prefix`) | always | Not offered | Defeats `diff.noprefix` and `diff.mnemonicPrefix` in a user's config |
| `--no-prefix` | never | Not offered | |
| `--full-index`, `--abbrev` | `--full-index` | Not offered | Full blob ids are cache keys |
| `--binary` | only when building a patch to apply | Not offered | Staging needs it; viewing does not |
| `--no-ext-diff`, `--ext-diff` | `--no-ext-diff` | Not offered | A user's external diff tool would replace the output we parse |
| `-D`, `--irreversible-delete` | never | Not offered | Produces patches that cannot be reversed |
| `-O<orderfile>`, `--skip-to`, `--rotate-to` | never | Not offered | We sort the list ourselves |
| `--relative[=<path>]` | on when the project root is below the repository root | Not offered | 7.8 |
| `--find-object` | never | Not offered | Forensics |
| `--exit-code`, `--quiet` | `--quiet` for "is anything different?" | Not offered | |
| `--ita-invisible-in-index` | never | Not offered | |
| `-1 --base`, `-2 --ours`, `-3 --theirs`, `-0` | used by the conflict view | Not offered here | Conflicts get their own design (7.8) |
| `--no-index` | used for unsaved buffers and loose files | Not offered | 7.6, 7.7 |

### Moved lines: is `--color-moved` available as data?

**No. Measured:**

- `git diff --color=never --color-moved=zebra …` on `F`: zero escape codes, and no
  other marker. The information exists only as colour.
- `--word-diff=porcelain --color-moved=zebra`: no moved colours at all.
- There is no `--porcelain` for it.

**But the colours can be parsed reliably**, because we can choose them:

```sh
git -c color.diff.old=red -c color.diff.new=green \
    -c color.diff.oldMoved=magenta -c color.diff.newMoved=cyan \
    -c color.diff.oldMovedAlternative=blue -c color.diff.newMovedAlternative=yellow \
    -c color.diff.meta=normal -c color.diff.frag=normal -c color.diff.func=normal \
    diff --color=always --color-moved=zebra --diff-algorithm=histogram -U0 $A $B -- $F
```

Every `-`/`+` line then starts with exactly one known code. **Measured** counts on
`F` (histogram; 1,245 deleted and 2,385 added lines):

| Mode | Deleted: plain / moved | Added: plain / moved |
|---|---|---|
| `plain` | 218 / 1,027 | 1,027 / 1,358 |
| `blocks` | 275 / 970 | 1,343 / 1,042 |
| `zebra` | 275 / 970 (672 + 298 alternate) | 1,343 / 1,042 (947 + 95 alternate) |
| `dimmed-zebra` | as zebra, with interiors as code `2` and only block edges coloured | |

So 970 of histogram's 1,245 "deleted" lines in `F` were moves. It works across
files in one invocation (2,376 moved lines over the whole range) and costs little:
**Measured** 3.8ms for `F`, 66.5ms for all 531 files against 42ms without.

**What it does not give:** where a block went. Colour says "this line is part of a
moved block" and, in zebra, where one block ends and the next begins. There is no
pairing of a removed block with its new position.

**Recommendation.** When the toggle is on, run the second, coloured pass and use it
only to classify lines as moved (keeping git's rules, such as its minimum block
size and `--color-moved-ws`). To offer "jump to where this went", pair the blocks
ourselves by hashing each moved run's lines, which is a few lines of Elixir once the
runs are known. Do not re-implement the detection. This is not phase 1.

### The indent heuristic

**Plainly.** When a new block is inserted between two identical lines, the diff can
be shown starting at either. The heuristic picks the one that starts at a natural
boundary.

**Measured:** it changes the output of 3 of the 126 modified Elixir files. In
`lib/utils/commands.ex`, with it (git's default):

```
     },
+    %{
+      id: :replace_all,
+      label: "Replace All",
 …
+    },
     %{
       id: :search_filename,
```

and with `--no-indent-heuristic`:

```
     %{
+      id: :replace_all,
+      label: "Replace All",
 …
+    },
+    %{
       id: :search_filename,
```

The first shows a whole map being added. The second shows the insides of one map
and the opening of the next. Leave it on.

### `-I<regex>`

**Measured:** `-I'^[[:space:]]*#'` on `lib/` in `A..B` reduces 419 hunks to 389
(`git diff --diff-algorithm=histogram -U0 -I… $A $B -- lib | grep -c '^@@'`). A
hunk disappears only when *every* changed line in it matches, so a comment edited
next to a code change stays. That rule is the right one, but it needs explaining in
the tooltip. Offer it in Advanced with two presets (Guess): "comment-only changes"
(`^\s*#`) and "`@doc`/`@moduledoc` lines".

### Function context and the Elixir driver

git decides what to print after `@@ … @@`, and where `-W` stops, from a "function
line" pattern. Its default pattern is any line starting with a letter in column 0.
In an Elixir file that is only ever `defmodule`.

git 2.43 has a built-in `elixir` driver, used only for paths that carry the
attribute `diff=elixir`. This repository has no `.gitattributes`.

**Measured** in a scratch repository holding both versions of `oracle.ex`:

```
no attribute     @@ -124,2 +139,7 @@ defmodule Quillex.TestHelpers.Oracle do
diff=elixir      @@ -124,2 +139,7 @@ defp apply_action(document, {:move_cursor, :line_end}),
```

| | Lines of output | First hunk |
|---|---|---|
| `git diff` (`-U3`) | 85 | |
| `git diff -W`, no attribute | 186 | `@@ -1,141 +1,167 @@` (the whole module) |
| `git diff -W`, `diff=elixir` | 91 | `@@ -1,15 +1,23 @@`, then one hunk per function |

Without the driver, "Show whole function" shows the whole file.

**We can switch the driver on without touching the user's repository.**
**Measured:** all three of these give the `defp …` headers:

```sh
git -c core.attributesFile=/path/to/quillex/attrs diff …    # file contains: *.ex diff=elixir
                                                            #                *.exs diff=elixir
git -c diff.default.xfuncname='^[ \t]*((def|defp|defmodule|defmacro|test|describe)[ \t].*)$' diff …
echo '*.ex diff=elixir' > .gitattributes                    # writes to the repo: not ours to do
```

Use the first. Two cautions: `core.attributesFile` replaces the user's own global
attributes file for that command, so merge theirs into ours when it exists; and a
repository's own `.gitattributes` still wins, which is correct.

The driver also changes `--word-diff` tokens (7.3), which we do not use.

### Flags Quillex always passes

Because user configuration changes git's output (the `diff.algorithm` finding
above), every read command is spelled out:

```sh
GIT_OPTIONAL_LOCKS=0 git --no-pager -c core.quotePath=false -c core.attributesFile=<ours> \
  diff --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ --full-index \
       --diff-algorithm=patience --indent-heuristic -M50% --ignore-submodules=dirty \
       -U0 -z …
```

`-z` applies to the list forms (`--name-status`, `--numstat`). **Lead:** other
config keys that alter output and are overridden by the flags above include
`diff.renames`, `diff.noprefix`, `diff.mnemonicPrefix`, `diff.external`,
`diff.interHunkContext`, `diff.indentHeuristic`, `diff.submodule`,
`diff.ignoreSubmodules`, `diff.orderFile`, `diff.colorMoved`.

---

## 7.3 Detail inside a changed line

git tells us "these 3 old lines became these 17 new lines". Two more steps turn
that into something readable: decide which old line each new line *is*, then mark
what changed inside each pair.

### What others do

| Tool | Pairing lines in an uneven hunk | Marking inside a line | Against confetti |
|---|---|---|---|
| `git --word-diff` | None. It flattens the hunk into one stream of words and diffs the stream | Whole "words" (runs of non-space, or the driver's regex) | None. **Measured** below |
| delta | **Lead:** pairs each removed line with the nearest unpaired added line whose edit distance is under `--max-line-distance` (default 0.6) | **Lead:** tokens from `--word-diff-regex` (default `\w+`) | The distance threshold: lines too different are not paired |
| GitHub | **Lead:** pairs removed and added lines by position within a block | **Lead:** one changed span per line, from the first to the last differing character | One span per line is its own limit |
| VS Code | **Lead:** computes a line diff, then a character diff within each changed region, so pairing falls out of the character alignment | **Lead:** characters, then widened to whole words and with short matches between changes removed | Those refinements, plus a time limit after which it marks whole lines |

**Measured:** git's word diff on the first hunk of `oracle.ex`
(`git diff -U0 --word-diff=plain`):

```
  defstruct lines: [""], line: 1, col: [-1-]{+1, goal: nil+}
  @type t :: [-%__MODULE__{lines:-]{+%__MODULE__{+}
{+          lines:+} [String.t()],
```

`1` became `1, goal: nil` because the "word" was `1` and is now `1,`. With the
`elixir` driver's word pattern the same line reads `col: 1{+, goal: nil+}`, which
is right. Either way the output is a third layout that maps onto neither pane, and
`--word-diff=porcelain` on `F` emits 3,165 changed fragments to re-attach to lines.
We do not use it.

### Recommended algorithm (pure Elixir)

Prototype: `intra.exs`. For each hunk with `m` removed and `n` added lines:

**Step 1. Pair lines.**

1. If `m == 0` or `n == 0`, there is nothing to pair.
2. If `m × n > 4,000`, do not pair (a 60-line rewrite is not a line-by-line edit).
3. Tokenise each line with
   `~r/[\p{L}\p{N}_]+[?!]?|\s+|[^\p{L}\p{N}_\s]/u`: identifiers (with Elixir's
   trailing `?`/`!`), runs of space, single punctuation marks.
4. Score every old/new pair: shared tokens, counted by characters, ignoring
   whitespace, as `2 × shared / (len_old + len_new)`.
5. Choose the set of pairs that keeps order (no crossing) and maximises total
   score, using only pairs scoring **0.5 or more**. This is a weighted
   longest-common-subsequence table, `m × n` cells.

Unpaired lines are whole-line removals or additions. In side by side they sit
opposite filler rows.

**Step 2. Mark each pair.**

1. Skip lines longer than 1,000 characters: mark the whole line.
2. `List.myers_difference/2` on the two token lists. Lines are short, so the cost
   that rules it out for whole files does not apply.
3. **Absorb scraps.** An unchanged token between two changes is folded into the
   change if it is whitespace, or at most 2 characters of punctuation.
4. **Give up when it is noise.** If more than **60%** of the characters are
   changed, or there are more than **3** separate changed spans, mark the whole
   line and no spans.

   **Changed on 2026-12-24, after use:** every difference is marked however much of
   the line it is, and only lines without a word in common get no spans. A line
   that was plain for being "too changed" read as the highlight not working.

**Measured** on real hunks (`SHOW=4 elixir intra.exs < oracle.diff`):

```
--- hunk: 1 old line, 4 new lines
  old 1:   defstruct lines: [""], line: 1, col: 1
  new 4:   defstruct lines: [""], line: 1, col: 1{+, goal: nil+}
--- hunk: 3 old lines, 17 new lines
  old 1:   defp apply_action(document, {:move_cursor, :down, count})[- do-]
  new 12:  defp apply_action(document, {:move_cursor, :down, count}){+,+}
  old 3:     %{document | line: line, col: min([-document.col-], line_length(document, line) + 1)}
  new 17:    %{document | line: line, col: min({+goal+}, line_length(document, line) + 1){+, goal: goal+}}
```

In the second hunk, old line 1 is paired with new line 12 of 17, which position
alone would never find.

**Why rule 4 has two parts.** With the 60% rule alone the prototype produced this:

```
  old 2:     [-do: %{-]document[- | -]col[-: max(-]1[-, -]document.[-col - count)}-]
  new 4:     {+if +}document{+.+}col{+ == +}1{+ and +}document.{+line > 1,+}
```

Five spans that share `document`, `col` and `1` by coincidence: confetti. The span
limit turns it into "paired, too different to mark". Over `lib/` it changed 2 of
311 pairs (18 whole-line became 20).

**Measured cost** (`elixir intra.exs < diff`, pairing and marking every hunk):

| Input | Hunks with both sides | Pairs | Total | Slowest hunk |
|---|---|---|---|---|
| `oracle.ex` | 5 | 9 | 5.2ms | 1.1ms |
| `F`, histogram | 79 | 79 | 28.4ms | 7.2ms |
| `F`, patience | 106 | 99 | 35.6ms | 5.4ms |
| all of `lib/` (36 files) | 272 | 311 | 76.7ms | 7.6ms |

No hunk in `lib/` exceeded the 4,000-cell limit. Compute it for the hunks on
screen, cache by the hunk's text, and it never matters.

**Guesses to test with real use:** the thresholds 0.5, 0.6 and 3 were chosen by
looking at a few dozen hunks from this repository, not tuned. A leading-whitespace
change with nothing else should probably be shown as an indentation change, not as
a marked span; the prototype does not do that.

---

## 7.4 Structural diff

**Difftastic** parses both files with tree-sitter and diffs the syntax trees, so it
ignores reformatting and shows changed expressions, not changed lines. **Lead**
(from its manual; it is not installed here and was not run): it is a separate Rust
binary; its matching is a graph search that is slow on large or heavily changed
files, with a size limit past which it falls back to a line diff; and its output is
its own two-column display for people, not hunks for a program. For Quillex that
means a second binary to ship, a NIF or port where the brief wants none, and output
that does not map onto an editable pane. **Not for the first release.**

Elixir's own parser gives two modest things cheaply. Both were prototyped in
`ast.exs` (`elixir ast.exs old.ex new.ex`, plain `elixir`, no Mix).

### "Only formatting changed"

Parse both sides with `Code.string_to_quoted/1`, remove all metadata, compare:

```elixir
strip = fn ast -> Macro.prewalk(ast, fn node -> Macro.update_meta(node, fn _ -> [] end) end) end
{:ok, a} = Code.string_to_quoted(old)
{:ok, b} = Code.string_to_quoted(new)
strip.(a) == strip.(b)
```

**Measured** on the new `F` (5,359 lines, 207KB), n=15:

| Step | Median |
|---|---|
| Parse one side | 11.0ms |
| Parse and strip one side | 14.1ms |
| Full check, file against a copy reformatted to 60 columns | 32.1ms |
| The same, comments compared too (`string_to_quoted_with_comments`) | 28.4ms |

The reformatted copy differs on 3,879 lines by line diff; the check says "same
code". That is the whole value: a 3,879-line diff becomes one sentence.

**What it calls "the same" (Measured):**

| Change | Same code? | Right? |
|---|---|---|
| `def f(x), do: x` → `do … end` block | yes | yes |
| A pipeline reflowed onto several lines | yes | yes |
| `foo 1, 2` → `foo(1, 2)` | yes | yes |
| `1_000` → `1000`; `"a\tb"` with an escape → a literal tab | yes | yes |
| **A comment edited** | **yes** | **no.** Use `string_to_quoted_with_comments` and compare the comment texts as well; then it says "different" |
| `'abc'` → `~c"abc"` | no | arguably wrong, but safe |
| Heredoc indentation changed | no | yes: the string's content changed |
| Keyword order `f(a: 1, b: 2)` → `f(b: 2, a: 1)` | no | yes |
| `x + 1` → `x + 2` | no | yes |

**Awkward cases.** Code that does not parse (anyone mid-keystroke) returns
`{:error, {[… line: 1 …], "missing terminator: end", ""}}`. That is a result to
state ("cannot tell: the file does not parse"), never a crash and never "same".
It applies only to `.ex` and `.exs`.

**Where to use it.** As a per-file badge in the changed-files list ("formatting
only") and a filter to hide such files. At 32ms per large file it belongs in the
background task that fills the list, on files whose line diff is non-empty.

### "This function moved"

Walk the tree for `def`, `defp`, `defmacro`, `defmacrop`; for each clause record
name, arity, line range (from `token_metadata: true`) and a hash of its stripped
tree. Clauses whose hash exists on both sides are unchanged; those whose relative
order changed have moved.

**Measured** on `F` (14.8ms per side to extract):

- 290 clauses in the old file, 380 in the new.
- 209 old clauses appear in the new file with identical code. 81 were removed or
  edited. 171 new clauses are not in the old file.
- 38 identical clauses changed order, in ten runs. The largest three are old lines
  2571–2658, 2673–2753 and 2771–2810: the `handle_event` block that swapped places
  with "Go to Line" in 7.1. The parser finds the same move the line algorithms
  argue about, and names it.

**Limits.** It sees only whole clauses. Module attributes, comments between
functions and a function that moved *and* changed one line are invisible to it
(the last could be matched by name and arity: Guess). It does not replace
`--color-moved`, which works on any language.

**Recommendation.** Neither is in the first release. "Formatting only" is the
better value for the effort and should be the first structural feature. "Function
moved" is a later refinement to the moved-lines marking.

---

## 7.5 Layouts

See DESIGN.md.

---

## 7.6 What can be compared

Every comparison has a **base** (left, old) and a **target** (right, new). The UI
must always show both by name, and for merge-base comparisons must name the commit
actually used. This repository shows why. **Measured:**

```
git diff --shortstat main...origin/main    410 files changed, 61465 insertions(+), 23810 deletions(-)
git diff --shortstat main origin/main      2 files changed, 4 insertions(+), 4 deletions(-)
```

Same two branches. The first compares `origin/main` with their merge-base, which is
`4af7f167`, an ancient commit, because history was rewritten.

### The two modes

| Mode | Label | Tooltip | Command |
|---|---|---|---|
| Merge-base | **Changes on `X` since it left `Y`** | Shows only what `X` did after the two branches diverged; ignores what `Y` did since. | `git diff Y...X`, or `git diff --merge-base Y X` |
| Direct | **Differences between `Y` and `X`** | Shows every difference between the two as they stand now, in either direction. | `git diff Y X` |

In merge-base mode the header reads, for example, *"`version-control` since it
left `main` at `4af7f16` (3 months ago, 412 commits behind)"*. Resolve the base
first with `git merge-base Y X`: it prints one commit id, or **exits 1 with no
output** when there is none (7.8). **Lead:** with several merge-bases (criss-cross
merges) `git merge-base` prints one and `--all` prints all; say so when it happens.

### The pairs

All commands take the fixed flags from 7.2. `P` is a path. Add `-- P` for one file.

| Base → target | Name in the UI | List the files | One file's hunks |
|---|---|---|---|
| HEAD → working tree | **Uncommitted changes** | `git status --porcelain=v2 -z` (also untracked) | `git diff -U0 HEAD -- P` |
| Index → working tree | **Unstaged changes** | `git diff --name-status -z` | `git diff -U0 -- P` |
| HEAD → index | **Staged changes** | `git diff --cached --name-status -z` | `git diff --cached -U0 -- P` |
| Merge-base of HEAD and `Y` → working tree | **This branch since `Y`, plus uncommitted work** (the default; what a pull request would show) | `git diff --merge-base Y --name-status -z` | `git diff --merge-base Y -U0 -- P` |
| Commit/tag/branch `Y` → working tree | **Working copy against `Y`** | `git diff --name-status -z Y` | `git diff -U0 Y -- P` |
| `Y` → `X`, **neither checked out** | **Differences between `Y` and `X`** | `git diff --name-status -z Y X` | `git diff -U0 Y X -- P` |
| Merge-base(`Y`,`X`) → `X`, neither checked out | **Changes on `X` since it left `Y`** | `git diff --name-status -z Y...X` | `git diff -U0 Y...X -- P` |
| One commit `C` | **Commit `C`** | `git diff-tree -r --root --no-commit-id --name-status -z C` | `git show --format= -U0 C -- P` |
| A range `C1..C2` | **`C1` to `C2`** (direct; list the commits beside it) | `git diff --name-status -z C1 C2` | as above |
| Stash `S` | **Stash `S`** | `git stash show --name-status -z --include-untracked S` | `git diff -U0 S^1 S -- P` |
| Another worktree | **Working copy against worktree `W`** | `git worktree list --porcelain`, then use its `HEAD` id as `Y` | as for `Y` |
| File on disk → unsaved buffer | **Unsaved changes** | (one file) | `git diff --no-index -U0 -- P <buffer file>` |
| Any base → unsaved buffer | (the live diff; same names as above) | | base blob to a file once: `git cat-file blob Y:P`; then `--no-index` as above (7.7) |
| Two arbitrary files | **`a.ex` against `b.ex`** | | `git diff --no-index -U0 -- a b` |
| Clipboard → selection | **Clipboard against selection** | | both written to the private directory, then `--no-index` |
| Two versions of a rebased branch | **What changed between versions of this branch** | `git range-diff --no-color Y..X1 Y..X2` | (its own view) |

**Measured** in scratch repositories (`awkward.sh`, section 17):

- **Branch against branch with neither checked out** works with no checkout and no
  worktree: on a detached HEAD at `v2`, `git diff --name-status main v1` and
  `main...v1` both listed the right files. The content of either side is
  `git cat-file blob X:P`. Both panes are read-only (7.5).
- **Index content** is `git cat-file blob :P` (the colon with nothing before it).
- **A stash's untracked files** are in its third parent. `git diff S^1 S` listed
  `M f` only; `git stash show --include-untracked S` listed `M f` and
  `A untracked`. `S^3` exists only when the stash was made with untracked files
  (`git rev-parse --verify -q S^3` exits 1 otherwise).
- **range-diff** output is commit pairs: `1: 8241eb9 = 1: 8241eb9 add x`,
  `2: 4ae7431 < -: ------- add y`, `-: ------- > 2: 502dbe4 add y, fixed`. The
  marks are `=` same, `!` changed (followed by a diff of the two diffs), `<` only
  in the old version, `>` only in the new. It is a list view of its own, not a
  two-pane file diff, and belongs to a later phase.
- **Another worktree's uncommitted work** is not reachable from here by a revision
  name. **Guess:** compare file against file with `--no-index`, or run git with
  `-C <worktree path>`. Not needed for phase 1.
- **`--no-index` exit codes:** 0 same, 1 different, and **also 1** for
  `error: Could not access 'nosuch'`. The exit code alone cannot tell "different"
  from "failed". Read stderr.

**Verify File** already asks "does the buffer match the disk?". It becomes the
"Unsaved changes" comparison with a yes/no answer:
`git diff --no-index --quiet -- P <buffer file>`, or simply comparing bytes.

---

## 7.7 Who computes it

### The candidates

| | What | Verdict |
|---|---|---|
| git, per file | `git diff -U0 … -- P` when a file is opened | **Yes**, for hunks |
| git, once for everything | `--name-status -z` and `--numstat -z` for the list; one big patch only if ever needed | **Yes**, for the list |
| Elixir, `List.myers_difference` | VimScenic's way | **No** for lines; yes for tokens within a line |
| Elixir, own patience | `patience.exs` | Works and is fast enough; **not needed** while git is this quick |
| NIF or long-lived port | libgit2, a diff library | **No.** Nothing here is slow enough to justify it |

### Numbers

**Measured from Elixir** (`elixir feed.exs`; `System.cmd` with
`GIT_OPTIONAL_LOCKS=0`, n=50 unless noted):

| Operation | Median | Range |
|---|---|---|
| `System.cmd("true", [])`: the floor for starting any process | 0.7ms | 0.6–16.1 |
| `git --version` | 1.2ms | 1.0–2.1 |
| `git diff -U0 $A $B -- $F` (two commits, 4,218 against 5,358 lines) | **4.2ms** | 3.8–5.5 |
| `git diff -U0 HEAD -- $F` (working tree, unchanged) | 1.6ms | 1.4–3.6 |
| `git cat-file blob REV:$F` (fetch a base text, 207KB) | 2.1ms | 1.8–2.9 |

**Measured from the shell** (`bench.py`, n=40):

| Operation | Median |
|---|---|
| `git diff --name-status -z -M $A $B` (531 files) | 1.9ms |
| `git status --porcelain=v2 -z` | 2.6ms |
| `git diff -U0 $A $B` (every hunk of 531 files as one patch) | 43ms |
| The same with `--color-moved=zebra` | 66.5ms |
| `git diff -U0 --word-diff=porcelain` on `F` | 4.6ms |

**Measured in-process** (`elixir patience.exs old.ex new.ex`):

| Operation | `List.myers_difference` | Pure-Elixir patience |
|---|---|---|
| Old `F` → new `F` (4,219 → 5,359 lines) | **1,840ms** (n=5) | 22.3ms (n=15) |
| One line edited in a 5,359-line file | 0.5ms | 1.9ms |
| Two edits 5,290 lines apart | 0.4ms | 7.1ms |
| Old `F` → new `F` with one more edit (a live diff against a distant base) | (as the first row) | 9.4ms |
| 3,000 lines against 3,000, nothing in common | 3,688ms (n=1) | 3,102ms (n=3) |
| `String.split/2` of the buffer into lines | 0.35ms | |

Three things follow.

- `List.myers_difference` is fine when the texts are nearly equal and useless when
  they are not. (The brief measured 519ms for the first row; this run measured
  1,840ms with the list of lines produced by `String.split(text, "\n")`. Either
  way it is two to three orders slower than git.) A live diff is against a *base*,
  which may be hundreds of lines away, not against the previous keystroke.
- A pure-Elixir patience is fast (9–22ms) and within one line of git's answer
  (+1,947 −807 against +1,948 −808; 193 change runs against 190).
- Its last row is a warning: with no unique common lines it falls back to Myers and
  takes three seconds. An in-process differ needs a hard bound on that fallback
  (Guess: when `m × n` exceeds about a million and there are no anchors, report
  one replaced block). git has the same shape of fallback, in C.

### The unsaved buffer

The live diff compares a base with text that exists only in memory. `System.cmd`
cannot write to a program's standard input, so the buffer must reach git some other
way. Buffer here: the new `F` plus one typed line, 5,360 lines, 207KB.

**Measured** (`elixir feed.exs`), each figure is one whole recompute from Elixir:

| Route | Median | Range | Verdict |
|---|---|---|---|
| **Temp file:** `File.write!` the buffer into a private (0700) directory, then `System.cmd git diff --no-index -U0 -- base buffer` | **2.6ms** | 2.2–3.8 | **Recommended** |
| The same, base 1,140 lines away (old `F`) | 3.9ms | 3.5–5.3 | |
| (`File.write!` alone) | 0.1ms | 0.1–14.1 | |
| **Port to git directly**, buffer on stdin (`… -- base -`) | never finishes | | **Does not work.** No output and no exit after 1,500ms: an Erlang port cannot close stdin and keep reading stdout, so git waits for the end of input for ever |
| **Port through `head -c`:** `sh -c 'head -c "$1" \| git diff --no-index -U0 -- "$2" -' sh <bytes> <base>` | **2.7ms** | 2.3–3.2 | **Works.** `head` stops after exactly the byte count, which gives git its end of input. Nothing is written. Needs `sh` and `head`; an empty buffer also works |
| The same with `/dev/stdin` as the path | works | | No advantage over `-` |
| Named pipes: `bash -c 'git diff --no-index <(…) <(…)'` | works | | git 2.43 reads FIFOs, but an Erlang port cannot create one without a shell, so this is `head -c` with more parts |
| `git hash-object -w --stdin`, then `git diff <blob> <blob>` | not measured as such | | **Unacceptable.** It writes into the user's object database: a scratch repository went from 3 objects (72KB) to 4 (136KB) for one buffer state. Every pause in typing would add a loose object |
| `git hash-object -w` with `GIT_OBJECT_DIRECTORY` set to a private directory and `GIT_ALTERNATE_OBJECT_DIRECTORIES` set to the real one, then `git diff HEAD:P <oid>` | 4.9ms (n=30) | 4.5–6.0 | Works, and **measured** to leave the real store untouched, but it is two processes, still needs a temp file or the `head` trick, and leaves objects to clean up. No advantage |

**Things `--no-index` does that we must allow for (Measured):**

- The header names the temp paths (`--- a/tmp/…/base`, `+++ b/-`). Ignore the
  header; we know which file it is. Parse only the `@@` lines.
- Exit status 1 means "different" *and* "error" (7.6).
- It reads user configuration (the `diff.algorithm` finding), so it takes the same
  fixed flags.
- Run inside a repository with `core.autocrlf=true`, it applies line-ending
  conversion to the two loose files as well (7.8, CRLF row). So the buffer must be
  written with the buffer's own `line_ending`, exactly as a save would, and the
  result then matches what `git diff` will show after saving.
- No attributes apply to a file called `buffer`, so no Elixir function names in
  hunk headers. Name the temp files with the real extension if that is wanted.

**Where the temp file lives.** A directory created at startup with mode 0700, one
per Quillex process, removed on exit. Unsaved text may be sensitive, so prefer
`$XDG_RUNTIME_DIR` (a per-user tmpfs on Linux, so the text never reaches a disk)
and otherwise `System.tmp_dir!/0`. Choose once, at startup, and crash if neither
can be created; do not quietly fall back between them per write.

### Recommendation

**git computes every line diff. Elixir computes what is inside a line.**

1. **The list:** `git diff --name-status -z` plus `--numstat -z` (or
   `git status --porcelain=v2 -z` for uncommitted work), in a store task shaped
   like `ProjectSearchStore`. About 2–3ms for 531 files.
2. **A file's hunks:** `git diff -U0 … -- P` when the file is first shown, cached
   by `{base blob id, target blob id, options}`. 4ms.
3. **The live diff:** on a change to the buffer, debounce (Guess: 30–50ms), write
   the buffer to the private directory and run `git diff --no-index -U0` against
   the cached base file, in a task, off the keystroke path. **2.6ms to 3.9ms per
   recompute, measured.** Drop a result when a newer buffer version exists. The
   base file is rewritten only when the base changes.
4. **Inside lines:** the 7.3 algorithm on the hunks that are on screen, cached by
   hunk text. Under 8ms for the worst hunk seen.

Per recompute, for a 5,360-line file: about 3–4ms of git, plus parsing a few
hundred `@@` lines, plus intra-line marking for visible hunks. That is well inside
one frame, and none of it runs in `RootScene` or on the typing path.

**Why not in-process, when patience in Elixir is 9–22ms?** One engine means one
set of options. Every flag in 7.2 (four algorithms, five whitespace modes, `-I`,
the indent heuristic, anchoring) works on the live diff for free, and the live
diff always agrees with what `git diff` shows after saving. An Elixir differ would
have to re-implement each option or silently ignore it. Keep `patience.exs` in
mind only if a platform turns up where starting a process is slow (**Lead:**
process creation on Windows is commonly tens of milliseconds; not measured).

**Very large files (Guess, not measured):** past some size (say 50,000 lines or
5MB) lengthen the debounce and show "diff paused while typing". Measure before
choosing the number.

---

## 7.8 Awkward inputs

Every row states what git does and what Quillex should do. **M** = measured in a
scratch repository (`awkward.sh`; output in `awkward.out`). **G** = a design guess
with no experiment behind it.

| Input | What git does | What Quillex does | |
|---|---|---|---|
| **No repository** | `git rev-parse --show-toplevel`: `fatal: not a git repository`, exit 128. `git status`: the same. **`git diff --name-status` prints a warning and its usage text and exits 129**, because outside a repository `git diff` means `--no-index` | Detect once with `rev-parse`; never call `git diff` to find out. Version Control menu shows "This folder is not a git repository". Unsaved-against-disk and file-against-file still work through `--no-index` | M |
| **No commits yet** | `git rev-parse --verify -q HEAD` exits 1, silent. `git diff HEAD`: `fatal: ambiguous argument 'HEAD'`, exit 128. `git status --porcelain=v2 --branch` prints `# branch.oid (initial)`. `git diff --cached` works | Base is "nothing yet": compare against the empty tree, `4b825dc642cb6eb9a060e54bf8d69288fbee4904` (`git hash-object -t tree /dev/null`), which lists every file as added. Label the base "Empty repository (no commits)" | M |
| **Detached HEAD** | `git symbolic-ref -q --short HEAD` exits 1, silent. `git rev-parse --abbrev-ref HEAD` prints the literal `HEAD`. Status prints `# branch.head (detached)`. Diffs work normally | Show "Detached at `e7557a5`" where a branch name would go. Never display `HEAD` as if it were a branch name. Merge-base default still works against the default branch | M |
| **Shallow clone** | `git rev-parse --is-shallow-repository` prints `true`. With depth 1, `git merge-base HEAD origin/side` **exits 1 with no output** and `git diff HEAD...origin/side` says `fatal: … no merge base`. Direct diff works. `git blame` blames everything on the boundary commit and marks it `boundary` | Say "History here is cut short (shallow clone), so there is no common starting point" and offer direct mode by name. Do not switch to it silently. Blame shows boundary lines as "before the start of this clone" | M |
| **Unrelated histories** | Identical to the shallow case: `merge-base` exits 1, no output; `A...B` is fatal; `A B` works | The same message without the shallow explanation: "These two have no common history." Offer direct mode | M |
| **Merge in progress** | `.git/MERGE_HEAD` exists. `git merge-base HEAD MERGE_HEAD` gives the base | Sidebar header says "Merging `topic` into `main`". Unmerged files are their own group, first | M |
| **Unmerged files** | `git diff --name-status -z` lists a conflicted path **twice**: `U\0f.ex\0M\0f.ex\0` (once only, `U`, when the working file is gone). `git diff --cached` prints `U` once, and for the patch prints the line `* Unmerged path f.ex` and nothing else. Plain `git diff -- f.ex` prints a **combined diff** (`diff --cc`, `@@@ … @@@`, two columns of markers). `git diff HEAD -- f.ex` prints an ordinary diff with the conflict markers as added lines. `--ours` works but prints `* Unmerged path f.ex` first. `git status --porcelain=v2 -z` prints `u AA N... <3 modes> <worktree mode> <3 blob ids> path` with codes `UU`, `AA`, `DU`, `UD`… `git ls-files -u -z` gives stages 1/2/3 | Take the list from `status --porcelain=v2`, where each path appears once and carries all three blob ids. Never parse a `diff --cc`. Show status **C** (conflict), not "modified". Until the conflict view exists, opening one shows ours against the working file (`git diff -U0 HEAD -- P`) with a banner; skip any line starting `* Unmerged path` | M |
| **Submodules** | Mode `160000`. The patch is `-Subproject commit <id>` / `+Subproject commit <id>`, with `-dirty` appended when the submodule has local edits. `--submodule=log` prints `Submodule sub 03b2672..df65dbc:` and one line per commit. `--numstat` reports `1 1`. Status v2 has a field `SC..` (commit changed, modified, untracked) | One row, not openable as text: "Submodule `sub`: 1 new commit". Pass `--ignore-submodules=dirty` by default so a build inside a submodule does not mark it changed. Do not count its `1 1` in line totals | M |
| **Symlinks** | Mode `120000`. Content is the target path, with `\ No newline at end of file` on both sides. A link replaced by a file is status `T` (type change); `--raw` shows `:120000 100644 … T` | Show "Link: `t1` → `t2`" in place of a text diff. `T` is its own status, shown as "type changed" | M |
| **Mode-only change** | Patch is three lines: the header, `old mode 100644`, `new mode 100755`, with no hunks. `--numstat` is `0 0`. `--name-status` is `M`. With `core.fileMode=false` it is not reported at all | A row with the note "made executable" and nothing to open. A parser that expects `@@` after every header will break here | M |
| **Binary** | `Binary files a/x and b/x differ`, no hunks. `--numstat` prints `-\t-\tpath`. git decides by looking for a NUL byte. `--text`, or the attribute `diff`, forces a text diff | Placeholder "Binary file, 5 bytes → 5 bytes" with "Show as text anyway" (`--text`). `-` in numstat is "binary", not zero | M |
| **Not UTF-8** | Latin-1 with no NUL is diffed as text; **git's output then contains bytes that are not valid UTF-8** (`caf\xe9`). UTF-16 contains NULs and is treated as binary | Read git's output as bytes and split on `\n` as bytes; never assume a diff is a valid `String`. A hunk whose lines are not valid UTF-8 is shown the way the buffer loader shows such a file (G: escaped bytes). UTF-16 gets the binary placeholder | M |
| **CRLF, `autocrlf` unset** | A file rewritten with CRLF shows every line changed, each new line ending `\r`. `--ignore-cr-at-eol` and `-w` both make the patch empty, but **`--name-status --ignore-cr-at-eol` still lists the file as `M`** | Pass `--ignore-cr-at-eol` when the buffer's `line_ending` differs from the base, and say "Line endings changed: Unix → Windows" as a file-level note. Derive "has changes" from the hunks, not from name-status, when a whitespace option is on | M |
| **CRLF, `autocrlf=true`** | The same working file shows **no** diff; an edited line shows as a one-line change with no `\r`. `git status` still marks the file `.M` until the index is refreshed. `git ls-files --eol` reports `i/lf w/crlf`. **`git diff --no-index` run inside the repository also converts** (the all-lines diff disappears) and warns on stderr | Nothing special for committed diffs. A file may appear in the list with an empty diff: show "No content changes" and do not treat it as an error. For the live diff write the buffer with its real line endings (7.7). stderr warnings are not failures | M |
| **No newline at end of file** | After the affected line git prints `\ No newline at end of file`. It is not a `+`, `-` or context line and is not counted in the hunk's line counts. Removing the final newline shows the last line as removed and re-added | The parser treats a line starting with `\` as a flag on the line before it. Show a small "no final newline" mark at the end of that line, on whichever side; do not draw it as a row | M |
| **`textconv`** | With a `diff=<driver>` attribute and `diff.<driver>.textconv` set, `git diff` runs the converter and diffs its output; `--no-textconv` restores the raw comparison (binary, in the UTF-16 test) | Read-only panes may use it and must say "Shown through a converter". An editable pane passes `--no-textconv`, because converted lines are not the file's lines. A converter is a program from the user's configuration: G: run it only if the user has allowed converters for this repository | M |
| **LFS** | `git lfs` 3.6.1 is installed here. A path with `filter=lfs diff=lfs` whose working file contained a NUL was reported as `Binary files … differ`. **Lead:** committed sides are pointer files (three lines: version, oid, size), and without the LFS filter configured a diff shows pointer text | Recognise the pointer (`version https://git-lfs.github.com/spec/v1`) and show "Large file (LFS), 12,345 bytes → …", never the pointer as if it were the content | M / Lead |
| **Paths with spaces** | Not quoted in name lists. **In a patch header git appends a TAB: `--- a/sp ace.txt\t`** | Use `-z` for lists. Take the path from our own request, not from the patch header | M |
| **Paths with newlines, tabs, quotes, non-ASCII** | Without `-z`: C-quoted, `"new\nline.txt"`, `"h\303\251llo.txt"` (octal bytes; `core.quotePath=false` leaves non-ASCII alone but still quotes newlines, tabs and quotes). With `-z`: raw bytes, NUL-terminated | Always `-z`. Never unquote. Pass `-c core.quotePath=false` anyway for messages on stderr | M |
| **Paths with a leading dash** | `git diff --name-only -n` is `error: -n requires an argument`, exit 128. `git diff --name-only -- -n` works | Every command ends `-- <paths>`. Every revision is passed as a full object id resolved by `rev-parse --verify`, which also stops a branch named like an option | M |
| **Renames in `-z` output** | `--name-status -z -M`: `R100\0old\0new\0`. `--numstat -z -M`: `1\t0\t\0old\0new\0` (an empty path field, then two). **`status --porcelain=v2 -z`: `2 RM … R100 new\0old\0`: new first, the opposite order** | Three parsers, three tested fixtures. Do not share the rename code between diff and status | M |
| **Project root below the repository root** | `git rev-parse --show-toplevel --show-prefix --show-cdup` gives the root, `apps/one/` and `../../`. `git diff --name-only` lists the **whole repository**, root-relative. `--relative` limits to the current directory and strips the prefix. `git status --porcelain=v2` without `-z` prints paths relative to the current directory (`../../other/o.ex`); **with `-z` they are root-relative** | Run in the project directory with `--relative` and `-- .`; store paths root-relative plus the prefix. Show a count, "and 1 change outside this folder", with a way to reveal them. Always use `-z` so the path base is known | M |
| **Project root above the repository root** (a folder holding several repositories) | `rev-parse --show-toplevel` in that folder: exit 128, not a repository. git does not look downward | G: phase 1 treats it as "no repository" and says "This folder contains repositories; open one of them". Later, find repositories one level down and let the user pick; never merge several into one list | M / G |
| **Bad or vanished revision** | Unknown name: `fatal: ambiguous argument`, exit 128. Unknown id: `fatal: bad object`, exit 128. `git rev-parse --verify -q 'name^{commit}'` exits 1, silent; `git cat-file -e <id>` exits 1 | Resolve every name with `rev-parse --verify -q` before use and report "`name` no longer exists" in the comparison header | M |
| **History rewritten under us** (rebase, amend, force-fetch while comparing) | Refs move; old commits usually remain in the object store for a while | Resolve names to ids when a comparison starts and diff by id, so one refresh is consistent. Re-resolve on each refresh; if the id changed, say "`main` moved (was `75b702d`)" and recompute; if the old id is gone, the row above applies. Recompute the merge-base whenever either side moves | G |
| **A file edited by an agent while being compared** | git reads the file once per command; nothing is locked. `GIT_OPTIONAL_LOCKS=0` stops `git status` from rewriting the index behind another process | `ExternalFileSync` already notices within 500ms. A clean buffer reloads and the diff recomputes against the new text. A dirty buffer keeps the user's text; the diff stays buffer-against-base and the existing "changed on disk" marker shows. Results carry the buffer version they were computed from and stale ones are dropped | G |
| **Generated files and lockfiles** | git has no opinion. `git check-attr` reports attributes such as `linguist-generated`; the attribute `-diff` makes git treat a path as binary | Collapse by default, with their counts shown apart: paths with `linguist-generated` set, plus a short built-in list (`mix.lock`, `package-lock.json`, `yarn.lock`, `Cargo.lock`). G: the list is a setting. They remain one click away | G |
| **Very large diffs** | 531 files list in 1.9ms; all hunks in 43ms | Never ask for all hunks up front: list first, hunks per file on demand. G: a file over 20,000 changed lines opens only on request | M / G |

**Parser rules that fall out of the table.** A patch reader must accept, between
the `diff --git` line and the first `@@`: nothing at all (mode-only), `old mode` /
`new mode`, `new file mode`, `deleted file mode`, `similarity index` /
`rename from` / `rename to`, `index …`, `Binary files … differ`, `--- ` and
`+++ ` lines that may end in a TAB or be C-quoted; and anywhere: `\ No newline at
end of file`, `* Unmerged path …`, `diff --cc` (reject: use status instead), and
`Submodule …` lines. Hunk bodies are bytes, not strings.

---

## Things in this document that are still guesses

- Patience as the default rests on one repository where eight files differ.
- The intra-line thresholds (0.5 to pair, 60% or more than 3 spans to give up)
  were chosen by eye.
- Debounce time for the live diff; the size at which it should pause.
- Process start-up cost on platforms other than this Linux machine.
- Everything attributed to delta, GitHub, VS Code and difftastic: none is
  installed here and none was run.
- LFS behaviour with a real LFS remote; several merge-bases; another worktree's
  uncommitted files.
