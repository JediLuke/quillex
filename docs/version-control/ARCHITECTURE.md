# Version Control in Quillex: the architecture

*Written 2026-12-23 on the branch `version-control`. Read `DESIGN.md` first for
what the user sees. This document says how it is built. Numbers marked
**Measured** come from `DIFFING.md` and the reports under `prototypes/`.*

## 1. The shape

```
                                THE STORE LINE
        FRONTEND                          ║   BACKEND
                                          ║
 ┌──────────────────┐  put_child          ║   ┌───────────────────────────────┐
 │    RootScene     │◀── :radix_vcs ──────╫───│ VcsStore            :radix_vcs│
 │ menu, layout,    │                     ║   │ mode, repo, comparison,       │
 │ focus, shortcuts │── action casts ─────╫──▶│ options, changed files        │
 └──┬───────┬───────┘                     ║   └───────┬───────────────────────┘
    │       │                             ║           │ tasks (never blocks)
    │       │                             ║           ▼
    │       │                             ║   ┌───────────────────────────────┐
    │       │                             ║   │ Quillex.VCS (behaviour)       │
    │       │                             ║   │   └ Quillex.VCS.Git           │
    │       │                             ║   │       └ Git.Exec  ← the ONLY  │
    │       │                             ║   │         code that runs git    │
    │       │                             ║   └───────────────────────────────┘
    ▼       ▼                             ║
 ┌───────┐ ┌──────────────┬─────────────┐ ║   ┌───────────────────────────────┐
 │Changes│ │ TextField    │ TextField   │ ║   │ DiffStore          :radix_diff│
 │ pane  │ │ :base_pane   │ :buffer_pane│ ║   │ the file on show: base text,  │
 │       │ │ (read-only)  │ (the editor)│ ║   │ hunks, alignment              │
 └───────┘ └──┬────────▲──┴──┬───────▲──┘ ║   │ publishes ALSO:               │
              │        │     │       │    ║   │  :radix_decor_base            │
              │        │     │       └────╫───│  :radix_decor_main            │
              │        └─────┼────────────╫───│                               │
              │              │            ║   │ follows :radix_pane_main      │
              │ actions      │ actions    ║   │ (as ProjectSearchStore does)  │
              ▼              ▼            ║   └───────┬───────────────────────┘
        PaneStore(:base)  PaneStore(:main)║           │ Quillex.Diff.* (pure):
        :radix_pane_base  :radix_pane_main║           │ engine → hunks → alignment
              │              │            ║           │ → intraline
              ▼              ▼            ║           ▼
        Buffer.Process    Buffer.Process  ║   git diff --no-index (the engine)
        (read-only,       (the real       ║
         no tab)           buffer)        ║
```

Seven pieces, each with one job:

| Piece | Kind | Knows about git? |
|---|---|---|
| `Quillex.VCS` | behaviour + data structs | no (it is the vocabulary) |
| `Quillex.VCS.Git`, `Quillex.VCS.Git.Exec` | implementation | **yes, and nothing else does** |
| `Quillex.Diff.Engine`, `.Hunk`, `.Alignment`, `.Intraline` | pure modules | no |
| `Quillex.RadixCache.VcsStore` | store | no (speaks `Quillex.VCS`) |
| `Quillex.RadixCache.DiffStore` | store | no |
| `PaneStore` instance for `:base` | store (existing module, generalised) | no |
| TextField row decorations, ChangesPane rows | widgets in `scenic-widget-contrib` | no; not even about diffs |

## 2. The answers to section 10's questions

**Is a diff one pane with decorations, two TextFields, or a new widget?** Two
TextFields, each with *row decorations*. The right one is the existing
`:buffer_pane`, untouched in identity: same process, same `PaneStore`, same
buffer. So focus, find, folding, undo and every shortcut on the working side
are exactly what they are today, because it is the same widget. A single pane
with decorations cannot show a deleted block beside its replacement without
inventing an inline layout (that is the later inline view). A new diff widget
would have to reimplement the editor. Prototype: `prototypes/WIDGET_SPIKE.md`.

**Is a base version a buffer?** It is a `Buffer.Process` with `read_only?:
true`, started under the buffer supervisor but **never registered with
`BufferManager`**. So it has no tab, no place in the buffer list, no path, and
cannot be saved; it does get the cursor, selection, search and copy that every
buffer has, and the buffer process already refuses mutating actions for
read-only buffers. `DiffStore` owns its lifetime: one base document per file on
show, stopped when the file changes or the mode ends.

**What happens to open files, sidebar state and scroll on entering and
leaving?** Nothing is closed or reset. `side_mode` is saved on entry and
restored on exit. The main pane is resized, never recreated, and keeps by itself
the row that was at its top (`TextField.Reducer.rest_on_anchor/1`).

**How does it refresh?** No timer runs outside the mode. Inside it, `VcsStore`
refreshes the change list on: entering; a `dirty? → false` transition of any
buffer (a save); `ExternalFileSync` or `NavigatorTreeSync` reporting a disk
change (they already poll; `VcsStore` subscribes to their result rather than
polling again); a fingerprint change of the repository (`HEAD`, the index file
and `refs` directory mtimes, read with `File.stat` every 2 s: three stats, no
process); and `F5`. An idle repository therefore costs three `stat` calls every
two seconds while the mode is on and nothing while it is off. A refresh is one
`git diff --name-status --numstat` pair plus `git ls-files --others`,
**Measured** at 30 ms for 531 files.

**How are writes serialised?** All index-writing commands (phase 2) go through
`VcsStore`'s single process, one at a time, each in a monitored task; a second
request queues behind the first. Reads never take the lock
(`GIT_OPTIONAL_LOCKS=0`). When an agent holds `index.lock`, git exits at once
with a recognisable message (`prototypes/GIT_MECHANICS.md`); `Git.Write` tries
again five times over a second and a half and then the store publishes the failure. It never deletes a lock
file.

**Which widget changes belong in `scenic-widget-contrib`, and in what order?**
Section 7.

## 3. Designing for several systems

### 3.1 What the interface is made of

The danger named in the brief is "git with the names changed". The defence is
to build the interface from what git, Jujutsu and Mercurial genuinely share
(`PRIOR_ART.md`, part 2, "What is truly common") and to put everything else
behind capabilities.

Vocabulary used everywhere above `Quillex.VCS.Git`:

| Term | Means | git | jj | hg |
|---|---|---|---|---|
| **revision** | an immutable snapshot with an id | commit | commit (also addressed by change id) | changeset |
| **revspec** | a string the system resolves to a revision | `main`, `HEAD~2`, sha | revset, change id, `trunk()` | revset |
| **ref** | a named pointer listed for the picker | branch, remote branch, tag | bookmark, tag | bookmark, branch, tag |
| **working copy** | the files on disk (plus Quillex's unsaved buffers) | working tree | `@` | working directory |
| **change** | one contiguous difference (a hunk) | | | |

`:working_copy` is a distinguished target, not a revision. **The backend never
supplies the working copy's content: Quillex does** (the buffer if open, else
the file on disk). That one rule removes git's unsaved-buffer problem and
Jujutsu's "reads snapshot the working copy" problem together: jj commands can
all run with `--ignore-working-copy --at-op=@`, which makes them pure reads,
because they are only ever asked about committed revisions.

