# Prototype: a list of 500+ changed files in the sidebar

Checked 2026-12-23 against `scenic_widget_contrib` at the pinned revision
`96a34b5` (the copy in `deps/`). Nothing in the repository was changed and no
window was opened; the benchmark loads the already-compiled test build.

**Question.** When Version Control mode takes over the file tree, the sidebar
shows only changed files, as a tree or a list, each row with a status letter,
`+12 −3`, a review tick box, colour and per-row actions. Extend
`ScenicWidgets.SideNav`, or write a dedicated pane as project search did? Does
either cope with 500 to 1,000 rows?

## 1. Answer

1. **Write a dedicated pane.** Make it generic (it knows rows, badges, tick
   boxes and actions; it does not know git), build its body the way
   `SearchPane` builds its result rows, and take its keyboard handling from
   `SideNav`.
2. **`SideNav` does not cope today.** It turns every row into primitives, and
   every arrow key, expand, collapse and change of active file rebuilds all of
   them: 50 ms at 531 rows, 95 ms at 1,000, 500 ms at 5,000, before the extra
   columns are added.
3. **`SearchPane`'s row body does cope.** It draws only the rows on screen:
   about 310 primitives and 6 to 8 ms per rebuild at 531 rows, 7 to 13 ms at
   1,000, whatever the size of the list.
4. Tree, list and compacted folders are all the same widget if the host hands
   it a **flat list of rows with a depth**. Compaction belongs in the host.

## 2. What was measured

Input: the real change list of trap 2 in the brief,
`git diff --name-status fa356b7 origin/local-work-2026-12`: 531 files (397 A,
132 M, 2 R), mostly 3 or 4 path segments deep. 100 is an even sample of it;
1,000 and 5,000 repeat it under `apps/pkgN/`. Pane 300 × 900 px with the
navigator's real theme (`SideNavThemes.for_editor(24)`, 27 px rows, 33 rows on
screen). Times are the median of 7 runs after a warm-up, on this machine.

Command (read-only: no `mix`, no compile, no application start):

```sh
cd /home/luke/workbench/flx/quillex   # so the project's Elixir version is used
elixir $(for d in $PWD/_build/test/lib/*/ebin; do printf -- '-pa %s ' $d; done) \
  /tmp/claude-1000/s/329395125491/scratchpad/sidenav/bench.exs
```

The script and its two input files (`names.txt`, `numstat.txt`) are in that
scratch directory, which a reboot may clear. It calls the widgets' own pure
functions: `SideNav.State.new/1`, `SideNav.Renderizer.initial_render/2` and
`update_render/3`, `SideNav.Reducer.handle_key_down/2`, `SideNav.Api.set_active/2`
and `update_tree/2`; `SearchPane.State.new/1`, `put_model/2`, `toggle_file/2`,
`SearchPane.Renderizer.render/1`, `update_render/3` and `scroll_to/3`.

### 2.1 SideNav (Measured, ms)

"Rows" counts folders too. "Compile" is `Scenic.Graph.Compiler.compile/1`, the
pure part of `push_graph`.

| Files | View | Rows | Build items | `State.new` | Full render | Compile | Primitives | Expand or collapse | Arrow key | Set active | Hover | Wheel scroll | New tree |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 100 | tree | 127 | 0.06 | 0.17 | 12.6 | 0.4 | 578 | 11.9 | 12.2 | 14.5 | 0.13 | 0.08 | 12.3 |
| 100 | compact tree | 121 | 0.06 | 0.06 | 11.5 | 0.4 | 542 | 7.1 | 11.1 | 11.0 | 0.07 | 0.07 | 11.3 |
| 100 | list | 100 | 0.00 | 0.03 | 8.4 | 0.4 | 416 | n/a | 10.0 | 10.0 | 0.07 | 0.07 | 10.0 |
| **531** | tree | 574 | 0.21 | 0.24 | **52.9** | 1.6 | **2,398** | 50.0 | **49.7** | 49.6 | 0.07 | 0.07 | 50.8 |
| **531** | compact tree | 570 | 0.26 | 0.23 | 48.2 | 1.5 | 2,374 | 48.1 | 48.7 | 50.5 | 0.07 | 0.07 | 50.1 |
| **531** | list | 531 | 0.01 | 0.16 | 44.8 | 1.4 | 2,140 | n/a | 45.8 | 43.8 | 0.07 | 0.07 | 44.7 |
| 1,000 | tree | 1,084 | 0.44 | 0.45 | 92.5 | 3.1 | 4,520 | 96.0 | 97.3 | 94.9 | 0.07 | 0.07 | 95.7 |
| 1,000 | compact tree | 1,076 | 0.61 | 0.44 | 93.1 | 3.3 | 4,472 | 95.1 | 93.9 | 94.6 | 0.07 | 0.08 | 93.5 |
| 1,000 | list | 1,000 | 0.01 | 0.31 | 84.2 | 2.7 | 4,016 | n/a | 84.7 | 85.0 | 0.07 | 0.08 | 84.7 |
| 5,000 | tree | 5,422 | 3.1 | 2.7 | 500 | 20 | 22,548 | 508 | 554 | 564 | 0.08 | 0.08 | 544 |
| 5,000 | compact tree | 5,384 | 3.8 | 2.9 | 534 | 30 | 22,320 | 493 | 487 | 493 | 0.07 | 0.07 | 492 |
| 5,000 | list | 5,000 | 0.07 | 1.9 | 444 | 16 | 20,016 | n/a | 431 | 438 | 0.07 | 0.07 | 439 |

