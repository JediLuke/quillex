# Version Control in Quillex: the design

*Written 2026-12-23 on the branch `version-control`. Companion documents:
`DIFFING.md` (what a diff is and every option), `PRIOR_ART.md` (what other tools
do), `ARCHITECTURE.md` (how it is built), `PLAN.md` (the order), and the
prototype reports under `prototypes/`. Where this document states a number, the
measurement is in one of those.*

## 1. The idea in one paragraph

Quillex gains one mode, **Version Control**, entered from a fifth menu of the same
name. In the mode, the sidebar stops listing every file and lists only the files
that differ between two named things: a **base** and a **target**. Selecting a
file shows it side by side: the base on the left, read-only; the target on the
right. When the target is the working copy, the right-hand side is the ordinary
editor, with the ordinary buffer, and the diff redraws as you type. Everything
else in the feature (staging, committing, blame, bisect) is reached from that
mode and that menu. Outside the mode, nothing in Quillex looks or behaves
differently, and no git command runs.

## 2. How the promise of requirement 7 is kept

"Someone who never opens this mode should not notice it exists."

| Promise | Mechanism |
|---|---|
| No new clutter in ordinary editing | One new icon in the menu strip. No gutter marks, status-bar text, tab decorations or sidebar badges outside the mode. Change marks in the normal editor (section 9) are an opt-in toggle, off by default |
| No cost when not in use | The version-control stores start idle. No git process is spawned, no timer runs and no file is polled until the mode is entered or a Version Control command is invoked. Leaving the mode stops the timers |
| No surprise writes | Nothing writes to a repository until phase 2, and then only from an explicit command. Read commands run with `GIT_OPTIONAL_LOCKS=0`, so even reading never takes the index lock |
| No new keys to trip over | One shortcut is claimed globally (`Mod+Shift+G`, enter or leave the mode). Every other shortcut is live only while the mode is on |
| A full client without a crowded editor | "Close to the full git client" lives entirely in the Version Control menu and the mode's sidebar. The File, Edit, View and Help menus do not change |

## 3. Modes and transitions

```
                     Mod+Shift+G, or Version Control ▸ Show File Diffs
   ┌──────────────┐ ─────────────────────────────────────────────▶ ┌────────────────────┐
   │   EDITING    │                                                │  VERSION CONTROL   │
   │ (as today)   │ ◀───────────────────────────────────────────── │  sidebar: changes  │
   └──────────────┘   Mod+Shift+G, the ✕ in the sidebar header,    │  editor: diff      │
                      Escape with the changes list focused,        └───────┬────────────┘
                      or the same menu row (it is a toggle)                │
                                                                           │ a file with no
                                                                           │ differences is active
                                                                           ▼
                                                                   the editor shows that file
                                                                   alone, as in EDITING; the
                                                                   sidebar still lists changes
```

**Entering** keeps everything: open tabs, the active buffer, its cursor and
scroll, unsaved text. The sidebar remembers what it was showing (files, or
project search) and returns to it on leaving. If the active file is one of the
changed files, it is shown as a diff at once, scrolled so the cursor's line
stays where it was. If it is not, the editor is unchanged and the first changed
file is merely highlighted in the list, not opened.

**Leaving** removes the base pane and the decorations and gives the editor its
full width back. Files opened while reviewing stay open as ordinary tabs:
reviewing an agent's work usually ends with editing it.

**Sidebar occupancy** becomes one value, `side_mode: :files | :search |
:changes`, instead of competing booleans. `Mod+Shift+F` (project search) while
in Version Control switches the sidebar to search and leaves the mode's diff
pane up; closing search returns to the change list. The mode itself is a
separate flag, `vcs_mode?`, so the sidebar can show search without the mode
ending.

**When the project is not a repository** the menu still opens. Its first row
reads "No repository found at /path/to/project" and is disabled, with "Compare
Two Files…" (later phase) remaining available. Nothing else is shown; this is
an empty state, not an error.

## 4. The menu

A fifth icon (a branch glyph: two dots joined to a third) sits after View and
before Help. The icon strip widens from 140 px to 175 px (five 35 px cells).

What is compared, and which files are listed, is chosen **in the list itself**, where
it is seen (section 5), and behind the gear over it (section 6). The menu has the mode's switch, the options that are used less,
and the commands with a shortcut. A row for something that is not built is not there.

```
┌─ Version Control ────────────────────────────────────┐
│ ✓ Show File Diffs                        Ctrl+Shift+G │   toggle: enter / leave the mode
│ ───────────────────────────────────────────────────── │
│   HOW TO COMPARE                                       │
│   Method          Patience                          ◂ │   select: algorithm
│   Whitespace      Show all changes                  ◂ │   select: whitespace policy
│   ☐ Ignore blank lines                                │
│   ☑ Changes within lines                              │
│ ───────────────────────────────────────────────────── │
│   SHOW                                                 │
│   ☐ Collapse unchanged lines                          │
│ ───────────────────────────────────────────────────── │
│   Next Change                                  Alt+↓  │
│   Previous Change                              Alt+↑  │
│   Next Changed File                       Alt+PageDn  │
│   Previous Changed File                   Alt+PageUp  │
│   Other Side                                     F6   │
│ ───────────────────────────────────────────────────── │
│   ☐ Reviewed                               Ctrl+Alt+V │   these two only with the
│   Next Unreviewed File                     Ctrl+Alt+N │   review checklist on
│ ───────────────────────────────────────────────────── │
│   ☐ Blame                                  Ctrl+Alt+B │   with more rows while it is on
│ ───────────────────────────────────────────────────── │
│   Bisect…                                              │
│ ───────────────────────────────────────────────────── │
│   Revert This Change                       Ctrl+Alt+R │
│ ───────────────────────────────────────────────────── │
│   Stage Change                             Ctrl+Alt+S │
│   Unstage Change                           Ctrl+Alt+U │
│   Discard Change…                          Ctrl+Alt+K │
│   Undo Discard                                         │
│   Commit…                                  Ctrl+Alt+C │
│ ───────────────────────────────────────────────────── │
│   Refresh                                        F5   │
└───────────────────────────────────────────────────────┘
```