### 3.2 The behaviour

```elixir
defmodule Quillex.VCS do
  @type repo :: %Quillex.VCS.Repo{system: atom, root: Path.t(), impl: module, meta: map}
  @type revspec :: String.t()
  @type side :: {:rev, revspec} | :working_copy | :index        # :index only with :staging

  # ── required: the common core ──────────────────────────────────────────
  @callback detect(Path.t()) :: {:ok, repo} | :none | {:error, Quillex.VCS.Error.t()}
  @callback capabilities(repo) :: MapSet.t(atom)
  @callback status(repo) :: {:ok, Quillex.VCS.Status.t()} | error     # where am I; anything in progress
  @callback refs(repo) :: {:ok, [Quillex.VCS.Ref.t()]} | error        # for the pickers, newest first
  @callback default_base(repo) :: {:ok, revspec} | :none | error      # NEVER guesses HEAD
  @callback resolve(repo, revspec) :: {:ok, Quillex.VCS.Revision.t()} | error
  @callback fork_point(repo, revspec, revspec) :: {:ok, Quillex.VCS.Revision.t()} | :none | error
  @callback changes(repo, from :: side, to :: side, opts) :: {:ok, [Quillex.VCS.Change.t()]} | error
  @callback read_file(repo, side, Path.t()) :: {:ok, binary} | {:error, :absent} | error
  @callback fingerprint(repo) :: term           # cheap; changes when the repository does

  # ── optional: each guarded by a capability atom ────────────────────────
  # `Quillex.VCS.Blame`: the text, each line's commit, and what each commit said
  @callback blame(repo, revspec, Path.t(), opts) :: {:ok, Blame.t()} | {:error, :absent} | error   # :blame
  @callback blame_fingerprint(repo) :: term     # what else decides it: the ignored revisions
  # what :: {:files, [Change.t()]} | {:part, Part.t()}
  @callback stage(repo, what) :: :ok | error                  # :staging, as all to last_message
  @callback unstage(repo, what) :: :ok | error
  @callback discard(repo, what) :: {:ok, [Discard.t()]} | error
  @callback undo_discard(repo, [Discard.t()]) :: :ok | error
  @callback saved(repo, Discard.t()) :: {:ok, binary} | error
  @callback commit(repo, message, amend: boolean) :: {:ok, Revision.t()} | error
  @callback last_message(repo) :: {:ok, String.t()} | error
  @callback bisect(repo) :: {:ok, Bisect.t() | nil} | error   # :bisect, as all below
  @callback bisect_range(repo, bad, good) :: {:ok, Bisect.range()} | error   # writes nothing
  @callback bisect_start(repo, range) :: {:ok, Bisect.t()} | error
  @callback bisect_resume(repo) :: {:ok, Bisect.t()} | error
  @callback bisect_mark(repo, id, :good | :bad | :skip) :: {:ok, Bisect.t()} | error
  @callback bisect_undo(repo) :: {:ok, Bisect.t()} | error
  @callback bisect_stop(repo) :: {:ok, Path.t()} | error      # where the log is kept
  @callback bisect_log(Bisect.t()) :: String.t()
end
```

Data, all plain structs with no git words in them:

```elixir
%Quillex.VCS.Change{
  path: "lib/vcs/diff.ex",            # relative to repo root, raw bytes (not assumed UTF-8)
  old_path: "lib/vcs/differ.ex" | nil,
  status: :modified | :added | :deleted | :renamed | :copied
          | :type_changed | :unmerged | :untracked,
  similarity: 0..100 | nil,
  added: non_neg_integer | nil,       # nil for binary
  removed: non_neg_integer | nil,
  binary?: boolean,
  old_mode: integer | nil, new_mode: integer | nil,
  old_id: String.t() | nil, new_id: String.t() | nil   # content ids, for "changed since reviewed"
}

%Quillex.VCS.Ref{name: "main", kind: :branch | :remote | :tag | :bookmark | :head,
                 revision: id, committed_at: DateTime.t(), subject: String.t(),
                 current?: boolean}
%Quillex.VCS.Revision{id: full_id, short: "a4465ae", subject:, author:, committed_at:}
%Quillex.VCS.Status{head: Revision.t() | nil, branch: String.t() | nil,
                    in_progress: nil | :merge | :rebase | :bisect | :cherry_pick | :revert,
                    shallow?: boolean}
%Quillex.VCS.Error{kind: :not_installed | :too_old | :bad_revision | :no_common_ancestor
                         | :locked | :stale_patch | :failed | :timeout,
                   message: String.t(),      # the system's own words, first line
                   detail: String.t()}       # full stderr
```

`Quillex.VCS.detect/1` (the dispatcher) asks each registered implementation in
a fixed order. For a folder holding both `.jj` and `.git`, a Jujutsu
implementation would come first, because running git *writes* in a colocated
repository desynchronises jj; until a jj implementation exists, git is used
read-only there and the write capabilities are withheld (`capabilities/1` is
per repository, not per system).

### 3.3 The paper test against Jujutsu

| Quillex operation | git | jj (0.48+, from its documentation; not run) | Does the interface hold? |
|---|---|---|---|
| `detect` | `git rev-parse --show-toplevel` | `jj root --ignore-working-copy` | yes |
| `refs` | `git for-each-ref` | `jj bookmark list -T …` | yes; `kind: :bookmark` |
| `default_base` | `origin/HEAD`, `main`, `master`, upstream | `trunk()` | yes; jj is better here |
| `fork_point` | `git merge-base` | `fork_point(a \| b)` revset | yes |
| `changes(rev, rev)` | `git diff --name-status -z A B` | `jj diff --from A --to B --summary` | yes |
| `changes(rev, :working_copy)` | `git diff --name-status -z A` + untracked | `jj diff --from A --to @`, but stale unless jj snapshots | **strained**: see below |
| `read_file` | `git cat-file blob A:path` | `jj file show -r A path` | yes |
| stage a change | `git apply --cached` | no index | capability `:staging` absent; "move change to parent/new change" under `:partial_commit` |
| discard | `git apply --reverse`, recoverable only by our own copy | `jj restore`, recoverable by `jj undo` | yes; recovery differs, the UI promise ("can be recovered") holds in both |
| bisect | `git bisect` session | `jj bisect run` only | `:bisect` absent, `:bisect_run` present |
| blame unsaved text | `--contents` | none | not needed: blame is of a revision, and lines edited since are marked "not committed" by our own diff, for git too (5.6) |

The strained row is the instructive one. `changes(rev, :working_copy)` needs
the *list* of files that differ from the working copy, and in jj that list is
only current if jj snapshots, which is a write. Two honest options: let jj
snapshot (it is what every jj command a user types does, and jj users expect
it), or compute the list as of the last snapshot and overlay Quillex's own
knowledge of dirty and externally-changed files. The interface allows either:
`changes/4` returns what the system knows and `VcsStore` already merges in open
buffers that differ from the base. The decision belongs to whoever builds the
jj backend, with a real binary; the interface does not need to change for it.

