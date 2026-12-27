# Version Control in Quillex: the plan

*Written 2026-12-23 on the branch `version-control`. `DESIGN.md` says what is
built, `ARCHITECTURE.md` how. This says in what order, how each step is tested,
and what is deliberately left out.*

## How to work

- **Spex first.** Each slice starts with a spex in `test/spex/quillex/` that
  drives the running app the way a person would and fails; the slice is done
  when it passes, along with the unit tests named. Run spex only through
  `scripts/run_spex_quiet.sh`.
- **Scratch repositories only.** Every test that needs a repository builds one
  under a temporary directory with `Quillex.TestHelpers.ScratchRepo` (new: `git
  init`, commits with a fixed identity and dates, branches). No test, and no
  manual check, runs a writing git command in a real repository.
- **Small commits,** each compiling with `--warnings-as-errors` and passing
  `mix test` (three failures in `project_search_test.exs` are the known
  ripgrep 12.1 ones and predate this work).
- **Two repositories.** Widget work is on the branch `version-control` of
  `scenic-widget-contrib` (cut from `96a34b5`, the pinned commit), checked out
  at `../scenic-widget-contrib-vc`. Quillex's `mix.exs` points at that checkout
  by path on this branch until the widget branch is pushed and can be pinned
  by commit id. That re-pin is the one step left for Luke before merging.
- **A phase is solid when** its spex pass three runs in a row, the whole
  existing spex suite has been run once with no new failures, and its "known
  limits" are written at the foot of this file.

## Phases at a glance

| Phase | Ships | Needs |
|---|---|---|
| **1a** | The mode, the menu, a base, the changed-files list, side by side with live editing, next/previous change, algorithm and whitespace options, the way out | widget: decorations, scroll link, row pane, icon |
| **1b** | Changes within lines; tree view, filter and sort; target picker (branch vs branch); swap sides; the "far behind" note | 1a |
| **1c** | Overview strip; collapse unchanged; base-side syntax highlighting; revert a change; narrow-window stacking; draggable divider | 1b |
| **2** | Stage, unstage, discard (file, change, selected lines) with recovery; commit and amend | 1b |
| **3** | Review ticks that reset; "since my last review"; blame; change marks in the ordinary editor; noise grouping | 1b (blame needs a gutter column) |
| **4** | Bisect: separate copy or in place, manual and automatic, undo, resume, culprit diff | 1b |
| **5** | The wider client: log and commit viewer, file and line history, branches, stash, fetch, conflicts, worktrees; inline layout; compare two files | 2 |

## Phase 1a: the smallest useful slice

The brief asks for the smallest useful slice of a large phase. It is: **compare
the working copy with a chosen base and edit while looking at it.** That is
already the motivating use (reading what an agent changed). Everything else in
phase 1 improves it but is not needed for it to be useful.

| # | Slice | Done when |
|---|---|---|
| 1 | `Quillex.VCS` structs and behaviour; `Git.Exec`; `Git.detect/status/refs/default_base/resolve/fork_point/changes/read_file` | Unit tests against scratch repositories cover: added, modified, deleted, renamed, copied, type change, untracked, binary, path with spaces, with a newline, with a leading dash, non-UTF-8 path; no repository; no commits; detached HEAD; no common ancestor; bad revspec. Containment test: only `Git.Exec` spawns git |
| 2 | `Quillex.Diff.Engine` (git `--no-index`), `Hunk` parser, `Alignment` | Unit tests for each hunk shape; a property test that both sides always have equal display-row counts; algorithm and whitespace options change the result on fixtures taken from `DIFFING.md` |
| 3 | Widget: TextField row decorations (fill, line background, gutter marks) with staleness shift | Widget unit tests for projection, cursor movement over fillers, click on a filler; existing widget tests unchanged |
| 4 | Widget: scroll link and `read_only` | Unit tests: a `scroll_to` put does not echo; a read-only field takes focus, selects, copies, refuses edits |
| 5 | `VcsStore`, sources, supervisor wiring; idle until entered | Unit tests: enter loads the list; options re-run; stale task replies dropped; a failing git publishes `{:error, …}`; **nothing runs before `enter/0`** (asserted by a mock exec counting calls) |
| 6 | The menu: icon, the Version Control menu rows of phase 1a, commands registered, `Mod+Shift+G` | Spex: the menu opens by mouse; each row is present; the toggle enters and leaves; outside a repository the menu says so |
| 7 | Sidebar: `side_mode`; the row pane widget; `ChangesPaneModel`; list view; header with the comparison spelled out; empty and error states | Spex: entering the mode in a scratch repository lists exactly the changed files with letters and counts; a deleted file and a dot-directory file are listed; leaving restores the file tree with its expansion state. Model unit tests. 531-row timing recorded |
| 8 | `PaneStore` generalised; `DiffStore`; the base pane beside the editor; linked scroll | Spex: selecting a changed file shows two panes; the left holds the base text; rows are level; scrolling one scrolls the other; the left refuses typing |
| 9 | Live diff | Spex: typing a new line on the right adds a filler on the left within 300 ms; undo removes it; the unit test for `DiffStore` debounce and generation. Typing latency in a 5,000-line file recorded with and without the mode |
| 10 | Base picker dialog; Since branching / Directly; the header names the commit used; no-common-ancestor and missing-base behaviour | Spex: choosing another base changes the list; Directly changes it again; the header text matches. Unit tests for default-base order |
| 11 | Next / previous change and file; `F5`; `F6`; Escape | Spex for each key |
| 12 | Palette tokens in all six themes; gutter marks legible in High Contrast and Typewriter | Unit test: every theme defines every diff token. Screenshot check by eye for two themes |
| 13 | Refresh on save and on external change | Spex: a file written to the scratch repository by the test (an "agent") appears in the list without a key press |
| 14 | Settings persistence for the six options | Existing settings spex extended |
| 15 | Requirement 7 audit | Spex: a session that never enters the mode spawns no git process (exec call counter is zero) and shows no new UI except the icon |

**Risks in 1a**

| Risk | Mitigation |
|---|---|
| Filler rows break an assumption somewhere in the TextField's 8,500 lines | The spike (`prototypes/WIDGET_SPIKE.md`) lists every function that walks the row mapping; each gets a test |
| Recreating the buffer pane when the layout splits loses cursor or scroll | Use the existing restore path; spex asserts cursor and first visible line survive entering and leaving |
| Z-order: the menu dropdown must stay above a second pane | The split is a layout change and takes the full-rebuild path of `AGENTS.md` |
| Focus: two text fields both listening for keys | The base pane is granted focus only by click or `F6`; RootScene's `keyboard_owner` gains `:base_pane`; the overlay gate applies to both |
| The existing spex suite depends on `show_project_search` | `side_mode` keeps a derived `show_project_search` in `RootScene.State` until the spex are moved |
| Spex flakiness from timing of async diff | Spex wait on store state (`DiffStore` generation), never on sleeps |

## Phase 1b

| Slice | Done when |
|---|---|
| `Diff.Intraline`: pairing and ranges; widget draws `ranges` | Unit tests from `DIFFING.md` 7.3 examples incl. the confetti guard; spex: a one-word edit highlights that word on both sides |
| Tree view with compacted folders; filter field; sort | Model unit tests; spex: filter narrows; list ↔ tree keeps the selection |
| Target picker; both-sides-read-only state; preview tab for target revisions | Spex: compare two branches in a scratch repository with neither checked out |
| Swap sides; the "far behind, compare directly?" note (trap 1) | Unit test reproduces trap 1 in a scratch repository with rewritten history |
| Rename detection toggle; untracked toggle | Unit tests |

## Phase 1c

Overview strip (widget), Collapse Unchanged (fold model driven by hunks, both
sides together), `HighlightStore` instance for the base pane, Revert This
Change, narrow-window stacking, draggable divider. Each with a spex.

## Phase 2: staging and committing

Mechanism, proved in `prototypes/GIT_MECHANICS.md`: build a patch for the
chosen change or lines from the *unfiltered* diff (never the whitespace-ignoring
one), apply with `git apply --cached` (and `--reverse` to unstage; to the
working tree to discard), no fuzz, no three-way; a patch that does not apply
exactly is reported as stale.

Rules the prototype established, which the implementation must keep:

- Build applied patches from `-U3` with exact counts. `-U0` with
  `--unidiff-zero` landed an addition two lines off, silently.
- Never send rename or mode header lines with a partial hunk (it un-renamed
  the file in the index, silently). Use a plain `a/P b/P` header.
- The last line without a newline needs the special rules in the report; the
  plain rule corrupts the file with exit 0.
- Git cannot detect a hunk made stale by a change to the *working file* only.
  Compare both blob ids from the `--full-index` header with `ls-files -s` and
  `hash-object` before applying.
- Never `--3way`, `-C`, `--reject`, `--recount`, `--ignore-whitespace`.
- Discard recovery: `hash-object -w --no-filters`, then `update-ref
  refs/quillex/discards/<ts>-<n>`, plus a journal line with the reversed patch.
