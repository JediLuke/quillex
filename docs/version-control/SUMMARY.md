# Version Control in Quillex: read this first

*2026-12-23, branch `version-control` (from `clean-base`). One page. The detail
is in `DESIGN.md`, `ARCHITECTURE.md`, `DIFFING.md`, `PRIOR_ART.md`, `PLAN.md`
and `prototypes/`.*

## What is proposed

One mode, behind **Version Control ▸ Show File Diffs**. In it the sidebar lists the
files that differ, or with "Show unmodified files" the whole project with those marked in
it. A switch over the list says what is compared: **Uncommitted**, your files against the
last commit, with a staging area and a commit box; or **Branches**, any two revisions. The
selected file is shown side by side: the older on the left (read-only), the newer on
the right. When the target is the working copy the right side is the ordinary
editor and the diff follows typing. Outside the mode nothing changes and no git
command runs.

## Decisions taken, with the evidence

| Decision | Why |
|---|---|
| Two TextFields with generic *row decorations*; the right one is the existing editor pane | Find, undo, folding and shortcuts stay exactly as they are. Spike: a typed character costs 10.4 ms without decorations and 10.5 ms with them (5,000 lines, 80 hunks) |
| git computes line diffs (`git diff --no-index` on two texts); Elixir marks detail within a line | 2.6–3.9 ms per recomputation of a 5,360-line unsaved buffer, against 1,840 ms for `List.myers_difference` |
| **Patience** is the default method | On `qlx_root_scene.ex` it is within two lines of the minimal diff; Myers reports 800 extra lines and histogram 440. Rests on this repository only |
| The base is a read-only buffer process with no tab | Cursor, selection, copy and search for free; cannot be saved |
| A dedicated, windowed changes pane, not the file tree widget | The tree widget rebuilds every row: 50 ms per key press at 531 files. A windowed pane: 6–8 ms |
| Word wrap and manual folds are off while comparing | A line that wraps differently on each side breaks alignment. "Collapse unchanged" replaces folding |
| The comparison is always named over the two sides, and spelled out when the pointer rests on the switch over the list, and no base is ever guessed silently | The brief's traps 1 and 2 |
| An interface built from what git, Jujutsu and Mercurial share, with capabilities for the rest; Quillex, not the backend, supplies the working copy | Removes git's unsaved-buffer problem and jj's "reads write" problem with one rule |
| Blame is of a commit, and what is typed is laid over it by the diff | `git blame --contents` would read the history again after each pause: 2 s for 10,000 lines and 2,000 commits, against 0.2 s, most of it the wait |
| Review ticks are kept in the settings folder, by content | Looking at a repository writes nothing to it, and a tick clears itself |
| A bisect runs in a separate copy, and a command that could not be run judges no commit | The user's files never move, 0.15 s to the first commit and 0.13 s for each after it; and `git bisect run` blames a commit when the command's name is mistyped |
| It opens on Uncommitted, and the choice is over the list and not in the menu | Its first user could not tell what was compared, and never found staging, which needed HEAD as the base |
| A file is shown with all that was done since the last commit; what is staged keeps its place in another colour | A staged change used to vanish, for the left side was the index. What is staged is worked out from the three texts, so a terminal's `git add -p` shows too |
| The sidebar is the file navigator with a slim section over it, drawn as Search is; all that is chosen once is behind a gear | Its user wanted the navigator they know, and little else |
| Only open folders are read for the whole tree | 20,000 files: 36 ms to the list, 0.4 s for the first filter on an idle machine, in a task |
| Phase 1 reads only | Nothing can be lost by the first release |

## The order

1a: the mode, menu, base, changed-files list, live side by side, options, next
and previous change. 1b: changes within lines, tree and filter, branch against
branch. 1c: overview strip, collapse unchanged. 2: stage, unstage, discard,
commit. 3: review ticks and blame. 4: bisect. 5: the wider client.

Built so far: 1a to 4, less what each entry of "Status and known limits" in
`PLAN.md` lists as missing. Of phase 3 that is "Since my last review" as a base,
change marks in the ordinary editor, and groups for tests and generated files; of
phase 4 it is bisecting in the user's own folder.

## Open questions for Luke

1. **Patience as the default?** Your own `~/.gitconfig` already sets it. The
   study the brief cites prefers histogram to Myers but did not test patience.
2. **Bisect in a separate copy by default** costs more per step than hoped for
   Quillex itself: most steps need `mix deps.get` because `mix.lock` changed
   (about 8 s, with network). Still recommended, because your files never
   move, and it is the only way that is built. The copy also has no `../scenic`
   beside it, so path dependencies are not found there: a command has to deal
   with that (`QUILLEX_PROJECT` is your folder). Agree?
3. **Trust.** From phase 2, git will run a repository's filters and hooks.
   Proposed: ask once per repository before the first write. Phase 1 already
   runs one kind of repository-chosen program: a `clean` filter from the
   repository's own `.git/config` runs when the changed files are listed.
   A clone never carries one; a copied or unpacked folder can. Ask on
   entering the mode instead, or accept this?
4. **Staging with unsaved edits is refused** ("save first"), so what is staged
   is always what is on disk and on screen. Acceptable, or should staging save
   for you?
5. **Staging half of a replaced block** (`-a -b +A +B`, staging only `-a +A`)
   leaves `b, A` in that order. Accept, or pair lines first?
6. **The widget branch.** Widget work is on `version-control` in a fresh clone
   at `../scenic-widget-contrib-vc` (your `../scenic-widget-contrib` was not
   touched). It is pushed, and `mix.exs` pins it by commit id. To settle before
   merging: whether it goes into `quillex-develop` first.
7. **Shortcuts:** `Mod+Shift+G` for the mode; `Alt+↓/↑` next and previous
   change; `Mod+Alt+S/U/K` stage, unstage, discard. Any clash with your habits?

## What was not verified

- No other tool was installed or run: every claim about other software comes
  from its documentation, labelled where it could not be fetched.
- No Jujutsu or Mercurial command was run. The multi-system interface is a
  paper design.
- Spike timings were taken without a GPU driver in the loop.
- Intra-line thresholds were chosen by eye.