**Sanity check against Mercurial:** no index (same as jj: `:staging` absent),
phases give `:immutable_revisions`, `hg bisect` is a full manual session
(`:bisect` present), `hg status --rev A --rev B` and `hg cat -r` cover the core.
Nothing in the required callbacks is git-shaped enough to fail.

**Which layers need no knowledge of the system at all:** `Quillex.Diff.*`
(they take two binaries and options), the stores, both widgets, the menu (built
from capabilities), and the whole layout. Only `Quillex.VCS.Git*` names a git
command. A test (`test/vcs/containment_test.exs`) greps `lib/` to hold this:
the string `"git"` as an executable name appears in exactly one module.

## 4. The diff pipeline (system-free)

```
 base text (binary) ─┐
                     ├─▶ Diff.Engine.diff(a, b, opts) ─▶ [%Hunk{}] ─▶ Diff.Alignment.build(hunks, a_lines, b_lines)
 target text ────────┘                                                  │
                                                                        ├─▶ left decorations, right decorations
                                              Diff.Intraline.ranges ────┘   (the widget's vocabulary)
```

### 4.1 The engine

```elixir
@callback diff(old :: binary, new :: binary, %Diff.Options{}) :: {:ok, [Hunk.t()]} | {:error, term}

%Diff.Options{algorithm: :histogram | :myers | :patience | :minimal,
              whitespace: :all | :eol | :amount | :ignore,
              ignore_blank_lines: boolean}
%Diff.Hunk{old_start: pos_integer, old_count: non_neg_integer,
           new_start: pos_integer, new_count: non_neg_integer}
```

**The one implementation is `git diff --no-index`** over two files in a private
temporary directory (`0700`, under `System.tmp_dir!/quillex-<os_pid>/`,
removed on exit), with `-U0` so the output is only hunk headers and changed
lines, and only the `@@` headers are parsed. Every algorithm and whitespace
option comes free, and identically to what `git diff` in a terminal shows.

- The base side is written once per file on show. The target side is rewritten
  on each recomputation (**Measured** in `DIFFING.md` 7.7).
- The exact command and its measured cost are in section 8.
- Why not pure Elixir: `List.myers_difference` took 519 ms on one real file
  and 3,340 ms on a worst case (**Measured**, brief section 6); it has one
  algorithm and no whitespace options.
- Why not a NIF: Quillex is deliberately NIF-free.
- If `git` is absent, the mode is unavailable and says so. There is no slower
  fallback engine: one path, per the house rule.
- The engine is a behaviour so that a jj-only machine could use another
  implementation later; nothing above it would change.

### 4.2 Hunks to alignment

Pure, and the same data serves side by side now and inline later.

```elixir
%Diff.Alignment{
  hunks: [%Hunk{}],
  left:  %Diff.Decorations{fill: %{line => n}, line_bg: %{line => kind}, marks: %{line => "−"},
                           ranges: %{line => [{from, to, kind}]}},
  right: %Diff.Decorations{...},
  change_starts: [{left_line, right_line}]        # for next / previous change
}
```

For a hunk replacing `m` old lines with `n` new lines:

- the first `min(m, n)` lines on each side are `:changed` (mark `~`);
- extra old lines (`m > n`) are `:removed` (mark `−`) and the right side gets
  `m − n` filler rows after its last changed line;
- extra new lines (`n > m`) are `:added` (mark `+`) and the left side gets
  `n − m` filler rows;
- a pure insertion (`m = 0`) puts `n` fillers on the left before the line that
  follows the insertion point; a pure deletion mirrors it.

`fill: %{line => n}` means "n blank rows *before* this source line"; the key
`line_count + 1` means after the last line. By construction both sides have the
same number of display rows, which is the invariant scroll linking relies on
and the property test asserts.

Inline layout later reads the same `hunks`: it interleaves old and new lines
in one column and needs no fillers.

### 4.3 Inside a changed line

`Diff.Intraline.ranges(old_line, new_line)` returns the 0-based grapheme spans
that differ on each side. The tokenising is specified in `DIFFING.md` 7.3. Lines
are paired by position, the ones that face each other on screen; pairing the
lines of an uneven hunk by likeness, as 7.3 has it, is not done. It is pure
Elixir, part of the diff's task, and is skipped for lines longer than 500
characters, hunks of more than 200 pairs, and a file with more than 2,000 pairs
in all.

### 4.4 Live recomputation

`DiffStore` subscribes to `:radix_pane_main` (the precedent is
`ProjectSearchStore`). On each snapshot whose `data` differs from the last one
diffed:

1. bump a generation counter and (re)start a 60 ms debounce timer;
2. when it fires, start a task under `Quillex.VCS.TaskSupervisor`: write the
   target file, run the engine, build the alignment;
3. when the task replies, drop the result if the generation has moved on;
   otherwise publish the two decoration sources.

The typing path (`TextField → PaneStore → Buffer.Process → PaneStore →
TextField`) is not touched: `DiffStore` is one more subscriber, and
`RootScene` is not involved. Decorations carry the `line_count` they were
computed for; the widget shifts stale decorations rather than drawing them on
the wrong lines (section 7.1).

## 5. The stores

### 5.1 `VcsStore` — `:radix_vcs`

```elixir
%{
  active?: boolean,                       # is the mode on
  repo: %VCS.Repo{} | nil,
  availability: :unknown | :ok | {:unavailable, %VCS.Error{}} | :no_repository,
  capabilities: MapSet.t(),
  status: %VCS.Status{} | nil,
  showing: :uncommitted | :branches,      # the switch over the list
  over: nil | :commit | :step,            # what is on show in place of either: 5.6, 5.8
  branches: %{base:, target:, mode:},     # Branches' own sides, while the other is on show
  comparison: %{
    base: revspec | nil,                  # what the user chose, as typed/picked
    target: :working_copy | :index | revspec,
    mode: :since_branching | :direct,
    left: %VCS.Revision{} | nil,          # the revision actually on the left (fork point or base)
    right: %VCS.Revision{} | nil,         # nil when the target is the working copy
    note: nil | {:no_common_ancestor | :shallow | :base_gone | :base_moved, map}
  },
  options: %{algorithm:, whitespace:, ignore_blank_lines:, intraline:, renames:, include_untracked:},
  view: %{layout: :tree | :list, sort: :path, collapsed: MapSet.t(),
          filter?: false, filter: "",                    # the field, and what is in it
          commit?: false,                                # the box under the list
          show_unmodified?: false, opened: MapSet.t(),   # 5.9
          checklist?: false, hide_reviewed?: false},
  changes: [%VCS.Change{}],               # the full list; filtering is the pane model's job
  totals: %{files:, added:, removed:},
  load: :idle | :loading | {:error, %VCS.Error{}},
  selected: path | nil,
  area: :staged | :unstaged | nil,        # which of a file's two entries
  staging: nil | %{index: term},          # nil: one list, no staging
  asking: nil | action,                   # a write that waits for answer_trust/1
  writing: nil | action,
  outcome: nil | %{id:, action:, ok?:, kind:, message:, detail:},  # of the last write
  undo: nil | %{label:},                  # there is a discard to undo
  amend: nil | :loading | %{short:, message:},
  reviews: %{Change.key => :reviewed | :changed},   # 5.7; not in it: never ticked
  review_news: nil | %{id:, ok?:, message:},        # a tick that went, or was refused
  blame: %{pane: nil | :main | :base, ignore_whitespace?:, follow_moves?:},
  back: nil | %{commit: %VCS.Blame.Commit{}, to: %{base:, target:}},  # a commit is on show
  touched: MapSet.t(),                    # paths whose content changed since last shown
  refused: nil | %{side:, revspec:, message:}  # what was typed in the picker and is not there
}
```