- Commit with `-F <tempfile>`, `GIT_EDITOR=false`.
- Before the first write in a repository, ask once whether it is trusted
  (its filters and hooks will run).

| Slice | Done when |
|---|---|
| `Quillex.VCS.Patch` (pure): hunk and line-subset patches, no-newline cases | Unit tests incl. every case in the prototype table |
| `Git.apply_patch/4`, write queue in `VcsStore`, lock retry | Scratch-repo tests: stage, unstage, discard; stale patch refused; held lock reported |
| Discard with a stored copy and Recover Discarded… | Scratch-repo test: discard then recover restores the bytes |
| STAGED / CHANGES sections; index as base and as target | Spex |
| Buttons between the panes; `Alt+S/U/K`; refusal on unsaved buffer | Spex |
| Commit box, amend, hook failure output, missing identity | Scratch-repo tests with a failing hook and with no identity; spex for commit |

## Phase 3: review and blame

Review ticks keyed on content id, reset when it changes; hide reviewed;
snapshots under `refs/quillex/review/` and "Since my last review" as a base;
blame column (`git blame --porcelain --contents`), open a commit from blame,
blame before a commit; change marks in the ordinary editor; noise groups
(tests, generated, formatting-only).

## Phase 4: bisect

As `DESIGN.md` section 11. From the prototype: one reused worktree per
repository under `~/.cache/quillex/bisect/`, with real copies (not symlinks)
of build directories. For Quillex itself the first test runs about 7 s after
creating the copy, but 69 of the 126 commits tried have a different `mix.lock`
and need a `mix deps.get` per step (about 8 s, with network), so the panel
needs a per-repository "prepare" command beside the test command, with "cannot
build" mapped to skip. Session state is read from git's own files so a
session started in a terminal can be resumed. Separate copy by default.
Automatic runs with consent, streamed output and cancel.

## Phase 5: the wider client

In rough order of how often it is needed: log and commit viewer; file history
and line history; branches (create, switch, delete with recovery noted);
stash; fetch; conflict resolution (three panes); worktrees ("several agents");
inline layout; compare two arbitrary files and "Compare with Saved"; pull and
push last, each with its own safety design.

## Answers to the brief's open questions

1. **Bisect's default location: a separate copy** (a temporary worktree). The
   user's files never move, unsaved work cannot be disturbed, and the editor
   stays usable during a long automatic run. The cost is preparing the copy
   (**Measured** in `prototypes/GIT_MECHANICS.md`). "In this folder" stays one
   click away.
2. **How much of a git client in the first release: none that writes.** Phase 1
   reads only. The first release that writes (phase 2) stages, unstages,
   discards and commits, and nothing else.
3. **Destructive actions and their recovery:** discard (a copy is kept and can
   be restored from the menu); amend (the old commit stays reachable; the
   prompt says so). Nothing else destructive is offered before phase 5, and
   there each action gets a written safety design first. Force-push, hard
   reset and history rewriting are on the not-doing list until then.
4. **Remotes:** not before phase 5. Fetch first (it changes nothing of the
   user's), with `GIT_TERMINAL_PROMPT=0` so a credential prompt fails rather
   than hangs. Pull and push are last.
5. **Entering and leaving:** `DESIGN.md` section 3. One toggle, nothing closed,
   nothing lost, the sidebar returns to what it showed.

## Not doing

| Not doing | Why |
|---|---|
| Word wrap inside the side-by-side view | Each wrapped row would need its own filler accounting on the other side. Wrap is switched off while comparing. Revisit with inline layout |
| Manual folding inside the diff | Was replaced by Collapse Unchanged (1c); it is there since 2026-12-25, on both sides together |
| A pure-Elixir diff engine, or a NIF | `ARCHITECTURE.md` section 11 |
| Structural (syntax-tree) diff as a layout | `DIFFING.md` 7.4: the modest version ("formatting only" detection) is phase 3; a difftastic-style view is not planned |
| Moved-code detection | `DIFFING.md` 7.2: git offers it only as colour. Revisit in phase 3 with our own detection if wanted |
| Three-way merge view | Phase 5 |
| GitHub pull requests as a base | Needs network and credentials; refs fetched by the user (`origin/pr/123`) already work as a base |
| Nested submenus | Unfinished in the widget; the menu is designed not to need them |
| Jujutsu and Mercurial backends | The interface is designed and paper-tested for them; neither is built or run. Neither binary is on this machine |
| Comments handed back to an agent | No agent protocol to hand them to; revisit when there is one |
| `git gc`, `prune`, force anything, config writes, lock removal | Never |
| LFS and textconv rendering | The diff shows the stored bytes (an LFS pointer is shown as the pointer, labelled). Running repository-chosen programs to render a diff is a trust decision that is not being made in these phases |

## Status and known limits

*(Kept up to date as phases land.)*

### 2026-12-23: Phase 1a backend

Slices 1, 2 and 5, and the store half of 8 and 9. No screen uses any of it yet:
no menu, sidebar, second text field or shortcut.

**What exists.** `Quillex.VCS` and its structs; `Quillex.VCS.Git` and
`Git.Exec`; `Quillex.Diff` (`Options`, `Hunk`, `Engine.GitNoIndex`,
`Alignment`, `Decorations`, `Intraline`); `PaneStore` as instances;
`VcsStore`; `DiffStore`; `ScratchRepo` for tests. Each store's moduledoc has
its exact snapshot.

**One claim in ARCHITECTURE.md is wrong, and needs a decision.** Section 8 says
phase 1 runs no program the repository chooses, because git never reads a
working file. Listing the changes against the working copy does read them, and
a `clean` filter set in the repository's own `.git/config` runs (**Measured**
in a scratch repository). A clone does not bring such a config with it; a
copied or unpacked repository can. Turning filters off by name would show every
LFS file as changed. So the trust question planned for phase 2 is already open
in phase 1. Hooks, fsmonitor, external diff and textconv do not run.

**Where the code differs from ARCHITECTURE.md**

| Difference | Why |
|---|---|
| The list is one `git diff --raw --numstat`, not `--name-status` beside `--numstat` | `Change` needs modes and ids, which only `--raw` has; and one process is one moment |
| Conflicted files come from `ls-files --unmerged` | A diff against a commit lists them as merely modified |
| `status/1` uses `symbolic-ref`, `rev-parse` and `log`, not `git status` | `git status` reads working files, and is slow until the index is refreshed |
| A fourth stderr text is recognised, "not a git repository" | Exit 128 also means refused ownership, a broken repository and more |
| Temporary folders are one per call, not one per session | Nothing is left to clear up at exit, and a cancelled call still removes its files |
| Cancelling needs no call: `Git.Exec` watches whoever asked | A store shuts its task down as usual, and git goes with it |
| Every editor line is given to the engine with a newline, the last included | Git's line numbers are then the editor's. A lost final newline is one empty line fewer, where `git diff` shows the last line changed |
| "Ignore blank lines" is applied after the engine, not by it | Git leaves those hunks out, and the rows below them could not be levelled |
| With no common ancestor the mode published is `:direct`, with a note | DESIGN.md section 5 |
| `DiffStore` has a `:waiting` state, and `change_starts` | The main pane may show another tab; next and previous change need the lines |
| `side` has no `:index`, and `capabilities/1` is empty | Both belong to staging, phase 2 |

**Known limits**

- `touched` compares listed facts (kind, counts, ids), so an edit that leaves a
  working file's line counts the same is missed.
- Untracked files have no line counts and add nothing to the totals.
- A target that is a revision is listed, but `DiffStore` answers
  `{:unshowable, :not_the_working_copy}` for its files (1b).
- Symlinks are `{:unshowable, :symlink}`, not one line of text as in DESIGN.md.
- `Intraline` pairs nothing and is not called: `ranges` is always empty (1b).
- The method is not initialised from the user's `diff.algorithm`.
- A project folder below the repository's root lists the whole repository.
- The refs for the base picker are not in the snapshot. `refs/1` starts a
  process, so call it from a task.

**Not tested:** a real shallow clone (the `:shallow` note), any git but 2.43
(the version check is tested with a stand-in), macOS, a store killed while its
base document is up, and typing latency with a diff on show.

**Measured** on this repository, warm: 527 files against `HEAD~60` in 55 ms
(untracked included), over the 30 ms expected and inside the 150 ms budget;
one diff of the 5,359-line root scene, 219 hunks, in 6.7 ms; the poll's
fingerprint in 0.08 ms.

### 2026-12-23: Phase 1a GUI, part 1

Slices 6, 7, 13, 14 and 15; of 10, everything but the picker; of 11, `F5` and
Escape; of 12, the tokens. The panes side by side and live (8, 9), the picker,
next and previous change, `F6` and the gutter marks by eye are not done.

**What works.** The Version Control menu, with every option acting at once;
Compare Changes (`Ctrl+Shift+G`) and back; the list of changed files, as a list
or a tree, with its filter; opening a file from it; `F5`; the list following
files on disk; the six options in Save Settings as Default. Spex 300 to 305.

