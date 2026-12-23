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
| Manual folding inside the diff | Replaced by Collapse Unchanged (1c), which folds both sides together |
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

*(Kept up to date as phases land. Empty at the time of planning.)*