Actions are casts (`enter/0`, `leave/0`, `set_base/1`, `set_target/1`,
`set_mode/1`, `set_option/2`, `set_view/2`, `select/1`, `refresh/0`). `choose/2`
is `set_base/1` or `set_target/1` for a name somebody typed: it is looked up
first, and one that is not there goes into `refused` and changes nothing else.
`show/1` goes between Uncommitted and Branches, each with its own sides and selection;
`set_base/1` and the others are about Branches and go there, but for HEAD against the
working copy, which is Uncommitted.
`swap_sides/0` needs two revisions; the working copy is no base. Every
mutation funnels through one `publish/1`. Loading follows
`ProjectSearchStore`: a task per refresh, a reference to recognise the current
one, stale replies dropped, the previous list kept and `load: :loading`
published so the pane can fade it.

**Writes** (`stage/1`, `unstage/1`, `discard/1`, `undo_discard/0`, `commit/1`)
are queued and done one at a time in a monitored task. The first in a repository
that `Quillex.VCS.Trust` does not know waits in `asking`. Leaving the mode does
not stop what is queued. After each, good or bad, the list is read again, and
`outcome` has what to tell the user. `staging` is there in Uncommitted alone; a file may then be in `changes` twice,
and `Change.key/1` tells the two apart.

Options live here rather than in `ViewStore` because the comparison must be
reproducible from one snapshot; the six persisted ones are mirrored to
`ViewStore` settings so "Save Settings as Default" writes them.

### 5.2 `DiffStore` — `:radix_diff`, `:radix_decor_main`, `:radix_decor_base`

```elixir
%{
  path: path | nil,
  state: :none | :loading | :ready | {:unshowable, :binary | :too_large | :submodule | ...}
         | {:error, %VCS.Error{}},
  left:  %{label: "a4465ae · main", revision:, path:, buffer_uuid:},
  right: %{label: "Working copy", editable?: true, buffer_uuid:},
  hunks: [%Hunk{}],
  change_count: n,
  areas: [:staged | :unstaged | :partly],   # of each change; [] where nothing is staged
  generation: n
}
```

It follows `:radix_vcs` (which file is selected, which comparison, which
options) and `:radix_pane_main` (the live text). It owns the base document's
`Buffer.Process` and tells `PaneStore(:base)` which buffer to show.

When the target is a revision there is no file to open. `DiffStore` then reads
that side too, into a read-only buffer in a tab of its own, one tab for whichever
file is on show; it closes the tab, and goes back to the one before it, when the
target is the working copy again or the mode is left.

With "Collapse unchanged lines" on, `Quillex.Diff.Collapse` goes over each new
alignment before the panes are given it. It works in rows, of which both sides
have as many, so it hides the same ones on each. The store keeps the alignment as
it was: a click or the option redraws without comparing. The panes say which row
was clicked (`{:collapsed_clicked, id, line}`) or which hidden line a caret has
come to (`{:hidden_line_reached, id, line}`), and RootScene passes that on to
`DiffStore.show_lines/3`. What was opened is kept in lines of the base, whose
numbers typing does not change.

`DiffStore.reversal(line)` answers with the edit that puts the base's lines back
for one change, or why there is none. The edit names the lines it expects to find
and how many the document has; a buffer that has gone on meanwhile ignores it.

The snapshot's `area` and `target` say which pair is on show: with `:unstaged` the last
commit and the file, with what is staged told apart; with `:staged` the last commit and
the index, which is what will be committed. `DiffStore.part/2` answers with the
`Quillex.VCS.Part` at a line, a selection or a change's key, for `:stage`, `:unstage` or
`:discard`: the hunks and the text of the two sides that action is between (index and
file, or commit and index) as the user saw them, which is what the writer checks
against before it touches anything.

**What is staged of a file** is `Quillex.Diff.Staged`, pure, from three texts. The index's
text is read along with the commit's. Commit against index is compared once for each text
read, index against file after each pause in typing, and the two are laid over each other
in the index's lines, which both count in. A line of the file is not staged if the index
has not got it, and is staged if the index has it and the commit has not; a line of the
commit is staged, as gone, if the index has not got it. Changes that only touch each
other stay apart. One made to what another had made is one section, `:partly` staged, in
which each line still says its own; if all of it is added lines, or all removed, it is cut
into runs of one kind. Property tests hold it to this: every line says what it is, the
sections of one kind together make the file or the commit, and one section or some lines
staged leave the others as they were. An unmerged file is not told apart, for its index
has no one text.

`:radix_diff_overview` (`Sources.overview/0`) has where each change is in the
whole file and of what kind, in the rows the panes draw, collapsed ones and all.
It comes of the diff already made, is published only when it is another one, and
is followed by the strip itself (`ScenicWidgets.OverviewStrip`); RootScene hears
of a click there and nothing else.

The decoration sources publish `nil` when no diff is on show; a TextField
with a `nil` decoration draws exactly as it does today.

### 5.3 `PaneStore`, generalised

Today: one process, `@pane :main`, follows `:radix_buffers`. Change: the pane
id and the *follow policy* become start arguments.

```elixir
{PaneStore, pane: :main, follow: :active_buffer}        # as today; registered name unchanged
{PaneStore, pane: :base, follow: :explicit, name: PaneStore.Base}
PaneStore.show(PaneStore.Base, uuid | nil)
```

This is the "splits are one more PaneStore" promise of `docs/ARCHITECTURE.md`,
cashed. `HighlightStore` is started per pane in the same way
(`HighlightStore.Base` publishes `highlights(:base)`), so both sides are
highlighted. A document that is a version of a file has `%{revision_of: path}`
for its source, which gives it the file's language and not its identity.

### 5.4 Sources

Added to `Quillex.RadixCache.Sources`, the only place they are minted:
`vcs/0 → :radix_vcs`, `diff/0 → :radix_diff`, `tree/0 → :radix_tree`, `decorations/1 →
:"radix_decor_<pane>"`, `annotations/1 → :"radix_annotations_<pane>"`. `pane(:base)`
already works.

### 5.5 Process tree