**Stubs.** Clicking what is compared runs `{:action, :vcs_pick_base}`, which
says that choosing is not built; `:vcs_pick_target` does the same and nothing
sends it yet. Base is a grey row in the menu, and there is no Target row. The
four commands for next and previous change and file are listed in Keyboard
Shortcuts and do nothing yet. `F6` is not registered.

**Decisions**

| Decision | Why |
|---|---|
| The file navigator is captured and restored, not kept alive hidden | A hidden pane would go on taking input and redrawing. `SideNav.State.snapshot/1` gives open folders, selection and scroll. Project search has the same benefit; its own scroll is not kept |
| `view.expanded` in `VcsStore` is now `view.collapsed` | Folders start open, those of files not seen yet included. A set of open ones cannot say that |
| `Quillex.Files.WorkingCopySync` is new | `ExternalFileSync` watches open buffers and `NavigatorTreeSync` watches the tree's names, so neither sees an edit to a file in no tab. It reads names, sizes and times once a second while the mode is on (less often if that takes long), and starts git only when they differ |
| It calls `VcsStore.look_again/0`, not `refresh/0` | The same comparison, but nothing is published unless the answer is another |
| The list has the keyboard on entering; the editor has it on leaving | The arrow keys work at once |
| The active file's row is selected when it comes to the front, or when it becomes a change. A tab that is not a change leaves the selection alone | The deleted file being looked at would otherwise be lost |
| Dragging the sidebar shut leaves the mode | The list is the mode |
| Alt with Down, Up, PageDown and PageUp are the registered keys for next and previous | They can be changed in `Quillex.Commands` |

**Where it differs from DESIGN.md.** A binary file keeps its status letter and
has `bin` where the counts go. A repository with no commits gets a sentence, not
every file as added. Both header lines lead to the base. Not done: the notice
that the base has moved, the sort menu, "N more changes outside this folder",
and a switch for finding renames.

**Known limits**

- Changes below `.git`, `_build`, `deps`, `node_modules`, `.elixir_ls` and
  `.lexical` are seen by `F5` only. A write to an ignored file costs one
  comparison that changes nothing.
- Links, submodules, deleted files and names that are not UTF-8 are selected
  and open no tab. Space opens an ordinary tab, not the preview one.
- With word wrap on, the editor comes back to the same line, not the same
  pixel.
- View > File Navigator, ticked while the list is up, changes what is under it.

**Found on the way.** The current choice of an open select was white on white in
High Contrast and black on black in Typewriter, View > Theme included.

**Not tested:** macOS; a repository of tens of thousands of files, for the walk
once a second; the list in Alchemical Light, Solarized and Typewriter by eye
(contrast is checked by a unit test).

### 2026-12-23: Phase 1a GUI, part 2

Slices 8 to 12: the two sides, linked scrolling, one keyboard between them, the
live diff, the base picker, and moving between changes. With part 1 that is
phase 1a, less what is listed below.

![Alchemical Dark](images/split_alchemical_dark.png)
![High Contrast](images/split_high_contrast.png)
![Typewriter](images/split_typewriter.png)

**What works, and the spex that shows it**

| Spex | What |
|---|---|
| 310 | Two equal panes under headers that say what they are; the editor stays the same process and keeps its caret and top line through entering, switching files and back; wrap off and its menu row disabled; new, deleted and binary files; menus above both panes |
| 311 | Either side scrolls the other, both ways; matching lines are on the same row |
| 312 | Click and `F6`; caret, selection and copy in the base; typing there is refused in words; find, undo and save act on the working copy; a dialog gates both sides |
| 313 | Typing, undo and edits redraw both sides; "No differences"; the root scene gets no message for a key, save the one that says the document has unsaved changes |
| 314 | The picker by menu, header and by itself; its filter; a typed revision; Since branching against Directly; two histories that share nothing |
| 315 | The four movements by key and menu, on into other files, through a deleted one, and at the ends |
| 316 | Leaving puts back wrap, folds, caret, top line and layout, and ends the base's process; five times over |
| 317 | The pictures above, looked at. The marks are there without the colours |
| 318 | The latencies below |
| 319 | The window, the chrome's zoom, a status message and the theme change round a comparison and round the open picker |

**Measured**, 5,000 lines with 80 changes, three runs, from the action being
sent to the pane having built its picture (the clock's own reads of the pane
are in it, on both rows):

| | median | p95 | worst |
|---|---|---|---|
| A key, no comparison | 12.1 to 12.4 ms | 14.5 to 15.0 | 17.3 |
| A key, with one on show | 14.2 to 14.4 ms | 16.7 to 17.8 | 19.7 |
| Enter to the blank row in the base | 79 to 82 ms | 96 to 100 | 109 |

So a key costs about 2 ms more, where ARCHITECTURE section 9 says 0. Nothing was
added to its path; which part of the pane's drawing it is was not looked into. The marks
are inside their 100 ms, except for the slowest few.

**Decisions, and where they differ from the plan**

| Decision | Why |
|---|---|
| The base pane, headers and covers are in a group that is always there, directly above the editor pane | Adding to it cannot land above a menu or a dialog, so the split needs no full rebuild, and the editor keeps its process |
| The picker is a `RowPane` in a dialog, not `ListSelectorDialog` | That widget can neither filter, nor group, nor take a typed revision |
| `Sources.diff_shown/0` is new | The scene needs to know which file is shown, not each new diff of it |
| A file that cannot be opened keeps its row selected and says why in the editor area | The file shown before would be taken for it |
| `VcsStore.deselect/1` is new | Letting go of one file could undo the choice of another made just before |
| Outside a comparison too, a sidebar that opens or closes keeps the top line of a wrapped or folded document | It moved by as many lines as the folds hid |

**Missing, against DESIGN sections 5 and 7**

- **The base side has no syntax highlighting.** `HighlightStore` follows the main
  pane only, so in themes that highlight, lines that are equal look different.
- Below 1,100 px nothing stacks or collapses: two narrow panes.
- "Show anyway" for a large file. In the mode it is covered by a sentence, and so
  cannot be edited there.
- Headers for a mode change and an unmerged file; the count of commits in a
  submodule; a symbolic link's target as text; the mark for a missing last
  newline (the header says it).
- The divider between the panes cannot be dragged. Searching in the base.
- In the picker: Staged, and recent commits. The base is not remembered per
  branch, and "main has moved N commits" is not said.
- Phase 1b and 1c as planned: the target picker (`:vcs_pick_target` is a stub),
  marks within a line, the overview strip, hatched filler.

**Known limits**

- A mistyped revision is accepted, and then reported as a base that "no longer
  exists", with the picker open again.
- With a deleted or binary file on show, the tab bar and `Ln, Col` are still
  those of the document underneath.
- A large untracked binary may be reported by the reason the editor could not
  open it, not as binary.
- With wrap on, leaving goes back to the start of the top line, not the row in it.
- `ScenicMcp.Probes.click_element/1` cannot click a name with a dot in it
  (it parses it as Elixir); the spex helper goes round it.

**How it was tested first.** Spex 310 to 314 were run and seen to fail before
their code was written. The code for moving between changes and for leaving came
with the split, before spex 315 and 316: 315 was then run with moving switched
off, and failed; 316 failed at first for a real fault, the top line. 317 and 318
look and measure, and 319 was written last, for ground nobody had walked: it
found nothing to mend.

**Regressions.** Spex 310 to 318 three times in a row and 319 three times; 300
to 305 once; and 62 older files once, all green: 01, 04, 10, 13, 17, 18, 19, 21
to 23, 31 to 37, 40, 41, 44 to 49, 51 to 53, 55, 67, 69, 77, 88, 96, 97, 103,
104, 111, 118, 119, 123, 126, 141, 158 to 161, 163, 172, 188, 191, 230, 232, 264
and 270. The rest of the suite was not run. `mix test` has its three known
failures (`project_search_test.exs`, an old ripgrep).

**Not tested:** macOS; a real mouse and a person's typing; the split in
Alchemical Light and the two Solarized themes by eye; how a narrow window looks;
submodules, links and large files on screen (their sentences have unit tests).

### 2026-12-23: Phase 1b

Most of phase 1b, and the faults of phase 1a that only a long run of the spex
showed.

**Mended in phase 1a**

| Fault | Cause and cure |
|---|---|
| "Scene exited or crashed before it was done initializing", now and then, in the vcs spex | Opening or closing the sidebar deleted the editor pane, the headers over it and the menu icons, and made new ones; two layout changes in one breath killed the new ones as they started. The pane is now made once, and what must lie above it is raised, not made again |
| With word wrap on, leaving came back to the line, not the row | The widget keeps the row at its top when it is laid out again (`top_anchor`) |
| Spex 31 and 33 red after 317 and 319 | They left their theme behind; `AppReset` puts it back |
| Spex 145 and 240 red now and then | Both races in the spex. 145 looked at a tab another process had yet to change. 240 forbade any Save As, also the rightful one for the tab that is left |
| "Save Settings as Default" (246, 305, 41, 53) did nothing in a long run | Not reproduced since the pane is no longer re-made. The likely cause is that a re-made pane was put above the dialog and took its click; this was not proved |

**What works, and the spex that shows it**