The rows use widget types that already exist (`Item`, `Toggle`, `Select`, `Section`,
`Divider`), so no nested submenus are needed.

**Every option acts at once.** Changing Method or Whitespace while a diff is on
screen re-runs the comparison and redraws; the menu stays open so the effect can
be watched (a `Select` row already keeps the menu open). Measured cost of a
re-run is in `DIFFING.md` section 7.7: a few milliseconds per file.

**Plain labels.** Nothing on screen says "merge-base", "patience diff" without
help, or `-w`. Each row's tooltip is the plain-language sentence from the options
table in `DIFFING.md`. The method names are kept (Histogram, Myers, Patience,
Minimal) because they are what people search for, with tooltips that say what
each is good at.

| Whitespace choice | git flag | Tooltip |
|---|---|---|
| Show all changes | *(none)* | Every difference counts, including spaces and tabs. |
| Ignore at line ends | `--ignore-space-at-eol` | Spaces added or removed at the end of a line are not shown as changes. |
| Ignore amount | `-b` | A run of spaces counts the same as one space; indentation changes of existing whitespace are hidden. |
| Ignore all | `-w` | Whitespace is ignored completely, even where it was added or removed inside a line. |

CR at end of line (`--ignore-cr-at-eol`) is always on: Quillex already tracks
each buffer's line ending separately and shows it, so a CRLF conversion is
reported once, in the file's header line ("line endings: LF → CRLF"), not as a
change on every line.

**What persists.** "Save Settings as Default" writes the options above, all that
is behind the gear, which of Uncommitted and Branches
was on show, and the two sides of Branches **with the repository they are of**: in another
one they are names of nothing and are not used. That is the way every setting of Quillex
is kept; a choice that is not saved lasts until the editor is closed.

## 5. The comparison, and never misleading about it

The rule: **what is compared is always spelled out, in words, and is changed at the top of
the list.** The switch there has two words for it, the headers over the two sides name the
two sides, and the switch says the whole of it when the pointer rests on it. The first version said "Working copy vs main · since branching" and
kept the choices in the menu. Its first user could not tell whether branches or the
"current git situation" was compared, and never saw that anything can be staged, for
that needed HEAD as the base.

```
┌──────────────────────────────────────┐   ┌──────────────────────────────────────┐
│ VERSION CONTROL                 ⚙  ✕ │   │ VERSION CONTROL                 ⚙  ✕ │
│ [ UNCOMMITTED ▏     Branches       ] │   │ [  Uncommitted    ▏   BRANCHES     ] │
├──────────────────────────────────────┤   │ [ From main                       ▾ ] │
│ Staged 0                          ▾  │   │ [ To   Your files now             ▾ ] │
├──────────────────────────────────────┤   ├──────────────────────────────────────┤
│ Changes 4                      +  ▾  │   │ Changes 36                        ▾  │
│ ▾ lib                         ↺  +   │   │ ▾ lib                                │
```

Resting on the half that is lit:

```
work, since its last commit                What work added since it left main,
(HEAD 6d256cc)                             uncommitted work included
5 files  +7  −206                          left at a4465ae · 3 days
                                           36 files  +2,140  −318
```

- **Uncommitted** is the git status: the index and the working copy against the last
  commit. **Show File Diffs always lands here** until the user has chosen Branches with
  the switch: a base that was remembered or found by itself never decides it. The sentence
  names the branch for whoever thinks of files and the commit for whoever thinks of git.
  With no branch it is "No branch · since commit 6d256cc (HEAD)", and before the first
  commit "main · no commits yet".
- **Branches** is any two revisions, or one and the working copy. Both sides are bordered
  buttons with an arrow, one as wide as the other, and open the picker. Behind the gear
  are "Swap From and To", where both are revisions, and the other question: "Everything
  that differs", and not only what was added since the two parted.
- Each of the two is as it was left when it is shown again.
- **HEAD against the working copy is Uncommitted**, however it is asked for: picked in
  Branches, it switches there and says so. The *name of the current branch* as the base
  does not switch, for it may be the first half of another question (this branch against
  a tag); the switch says "work is the branch you are on: Uncommitted shows the same".