What the numbers say:

- **Not windowed.** `Renderizer.render_tree/4` walks the whole expanded tree and
  `render_item/5` emits a group of 4 to 6 primitives for every row that has
  bounds, on screen or not. 531 files as a tree is **2,398 primitives** for 33
  visible rows.
- **Building items and state is free** (under 0.5 ms at 1,000). The cost is all
  in the graph: about 21 µs per primitive, and a profile (`:eprof`, 531-row
  list) shows it is Scenic's own option validation (`NimbleOptions`,
  `Keyword`) for each primitive. It cannot be tuned away inside the widget;
  only drawing fewer rows helps.
- **Hover and wheel scrolling are cheap** (one restyled row; one transform).
- **Everything else is a full rebuild**, by the explicit `cond` in
  `update_render/3`: expand or collapse, a focus move (every arrow key, Page
  Up/Down, Home, End), a change of active row, a new tree. At 531 rows that is
  50 ms per key press; a held arrow key repeats faster than that.
- A changed-files row needs more than a file row. Estimate, not measured: a
  status letter, two count texts, a tick box with its hit area and one action
  hit area add 5 or 6 primitives to the 4 there now, so roughly **105 ms at 531
  rows and 200 ms at 1,000** per key press.

Not measured, and in addition to the above: sending the compiled script to the
driver, and `register_semantic_elements/2`, which inserts two ETS entries per
row after every expand, tree update and scroll step whenever the semantic
layer is on (dev and test).

### 2.2 SearchPane (Measured, ms)

Model: one file group per changed file with no matches, so each file is one
row. "Full render" includes the pane's header and its two text fields.

| Files | View | Rows | `State.new` | Full render | Compile | Primitives | `visible_rows` | New model | Collapse a folder | Scroll past the window |
|---|---|---|---|---|---|---|---|---|---|---|
| 100 | tree | 127 | 0.19 | 6.4 | 0.13 | 302 | 0.18 | 5.7 | 5.8 | 6.0 |
| 100 | list | 100 | 0.10 | 6.8 | 0.14 | 330 | 0.02 | 6.1 | 6.0 | 6.1 |
| **531** | tree | 574 | 0.97 | **8.1** | 0.13 | **310** | 0.99 | 7.9 | 8.0 | 7.0 |
| **531** | list | 531 | 0.46 | 6.7 | 0.14 | 330 | 0.06 | 6.3 | 6.3 | 6.2 |
| 1,000 | tree | 1,084 | 2.1 | 11.0 | 0.13 | 306 | 2.1 | 12.8 | 12.8 | 11.1 |
| 1,000 | list | 1,000 | 1.1 | 7.2 | 0.14 | 330 | 0.09 | 6.4 | 6.4 | 6.8 |
| 5,000 | tree | 5,422 | 13.1 | 32.8 | 0.13 | 306 | 14.0 | 39.3 | 40.1 | 30.3 |
| 5,000 | list | 5,000 | 6.1 | 8.3 | 0.13 | 330 | 0.47 | 7.3 | 7.3 | 6.8 |