| Spex | What |
|---|---|
| 320 | The base is highlighted as the editor is: a `HighlightStore` per pane |
| 321 | The changed words of a line are marked on both sides, follow typing, and go with the option; the root scene hears nothing of it |
| 322 | With a deleted or binary file on show no tab is the selected one, and `Ln, Col` is the base's caret, or nothing. A click on the covered document's tab brings it back |
| 323 | A mistyped revision is refused in the picker, in words, and the comparison stays as it was |
| 324 | Any two revisions: a picker for the target, Swap Sides, both sides read-only, in one tab that goes with the comparison |
| 325 | The list by path, name, status or most changed, which next and previous file follow; "main has moved 412 commits… Compare directly?" |

![Alchemical Dark](images/split_alchemical_dark.png)
![High Contrast](images/split_high_contrast.png)

The pictures under part 2 are the same files, taken again. Looking at them led to
two repairs: "vs" stood against the name before it, and in High Contrast and both
Solarized themes the marked words hardly differed from their line. A unit test now
holds every theme to a least contrast between the two.

**What a comparison costs a key.** Spex 318 was wrong: it typed every run on the
same line, which got longer, so what came last was slowest. Each run now has a line
of its own, and they take turns. 5,000 lines, 80 changes with marked words, three
runs:

| | median | p95 |
|---|---|---|
| A key, no comparison | 12.1 to 13.1 ms | 16.1 to 17.0 |
| A key, with one on show | 16.1 to 16.3 ms | 20.2 to 20.9 |
| Enter to the blank row in the base | 80 to 86 ms | 85 to 98 |