- **A commit from blame and a step of a bisect** are neither: then no half of the switch
  is lit, a line under it says what is on show ("‹ Back to Uncommitted", "Bisect: what commit …
  changed"), and either half is a way out.
- **When the two questions disagree wildly** the switch says so. If the branching
  point is more than 200 commits behind the base, or the direct comparison has
  less than a tenth as many changed files: *"main has moved 412 commits since. Everything
  that differs: 2 files"*. (Cost: one extra `git diff --shortstat`, 3 ms.)
- **Default base of Branches.** The remote's default branch (`origin/HEAD`), else `main`,
  else `master`, else the branch's upstream. If none exists it says *"No base chosen.
  Pick what to compare against."*, where the list would be, with a button that opens the
  choice.
- **Stacked branches.** The picker lists refs by most recent commit and
  marks those that are ancestors of HEAD with how far back they are ("3 commits
  behind"). A parent branch of a stack is therefore near the top and visibly
  nearer than `main`. The chosen base is remembered per branch for the session.
- **No common ancestor.** A line under the switch says *"main and this branch share no history;
  comparing directly"*, and "Everything that differs" is on and cannot be turned off.
- **The headers over the two sides** use the same words: "Last commit (6d256cc)" and "Your
  file · a.ex"; "main, where your work branched off (a4465ae)"; "What will be committed".

### The base and target pickers

A dialog (the existing list-selector widget) with a filter field:

```
┌─ Compare against ──────────────────────────────────────────┐
│ Filter: [                    ]                              │
│ SUGGESTED                                                   │
│   main                where this branch started   3 days    │
│   spex-seam-exports   3 commits behind HEAD       2 days    │
│   HEAD                last commit: uncommitted work only    │
│   Staged              the index                    (git)    │
│ BRANCHES                                                    │
│   clean-base                                      6 hours   │
│   origin/main                                     3 days    │
│ TAGS                                                        │
│   v1.0.0                                          5 weeks   │
│ RECENT COMMITS                                              │
│   a4465ae  The QA loop's fixes and tests…         6 hours   │
│ Or type any revision: a commit id, HEAD~3, a tag            │
└─────────────────────────────────────────────────────────────┘
```

The target picker is the same list with "Working copy" first. Choosing a
target other than the working copy gives **branch against branch with neither
checked out** (requirement 3; VimScenic cannot do it).

### What can be compared, and what each side is

| Target (right) | Base (left) | Right side is | Editing |
|---|---|---|---|
| Working copy | any revision | the live buffer (unsaved text included) | yes, live diff |
| Working copy | Staged (index) | the live buffer | yes (phase 2: this is the "unstaged changes" view) |
| Staged (index) | HEAD | a read-only view of the staged file | no (phase 2: "staged changes") |
| a revision | a revision | a read-only view at that revision | no |
| a buffer | its file on disk | the live buffer | yes ("Compare with Saved"; replaces what File ▸ Verify File can only say in a status line) |

When neither side is the working copy, both panes are read-only, the header of
the right pane says so, and typing does nothing but flash the status line
*"This side is main as of a4465ae and cannot be edited. Open the working file?
(Enter)"*.

## 6. The sidebar: changed files

**The file navigator, with a slim section over it.** The first version was a panel of its
own, with sentences, counts, a checkbox and a filter over the list. Its first user wanted
the normal navigator, a small section at the top that looks like Search, and the rest out
of sight until it is asked for.

- **The top** is Search's: the title, the gear, the cross, the colours and the distances
  are drawn by the same code (`ScenicWidgets.PaneLook`). Under it the switch of section 5,
  drawn as "Show results as" is in Search's settings.
- **Each part of the list has a bar**, like Search's "1 of 10": a name, a count, on the
  right `+` or `−` for all of it, and at the edge a caret. A press anywhere on the bar shuts
  the part and opens it. It stays shut while the mode is on. In Uncommitted there are
  Staged and Changes (section 8), of branches Changes alone.
- **The rows are the navigator's**: its height, type, indentation, carets, order and
  colours; a tree, unless "Show files as" says list. Then a file is one line, with its
  folder after the name. What is more is the letter, where the navigator has a folder's
  caret, so that the names stand where they stood; the colour of the name; the buttons; and
  the counts where there is room. A folder has a number when it is shut.
- **Turning it on reads as the same tree.** The folders that are open in the navigator are
  open in the list, and with every file shown it is scrolled to where the navigator was.
  The list is as wide as the navigator was.
  Turning it off gives the navigator back as it was.

**Behind the gear**, in a panel like Search's, over whatever is beside it:

| Setting | Default | |
|---|---|---|
| Show unmodified files | off | Below |
| Filter files | off | On, there is a field under the switch, and it has the keys. Off, it goes, and what was typed in it |
| Show commit section | off | Section 8 |
| Show files as | tree | or list. Not there while every file is shown: that is a tree |
| Sorted by | Path | or name, kind of change, most changed. Not there either, then |
| Include untracked files | on | |
| Review checklist | off | Section 14. On, "Hide reviewed files" is under it |
| Everything that differs | off | Of branches only: section 5 |

**Show unmodified files** shows the whole project:

```
│ Changes 3                      +  ▾ │
│ ▸ docs                              │   nothing changed in it: shut, and not read
│ ▾ lib                         ↺  +  │   something changed in it: open
│   ▾ gui                       ↺  +  │
│       pane.ex                       │
│     M pane_store.ex   +2 −1   ↺  +  │
│   M calc.ex         +1 −201   ↺  +  │
│ ▾ test                        ↺  +  │
│   D calc_test.exs        −2   ↺  +  │   deleted, struck through, where it was
│   fresh.txt                  staged │   all of it is staged: it is in the section above
│   same.txt                          │
```

- They are the files the ordinary navigator shows, by the same code. A changed file that
  the navigator hides (`.github/ci.yml`) is there all the same; the unchanged ones beside
  it are not. For two revisions it is the tree of the second one, from git.
- It is always a tree, in the navigator's order, whatever the list's order and layout are.
- A folder is read when it is open, not before; the whole project is walked for a filter
  only, which then finds files in folders that were never opened. More than 500 are not
  shown, and the last row says so.
- A file that is not changed opens as an ordinary single editor, still in the mode, and
  its row is lit. Of two revisions it is opened read-only, as it is in the second. The
  next and previous *changed* file go on from the last change that was on show.

- **Status letters**, always shown, so the list reads without colour: `M`
  modified, `A` added, `D` deleted, `R` renamed (with `← old name`), `C`
  copied, `T` type changed (file ↔ symlink), `U` unmerged (conflict), `?`
  untracked, `B` after the letter for binary. Type changes, copies and unmerged
  files are kept distinct (VimScenic flattens them). Colour is a second signal:
  the palette gains `diff_added`, `diff_removed`, `diff_changed` and
  `diff_conflict` in each of the six themes.
- **Counts** `+N −N` from `--numstat`, right-aligned. Binary files show `bin`.
- **Deleted files** are listed, though they are not on disk. Selecting one
  shows the base content on the left and, on the right, an empty pane labelled
  *"Deleted in the working copy"*. Dot-directories and `deps/`-style folders
  that the ordinary tree hides are listed too: the list comes from the
  repository, not from the tree walker.
- **Narrowing** (trap 3: hundreds of files is normal). The filter field narrows by path
  substring as you type, and opens what was shut. With the field there, typing while the
  list has the keys goes to it.
- **Keys with the list focused:** `↑ ↓` move, `Enter` opens the diff and moves
  focus to the editor, `Space` opens the diff and keeps focus in the list (for
  flicking through files), `← →` collapse and expand in tree view, `Escape`
  leaves the mode.
- **The selected file follows the active tab**, and the other way round:
  switching tabs to a changed file selects its row.
- **Refreshing.** The list is recomputed on entering the mode, when any buffer
  is saved, when the existing file watchers report a change on disk (this is
  how an agent's edits arrive), when HEAD or the index changes, and on `F5`.
  While a refresh runs the old list stays, slightly faded, exactly as project
  search fades stale results. A file whose content changed since it was last
  shown gets a dot before its status letter until it is opened again; phase 3's
  review ticks build on this.

Empty states, each a sentence in the list area:

| State | Text |
|---|---|
| No differences | "No differences between your files and main." In Uncommitted the two bars say 0, and nothing is under them |
| Still loading (first time) | "Comparing…" |
| Filter matches nothing | "No changed file matches 'xyz'." with a click target to clear |
| git failed | The first line of git's own message, and "Details" opening the full output in a read-only buffer |
| Repository has no commits | "This repository has no commits yet. Everything is new." and all files listed as `A` against the empty tree |

## 7. Side by side

### Wide window (≥ 1,100 px of editor width)

```
┌ Changes ─────────────┬ a4465ae · main (since branching) ──────┬ Working copy · qlx_root_scene.ex ──────┐
│ M qlx_root_scene.ex  │  118   defp side_pane_id(%{show_pro…   │  118   defp side_pane_id(%{side_mode…  │
│ M renderizer.ex      │  119 − do: :project_search_pane        │  119 + do: :project_search_pane        │
│ A git.ex             │ ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░ │  120 + defp side_pane_id(%{side_mode:  │
│                      │ ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░ │  121 +   do: :changes_pane             │
│                      │  120   defp side_pane_id(_state),      │  122   defp side_pane_id(_state),      │
│                      │  121 − do: :file_nav                   │ ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░ │
│                      │  122                                   │  123                                   │
└──────────────────────┴────────────────────────────────────────┴───────────────────────────────── ▮ ────┘
                                                                                     overview strip ┘
```

- Two text panes of equal width. **Left: the base, read-only. Right: the
  target.** Each has a one-line header saying exactly what it is (revision and
  short id on the left; "Working copy", or the revision, on the right).
- **Filler rows** (`░`) keep matching lines level. They are drawn hatched, have
  no line number, and cannot hold the cursor.
- **Line backgrounds:** removed lines on the left, added lines on the right; a
  line that exists on both sides but differs is "changed" on both. **Gutter
  marks** `−`, `+` and `~` sit beside the line numbers so the diff reads in the
  High Contrast and Typewriter themes and for colour-blind users.
- **Within a changed line**, the words that differ get a background of their own:
  darker than the line on the left, where they went, and lighter than it on the
  right, where they came. In a staged line both sides have the same one (section 7.3 of `DIFFING.md`).
  Every difference is marked, however much of the line it is; two lines without
  a word in common are drawn as changed lines and no more.
- **Scrolling** either pane vertically scrolls the other. Horizontal scroll is
  linked too, so long lines stay comparable.
- **Overview strip:** a narrow column at the far right showing where in the
  whole file the changes are, as ticks: green for added, red for removed, amber
  for changed lines. A click goes to the nearest one, on both sides. It is there
  only beside two sides.
- **The divider** between panes is dragged by a round button on it, as the
  sidebar's edge is and at the same height, for Scenic cannot change the pointer
  over an edge. Both sides follow while it is held; a double click puts it back
  in the middle. What is kept is a share of the width, so it survives another
  window size, and lasts by "Save Settings as Default".

### Narrow window

Below 1,100 px of editor width two panes are too narrow to read code. The
sidebar is the first thing to give: at under 1,100 px it collapses to its
minimum width; under 800 px the view **stacks to a single pane showing the
target with change marks** (the layout of section 9), and the header offers
"Show base" which swaps the single pane to the base side. The inline (unified)
layout, when it arrives, becomes the narrow-window default instead. The
threshold is a setting in advanced settings, not in the menu.

### Word wrap, folding, long lines

- **Word wrap is off in both panes while a diff is shown**, whatever the
  editor's setting, and comes back on leaving. With wrap on, one source line is
  a different number of rows on each side and alignment would need a filler
  model per wrapped row; that is deferred (see `PLAN.md`, not doing in phase 1).
  The View ▸ Word Wrap toggle shows as off-and-disabled with the tooltip "Not
  available while comparing side by side".
- **The middle button held down** scrolls either side towards the pointer, from four
  arrows drawn where it was pressed, and the other side goes along. It is the same
  without a comparison.
- **Folding** works as it does without a comparison: the triangle beside a line's
  number, the keys, the View menu, the menu of the gutter. A block is folded on both
  sides at once, whichever was asked, with the rows that face it, so the sides stay
  level and scroll as one. The row under the header says how many lines are hidden on
  its side, and how many changes: "… 12 lines, 2 changes". A block that only one side
  has faces a blank row. What sends the caret into a fold (a change, a match, a line
  gone to) opens it. These folds are the comparison's: the document's own are put
  aside on entering and are there again after. A deleted file, shown by itself, folds
  by itself.
- Phase 1c adds **Collapse Unchanged**: runs of more
  than eight unchanged lines fold to one row ("… 212 unchanged lines") on both
  sides at once, with three lines of context kept around each change. Off until
  chosen. A click on the row shows its lines; a caret that is sent to a hidden
  line (go to line, find, undo) shows that one and three on either side. What is
  shown stays so until another file, another base, or the option is set again:
  no run closes under a caret that has only just left it. Up and Down step over
  a collapsed row, and a run is never collapsed where the caret is.
- **Long lines** scroll horizontally, linked.

### Editing on the working side

The right pane *is* the editor pane. It is the same widget instance, showing
the same buffer through the same store as before the mode was entered. So:

- **Find, replace, go to line, undo, redo, save, every editing shortcut** act
  on the working side exactly as they do in ordinary editing. Find searches the
  working side only. Undo history is the buffer's and does not know the diff
  exists.
- **The diff follows typing.** Each change to the buffer schedules a
  recomputation 60 ms after the last keystroke; the comparison runs off the
  editing path and its result is dropped if the text has changed again. The
  typing path itself gains no work at all: the decorations arrive on their own
  channel. Measured costs are in `DIFFING.md` section 7.7 and
  `prototypes/WIDGET_SPIKE.md`.
- **Filler rows appearing and vanishing.** Fillers live only on the display.
  The cursor is stored as a source position, as it is today under wrapping and
  folding, so when a filler appears above it the cursor stays on its character
  and the view is shifted to keep that character at the same height on screen.
  Arrow keys skip filler rows. Clicking a filler puts the cursor on the nearest
  real line.
- **Between the keystroke and the new diff** (up to about 70 ms) the old
  decorations are shown, shifted by the number of lines the edit inserted or
  removed above them, so colours do not jump to the wrong lines.
- **The base side** can be scrolled, selected with mouse or keyboard, searched
  and copied from; it has a cursor. It refuses edits. `Tab`-style focus moves
  between the panes with `F6`, or by clicking.
- **Copying a change across** (phase 1c): with the cursor in a change,
  "Revert This Change" replaces the working side's lines with the base's, which in
  Uncommitted are the last commit's, staged or not. It is
  an ordinary buffer edit, so undo undoes it, and nothing is saved. Any line of
  the change will do. Removed lines are not there to be stood on, so for them it
  is the line after, where `Alt+↓` goes, or the one before. Away from a change,
  in a file the base does not have, and on a side that is only read, it does
  nothing and says why.

### Moving between changes

`Alt+↓` / `Alt+↑` move the cursor to the next or previous change in the file
and centre it. At the last change, `Alt+↓` moves to the first change of the
next changed file (and says so in the status line); the list selection follows.
`Alt+PageDown` / `Alt+PageUp` step whole files. The right pane's header shows
"change 3 of 17".

### Awkward files

| File | What the diff area shows |
|---|---|
| Binary | No panes. "Binary file. 14.2 KB → 15.0 KB." |
| Not valid UTF-8 | Same as the editor's existing rule for such files: not opened as text; sizes shown |
| Larger than 2 MB or 50,000 lines | "Large file: comparison not shown automatically. Show anyway" |
| Mode change only | Panes as normal (no differences) with a header line "Mode: 644 → 755" |
| Symlink | The link targets as one-line text, labelled "symbolic link" |
| Submodule | "Submodule lib/foo: a1b2c3d → e4f5a6b (12 commits)". No panes |
| Unmerged (conflict) | Phase 1: opens the working file with its conflict markers and a header "Unmerged: resolve the markers, then stage". A three-way view is phase 5 |
| Renamed | Left header shows the old path, right the new |
| Only line endings differ | No changed lines; header "Line endings: LF → CRLF" |
| No newline at end of file changed | A mark on the last line's gutter (`⏎̸`) and the header says "No newline at end of file" for the side that lacks it |

The full table of awkward repository states is in `DIFFING.md` section 7.8.

## 8. Staging and committing (phase 2)

The model is Magit's, made visible: **the change under the cursor is the thing
commands act on**, and the same command works on a line selection, a change
(hunk) or a whole file depending on where it is invoked.

In Uncommitted, and nowhere else, the list has two places, **always both**:

```
│ Staged 0                          ▾ │
│ Changes 4                      +  ▾ │   ← stage all
│   M git.ex        +40 −2   ↺   +    │
│   ? notes.txt              ↺   +    │   ← not in git yet: among the changes, by its letter
├─────────────────────────────────────┤
│ ┌─────────────────────────────────┐ │   ← only if it is asked for
│ │ Commit message                  │ │
│ └─────────────────────────────────┘ │
│ [ Commit 2 files ]        ☐ Amend   │
```

- **The buttons are always in sight**, not only under the pointer: `+` stage and `↺`
  discard on a change, `−` unstage on what is staged; the bars stage or unstage all,
  and a folder's row all that is in it. Each has a tooltip. In the narrowest sidebar
  names come first: the counts go, and then `↺`, until the pointer is on the row.
- **No dragging** of files between the two: neither list widget has it in a form that
  could be used, and the buttons do the same.
- **A file is shown with all that was done to it** since the last commit: that commit on the
  left, the file on the right. **What is staged of it keeps its place** and takes a colour
  of its own on both sides, with a `✓` in the margin where the others have `+ − ~`, and a
  narrower mark in the strip at the right. Staging and unstaging change the colour and
  nothing else: no line moves, and the caret stays.
- Each change has its buttons over the text, at its top right: **Stage** and **Discard**
  while it is not staged, the word "Staged" and **Unstage** when it is. They float on the
  line above the change, or on its first where another change ends there, and stay in
  sight while any of it is. Where they would take half the pane they are `+`, `↺`, `−`.
- **What is staged is worked out from the three texts** (commit, index, file) each time, never
  from a note of what was clicked. So `git add -p` in a terminal is seen as it is. Changes
  beside each other are separate, each with its kind. Where a staged line was edited
  again the two cannot be separated: it is one change, "partly staged", in which each line
  still has its own colour and sign, with both Stage and Unstage. It can be discarded
  by its key.
- Text that was staged and is no longer in the file or the commit has no line to be shown
  on: a blank row marks its place, with Unstage.
- **The row under Staged shows exactly what will be committed**, the last commit against
  the index, read-only, and its header says "What will be committed · a.ex". The row
  under Changes is the view to work in. The two answer different questions and each says
  which.
- With a selection the keys act on the selected lines only; the status line says what was
  done.
- Keys, when the mode is on and the editor or list has focus: `Mod+Alt+S` stage,
  `Mod+Alt+U` unstage, `Mod+Alt+K` discard (asks first). They act on the
  selection, else the change under the cursor; in the list, and for a file with no
  lines to show, on the selected file.
- **Unsaved buffers.** Staging works on files, not buffers. If the buffer has
  unsaved edits, stage is refused with "Save qlx_root_scene.ex before staging
  (the change shown includes unsaved text)". Nothing is ever
  staged that is not on disk, and nothing on screen is silently different from
  what gets staged.
- **Stale changes are refused.** If the file changed between drawing the
  change and staging it (an agent is still writing), git rejects the patch; the
  status line says "This change is out of date; the file changed. Refreshed."
  and the view refreshes. A patch is never applied approximately.
- **Discard always asks,** naming what will be lost ("Discard 12 lines in
  palette.ex?"), and always keeps a copy first. "Undo discard" stands in the
  sidebar's header, and in the menu, until the next discard. (Not built: Version
  Control ▸ Recover Discarded…, a list of earlier ones.) The mechanism is in
  `ARCHITECTURE.md`.
- **Asked once.** Before the first write in a repository Quillex asks whether it
  may, says that the repository's configuration can name filters and hooks which
  git then runs, and that filters run already when files are compared. A yes is
  remembered for that folder.
- **Commit.** The message box is a small editor at the foot of the sidebar, **there only
  with "Show commit section" on**, or for this once after `Mod+Alt+C` or "Commit…". That
  goes to it, `Mod+Enter` in it commits, `Escape` goes back to the list. When it was
  there for once, `Escape` and a commit that is done put it away; what was typed is kept. The button counts the staged files. The result, or the first and last
  lines of what a hook said, stand under it; "Show all" opens the rest in a
  read-only buffer titled "Commit output". A missing identity produces "git does not know
  your name and email" with the two commands to run; Quillex does not guess or
  write config. Quillex adds nothing to the message. Signing is whatever git is
  configured to do; if it would need a terminal prompt it fails with git's
  message rather than hanging.

In a system without an index (Jujutsu), the two sections are replaced by one
(CHANGES in the working-copy commit) and "Stage" does not appear at all; the
equivalent action is "Move to a new commit" (split). The menu is built from
the backend's capabilities, so neither system's menu lies about the other.

## 9. Change marks in the ordinary editor (phase 3, off by default)

*(Not built.)*

A View-menu toggle, "Show Change Marks", draws the gutter marks (`+ ~ −`)
against HEAD in the normal single-pane editor. It is the third layout of
section 7.5 of the brief and reuses the same decorations with fillers turned
off. Off by default, per requirement 7.

## 10. Blame (phase 3)

Version Control ▸ Blame toggles a column to the left of the line numbers in
the working pane (and works outside the diff, in the single pane, while the
mode is on):

```
│ a4465ae Luke       3d    118   defp side_pane_id(%{side_mode: :search}),
│                          119     do: :project_search_pane
│ 75b702d Luke       5d    120
│ Not committed            121   defp side_pane_id(%{side_mode: :changes}),
```

- It goes beside the text that has the keyboard, so in a comparison `F6` and
  `Mod+Alt+B` blame the base. One side has it at a time. Line numbers are shown
  with it, whatever the setting.
- Consecutive lines from one commit show the details once, and again every 20
  lines. The age is short because every character is one less of the text; the
  rest is in the tooltip: the message, the author, how long ago in words, the date
  and the whole id. Lines changed in the buffer but not committed say so, by
  Quillex's own comparison with the blamed text (`ARCHITECTURE.md` 5.6).
- Clicking a blame entry, or `Mod+Alt+O` for the caret's line, opens that commit: the mode's base and target become
  `commit^` and `commit`, so the ordinary sidebar and diff show what that
  commit did, at that line. "Back to …" in the header returns to the previous
  comparison, one commit at a time; choosing another base or target, or leaving,
  forgets the way back. **Blame Before This Commit** (`Mod+Alt+P`) does both in
  one: it opens the line's commit and blames the file as of `commit^`, with the
  caret on what the line was then, so pressing it again goes further back. The
  first commit of a repository has nothing before it, and that is said.
- Options in the menu while blame is on: Ignore whitespace (`-w`), Follow moved
  lines (`-M -C`). `.git-blame-ignore-revs` is honoured when present.
- Blame credits the commit's author. When an agent wrote the code, that is
  whoever committed it; Quillex shows the author as recorded and, when the
  commit has `Co-authored-by` trailers, lists them in the tooltip. It does not
  guess.

## 11. Bisect (phase 4)

The journey, as a panel over the list of changes, in the upper half of the sidebar,
for as long as a bisect goes on:

```
┌──────────────────────────────────────┐
│ Bisect, step 3                     × │
│ cad5d34 Settle before it is drawn    │
│ 6 commits it can be, about 3 steps   │
│ …quillex/bisect/project-6bc10ecfa713 │   a click copies the whole path
│ [Good] [Bad] [Skip] [Undo] [Run…]    │
│ [Stop]                               │
├──────────────────────────────────────┤
│ Tests for two panes             bad  │
│ 9bb300b · Chris · 3 days ago         │
│●Settle before it is drawn   testing  │
│ cad5d34 · Ann Archer · 5 days ago    │
│ Typing goes to one process  skipped  │
│ …                                    │
├──────────────────────────────────────┤
│ cad5d34  vs  cad5d34^              × │
│ M pane.ex                       +11  │
└──────────────────────────────────────┘
```

1. **Start.** Version Control ▸ Bisect… asks for a *bad* revision (HEAD is
   suggested) and then a *good* one (the newest tag is), with the picker of
   section 5. If the good one is not an ancestor of the bad one, or they are the
   same, or the wrong way round, that is said in the dialog, which stays open.
2. **Where.** In a separate copy, a `git worktree` in the cache folder: the user's
   files do not move, and may have edits. The second choice this section once had,
   "in this folder", is not built.
3. **Each step** compares the commit in question with the one before it, at the first
   change of its first file. The user tests in the copy however they like and answers
   Good, Bad or Skip: by the buttons, by `g`, `b`, `s` in the panel, or from anywhere
   with `Mod+Alt+G`, `X`, `J`. **Undo** (`u`, `Mod+Alt+Z`) takes back the last answer,
   as often as there are any. What a test changed in tracked files of the copy is
   thrown away at the next step; untracked files, such as a build, stay. Any other
   commit in the list can be looked at meanwhile.
4. **Automatic.** "Run…" asks for a command, then for one to prepare each commit
   with, which may be empty, and shows both in full with the folder they will run in.
   That is agreed to each time, and Cancel is the default. The output goes to a
   read-only tab as it comes; Cancel Run stops the command and all it started. Exit
   status 0 is good, 125 is a skip, any other up to 125 is bad. 126 and 127 (it could
   not be run) and 128 and up (it was killed) say nothing about the commit: the run ends
   there and the bisect waits. `git bisect run` takes 126 and 127 for bad, and so
   blames a commit for a typing mistake. A commit that cannot be prepared is skipped.
   There is no time limit. `QUILLEX_PROJECT` is the user's own folder, for a command
   that wants something from it.
5. **The culprit.** When it is found the panel names it, its comparison with the commit
   before it is open, and Copy Id copies its id. If only skipped commits are left,
   they are named as what it can be.
6. **Leaving.** Stop ends the bisect, deletes the copy, and compares again what was
   compared before. The log is kept, for `git bisect replay`, and the status line says
   where. Leaving the mode, or closing Quillex, stops a command but not the bisect: on
   entering again the panel offers Resume and Stop, and the menu says "Resume Bisect
   (step 3)…". A bisect begun in a terminal, in the user's own folder, is shown as it
   goes on and cannot be answered or stopped here: it is the terminal's.

## 12. Shortcuts

Only the first is live outside the mode.

| Keys | Action | Phase |
|---|---|---|
| `Mod+Shift+G` | Show File Diffs: enter / leave the mode | 1 |
| `Alt+↓` / `Alt+↑` | Next / previous change | 1 |
| `Alt+PageDown` / `Alt+PageUp` | Next / previous changed file | 1 |
| `F5` | Refresh the comparison | 1 |
| `F6` | Move focus between base pane and working pane | 1 |
| `Mod+Alt+R` | Revert this change (with `Mod`: Option and a letter types a character on a Mac) | 1c |
| `Escape` (changes list focused) | Leave the mode | 1 |
| `Mod+Alt+S` / `Mod+Alt+U` / `Mod+Alt+K` | Stage / unstage / discard (with `Mod` for the same reason) | 2 |
| `Mod+Alt+C` | Go to the commit message, and show its box if it is not there | 2 |
| `Mod+Alt+G` / `Mod+Alt+X` / `Mod+Alt+J` / `Mod+Alt+Z` | In a bisect: good / bad / skip / undo the last answer. In its panel also `g`, `b`, `s`, `u` | 4 |
| `Mod+Enter` (in the commit box) | Commit | 2 |

All are registered in `Quillex.Commands`, so they appear in the menu and in
Help ▸ Keyboard Shortcuts under a "Version Control" heading.

## 13. Error states

The rule is the house rule: say what happened, in git's words where git said
it, and never substitute something else silently.

| Situation | Behaviour |
|---|---|
| `git` is not installed or older than 2.31 | Entering the mode shows "Quillex needs git 2.31 or newer for Version Control (found: none)". Nothing else |
| The base no longer exists (branch deleted, history rewritten) | Where the list would be: "The base 'feature-x' no longer exists", with a button that opens the choice. The old list is cleared, not kept |
| The project folder is inside a larger repository | Works; paths are shown relative to the project folder and files outside it are counted in one row, "12 more changes outside this folder" |
| The project folder contains several repositories | The mode uses the repository of the active file, names it in the header, and offers "Change repository…" |
| An agent holds `index.lock` during a write (phase 2) | The write is retried briefly, then fails with "Another git command is running in this repository. Try again." Reads never wait: they do not take the lock |
| A git command takes longer than two seconds | The header shows a spinner and the command; `Escape` cancels it |
| A merge, rebase or bisect is in progress | A banner under the header names it ("Rebase in progress: 3 of 7"). Comparison still works |
| Shallow clone, and the branching point is beyond the boundary | "This clone's history is too shallow to find where the branch started; comparing directly" with the mode switched visibly, as for unrelated histories |

## 14. Reviewing agents' work

The whole mode serves requirement 8, and four things in it are there
specifically for agents:

1. **Since I last looked** (phase 3; **off** until "Review checklist" is chosen
   behind the gear: off, there are no boxes, no count, no menu rows, and the keys do nothing. The
   ticks are kept for when it is on again). A review tick per file, cleared
   automatically when the file changes again (Git Tree Compare's best idea): a box
   in the list, or `Mod+Alt+V`. A tick is for the file's content against the base's.
   When either is another one the box shows a dash, the row says "changed since
   reviewed" and so does the status line; put back as it was, the file is ticked
   again. The bar counts them ("6 · 3 reviewed · 1 changed since"), and "Hide reviewed
   files" leaves them out; `Mod+Alt+N` goes to the next that is left. Ticks are per file, not per
   change, and a file with unsaved edits cannot be ticked.

   *(Not built:)* a "Changes since last review" base: when a tick is set, Quillex records
   a snapshot of the working tree (a commit object under `refs/quillex/review/`,
   created without touching the index or the working tree). Choosing "Since my
   last review" as the base compares against that snapshot.
2. **Readable while being written.** The live diff, the fade-while-refreshing
   list, the changed-since-opened dot, and the refusal of stale changes exist
   because the files move under the reviewer.
3. **Noise apart from change** (phase 3, not built). Sidebar groups: Source, Tests,
   Generated and lock files (collapsed), Formatting only (files whose syntax
   tree is unchanged; see `DIFFING.md` 7.4). Signals in the header: "2 test
   files deleted", "new dependency in mix.exs".
4. **Several agents in several worktrees** (phase 5). "Change repository…"
   lists the repository's worktrees with their branches; each is just another
   target.

Accept or reject per change is staging and discarding (phase 2): staging is
"accept", discard is "reject", and both are recoverable. Comments handed back
to an agent are out of scope until there is an agent to hand them to.