- **Windowed.** `State.visible_rows/1` builds only the rows in the viewport
  plus 6 either side (`@overscan`); `Renderizer.render_body/2` draws those.
  The primitive count stays near 310 from 100 to 5,000 files.
- The tree view grows slowly with the list because `blocks/1` regroups every
  file into directory nodes on each call (1 ms at 531, 14 ms at 5,000), and
  one rebuild calls it more than once. A flat row list supplied by the host
  removes that (see 4.2).
- Hit testing is arithmetic on the row height (`State.hit_test/2`,
  `action_bounds/2`), not one input rectangle per row, which is what lets the
  rows off screen not exist.

## 3. Extend SideNav, or a dedicated pane

### 3.1 What extending `SideNav.Item` would take

`Item` is `id, title, type, url, action, children, depth, expanded`. The fields
themselves are easy and can stay generic:

| Field | Meaning | Drawn as |
|---|---|---|
| `badge: %{text, tone}` | one or two characters | status letter at the right edge |
| `trailing: [%{text, tone}]` | short right-aligned texts | `+12`, `−3` |
| `check: nil \| true \| false` | `nil` = no box | tick box |
| `actions: [%{id, glyph, tooltip}]` | per-row buttons | shown on hover or focus |
| `tone`, `strike?` | a theme colour key, a line through the label | colour, deleted |

`tone` is a key the host's theme resolves (`:added`, `:removed`, `:muted`), so
the widget has no git knowledge. The work is elsewhere:

1. **Rendering must become windowed**, or section 2.1 applies. That changes
   `render_tree/4`, `update_render/3` (a focus move may no longer rebuild
   everything), the scroll handler (it must rebuild when the window is
   passed), `item_bounds` (a map keyed by id, sorted again on every arrow key
   by `visible_items/1`) and `register_semantic_elements/2`.
2. **Hit targets.** Rows are hit by per-row input rectangles with ids
   `{:row_click, id}` and `{:chevron_click, id}`. A tick box and an action need
   `{:check_click, id}` and `{:action_click, id, action}` drawn after the row
   rectangle, plus new events; today the only outbound row event is
   `{:sidebar, :navigate, id}`.
3. **File-manager behaviour must be switched off**, none of which has a switch
   today: press-and-drag to move (`begin_row_drag/4` on every click), inline
   rename, the right-click menu hard-coded to "Rename" and "Delete…", Delete
   sending `{:sidebar, :delete_requested, ids}`, and the focus event hard-coded
   as `{:focus_taken, :file_nav}`.
4. **Row ids become atoms.** `Renderizer.element_id/2` calls `String.to_atom/1`
   three times per row. A file tree is stable; a change list across bases,
   renames and deleted paths keeps minting new atoms, which are never freed.
5. **Filtering** (`Api.set_filter/2`) overwrites `state.tree` with the filtered
   tree, so clearing the filter cannot bring rows back, and it leaves the
   scroll height stale. Quillex does not call it.

That is a rewrite of the core of a 1,564-line component that carries dozens of
navigator fixes (the `QA B-…` comments) and the navigator's spex. Every item
above is a way to break the file navigator while building something else.

### 3.2 Why a dedicated pane

- **Performance is decided by windowing**, which `SearchPane` has and has
  already paid for; the doc of `SearchPane.State.visible_rows/1` records that
  drawing every row is why that pane "used to stall for a tenth of a second
  every time results landed".
- **The precedent is the same problem.** `SearchPaneModel`'s moduledoc says
  project search left `SideNav` because actions had to be smuggled through
  synthetic item ids when a row's only event is "navigate". Tick boxes, stage
  and discard are the same shape of problem.
- **The pane needs a header** that a tree does not have: what is compared with
  what (trap 1 in the brief makes this mandatory), totals, a filter field, the
  tree/list switch, "hide ticked". `SearchPane` already has a header with a
  text field, toggles and a status line to copy from.
- **The file navigator is left alone**, with its tests.

What it costs: `SearchPane` has no keyboard row navigation at all (its keys are
Escape, Replace All and the text fields), so that part is new, modelled on
`SideNav.Reducer`. And two panes will share a row-drawing idea without sharing
code. Recommendation: write the new body as a self-contained module that
`SearchPane` could adopt later, and do not refactor `SearchPane` now.

### 3.3 Not recommended: reuse `SearchPane` itself