So it is 3 to 4 ms when the spex runs by itself. After the other vcs spex, in the
same process, it was 1.0 to 1.5 ms (13.6 to 14.0 against 12.5 to 12.7). Most of it is garbage collection in the editor
pane's process: 4.2 ms a key against 2.4, with twice the full collections. It is not the
word marks (the same with them off), nor `DiffStore` (the same with it asleep),
nor the drawing (0.2 ms, by the widget's own performance test). A larger minimum
heap for the pane would probably buy it back with memory; that was not tried.

**Decisions**

| Decision | Why |
|---|---|
| The target's text is a buffer in a tab of its own | Find, copy, `F6` and the caret work on it as on any document. One tab for the whole comparison |
| The list is emptied when the target becomes the working copy | Its rows are opened as files, and those of two revisions may not be on disk: a click, or the selection itself, opened an empty document |
| A click on a branch in the list is not looked up first; a typed name is | The list has just come from git |
| "Has moved" is said above 200 commits, or when the direct comparison has less than a tenth of the files | DESIGN.md section 5 |

**Missing**

- Words are marked between lines that face each other. Pairing the lines of an
  uneven change by likeness (DIFFING.md 7.3) is not done.
- Sorting by "recently modified" (needs every file's time), and a list for a
  repository without commits (needs a revision for the empty tree). It still gets
  a sentence.
- "N more changes outside this folder", a switch for finding renames, the base
  remembered per branch, Staged and recent commits in the picker.
- All of part 2's "Missing", less base highlighting, the target picker, marks
  within a line and "has moved N commits".

**How it was tested first.** Spex 320 to 325 were run and seen to fail before their
code was there. 320, 322 and 324 then had mistakes of their own to mend; 324 also
found the empty document above. The contrast test failed first; the gap beside
"vs" was seen in a picture and its test written with the repair, as was the
store's test for the emptied list, after spex 324 had failed for it.

**Regressions.** All 22 vcs spex files three times in a row; 300 to 319 with 31, 32,
33, 47, 145 and 246 three times in a row; the whole suite once, 444 of 450. Red
there: 60, 61, 156 and 173, as before, and two scenarios of 09, which saves
`test_save_as.txt` in the folder it is started from and found one left by an
earlier run. `mix test` has its three known failures, the widget library its six.

**Not tested:** macOS; a real mouse and a person's typing; Alchemical Light and
the two Solarized themes by eye; a real repository whose base is hundreds of
commits ahead (the count has a unit test, the notice a scratch repository).

**Known limits gone:** the first, second and fourth of part 2, and in part 1 the
one about word wrap.

### 2026-12-23: Phase 1c

Three of the six things planned for it. Base highlighting was done in 1b.

**What works, and the spex that shows it**

| Spex | What |
|---|---|
| 330 | Collapse unchanged lines: more than eight are one row on both sides, but for three beside each change. A click on either side shows them, and so does a caret that is sent there. Scrolling, next and previous change, typing and undo go on as without it. Off until chosen; saved with the settings (305) |
| 331 | Revert This Change, `Ctrl+Alt+R`: changed, added and removed lines, at the top and at the end too. One undo step; the file on disk, git's index and its refs are not touched. Where it cannot be done it says why |
| 332 | The overview strip, by kind, in the rows both sides draw. A click goes to the nearest change. It follows the typing without a message to the root scene |
| 304, 316 | Who never enters the mode sees none of it, also with collapsing saved as the default; who leaves it keeps none of it |

![Collapsed](images/collapsed_alchemical_dark.png)
![Collapsed, High Contrast](images/collapsed_high_contrast.png)
![Overview strip](images/overview_alchemical_dark.png)
![Overview strip, High Contrast](images/overview_high_contrast.png)
![The menu](images/menu_alchemical_dark.png)
![The menu, High Contrast](images/menu_high_contrast.png)

Looking at them led to four repairs: a colour of its own for the collapsed row,
which was hardly there in Alchemical Light and like the blank rows in High
Contrast; two sides equally wide with the strip beside them; the strip's marks
beside their lines in a file shorter than the window; and "…" for "▸" after Base
and Target in the menu, whose font has no such character and drew a box.

**What it costs a key.** Spex 318 by itself, three times, 5,000 lines and 80
changes, the strip on screen:

| | median | p95 |
|---|---|---|
| A key, no comparison | 12.2 to 12.8 ms | 16.8 to 17.5 |
| A key, with one on show | 15.9 to 16.7 ms | 19.5 to 20.2 |
| A key, unchanged lines collapsed | 9.8 to 9.9 ms | 11.9 to 12.3 |
| Enter to the blank row in the base | 81 to 84 ms | 85 to 96 |
| The same, collapsed | 80 to 83 ms | 90 to 99 |

With a comparison it is what it was in 1b, so the strip costs nothing that can be
measured. Collapsed is faster than no comparison at all; that there are fewer rows
to lay out is the likely reason, and was not looked into.

**Decisions**

| Decision | Why |
|---|---|
| `Mod+Alt+R`, not `Alt+R` | DESIGN.md named no key. Option and a letter types a character on a Mac. The same holds for `Alt+S`, `Alt+U` and `Alt+K`, planned for phase 2 |
| Collapsing is off by default | A file opened from the list looks as it did |
| What was opened stays open | A run that shut behind the caret made the text jump. Another file, another base, or the option set again closes it |
| Revert is refused for a file the base does not have | It would empty the file. Discarding is phase 2 |
| Revert is refused from the base's side | What acts at the caret means the side the caret is in |
| No button in the gutter | DESIGN.md has none for this phase |

**Missing**

- Narrow-window stacking and the draggable divider. Neither is cheap: one needs a
  layout with a single pane and a button in the header, the other a second drag
  handle and both panes laid out anew as it moves. Below 1,100 px there are still
  two narrow panes.
- All of 1b's "Missing".

**Known limits**

- Right after a key, for some 80 ms, Revert says to try again: it waits for the
  comparison of the text as it is.
- Where lines were removed on both sides of a single remaining line, Revert there
  takes the first of the two changes; again takes the other.
- The strip gives a change one colour. Lines changed and lines added in the same
  change are amber together.
- In a short file the strip's marks are 4 px above their lines, the pane's margin.

**How it was tested first.** Spex 330, 331 and 332 were run and seen to fail before
their code in Quillex was there, 330 on its set-up and the others on their first
use of what was missing, so most of their steps were never seen red. 330, 331 and
332 then had assertions of their own to mend. The unit tests for collapsing were
written with the module and first run after it, as were those for Revert, the
overview and `DiffStore`. The checks added to 304 and 316 passed at once. The strip's own
tests failed first; 332 found a crash they had missed, when the pointer passes over
it, and a test for that was then seen to fail on the old code.

**Not tested:** macOS; a real mouse and a person's typing; the two Solarized themes
by eye; collapsing with blank lines ignored on screen (it has a property test);
the whole suite.

**Regressions.** All 25 vcs spex files three times in a row; they and 01, 04, 10, 13,
31, 32, 33, 37, 41, 45, 47, 53, 67, 69, 82, 88, 89, 145 and 246 in one go, 82
scenarios, all green. `mix test` has its three known failures, the widget library
its six.

### 2026-12-23: Phase 2

**What works, and the spex that shows it**

| Spex | What |
|---|---|
| 340 | Staged, Unstaged and Untracked in the list; a row's button or a key stages and unstages a file, a section's button all of it. The question before the first write, asked once for each repository. A `git add` or a commit in a terminal shows here. Unsaved edits are refused: "Save … before staging" |
| 341 | Index and file side by side, or HEAD and index. Stage and unstage one change, or the selected lines, half a replaced block too, with a key or the buttons between the panes, from either side and with unchanged lines collapsed |
| 342 | Discard asks first and says what is lost: a file, a change, selected lines, a new file. "Undo discard" puts it back; an open document follows both ways |
| 343 | The commit box: several lines, the count of staged files, `Ctrl+Enter`, amend, a hook's refusal with its output in a tab, an empty message, nothing staged. The list is empty after the last commit |
| 344 | A deleted, a binary and a new file, which have no lines to point at: the keys act on the file |
| 304, 316 | Who never enters the mode sees none of it, and git is not called; who leaves it keeps none of it |

![Staging](images/staging_alchemical_dark.png)
![Staging, High Contrast](images/staging_high_contrast.png)
![The commit box, after a hook refused](images/commit_alchemical_dark.png)
![The commit box, High Contrast](images/commit_high_contrast.png)
![Discard](images/discard_alchemical_dark.png)
![Discard, High Contrast](images/discard_high_contrast.png)
![The question before the first write](images/trust_alchemical_dark.png)
![The question, High Contrast](images/trust_high_contrast.png)

Looking at them led to five repairs: "↺" was a box, in a font without it; the
buttons stood 4 px off their rows; a file with one change staged and one not was
counted as two files; Cancel was black on dark grey in High Contrast; and an empty
commit box did not say what it was for.

**Nothing outside a scratch repository is written to by a test.** `Git.Exec`
refuses any git command that writes, in tests, unless the repository is under a
folder named `quillex-scratch-…`; `test/vcs/write_guard_test.exs` holds it to that,
and each spex checks where it is before its first write.

**Found on the way, and mended**

| | |
|---|---|
| Leaving the mode sometimes put the editor at its first line | The pane hears that the comparison is over from two processes, and in one order it forgot which line was at its top. Older than this phase in principle; whether this phase made it more frequent is not known |
| Leaving with the staged entry of a deleted file on show crashed the root scene | It drew once with the layout of a comparison that was gone. Found by a unit test's log, then by 344 |
| The staged and the unstaged entry of a deleted file were taken for each other | `DiffStore` did not say that it was the other one now |
| Two store tests red now and then | The running editor answered an earlier test's repository during the next one. The tests wait for it now |

**What it costs a key.** Spex 318 by itself, three times, 5,000 lines and 80 changes:

| | median | p95 |
|---|---|---|
| A key, no comparison | 12.7 to 13.2 ms | 16.5 to 19.0 |
| A key, with one on show | 16.1 to 16.8 ms | 19.9 to 21.2 |
| A key, unchanged lines collapsed | 9.9 to 10.1 ms | 12.2 to 12.8 |
| Enter to the blank row in the base | 83 to 85 ms | 90 to 106 |
| The same, collapsed | 81 to 82 ms | 94 to 99 |

The medians are those of 1c, a few tenths up in places; the slowest marks went past
the budget of 100 ms.
The base is `HEAD`, so the buttons between the panes and the commit box are on
screen while it is measured.

**Decisions**

| Decision | Why |
|---|---|
| `Mod+Alt+S`, `U`, `K` and `C` | `Alt` and a letter types a character on a Mac; the family of `Mod+Alt+R` |
| The index's new text is worked out first, and git makes the patch from it | The rules for a last line without a newline are then in one pure module, and git still checks the context. Every case of the prototype's table is a test |
| Taking only the last line away, when that is all that differs, gives exactly what HEAD has | The prototype keeps a newline there that HEAD does not have. The one difference from its table |
| Part of a file is discarded by writing the file, not with `git apply --reverse` | That converts the line endings of all the rest |
| Sections only for the base `HEAD` by that name | Against a branch, "staged" would be a third text that neither side shows |
| Hooks are off for all but the commit | A `post-index-change` hook would run on each stage |

**Missing**

- Version Control ▸ Recover Discarded…, planned for this phase. What was discarded
  is kept, under `refs/quillex/discards/` and in `.git/quillex/discards.log`, but
  only the last discard can be undone from Quillex; for an earlier one use
  `git cat-file blob <ref>`. Nothing removes old ones.
- Staging in a repository without a commit: it has no list yet (1b's "Missing").
- A Save button in "Save … before staging"; tooltips on the buttons between the
  panes; git's prepared message after a merge in the commit box.
- All of 1c's "Missing".

**Known limits**

- A commit takes the index as it is at that moment. If a terminal stages something
  just before, that is in it too, and nothing says so.
- Discarding a whole file saves it and then has git put the old one back. What
  another program writes in the instant between the two is lost.
- A file that a filter of the repository rewrites can only be staged whole.
- The wheel does nothing over the strip of buttons.

**How it was tested first.** Spex 340 to 343 were run and seen to fail before their
code in Quillex was there, each on the first thing that was missing, so most of
their steps were never seen red. 344 was written after the code; it found one of
the faults above and showed another. The additions to 304 and 316 were written after the code too. The
tests of `Staging` and `CommitBox` were written with or after them, and those of
`MarginActions`, `Pick` and `Trust` together with them. 341, 342 and 316 had mistakes
of their own to mend.

**Not tested:** macOS; a real mouse and a person's typing; themes other than
Alchemical Dark and High Contrast by eye; a signed commit; a file added with
`git add --intent-to-add`; a filter such as LFS in a real repository; the whole
spex suite.

**Regressions.** All 30 vcs spex files three times in a row; they and 01, 04, 10, 13,
31, 32, 33, 37, 41, 45, 47, 53, 67, 69, 82, 88, 89, 145 and 246 in one go, 87
scenarios, all green. `mix test` has its three known failures, the widget library
its six.

### 2026-12-23: Phase 3

**What works, and the spex that shows it**

| Spex | What |
|---|---|
| 350 | A tick for each file, by its box or `Mod+Alt+V`, counted in the header. It goes when the file changes again, which the row and the status line say, and is back when the file is as it was. `Mod+Alt+N` goes to the next that is left. Hiding the reviewed ones. The ticks are there after the mode was left, and after another project was open; nothing of them is in the repository. A file with unsaved edits is refused: "Save … before ticking it" |
| 351 | Blame beside the working copy, the base, a file that did not change, one that is not under version control. What is typed is "Not committed" at once and the notes below move with their lines. The commit's message on hover. Line numbers are shown for it and go with it. Gone when the mode is left |
| 352 | From a line to its commit against the one before it, by a click or `Mod+Alt+O`, at that line; back, a step at a time. `Mod+Alt+P` through three commits to where the file starts. An uncommitted line, and the first commit, say why there is nothing to open |
| 353 | What blame costs: see below |
| 304, 316 | Who never enters the mode sees none of it, and git is not called; who leaves it keeps none of it |

![Ticks](images/ticks_alchemical_dark.png)
![Ticks, High Contrast](images/ticks_high_contrast.png)
![Blame](images/blame_alchemical_dark.png)
![Blame, High Contrast](images/blame_high_contrast.png)
![A commit, and blame before it](images/blame_before_alchemical_dark.png)
![The same, High Contrast](images/blame_before_high_contrast.png)

Looking at them led to three repairs: "●" was a box, in a font without it, so an
uncommitted line has only words; what a commit said was cut at the edge of the pane,
and is folded now; its subject was the faintest line of the header.

**What blame costs.** Spex 353: a file of 10,000 lines and 2,000 commits, in a scratch
repository, with the side by side view off. Six runs.

| | |
|---|---|
| The column is there | 29 ms after it is asked for |
| The blame is in it | 2.1 to 2.2 s: git, once for a commit |
| A key while git is at it | 48 to 56 ms, and once 110, one key each run |
| A key without blame, median | 39.6 to 40.5 ms |
| A key with it, median | 43.3 to 45.6 ms, so 3 to 6 ms more |
| A new line to the blame laid over the new text, median | 218 to 237 ms, of which 150 are waited |

A key costs 40 ms there without any of this: it is the length of the file. With blame
off no pane is followed and nothing is added to a key.

Spex 318, among the other vcs spex, 5,000 lines and 80 changes: a key
12.6 to 12.8 ms without a comparison and 13.5 to 14.7 with one, as before this phase;
Enter to the marks 80 to 85 ms.

**Decisions**

| Decision | Why |
|---|---|
| Unsaved text is blamed by comparing it with the blamed commit, not with `git blame --contents` as planned | `--contents` would take the 2 s above again after each pause in typing, and its answer cannot be kept. A test holds the two to the same answer on edited text |
| Ticks are a file in the settings folder, not in `.git` | Nothing is written to a repository by looking at it, and the question of trust is not asked for it |
| One side has blame at a time | The column takes 220 px of the text. It goes to the side with the keyboard |
| The rows that need blame are in the menu only while it is on | The menu is 1,170 px high with them. In a lower window it scrolls |
| Blame, its options and hiding reviewed files are not saved as defaults | They are for the work at hand |

**Missing**

- "Since my last review" as a base. It needs a snapshot of the working copy under
  `refs/quillex/review/`, which is a write to the repository.
- Change marks in the ordinary editor (DESIGN 9).
- Groups in the list for tests, generated files and changes of format only, and the
  signals in the header (DESIGN 14).
- A tick for a single change; a key for Back (the header and the menu have it).
- All of phase 2's "Missing".

**Known limits**

- With `core.autocrlf`, a `clean` filter such as LFS, or a SHA-256 repository, a tick is
  lost when the file is staged: git's id is then not the one worked out here.
- A file that changed on disk while the editor still shows the old text is not ticked,
  and that is said. In a file that is not open it cannot be noticed.
- Lines from the other parent of a merge that is not finished say "Not committed".
- With "Ignore whitespace in blame", a line of which only the spaces were edited keeps
  its commit, as with git's `-w`.
- "Follow moved lines" can take many times as long. After 30 s blame gives up and says
  so in the column.
- Author names are cut at ten characters in the column. Wide characters can run into the
  line numbers.

**How it was tested first.** Spex 350, 351 and 352 were run and seen to fail before
the screens were there, each on the first thing that was missing, so most of their steps
were never seen red. The tests of git's blame, of the column in the widget, and of
`BlameStore` were written and seen to fail before their code. Written after the code:
the unit tests of `Reviews`, `BlameNotes` and `Comparison.line_before/2`, spex 353 and
359, and the additions to 304 and 316. The refusal to tick a file that has "just changed"
has a unit test and no spex. 350, 351 and 352 had mistakes of their own to mend.

**Not tested:** macOS; a real mouse and a person's typing; themes other than Alchemical
Dark and High Contrast by eye; a real shallow clone (only what it would say is written);
"Follow moved lines" and "Ignore whitespace" from the menu, where only the store and git
behind them are; the 30 s limit; an author whose name is in a wide script; the whole spex
suite.

**Regressions.** All 35 vcs spex files three times in a row; they and 01, 04, 10, 13, 31,
32, 33, 37, 41, 45, 47, 53, 67, 69, 82, 88, 89, 145 and 246 in one go, 92 scenarios, all
green. After that a constant in the widget was replaced by the function that had it
already, and the vcs spex were run once more, green. `mix test` has its three known
failures, the widget library its six.

### 2026-12-23: Phase 4

**What works, and the spex that shows it**

| Spex | What |
|---|---|
| 360 | From the menu: the bad commit and the good one, asked for with HEAD and the newest tag suggested; the wrong way round is said in the dialog. The panel: the commit in question, how many it can be, about how many steps, where the copy is, and each commit with what is known of it. Answers by button, by letter and by shortcut; the last one taken back; another commit looked at meanwhile. Each step compared with the commit before it. The first bad commit, its comparison, its id copied. Stopped, the user's folder, its unfinished edit, HEAD and refs are as before, and the copy is gone |
| 361 | A command that answers: not run until it is agreed to; one that cannot be run judges no commit; the output of one that runs is in a tab while it runs, and nobody can answer meanwhile; cancelled, the bisect is where it was; one that knows finds the commit by itself |
| 362 | The first write to a repository is asked about. One nobody finished is offered after the store was killed and the mode left: put away, taken up from the menu, or stopped as it is. One begun in a terminal in the user's own folder is shown, followed as it goes on there, and not touched |
| 363 | The pictures, and that a step opens at what the commit changed |
| 304, 316 | Who never enters the mode sees none of it, and git is not called; who leaves it keeps none of it on screen or running, and finds the bisect on coming back |

![A step](images/bisect_alchemical_dark.png)
![A step, High Contrast](images/bisect_high_contrast.png)
![The first bad commit](images/bisect_found_alchemical_dark.png)
![The same, High Contrast](images/bisect_found_high_contrast.png)
![What is agreed to](images/bisect_consent_alchemical_dark.png)
![The same, High Contrast](images/bisect_consent_high_contrast.png)
![A command running](images/bisect_running_alchemical_dark.png)
![The same, High Contrast](images/bisect_running_high_contrast.png)

Looking at them led to four repairs: a step opened at line 1, with what the commit
changed out of sight; a long author's name pushed the commit's id out of the row;
"skipped" was as red as "bad"; in High Contrast a button that could do nothing had an
outline and one that could had none.

**What a step costs.** One run, a scratch repository with this one's history (536
commits), 150 of them between good and bad. To the comparison being ready, polled every
20 ms; the test itself comes on top.

| | |
|---|---|
| The first step, with the copy made | 147 ms |
| Each of the six after it | 105 to 127 ms |
| Stop, with the copy deleted | 42 ms |

**Decisions**

| Decision | Why |
|---|---|
| The copy is deleted by Stop, and is the same one until then, over a restart too | This plan had one that is kept, the design one that is removed. Kept, it would be a worktree in `git worktree list` that nobody asked for. The build in it goes with it |
| A command that cannot be run (126, 127) or was killed ends the run and judges nothing | `git bisect run` takes the first for bad: a command typed wrongly would find a culprit |
| A bisect of a terminal's is only shown | Its folder is the user's own. The design would have answered it and stopped it from here |
| The command is agreed to each time, not once | It is another command each time |
| While a command runs the comparison does not follow it | The output is what is read then; the culprit is compared when it is found |
| The newest tag is suggested as good, wherever it is | If it is on another branch it is refused, and that is said |

**Mended on the way**

- A list of changes under a panel that was there on entering kept its full height, and
  took the clicks on the panel's buttons. Found by 316, which failed at a dead Stop.
- A dialog closed with the sidebar in use left the document deaf to clicks.
- Older than this phase: Back from a line's commit took the caret of an open file to a
  change, of either comparison, whichever was there first. Spex 352 passed because its
  caret was on such a line; it is on another now. The end of a bisect goes the same way.
- Older too: a wrapped document, scrolled while it was compared and so not
  wrapped, came back at another line if another document had been on show in between
  (`TextField`); after a filter Enter shut a section instead of opening the first match
  (`RowPane`); going back to the working copy from a comparison without a base could
  crash the list.

**Missing**

- Bisecting in the user's own folder, and a choice between the two.
- Opening a terminal, or a file, in the copy. Its path is copied by a click on it.
- The command and what prepares for it are not remembered for the next bisect.
- `git bisect start -- <paths>`, other words than good and bad, `--first-parent`.
- The logs that are kept are not listed anywhere, and nothing deletes them.
- All of phase 3's "Missing".

**Known limits**

- What is beside the user's folder is not beside the copy. Path dependencies such as
  this project's `../scenic` are not found there; a command can use `QUILLEX_PROJECT`.
- Submodules are not filled in the copy, and nothing in `.gitignore` is copied to it.
- If the first commit of a repository is in question there is nothing to compare it with.
- One bisect for a repository, whichever of its worktrees is open.
- A key or button pressed while an answer is being written is dropped, not kept.

**How it was tested first.** Seen to fail before their code: the tests of git's bisect,
of the command runner, of `BisectStore` and of the two models; spex 360, on its first
missing thing; the assertion in 363 that a step opens at its change; each repair above
that has a unit test. Written after the code: spex 361, whose first runs failed on the
spex's own mistakes and then on the deaf document; 362, which passed the first time;
363's pictures; the additions to 304, 316 and to the tests of the menu. One commit,
`ef4566b`, was made with two tests of `containment_test.exs` failing; the next mends them.

**Not tested:** macOS; a real mouse and a person's typing; themes other than those two by
eye; a real project's build and tests in the copy; a repository with submodules, LFS or
a sparse checkout; a very large one, or a slow disk; the whole spex suite. All spex ran
on a virtual display (Xvfb), where the editor's own screenshots are black, so the
pictures are of that display.

**Regressions.** All 39 vcs spex files three times in a row; they and 01, 04, 10, 13, 31,
32, 33, 37, 41, 45, 47, 53, 67, 69, 82, 88, 89, 145 and 246 in one go, 96 scenarios, all
green. The first round before those had one failure, spex 352, which was the moved caret
above; the rounds were begun again after its repair. `mix test` has its three known
failures, the widget library its six.

### 2026-12-23: After the first use

The first user of the mode could not tell what was being compared, never found staging,
and wanted the whole project in the list. `DESIGN.md` 4 to 6 and 8 have the result.

**What works, and the spex that shows it**

| Spex | What |
|---|---|
| 370 | "Show File Diffs" lands on Uncommitted in a repository with an upstream, a main branch and `origin/HEAD`, on a feature branch; the line names the branch and HEAD's id; the switch to Branches and back, each side as it was left; HEAD picked as the base goes to Uncommitted, the current branch's name leads there; a detached HEAD, and no commits |
| 371 | The staging area is there before anything is staged and says how to fill it; the buttons are in sight with no pointer on them; a file, a folder and everything go up and down again; from Branches the switch leads to it |
| 372 | The review checklist is off: no boxes, no count, no menu rows, dead keys; on again the ticks are there |
| 373 | One of three changes staged with its button: it changes colour in place, the caret stays, the commit from the box has that one and no other, the other two are still there. The same for selected lines. An index changed from outside is shown as it is. What is under Staged is what will be committed |
| 374 | "Show unmodified files" in Uncommitted and between two branches: order, letters, counts, a deleted file in its place, folders read as they are opened, a filter that finds files in shut ones, a file that is not changed on its own, the next changed file, files that come and go |
| 375 | What that costs in 20,000 files |
| 318 | Typing with half of a comparison staged, beside what it measured before |
| 376 | The pictures |

![Nothing staged](images/uncommitted_alchemical_dark.png)
![Nothing staged, High Contrast](images/uncommitted_high_contrast.png)
![Some staged](images/staging_alchemical_dark.png)
![Some staged, High Contrast](images/staging_high_contrast.png)
![A file with a staged change](images/staged_sections_alchemical_dark.png)
![The same, High Contrast](images/staged_sections_high_contrast.png)
![Every file](images/every_file_alchemical_dark.png)
![Every file, High Contrast](images/every_file_high_contrast.png)
![Branches](images/branches_alchemical_dark.png)
![Branches, High Contrast](images/branches_high_contrast.png)
![The menu](images/menu_alchemical_dark.png)
![The menu, High Contrast](images/menu_high_contrast.png)
![The narrowest sidebar](images/narrow_alchemical_dark.png)
![The same, High Contrast](images/narrow_high_contrast.png)
![The narrowest, every file](images/narrow_every_file_alchemical_dark.png)
![The same, High Contrast](images/narrow_every_file_high_contrast.png)
![The narrowest, Branches](images/narrow_branches_alchemical_dark.png)
![The same, High Contrast](images/narrow_branches_high_contrast.png)

Pictures further up are of the list as it was then. Looking at the new ones led to three
repairs, all in the narrowest sidebar: the Commit button lay over "Amend"; names were cut
to two or three letters, or to none in a tree, by the buttons beside them; and the two
sections of a tree had two orders.

**What it costs** (this machine, virtual display; the first figures from a spex run alone)

| | |
|---|---|
| The tree of 20,000 files, 19 folders of 100 open | 36 ms; the scene never busy for more than 15 ms |
| A folder of 1,000 opened as well | 54 ms; 19 ms |
| The first letters of a filter, with the walk of all of it | 408 ms, and up to 1.8 s with three other editors under test; 7 ms |
| The next letters | 11 ms |
| A key in 5,000 lines with 80 changes: alone, compared, half of it staged | 13.7, 18.3, 16.0 ms (median) |
| Enter until the marks have followed: compared, half of it staged | 84, 81 ms (median). The budget is 100; in three more runs the slowest of 15 was 94 to 106, with nothing staged as well |

**Decisions**

| Decision | Why |
|---|---|
| Settings of the list last by "Save Settings as Default", as all others do | A second way to keep settings would surprise. A base saved by the old version is not read |
| The current branch's name as the base leads to Uncommitted and does not switch there | It may be the first half of another question |
| The row under Staged shows what will be committed, the one under Changes everything | Each answers one question exactly, and the header says which |
| A change is staged by lines that are the same, not by a record of clicks | It is right after `git add -p`, an outside commit or a restart |
| "Partly staged" has `+` and `−` between the panes, and `↺` only by its key | Three buttons do not fit, and that one loses work |
| Discard still goes back to what is staged, Revert This Change to the last commit | Discard is git's own; Revert goes to the text on the left, and that is the last commit's now |
| No dragging between the sections | `RowPane` has none, and `SideNav`'s is made for moving files on disk |
| With every file on, a file that is all staged is also in the tree, marked "staged" | It is part of the project; its row leads to the one above |

**Mended on the way**

- Next and Previous Changed File, by key or menu, brought the whole window down when the
  list had sections. It was so since phase 1a's part 2 met phase 2's sections; no spex
  had pressed those keys there. Found by 374.
- Undo Discard asked for a second time before the first was done killed `VcsStore`. It says
  that there is none now.
- Enter in the picker of a base chose a name that began like the one typed, though that
  one was there.
- `mix compile --warnings-as-errors` failed on a test helper's use of `Quillex.VCS.Trust`.

**Missing**

- Dragging, as above. Staging from a Branches comparison: the switch is the way.
- All of phases 3 and 4's "Missing".

**Known limits**

- A file taken out of the index and still there (`git rm --cached`) is shown as all
  staged for removal and all new.
- Names of files that are not text cannot be opened, in the whole tree as in the list.
- With every file on, a file or folder that is made shows within two seconds.
- "Sorted by" has no effect while every file is shown.
- `✓` is drawn by the editor's font as something nearer to a root sign.

**How it was tested first.** Seen to fail before their code: spex 370 to 373, step by step;
the unit tests of `Diff.Staged`; the second Undo Discard. Spex 374 was written before its
code and first run after it: its failures then were the crash of Next Changed File, the
missing listing of a revision's root, and a revision that could be typed in. Written
after the code: 375 and 376, `TreeStore`'s unit tests, the widget library's parts of this
(`RowPane`'s header, buttons and notes, `MarginActions`, `OverviewStrip`), and the
picker's exact names.

**Not tested:** macOS; a real mouse and a person's typing; the four other themes by eye
(their colours are held to distances and contrasts by `palette_test.exs`); a slow or
network disk under "Show unmodified files"; the whole spex suite.

**Regressions.** All 46 vcs spex files three times in a row, and once more with 01, 04, 10,
13, 31, 32, 33, 37, 41, 45, 47, 53, 67, 69, 82, 88, 89, 145 and 246, all green. `mix test`
has its three known failures, the widget library its six.

### 2026-12-24: the partition can be dragged

Asked for after more use. A pill on the partition, like the sidebar's and at its height,
in Uncommitted and in Branches. Spex 377, written first.

| Decision | Why |
|---|---|
| The share is kept in thousandths (`diff_split` in `ViewStore`, 100 to 900) | It means the same in another window. A side is never under 160 px |
| The pill is in the layer of the comparison, not at the end of the graph | Menus and dialogs are over it without a rule of their own |
| A press is a drag only after 3 px | A hand moves as it clicks, and a double click was lost |

**Mended on the way.** With the box to commit from on screen, the sidebar's own pill was
drawn higher than where a press on it was looked for, so it could not be dragged.

**Known limits.** A jump of some hundred pixels at once shows a black gap for a moment; at
the speed of a hand there was none in the pictures taken. Not tested: a real mouse.

### 2026-12-24: staging a section, where it is looked for

The `+` of a change was in a strip between the panes, and was not found. It is a button
with a word on it now, over the change and at its top right; the strip is gone, and both
panes are wider for it. `MarginActions` was taken out of the widget library, which has
`TextField.RowButtons` in its place.

**Known limits.** The buttons lie over the end of a line, where that is long: scroll
sideways, or make the pane wider. They are in Uncommitted alone, as staging is.

**How it was tested.** The unit tests of `RowButtons` and the words in 373 came after the
code. 341, 342, 373, 376 and 377 press the new buttons where they pressed the old.

**Mended on the way.** A press on the pill between the sides, or on the sidebar's, also
put the caret of the text under it there: a `TextField` hears of every press. It is told
now what lies over it (`covers`). Found by 377.

### 2026-12-24: the file navigator, with a slim section over it

Asked for after more use: "I more or less wanted to see the normal file navigator, now
with a new section up the top", like Search; "we don't need lots of what we have now".
`DESIGN.md` 5, 6 and 8 have the result.

| Spex | What |
|---|---|
| 378 | The title, the gear, the switch, and nothing in words; the bars, their carets, a part that is shut and stays so; an empty part; every setting behind the gear; the filter field that comes with the keys and goes with its text; the commit box for once, by its keys and by the menu, put away by Escape and by a commit, with its draft kept; the menu without what is behind the gear |
| 379 | The navigator's open folders are open in the list, and with every file shown the same row is at the top, to the pixel; off, the navigator is as it was |
| 376 | The pictures, now with the navigator and a search to hold them against |
| 377 | The sidebar's pill can be dragged where it is drawn, with the commit box under the list and without it |

![The navigator, the list, its settings, and Search with its own](images/beside_search_alchemical_dark.png)
![The same, High Contrast](images/beside_search_high_contrast.png)
![What is compared, said by the switch](images/tooltip_alchemical_dark.png)
![The same, High Contrast](images/tooltip_high_contrast.png)
![The filter, a list, and the commit box, all asked for](images/filter_and_commit_alchemical_dark.png)
![The same, High Contrast](images/filter_and_commit_high_contrast.png)
![The review checklist, and the orders](images/checklist_alchemical_dark.png)
![The same, High Contrast](images/checklist_high_contrast.png)

The pictures of the entry "After the first use" were taken again and show this one. Those
of ticks, blame, commits, discarding and bisecting are of the older list.

**Decisions**

| Decision | Why |
|---|---|
| Search and this list draw their tops with one module, `ScenicWidgets.PaneLook` | Two copies would part. For Search nothing changed but its title: it was larger and brighter until the pane was drawn a second time, and is now from the start as it was after that |
| What is compared, the commit it is from and the totals are in the tooltip of the lit half of the switch | It is one rest of the pointer away, and the two sides are named over the panes all the time |
| A line stands under the switch only for what is out of the ordinary: a commit that was opened, histories with nothing in common, a discard that can be undone | Each of them is lost if it is not seen. "main has moved" and "this is the branch you are on" are not, and are in the tooltip |
| No base, and a base that is gone, are said where the list would be, with a button | There is nothing else to show there |
| The letter stands where a folder has its caret | So names are where they are in the navigator, to the pixel, and nothing moves when the mode is turned on |
| Chains of folders are no longer one row, and a folder's number is there only when it is shut | The navigator has neither |
| Names in capitals are among the others, as in the navigator | One tree, one order |
| "Show files as" and "Sorted by" are not there while every file is shown | They have no effect then |
| Files that are not in git are in the colour of the text, with their `?` | Dim is what the navigator has for nothing |
| The settings are saved under new names (`vcs_show_files_as`, `vcs_filter_files`, `vcs_show_commit`); `vcs_changes_view` is not read | Everybody who had saved anything had "list" saved with it, and would not have had the tree |
| The navigator's open folders replace those that were open or shut in the list when the mode is turned on, and only if the navigator was there | It is then the same tree. What is shut in the list stays shut while the mode is on |
| How far the navigator is scrolled is carried only with every file shown | A list of the changes alone has other rows, and starts at its top |

**Known limits**

- At 160 px the title is cut to "VERSION …", and the two halves of the switch are one
  under the other.
- The bars scroll with the rows; they do not stay at the top.
- On entering, the sidebar is at least 360 px wide, as it was before this. A navigator
  that is narrower than that grows with it, and is given its width back afterwards.
- "Show commit section" is behind the gear in Branches too, where there is never a box.
- A file that is not in the navigator (deleted, or in a hidden folder) can move the rows
  after it, so the tree with every file is not row for row the same.

**Mended on the way**

- The choice a setting has now could not be read in High Contrast: white on white. Seen in
  the pictures.
- A tooltip stayed on when the panel it was over shut under a pointer that did not move.
  Found by a random test.
- Closing the panel by its gear took the keys from the filter field.

**How it was tested first.** 378 was seen to fail on the old code, at the title. A part of
the new code was there by then, so that run was in a copy of the last commit. 379 came
after its code and was not seen to fail for want of it. The spex changed because they
described the old look: 300 to 303, 305, 314 to 316, 323 to 325, 340, 343, 350, 352, 370
to 372, 374, 376 and 377. Most were seen to fail on the new code before they were changed; 300, 350, 370 and 374
were changed without a run of the old text of them, for they share its words.

**Not tested:** a real mouse, macOS, the four other themes by eye, the whole spex suite.

**Regressions.** All vcs spex with 27, 31, 32, 41, 64, 127, 193, 203 and 205, twice: green
the first time, and all but 27 the second. 27 counts on having folders enough to open, and
fails after some orders of the others; it does so with the same order on the commit before
this. The other spex that touch Search were run once: 60, 61, 156 and 173 fail, as they do
on the commit before; 58 failed under load and passed three times by itself. `mix test` has
its three known failures, the widget library its six.

## 2026-12-24: what changed inside a line

Asked for after use: what went is a darker shade than its line, on the left; what came is
a lighter one, on the right; and every difference is marked, however much of the line it is.

- `Palette.decoration_styles/2` takes the side. `diff_changed_old` and `diff_changed_new`
  stand for the one shade there was. Some themes' changed lines moved a little, to have room
  on both sides of them.
- `Diff.Intraline` has no limits but the length of a line, and one question: is there a word
  in common. Of 8,000 facing lines from this repository's history 5,316 have marks, against
  4,280 before.
- Not so: a staged line has one shade on both sides. Lines are still paired by position, so
  a line edited beside one that was added may be compared with its neighbour.
- Solarized Light's shades lie close (1.17), for its text is dim and has to be read on them.

## 2026-12-25: three small things from use

- **Shift and the wheel** went sideways only over the side with the keyboard: a wheel
  event says nothing of Shift, and a `TextField` without the keyboard dropped every key.
  It hears Shift now (`State.hear_shift/2`). 311 has it for both sides, typing in either.
- **The list opens as wide as the sidebar is**, and leaving changes no width. It used to be
  made 360 px wide at least; a search still is.
- **From and To are equally wide.** The button to swap them could not be used beside
  "Your files now", and looked like a gap. It is "Swap From and To" behind the gear, and
  there only when both sides are revisions.

## 2026-12-25: the find bar's clicks, and the close of a dialog

- **Next went on from the wrong line.** The gate over the text is there while the find bar
  has the keyboard. A click in the text, or on another file, takes the keyboard and leaves
  the bar, and from then on a press on Next was also a press on the line behind it: matches
  were skipped, or the same one was found for ever. The bar is one of the text's `covers`
  now, whoever has the keyboard. It was so in every file, not only in a comparison. 380.
- **A close lights up as a menu's row does**, in every panel and dialog (`PaneLook.close/4`).
  It was lit with `row_hover`, which on a dialog's header is the header's own colour. Go to
  Line and Search Files by Name had no light at all. 381.
- Not so: there is no colour for the press itself, for the press shuts the dialog.

## 2026-12-25: folding in a comparison, and no + and − unless asked for

- **Code folds in a comparison as it does without one**, on both sides at once
  (`Quillex.Diff.Folds`, `DiffStore.fold/2`). A `TextField` with `folding: :host` looks
  and is used as ever, and asks for each fold; the answer is a collapsed run and
  `folded` in the decorations of both sides. The rows of a block are hidden with
  whatever faces them. 382, and a property: both sides have as many rows, whatever is
  folded.
- A change that is all in a fold has no buttons, and is counted on the row that stands
  for it. Going to it opens the fold.
- **The + and − in the gutter are an option**, off at first: "+ and − beside changed
  lines" in the Version Control menu, saved with the other settings. The gutter is
  then as wide as it is without a comparison.
- Not so: folds in a comparison are not kept when another file is chosen. Where a change
  makes a block of one side face lines after the block on the other, those are hidden
  too, for the two would not be level otherwise.

## 2026-12-25: free scroll with the middle button

- **The middle button held down scrolls the text towards the pointer**, up, down and
  sideways, in a file by itself and on either side of a comparison, where the other side
  goes along (`ScenicWidgets.TextField.FreeScroll`). Four arrows are drawn where it was
  pressed; within 12 pixels of them nothing moves, and further away it is faster. The
  caret, the selection and the keyboard stay where they were. 383.
- The pointer is the field's alone meanwhile, so it may leave the pane, and nothing it
  passes lights up.
- The arrows were in the graph and not on the screen at first: what is drawn after the
  text is clipped as the text was, unless it has a clip of its own.
- Not so: the sidebar's lists have no free scroll, only text has.

## 2026-12-25: a search result's line, read sideways

- **Shift and the wheel over a result moves its line in the row**, back to its start and
  on to its end; a wheel that goes sideways does without Shift
  (`ScenicWidgets.SearchPane.Sideways`). Its number stays. One row at a time is moved,
  and it shows its match again when the pointer goes to another row or off the pane. 384.
- The model sends all of the line (`whole`) beside the piece the row shows. A line of a
  megabyte takes 0.2 s to be moved the first time, and under 1 ms after that.
- Rows end before the scrollbar: a line's last letter was under it. A row is no longer
  lit once the pointer has left the pane.
- 343 clicked the second file's button while the list was still moving; it waits now.
- Not so: names of files and folders that are too long for the pane are not moved.

## 2026-12-25: Shift and the wheel with Find open; the other places of a selected word

- **With the find bar open, Shift and the wheel scrolled down and not sideways**, until
  the text was clicked: a field with something over it heard no keys at all, and so not
  Shift. It hears that one now, on both sides of a comparison. 385 failed first.
- **A word that is selected is lit faintly wherever else it is on the screen**, in a file
  by itself and on both sides of a comparison (`ScenicWidgets.TextField.Occurrences`).
  A whole word is lit where it is a whole word, a piece of one wherever it is; capitals
  count. Only the lines that are drawn are looked at. The colours come from each theme's
  selection and text. 385.
- Not lit: a selection of more than one line, of blanks, or of one letter of a word; and
  nothing in lines of more than 10,000 bytes.
- 08 and 151 fail now and then when run after certain others, before this too.
- **It can be turned off**: "Highlight Matching Words" in the View menu, on at first and
  saved with the other settings. 385.
- **Enter in an indented line, before spaces, deleted them**: they were taken for
  indentation. They are text, and stay. Inside the indentation it was right, and the
  model that 25 compares the editor with was wrong: its text moved to the right.
- 09's Save As tests failed now and then because they saved into the project's own folder:
  the next run was asked whether to replace what the last had left there, and never
  answered. The editor was right. Each has a folder of its own now, and the one about an
  existing file answers, and reads what was saved.
- **A button on the row of the chosen file** looked the same under the pointer as beside it:
  a lit button and that row were one colour. It is lit in the accent now, as a menu's row
  is, on every row. 386, and `palette_test` for the six themes.