```
Quillex.RadixCache.Supervisor
 ├ ViewStore, PaneStore(:main), Search.TaskSupervisor, ProjectSearchStore, HighlightStore(:main)   (as today)
 ├ {Task.Supervisor, name: Quillex.VCS.TaskSupervisor}
 ├ PaneStore(:base), HighlightStore(:base)
 ├ VcsStore
 ├ DiffStore            # after VcsStore and both PaneStores: it subscribes to their sources
 ├ TreeStore            # after VcsStore: it subscribes to its source
 ├ BlameStore           # after DiffStore, for the same reason
 └ BisectStore          # after VcsStore: it subscribes to its source
```

All these stores start idle and do nothing until `VcsStore.enter/0`.

### 5.6 `BlameStore` — `:radix_annotations_main`, `:radix_annotations_base`

Who last changed each line of the document in one pane, as `TextField` annotations
(7.6), or nil. `VcsStore`'s snapshot says which pane (`blame.pane`); until then the
store follows no pane and runs nothing.

- **A revision is blamed, never the editor's text.** `git blame --porcelain` of the
  revision the document is of (HEAD for the working copy and the index) runs in a
  task, at most 30 s, killed when nobody asks for it any more. Its answer is kept by
  repository, commit, path, options and the state of `.git-blame-ignore-revs`, the
  last eight of them.
- **What is typed is laid over it** 150 ms after the last key: the text is compared
  with the blamed text by `Quillex.Diff`, a line in a difference is not committed,
  and any other is its line in the revision. This took the place of
  `git blame --contents`, which reads the whole history again for each pause in
  typing and can keep nothing; a test holds the two to the same answer. An unfinished
  merge's second parent is not looked at: its lines say "Not committed".
- Between two keys the field moves its notes itself, as it does decorations.
- A path that HEAD has under another name because the rename is only staged is
  followed to the old one.

`VcsStore.open_commit/3` compares a commit with the one before it, and keeps what was
compared, with the selected file and the side with the blame, for `back/0`. The file is
selected once the new list is there.

### 5.7 Review ticks

`Quillex.VCS.Reviews` keeps them in one file for each repository, in `reviews/` of the
settings folder, by the hash of the root's path; nothing of them is in the repository.
A tick is `{path, the base's content id} => the content's id`, so it holds in any
comparison in which the file is the same change, and clears without being told. The id is
git's blob id, computed here from what is on disk; so with `core.autocrlf`, a `clean`
filter or a SHA-256 repository a tick is lost when the file is staged. 5,000 are kept,
the oldest go first. `VcsStore` writes them; a list on its way is made again.

### 5.8 `BisectStore` — `:radix_bisect`

- **Git has the state.** `Quillex.VCS.Git.Bisect` reads it from the copy's own
  `git bisect log`, each time. The store can crash and the editor be closed; neither
  loses an answer.
- **The copy** is a worktree at `<cache>/bisect/<name>-<hash of the common git dir>`, one
  for each repository. It is made with `--no-checkout` and bisected with
  `--no-checkout`, and the store then checks out the commit in question, detached. So
  an answer is written before a file moves, and one interrupted in between goes on.
  Undo is `git bisect replay` of the log without its last answer; both ends have to be
  in the log's `git bisect start` line, or `--no-checkout` is forgotten.
- **One thing at a time.** What is asked for while something is done is dropped, for an
  answer is about the commit on show; `mark/3` names it, and refuses another.
- **What is compared** goes through `VcsStore.follow_step/1`, which keeps what was
  compared before the first step for when the bisect is over.
- **A command of the user's** runs in `Quillex.UserCommand`, the only module for it, and
  only `BisectStore` may call that (a test holds it to this). It is a process group:
  when whoever asked goes, all it started is killed. The store waits for that before
  the copy is deleted. The last 200 kB of output are in the tab, renewed at most every
  200 ms; no command, no timer.

### 5.9 `TreeStore` — `:radix_tree`

The files that are not changed, for "Show unmodified files". Off, it does nothing.

- `Quillex.Utils.FileTree.entries/1` says what is in one folder, for the navigator's tree
  too, so the two cannot differ. For a revision it is `VCS.folders/3` (`git ls-tree` of all
  the folders asked for at once) with the same names left out.
- **Only folders that are open are read**, in a task. `ChangesPaneModel.open_folders/1` says
  which: those with a change in them unless they are in `view.collapsed`, others if they
  are in `view.opened`. Every two seconds the open ones of the working copy get a `stat`,
  and are read again if their time has moved, or was too near to the last reading to tell.
- **A filter** needs all the paths: one walk in a task, kept while there is a filter, 500
  matches at most published.
- `ChangesPaneModel` puts the changes among them; a change is never missing because a
  folder has not been read. The scene builds rows for open folders only, and `RowPane`
  draws those in sight.
- **From the navigator.** `VcsStore.open_as/1` takes the folders that are open in it, each
  under the id it has in the one list and in the two parts.

## 6. RootScene's part

RootScene stays a thin shell. It gains:

- a subscription to `:radix_vcs` and `:radix_diff`, copied into
  `RootScene.State` like the other snapshots;
- `side_mode` (in `ViewStore`) replacing `show_project_search` as the decider
  in `side_pane_id/1`, in both the scene and the renderizer;
- layout: when `vcs.active?` and `diff.state == :ready`, the buffer frame is
  split in two and a second TextField (`:base_pane`) is created to the left of
  `:buffer_pane`. Z-order rules from `AGENTS.md` apply: adding `:base_pane` is
  a layout change and goes through the full-rebuild path;
- `carried_tree` and `carried_top`: the navigator's open folders are given to `VcsStore`
  on entering, and once the rows of every file are there `RowPane` is told which row to
  have at its top (`{:show_at, id, px}`), once;
- `commit_once?`: the commit box is there though `view.commit?` is off. Escape in it, a
  commit that is done and another comparison end that;
- `side_settings_open?`: the panel under a gear is open, Search's or this one. The pill
  that resizes the sidebar is not drawn then, for it would be over it;
- scroll linking: each TextField reports its scroll as an event; RootScene
  forwards it to the other pane with `put_child`. This is one message per
  scroll tick and no re-render. (Typing still does not touch RootScene; a
  keystroke that scrolls sends one forwarded message.)
- the questions before a first write and before a discard, whose words are
  `Quillex.GUI.Staging`'s; the buttons over each change
  (`ScenicWidgets.TextField.RowButtons`), which the right pane draws itself from
  `:radix_diff_overview`, so they scroll with the text and a press on one does not move
  the caret; the commit box
  (`Quillex.GUI.CommitBox`), which owns its text and leaves a draft with
  `VcsStore`;
- commands registered in `Quillex.Commands` with `menu: :vcs`; the
  mode-only shortcuts are dispatched only when `vcs.active?`.

## 7. Widget changes, in order

All on the branch `version-control` of `scenic-widget-contrib`, cut from
`96a34b5`. None of them mentions git or diffs.

### 7.1 TextField: row decorations