Its model can be filled synthetically (section 2.2 did so), but a file row is
labelled `name  (N)` with a match count, its actions are the fixed search set
(`replace_file`, `dismiss_file`, …), its events are `{:search_pane, …}`, and
its header is a query and a replacement field. Bending it would put git-shaped
exceptions into search.

## 4. The recommended widget, concretely

Working name `ScenicWidgets.RowListPane` in `scenic_widget_contrib` (a new
component beside `side_nav/` and `search_pane/`; nothing existing changes).

### 4.1 Data in

```elixir
%{
  frame: frame,
  theme: %{...},                # includes a :tones map, e.g. %{added: rgb, removed: rgb, muted: rgb}
  header: %{title: "main ↔ working tree", summary: "531 files  +1,204 −310",
            toggles: [%{id: :view, glyph: :tree, on?: true, tooltip: "…"}, ...],
            filter: ""},        # nil = no filter field
  rows: [row],                  # FLAT, already in display order
  active_id: id | nil,
  empty_text: "No changes against main"
}

row: %{
  id: term,                     # never turned into an atom
  kind: :group | :leaf,
  depth: non_neg_integer,
  label: String.t(),
  badge: nil | %{text: "M", tone: :modified},
  trailing: [%{text: "+12", tone: :added}, %{text: "−3", tone: :removed}],
  check: nil | boolean,
  actions: [%{id: :discard, glyph: :undo, tooltip: "Discard changes"}],
  tone: nil | atom,             # label colour
  strike?: boolean              # line through the label
}
```

### 4.2 Behaviour the widget owns

- **Windowed body**: uniform row height, visible rows plus overscan, hit
  testing by arithmetic, hover as a one-row repaint, scroll inside the window
  as a transform. Copy `SearchPane.State.visible_window/1`, `action_bounds/2`,
  `hit_test/2` and `Renderizer.render_body/2`.
- **Collapse** of group rows: a collapsed group hides the following rows of
  greater depth. The widget keeps the collapsed set (keyed by row id) and
  recomputes the list of visible indexes on a toggle or a new row list, which
  is linear in the rows and far under 1 ms at 1,000 (compare "Build items" in
  2.1). It survives `{:update_rows, rows}`.
- **Keyboard**, only while focused: Up/Down (repeat), Page Up/Down, Home/End,
  Left = collapse or go to parent, Right = expand or go to first child, Enter
  = activate, Space = toggle the tick box, Shift+Up/Down and Ctrl/Shift+click
  for a multi-selection, Escape. Port `SideNav.Reducer` (`handle_key_*`,
  `move_focus_by/2`, `auto_scroll_to_item/2`) onto row indexes. A focus move
  repaints two rows unless it scrolls past the window.
- **Filter field** in the header: a one-line `TextField` as `SearchPane` uses.
  The widget only reports the text; the host filters and sends new rows.
- **Row layout**, left to right: tick box, indent, triangle (groups), label
  (clipped from the left for paths, as `SearchPane` clips), then right-aligned
  counts and badge. Actions appear over the counts on hover or keyboard focus.
  Colour is never the only signal: the letter, the `+`/`−` signs and the
  strike-through carry it in the High Contrast and Typewriter themes.
- **Semantic registration** for the rows in the window, as `SearchPane` does,
  so spex and `scenic-mcp` can click a row, its tick box and its actions.

### 4.3 Events out

`{:row_list, :activate, id}` (click or Enter), `{:row_list, :check, id,
boolean}`, `{:row_list, :action, action_id, ids}` (the selection when the row
is part of it, otherwise the one row), `{:row_list, :toggle, toggle_id}`,
`{:row_list, :filter_changed, text}`, `{:row_list, :collapsed, id, boolean}`
and `{:focus_taken, id}` using the component's own `:id`.

Messages in: `{:update_rows, rows}`, `{:update_header, header}`,
`{:set_active, id}`, `{:reveal, id}`, `{:set_theme, theme}`, `{:update_frame,
frame}`, `:focus`, `:blur`, `:collapse_all`, `:expand_all`.

### 4.4 What stays in Quillex

A `Quillex.GUI.ChangesPaneModel`, the counterpart of `SearchPaneModel`: git
store snapshot + view settings + filter text → header and flat rows.