```elixir
# new init params
decoration_source: atom | nil          # a Scenic.PubSub source, like highlight_source
# what it publishes
%{
  line_count: pos_integer,             # the document the decorations were computed for
  fill:    %{source_line => n},        # blank rows before that line; line_count + 1 = after the last
  line_bg: %{source_line => :added | :removed | :changed},
  ranges:  %{source_line => [{from, to_exclusive, kind}]},
  marks:   %{source_line => String.t()},     # one gutter character
  collapsed: %{first_line => %{count: n, label: String.t()}}   # drawn as one row
} | nil
# new colours (host supplies; the widget has neutral defaults)
colors: %{..., decor_added:, decor_removed:, decor_changed:, decor_added_strong:,
          decor_removed_strong:, decor_filler:, decor_mark:}
```

- The display projection gains a third kind of row. Today a mapping entry is
  `{source_line, first?}`; fold summaries are already rows with no source text
  of their own. Filler rows become `{source_line, :filler}` entries placed
  before `source_line`'s first row. Every function that walks the mapping is
  listed in `prototypes/WIDGET_SPIKE.md`.
- Vertical cursor movement skips filler rows; a click on one resolves to the
  nearest real row; selection and search rectangles are computed from source
  positions as now and so never cover fillers.
- **Staleness.** If the document's line count differs from the decoration's
  `line_count`, the widget shifts the decorations below the cursor's line by
  the difference (an edit happens at the cursor) until fresh ones arrive. If
  the difference is more than 200 lines (a paste, a reload) it drops them.
- Backgrounds are rectangles drawn under the text for the rows in the render
  window only, like search matches.

**Amendments from the spike** (`prototypes/WIDGET_SPIKE.md`; spike branch
`spike/row-decorations`, commit `792b4c1`, which the production work builds on):

- `kind` is an open atom resolved through a host-supplied `decoration_styles`
  map, as `highlight_styles` is. The widget hard-codes no `:added` or
  `:removed`; Quillex supplies those names and their colours.
- `line_count` is required. A payload whose `line_count` does not match the
  text on show is refused; the decorations already held are shifted through
  each edit by the rule folds follow. **Measured:** 0.07–0.11 ms for both.
- `fill` counts display rows. It equals source lines only with wrap off, which
  is one more reason wrap is off while comparing.
- Marks get their own gutter column, present only while decorations are.
- The mapping names all four row kinds: `:first | :wrap | :fold_summary |
  :filler`. Fourteen functions walk it; the spike report lists them.
- Filler rows are drawn as one flat rectangle, not hatching. Hatching cost
  about 50 primitives per row and was nearly all of the measured overhead
  (**Measured**, 5,000 lines, 80 hunks: a typed character 10.4 ms without
  decorations, 10.5 ms with flat fillers, 10.7 ms hatched; Enter above every
  hunk 17 ms flat against 36 ms hatched; a wheel event 1.0 ms flat against
  2.3 ms hatched).
- Scroll linking: 400 alternating wheel events produced exactly 400 forwarded
  messages and no echo; the follower finished a median 0.9 ms after the driven
  field (no GPU time included: this ran without a driver).

### 7.2 TextField: linked scrolling and read-only

- `scroll_link: true` makes the field emit `{:scrolled, id, %{offset_x:,
  offset_y:}}` to its parent when its scroll changes for a reason other than
  a `{:scroll_to, …}` put; `handle_put({:scroll_to, offsets})` sets the scroll
  without emitting. That asymmetry is what prevents a feedback loop.
- The base pane is a normal editable-mode field over a read-only buffer: it
  takes focus, moves a cursor, selects and copies, and its mutating actions
  are refused by the store. `editable: false` is not used, because it refuses
  focus and the keyboard entirely. A `read_only: true` flag is added so the
  field does not *offer* mutating actions (no IME capture, no paste), and
  reports `{:read_only_edit_attempt, id}` so the host can explain.

### 7.3 ChangesPane rows

Decision and measurements: `prototypes/CHANGES_SIDEBAR.md`. The row data the
host supplies is generic:

```elixir
%{id:, label:, sublabel:, depth:, kind: :leaf | :branch, expanded?:,
  badge: %{text: "M", tone: :changed},         # status letter
  trailing: [%{text: "+12", tone: :added}, %{text: "−3", tone: :removed}],
  marker: nil | :dot,                           # changed since last shown
  actions: [%{id: :stage, glyph: "+", tooltip: "Stage"}]}   # on hover, or `actions: :always`
```

The header may have a `title` with `settings` behind a gear beside it, `controls` (a
`:segmented` choice, `:picker`s with a button beside them), `lines`, `toggles`, a filter
and buttons. A row may be a `:note`, which only says something, or a `:section`, a bar
over the rows after it. All of it wraps or gives way in a narrow pane: first the counts, then
all of a row's buttons but the last, until the pointer is on it.

`Quillex.GUI.ChangesPaneModel.build/1` turns the `VcsStore` snapshot into rows
(filter, sort, tree building), as `SearchPaneModel` does for search. It is pure and
unit-tested.

**One look for two panes.** `ScenicWidgets.PaneLook` has what `SearchPane` and a `RowPane`
with a title share: where the title, the gear and the cross are, how they are drawn, the
caret, and the theme of the panel under the gear. The rows of that panel are
`Menu.Dropdown`'s in both; `RowPane.Settings` is this pane's use of them, and answers with
`{tag, :setting, id, value}`. The switch is `Dropdown.segmented_track/5`, which draws "tree
| list" there.

### 7.4 IconMenu

A `:vcs` clause in `render_icon`, and the strip width passed by the host
instead of assumed (`@icon_menu_width` in Quillex becomes `35 px × menu
count`).

### 7.5 Order

1. TextField decorations (projection, renderer, staleness) with unit tests.
2. Scroll link and `read_only`.
3. Changes rows.
4. IconMenu icon.

### 7.6 TextField: annotations

`annotation_source` publishes `ScenicWidgets.TextField.Annotations`, or nil: short
notes on runs of lines, drawn in a column left of the line numbers, smaller than the
text. nil is no column and no work. They move through edits, are refused for another
number of lines and carried across documents as decorations are; a line that is typed
in takes the key the host named for that. Resting on a note shows the rest of it in a
panel over the text; a click is `{:annotation_clicked, id, line}` and nothing else. The
field knows nothing of commits.

`RowPane` has a third state for a tick box, `:mixed`, and a key that ticks the row its
cursor is on.

## 8. Running git

### 8.1 The rules, all enforced in `Git.Exec`

```elixir
Git.Exec.run(repo_root, args, kind: :read | :write, stdin: nil | iodata, timeout: ms)
  :: {:ok, stdout :: binary} | {:error, %VCS.Error{}}
```

- **Argument lists only.** No shell, ever. The executable is resolved once
  with `System.find_executable("git")`.
- **Refs before `--`, paths after.** Every command that takes both uses
  `--end-of-options` before the first revision and `--` before the first path;
  revspecs from the user are first passed through `git rev-parse --verify
  --end-of-options <spec>^{commit}` and only the resulting full id is used
  afterwards. A revspec can therefore never be read as an option.
- **Paths are literal.** `--literal-pathspecs` on every command.
- **NUL-separated output** (`-z`) wherever paths are printed; never
  line-split path output.