- **Tree or list** is how rows are built. List: one leaf per file, depth 0,
  label = the whole path. Tree: group rows for directories, leaves labelled by
  file name. A saved `changes_view: :tree | :list`, next to
  `search_results_view` in `SettingsFile`'s `@persisted`.
- **Compacting single-child folder chains is host-side.** While building the
  tree, a directory whose only entry is one directory is folded into its
  parent's row with the label joined by `/` (`lib/gui/scenes/root`); the row id
  is the deepest directory's path, so collapse state is stable. The prototype
  does this in 30 lines (`ChangeTree.dir/4` in the benchmark): 0.26 ms for 531
  files. On this repository's change list it saves only 4 rows of 574, because
  the paths are shallow; it matters for deep trees.
- **Status letters, counts, colours, sorting** (name, path, status, recently
  modified), **hiding ticked files**, the totals, and group rows that sum their
  children's counts are all row-building.
- **It does not read the disk.** Rows come from git's change list, so deleted
  files and `.github/…` appear; `Quillex.Utils.FileTree` (which hides dotfiles,
  `deps`, `_build`) is not involved.
- **Hosting.** Replace the two booleans with `side_mode: :files | :search |
  :changes`. The places that assume two occupants: `side_pane_id/1` and
  `side_pane_open?/1` (each defined in both `qlx_root_scene.ex` and the
  renderizer), `maybe_update_file_nav/3` (deletes "the other" pane, singular),
  the `maybe_create_file_nav/3` clauses, the `{:focus_taken, pane}` guard at
  `qlx_root_scene.ex:2246`, and `maybe_clear_file_nav_hover/2`. Keyboard
  ownership needs nothing new: `grant_keyboard(scene, :side_pane)` already
  focuses whichever pane `side_pane_id/1` names and blurs the editor.
- **Active row.** The navigator is told `{:set_active, active.path}` with an
  absolute path. Change ids should be repository-relative paths (a rename
  keeps its old path in the record), so the host maps one to the other.

### 4.5 A row for a deleted file

Today a navigator click goes to `handle_event({:sidebar, :navigate, id}, …)`,
which asks the disk: `File.regular?/1` opens, anything else shows "cannot
open" in the status bar. A deleted file would land there. In the changes pane:

- A click or Enter means **open the changes**, never "open the file", and is
  answered from the change record. For a deletion that is the base version on
  the left, read-only, and an empty right side.
- "Open file" is not offered for status D. "Discard" is offered and means
  restore the file.
- The label is struck through and uses the removed tone; counts show `−N`.
- The tick box works like any other row's.
- If the file reappears, the next snapshot replaces the row (D becomes M or
  goes away); the tick resets by the brief's "untick when the file changes
  again" rule.

## 5. Risks and open points

1. **The numbers for the new pane are borrowed.** Section 2.2 measures
   `SearchPane` drawing plain rows. A row with a tick box, badge and two
   counts has about twice the primitives, so expect 10 to 15 ms per rebuild at
   any list size, not 6 to 8. Estimate; measure when the body exists.
2. **Keyboard navigation is new code** in a windowed list. The awkward cases
   are a focus move that crosses the window edge, Page Down at the end, and
   focus on a row that a new snapshot removes.
3. **Snapshots arrive while the user is in the list** (an agent keeps editing).
   `{:update_rows, …}` must keep scroll offset, focus, selection and collapsed
   groups by id, and must not move the row under the pointer more than the
   change requires. `SideNav.Api.update_tree/2` shows what has to be carried.
4. **Only on-screen rows are in the semantic layer**, so a spex cannot click
   row 400 by id without filtering or scrolling first.
5. **Switching modes destroys the outgoing pane.** `maybe_update_file_nav/3`
   deletes the other child, so the navigator's expanded folders and scroll
   are lost when search opens today, and would be when changes opens. Either
   accept it or keep the collapsed set and scroll offset in the host and hand
   them back. Decide before building.
6. **Two near-identical row bodies** (`SearchPane`, the new pane) until one is
   moved onto the other. Deliberately deferred.
7. **`SideNav` itself stays slow for big folders** (a 3,000-file folder is
   already noted in its code under QA B-291). This prototype does not fix
   that; the new body could later serve the navigator too.
8. **Not tested here:** anything on screen. No window was opened, so driver
   transfer time, real key-repeat feel and text clipping at narrow widths are
   unverified.