- **Environment for every command:** `LC_ALL=C`, `GIT_TERMINAL_PROMPT=0`,
  `GIT_PAGER=cat`, `GIT_CONFIG_NOSYSTEM` left alone (the user's system config
  is theirs), `GIT_OPTIONAL_LOCKS=0` for `kind: :read`.
- **Config overrides for every command:** `-c color.ui=false -c
  core.quotePath=false -c core.fsmonitor=false`, plus for diffs
  `--no-ext-diff --no-textconv --no-color`.
- **stderr** is captured separately and only its first line is ever shown as a
  message; parsing never depends on stderr text except for the three
  signatures listed in `prototypes/GIT_MECHANICS.md` (lock held, patch does not
  apply, bad revision), each matched under `LC_ALL=C`.
- **Timeouts and cancelling.** Every call has a timeout (2 s for reads the UI
  waits on, 30 s for blame and log). The task owns the OS process and kills it
  on timeout or when the result is no longer wanted.
- **Minimum git: 2.31** (`--end-of-options` everywhere it is used here,
  `GIT_LITERAL_PATHSPECS`, `status --porcelain=v2`, `diff --no-index` reading
  both files). The version is read once (`git version`) when the mode is first
  entered and the mode refuses to start below it. This machine has 2.43.

**Amendments from the mechanics prototype** (`prototypes/GIT_MECHANICS.md`,
each verified in a repository with hostile config and hooks):

- **The runner** is a port inside a task, started as the constant script
  `sh -c 'exec "$@" 2>"$0"' <errfile> git <args…>`. The script text never
  varies and all data travels as arguments, so this is not "building a shell
  command"; it exists only because a port cannot keep stderr separate, and a
  successful `git diff` can print a CRLF warning there. **Measured:** 0.5 ms
  extra per call (`rev-parse` 1.55 ms, `diff -U0` of one file 3.45 ms).
- **Cancelling** is `kill -TERM -- -<os_pid>` (the port's child leads its own
  process group); `Port.close` alone stops nothing.
- **Input is always a file,** never stdin: a port cannot send end-of-file, so
  `git commit -F -` and `git apply` on stdin hang. Patches and commit messages
  are written to the private temporary directory.
- **Every call:** `--no-pager --literal-pathspecs -c core.quotePath=false -c
  color.ui=false -c core.fsmonitor=false -c core.safecrlf=false`, with
  `LC_ALL=C GIT_TERMINAL_PROMPT=0 GIT_PAGER=cat GIT_EDITOR=false`.
- **Reads** add `GIT_OPTIONAL_LOCKS=0` and `-c core.hooksPath=/dev/null`; diff,
  log and blame add `--no-ext-diff --no-textconv --full-index --src-prefix=a/
  --dst-prefix=b/` and an explicit `-U`.
- `-c diff.external=` makes diff fail (exit 128): use `--no-ext-diff`.
  `GIT_CONFIG_NOSYSTEM` is not used (it would drop the system LFS filter).
- With optional locks off, `status` took 17.7 ms instead of 2.9 ms until the
  index was refreshed once. Phase 1 does not use `status` for the file list;
  phase 2 runs `update-index -q --refresh` through the writer on entry.
- **Clean and smudge filters** cannot be switched off by a flag and run on
  diff of working files. The side-by-side view never asks git to read a working
  file (Quillex supplies the working copy itself, and `cat-file blob` applies
  no filter). Listing the changed files against the working copy does: a
  `clean` filter set in the repository's own `.git/config` runs then
  (**Measured** in a scratch repository). A clone does not bring such a config
  with it; a copied or unpacked repository can. So the trust question is open
  from phase 1, not phase 2; it is recorded in `PLAN.md` and `SUMMARY.md`.

**What is respected and what is overridden.** Respected: the user's identity,
hooks (they are the user's policy, and they only run on writes the user asked
for), `.gitattributes`, `core.autocrlf`, ignore files. Overridden for reading:
external diff and textconv (they run programs chosen by the repository),
fsmonitor (the same), colour, pager, path quoting, and `diff.algorithm` and
the whitespace settings, because the menu states the method in force and the
menu must be telling the truth. The first time the mode is entered in a
repository, the menu's Method is initialised *from* the user's
`diff.algorithm` if it is set and nothing is saved in Quillex's settings.

### 8.2 The commands

Each is shown as its argument list after `git -c … `; sample output is real,
from this repository.

**Is this a repository, and where is its root**

```
rev-parse --show-toplevel --git-dir --is-shallow-repository
→ /home/luke/workbench/flx/quillex\n.git\nfalse\n
```

**What is in some folders of a revision, and every file in it**

```
ls-tree -z --full-tree --end-of-options <commit id> lib/ lib/gui/
ls-tree -z --full-tree -r --end-of-options <commit id>
→ 040000 tree 42c677870d1fc37f1a89bd98682014785f3c33d6\tlib/api\0100644 blob …\tlib/app.ex\0
```

Asked for a folder and one inside it, git goes into the second and leaves its own entry
out; it is put back. `--` after the revision would be taken for a path.

**Where am I**

```
status --porcelain=v2 --branch --untracked-files=no -z
→ # branch.oid a4465ae…\0# branch.head clean-base\0…
```

plus `File.exists?` on `MERGE_HEAD`, `rebase-merge`, `rebase-apply`,
`BISECT_LOG`, `CHERRY_PICK_HEAD`, `REVERT_HEAD` under the git dir.

**Refs for the picker, newest first**

```
for-each-ref --sort=-committerdate
  --format=%(refname)%00%(objectname)%00%(committerdate:unix)%00%(contents:subject)%00%(HEAD)
  refs/heads refs/remotes refs/tags
```

**The default base**

```
symbolic-ref --quiet refs/remotes/origin/HEAD     → refs/remotes/origin/main   (exit 1 if unset)
```

then, in order, `refs/heads/main`, `refs/heads/master`, the current branch's
upstream (`rev-parse --abbrev-ref --symbolic-full-name @{upstream}`). The first
that exists and is not the current branch itself. None: `:none`, and the UI
asks.

**Resolve what the user typed**

```
rev-parse --verify --quiet --end-of-options <spec>^{commit}      → full id, or exit 1
log -1 --format=%H%x00%h%x00%an%x00%ct%x00%s --end-of-options <id>
```

**Where the branch started**

```
merge-base --end-of-options <base-id> <target-id or HEAD>        → id; exit 1 and no output = no common ancestor
```

**The changed files** (revision → working copy; for revision → revision add
the second id; for the index add `--cached`)

```
diff --name-status -z -M --no-ext-diff --no-textconv --end-of-options <left-id> --
→ M\0lib/gui/palette.ex\0R087\0lib/a.ex\0lib/b.ex\0D\0lib/utils/old.ex\0

diff --numstat -z -M --no-ext-diff --no-textconv --end-of-options <left-id> --
→ 12\t3\tlib/gui/palette.ex\0 10\t4\t\0lib/a.ex\0lib/b.ex\0 -\t-\tassets/logo.png\0

ls-files --others --exclude-standard -z --                       # untracked, when included
```

Both diff commands run concurrently and are joined by path. **Measured:** 30 ms
for 531 files with any algorithm.

**A file at a revision**

```
cat-file blob <left-id>:<path>          # path taken from the change list; exit 128 = absent there
```

`cat-file` rather than `show` so that textconv and CRLF conversion are never
applied: the bytes are the committed bytes.

**The diff of two texts** (the engine)

```
diff --no-index --no-ext-diff --no-textconv --no-color -U0 --diff-algorithm=patience
     [--ignore-space-at-eol | -b | -w] [--ignore-blank-lines] --ignore-cr-at-eol
     -- <tmp>/base <tmp>/target
→ exit 1 with:  @@ -119 +119,3 @@ …   @@ -121 +122,0 @@ …      (exit 0 = identical)
```

Only `@@ -a[,b] +c[,d] @@` lines are parsed. Exit 0 means identical. Exit 1
means *either* "different" or "could not read a file"; they are told apart by
stderr being empty, so a non-empty stderr is always an error. Anything else is
an error.

The command runs with the temporary directory as its working directory, never
inside the user's repository: run inside a repository with `autocrlf=true`,
`--no-index` applies that repository's line-ending conversion to the loose
files (**Measured**, `DIFFING.md` 7.8). Every option is passed explicitly,
because the user's own config changes a bare `git diff` (on this machine
`diff.algorithm = patience` is set globally).

The default method is **patience**, on the evidence in `DIFFING.md` 7.1: on
this repository's largest file it stays within two lines of the minimal diff
where Myers and histogram report 800 and 440 extra lines.

Later phases' commands (partial patches, discard recovery, commit, blame,
bisect) are specified with their exact forms and failure signatures in
`prototypes/GIT_MECHANICS.md` and are summarised in `PLAN.md` under the phase
that uses them.

## 9. Performance budgets

| Operation | Budget | Evidence |
|---|---|---|
| Keystroke in a 5,000-line file with a diff on show: added work on the typing path | 0 ms (no new work on the path) | by construction, section 4.4 |
| Keystroke → decorations redrawn | ≤ 100 ms (60 ms debounce + compute + draw) | `DIFFING.md` 7.7, `WIDGET_SPIKE.md` |
| Change an option with a diff on show | ≤ 50 ms for the file; ≤ 150 ms for the list | brief section 6: 30 ms for 531 files |
| Enter the mode in a 500-file comparison | ≤ 300 ms to the list on screen | `CHANGES_SIDEBAR.md` |
| Select a file | ≤ 100 ms to both panes drawn | cat-file + diff + render |
| Scroll with linked panes | no added frame cost beyond a second pane's own scroll | `WIDGET_SPIKE.md` |
| Idle, mode on | 3 `stat` calls per 2 s, and one for each open folder with "Show unmodified files" | sections 2, 5.9 |
| "Show unmodified files" in 20,000 files | ≤ 300 ms to the list, and the editor answering within 50 ms meanwhile | spex 375 |
| Idle, mode off | nothing | section 2 |

A budget that is missed in practice is a bug to be recorded in `PLAN.md`, not
a number to be quietly changed.

## 10. Safety of writes (phase 2 onward)

| Action | What could be lost | Recovery built in |
|---|---|---|
| Stage / unstage a change | nothing (moves content between index and working copy) | the inverse action |
| Discard a change or file | uncommitted work | a copy is stored before every discard (mechanism in `GIT_MECHANICS.md`); Version Control ▸ Recover Discarded… |
| Commit | nothing | Amend, or the reflog |
| Amend | the previous commit object (still in the reflog) | shown in the confirmation: "the previous commit stays recoverable as a4465ae" |
| Bisect, in a separate copy | nothing of the user's; edits made to tracked files *in the copy*, at the next step | the log is kept |
| A command run at each step | whatever that command does outside the copy | shown in full, and agreed to each time |
| Branch delete, reset, rebase, force-push (phase 5+) | commits | each gets its own design before it is built; none is in phases 1–4 |

Quillex never passes `--force` but for the copy it bisects in, which is its own
(`worktree add`, `checkout` and `worktree remove` there), never deletes a lock file, never runs `gc` or
`prune`, and never writes git config.

**Part of a file.** `Quillex.Diff.Partial.take/4` works out, in bytes, what the
index is to hold. `git diff --no-index -U3` of the index's text and that makes the
patch, its header is reduced to `a/P b/P`, and `git apply --cached` applies it. So
the rules for a last line without a newline are kept in one pure module, and git
still checks every line of context. Before that the index and the file are
compared with what the user was shown; if either has moved it is refused as stale.

**Discarding part of a file** writes the wanted bytes to the file. `git apply
--reverse` would convert the line endings of all the rest of it.

**Discards** are saved with `hash-object -w --no-filters` under
`refs/quillex/discards/`, with a line each in `.git/quillex/discards.log`. Undo
refuses if the file has been changed since.

**Hooks** run for the user's commit only; every other command has
`core.hooksPath=/dev/null`.

**In tests** `Git.Exec` refuses every write outside a folder whose name begins
with `quillex-scratch-` (`config/test.exs`, `test/vcs/write_guard_test.exs`).

## 11. Rejected alternatives

| Alternative | Why not |
|---|---|
| One pane with inline decorations as the first layout | Luke decided side by side first. Also cannot show a replaced block beside its replacement |
| A dedicated diff widget | Reimplements the editor; the working side must *be* the editor |
| Base content as a tabbed, read-only buffer | Clutters the tabs and appears in buffer lists; requirement stated in brief section 10 |
| Base content held as plain lines in `DiffStore`, with its own cursor logic | Duplicates the buffer reducer for cursor, selection, search and copy |
| Decorations inside the pane snapshot | Would put `DiffStore` on the typing path (every keystroke republished through it). A separate source, like highlights, keeps the hot path as it is |
| `List.myers_difference` | 519 ms to 3,340 ms; one algorithm; no whitespace options |
| A pure-Elixir histogram diff | Weeks of work to match git's output, and it would still differ from `git diff` in a terminal in edge cases. Git is already required |
| `git diff <rev> -- path` per file instead of `--no-index` on two texts | Cannot see unsaved buffer text; needs a different path for every pair of sides. Two texts in, hunks out, is one path for all pairs |
| Feeding text to git on stdin | Erlang ports cannot half-close stdin; see `DIFFING.md` 7.7 for what was measured |
| A NIF (libgit2) or a long-lived helper process | Quillex is NIF-free on purpose; process spawn costs are already inside budget |
| Polling `git status` on a timer | Spawns a process when idle. Three `stat` calls detect the same changes |
| Extending File ▸ Verify File into the feature | Verify answers one question in a status line; "Compare with Saved" (same engine) supersedes it in a later phase |
| Booleans `show_changes` beside `show_project_search` | A third boolean makes eight combinations, five of them meaningless. `side_mode` is one value |
| A fallback to HEAD when no base can be found | Breaks the no-fallback rule and causes trap 1 |
