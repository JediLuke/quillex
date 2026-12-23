# Widget spike: row decorations, a second pane, read-only

Prototype, not production code. It retires the riskiest guesses about a
side-by-side diff in `TextField` and reports numbers.

- **Where:** `/home/luke/workbench/flx/scenic-widget-contrib-vc`, branch
  `spike/row-decorations`, four commits on top of `96a34b5` (the commit Quillex
  pins). Final commit `792b4c1`. Nothing pushed.
- **Machine:** AMD Ryzen 9 7950X3D, Elixir 1.18.4 / OTP 28, `MIX_ENV=test`.
- **Tests:** before the spike `1 doctest, 211 tests, 6 failures`; after
  `1 doctest, 246 tests, 6 failures`. The six are the same six both times, and
  none is in TextField: two in `IconMenu.LayoutTest`, four in
  `MenuBarSimpleTest` (its driver options lack `:debugger`).
  Command: `SCENIC_LOCAL_TARGET=glfw mix test`.
- **Labels:** "Measured" means a number from a command given here. "Read" means
  established by reading code. "Guess" means neither.

## The short answers

| Question | Answer |
|---|---|
| Do filler rows fit the projection? | Yes. They need a **third row kind** in the mapping; 14 places changed, listed below. Wrap and folds both work. |
| Biggest catch | **Word wrap.** Filler counted in source lines cannot align two panes when a changed line wraps to a different number of rows on each side. See 1.4. |
| How decorations arrive | A `decoration_source` the field subscribes to, guarded by the `line_count` the payload was computed for, with the field **shifting** the set it holds through each edit. |
| Scroll sync | A new `{:scroll_to, offsets}` put that never reports, plus a report on every user-caused scroll. One message per scroll, no echo. Follower trails the driven pane by a median 0.9 to 2.7 ms. |
| Read-only | A new `read_only: true` in the widget (allowlist where input becomes an action) **and** the buffer's own `read_only?`. `editable: false` is the wrong tool. |
| Cost | Typing a character: no measurable change. Enter above 80 hunks: +0 to 3 ms without hatching, +12 to 20 ms with it. Scrolling: +0 ms without hatching, +1.3 ms per wheel event with it. |
| Is the spike code a base to build on? | The pure parts yes (`Decorations`, the projection change, the mapping functions and their 25 tests). The delivery, scroll link and drawing should be rewritten; see section 8. |

Two screenshots of the prototype running (base pane read-only on the left,
wrap on, one fold on each side) are in the spike branch under `docs/spike/`.

## 1. Filler rows and line backgrounds, with wrap and folds

### 1.1 The mapping needs a third row kind

Today a mapping entry is `{source_line, first?}`. A fold's "… N lines" row is
`{header_line, false}`, the same as a wrap continuation; nothing in the mapping
says which it is, and `fold_placeholder_row?/2` works it out from the folds.

That trick does not stretch to filler. Filler sits *before* its line's first
row, so encoded as `{line, false}` it would become the row
`first_display_row/2` finds for that line: the caret, the selection and every
search match on that line would be drawn on the filler. The spike uses

```
{source_line, true}      first row of a source line
{source_line, false}     wrap continuation, or a fold summary (unchanged)
{source_line, :filler}   a row with no source text
```

Filler before line L carries L. Filler keyed `line_count + 1` carries the last
line *shown* (the last line itself may be inside a fold). Keeping a source line
in the entry is what lets most code keep working: `{source, _}` still matches.

For production the entry should become `{source_line, kind}` with
`kind :: :first | :wrap | :fold_summary | :filler`. The fold summary is already
a second synthetic row kind hiding behind `false`, and two special cases are
the point at which to name them.

### 1.2 Every function that assumed "a row is a source row or a wrap continuation"

Changed in the spike (all in `lib/components/text_field/`):

| Function | What it assumed | Change |
|---|---|---|
| `Renderer.display_cache_key/1` | the projection depends on lines, folds, wrap, width, font, tabs | adds `fill`. Only `fill`: backgrounds, ranges and marks do not rebuild the projection |
| `Renderer.build_display_projection_with_memo/1` | rows come only from visible source lines | emits filler rows before a line's first row and after the last |
| `Renderer.first_display_row/2` | the first entry naming a line is its first text row | skips filler |
| `Renderer.source_to_display_cursor/2` | consecutive entries naming a line are its segments | stops at filler (trailing filler names the last line) |
| `Renderer.display_to_source_cursor/2` | every row has text to measure a column in | filler before a line gives that line's start; filler after the last gives its end |
| `Renderer.display_row_last_col/2` | same | filler has one column |
| `Renderer.fold_placeholder_row?/2` | "next entry names another line" means "last row of the header" | filler is never a summary, and filler after a summary does not hide it |
| `Renderer.collect_runs/7` (behind `windowed_source_runs/4`) | consecutive entries with one source are one run of segments | filler is in no run but still counts as a row. This one function is what keeps selection rectangles, search-match rectangles, syntax-highlight rows and the new ranges right |
| `Renderer.render_line_number_gutter/3` | `first?` is a boolean (`if first?`) | `:filler` is truthy: without `== true` filler rows were numbered |
| `Reducer.display_equals_source?/1` | no wrap and no folds means row = line | also requires no filler. Without this Up/Down take the fast path and ignore filler entirely |
| `Reducer.step_over_fold_summary/3`, `display_step_target/3` | at most one row to step over | steps over a run of filler; stays put when filler is at the document's edge |
| `Reducer.update_scroll_content_size/1` | with wrap off, height = line count | height = row count (from the cache it has just built) |
| `TextField` gutter click and fold hover | `display_to_source_line` names the line beside the pointer | the gutter beside filler belongs to no line (a click there toggled the fold of the line below) |
| `TextField.init/3` | `State.new` sized the content | `State.calculate_content_height/4` counts lines; filler given at creation needs `update_scroll_content_size` |

Correct without change, because they go through the functions above:
`render_cursor`, `cursor_guide_position` (current-line highlight),
`matching_brace_geometries`, `render_selection_rectangles`,
`render_search_matches`, `highlight_row_segments`,
`State.click_to_cursor`, `State.ensure_cursor_visible`,
`State.cursor_on_screen?`, `State.reveal_cursor_centered`,
`State.visible_display_range`, `State.advance_render_window`,
`maybe_render_fold_triangle` (it matches `true` literally), `render_lines` and
`update_visible_line_primitives` (they index by row and draw `""` for filler).

Not changed, and wrong or untested with filler:

- `State.calculate_line_offset/3` (initial scroll to a line) counts source lines.
- `State.visible_line_range/1` and `should_render_line?/2` are source-line based. They look unused (Guess: not traced).
- The `:view_state` cast persists `offset_y` in pixels of display rows. An offset saved while filler is shown points elsewhere once it is gone, so entering and leaving a diff needs its own rule for restoring the view.

### 1.3 What each behaviour does now (Measured: `test/components/text_field_decorations_test.exs`, 25 tests)

- **Up/Down** step over filler in both input modes. Store-backed, the action
  sent is the absolute position past the filler (`{:set_cursor, {3, 3}}`,
  `{:select_to, …}` with Shift).
- **Click on filler** lands on the start of the line it precedes; on trailing
  filler, the end of the last line.
- **Selection** rectangles are drawn on text rows only, so a selection across
  filler has a gap there. That reads correctly: nothing on those rows is selected.
- **Search matches** and the **current-line highlight** sit on the right rows.
- **Scroll range** grows by exactly `filler rows × line height`.
- **Line numbers** are blank beside filler; **fold triangles** are unaffected.
- **Folds:** filler before a line a fold hides is hidden with it. The summary
  row survives filler on either side.
- **Wrap:** filler sits before the line's first row only; a `line_bg` covers
  every wrapped row of its line.

### 1.4 The catch: wrap breaks row alignment between panes

`fill` is counted in display rows but computed by a host that knows only source
lines. With wrap off those are the same. With wrap on they are not: a changed
line that wraps to two rows on the left and three on the right puts every row
below it one out, and no git-agnostic aligner can know that, because wrapping
is a fact about the view.

The demo screenshot looks aligned with wrap on only because both versions of
its long line happen to wrap to three rows.

Options:

1. **Side-by-side panes do not wrap.** Horizontal scroll is linked instead
   (the spike links `offset_x` too). Simplest, and it is what phase 1 should do.
2. The host declares pairs (`pair: %{line => peer_line}`) and the two fields
   exchange row counts for paired lines over the same channel as scroll, each
   padding to the larger. Real work, and it adds a layout pass that depends on
   the other pane. Later, if wrap in a diff is wanted.

Folds have the same shape of problem and a cheaper answer: a fold on one side
hides rows the other still shows. The field already emits
`{:folds_changed, id, lines}`; the host must mirror folds across the pair or
turn folding off in the diff. Not prototyped beyond folding both sides by hand.

## 2. How decorations should arrive

**Recommendation: a `decoration_source`, as `highlight_source` works, not a put.**
`ARCHITECTURE.md` says typing never touches `RootScene`. A put has to come from
the parent scene, so a live diff delivered by put would put `RootScene` in the
keystroke path twice per key (once for each pane). A source goes from the diff
store straight to both fields. The spike implements both; the put
(`{:decorations, map}`) is worth keeping for tests and for hosts with no store.

Both panes must take their decorations from **one publish**, each picking its
own side, so that the two never apply different generations. The spike does not
do this (each field has its own payload); it is the first thing to change.

### The stale window

Highlights are guarded per row: each entry is `{line_text, spans}` and a row is
styled only while its text still equals `line_text`. That cannot guard filler,
which has no text, and it is the wrong guard for position: a line inserted above
a hunk changes no text in the hunk, it moves it.

Without a guard, for the 20 to 60 ms after Enter above a hunk every decoration
below the caret is one line too high: the background on the wrong line, filler
one row early, the gutter mark beside the wrong number.

The spike does two cheap things (Measured: 0.07 to 0.11 ms for both):

1. **Shift on edit.** The field sees every text change before the host can
   re-diff. `Decorations.shift_after_edit/3` applies the rule folds already
   follow (`Folding.shift_after_edit/3`): the edit is the span between the
   common prefix and common suffix of old and new lines; keys above it stay,
   keys below move by the line-count change, and inside it backgrounds and
   marks go with their lines. An edit that keeps the line count keeps the
   line's background and drops only its `ranges`, whose columns describe text
   that has changed.
2. **Refuse a payload for another line count.** Decorations carry the
   `line_count` they were computed for. A payload that does not match the text
   shown is dropped: the shifted set already held is closer to right, and a
   fitting one is on its way.

What the user sees in the gap, after this: the edited pane is right. The other
pane has not yet received its extra filler row, so rows below the edit are one
row out between the panes for those 20 to 60 ms (two or three frames). That is
inherent: only the differ knows the other side needs a row.

`line_count` misses an edit that removes one line and adds another in the same
gap. It corrects itself on the next payload. An exact guard needs the store to
publish a revision number and the payload to name the one it was computed for;
the snapshot contract has no revision today. Worth adding when the store is
touched anyway.

## 3. Two fields scrolling together

**What exists (Read).** Scroll is reported only by
`GenServer.cast(dispatch, {:view_state, %{offset_x, offset_y, folds}})`, only in
store-backed mode, to the store. Quillex's `PaneStore` keeps it per buffer and
republishes it as `pane_view`, which the field applies only on a buffer
*switch*. There was no `{:scroll_to, …}` put. So nothing existing could drive a
second field, and routing through the store would add two hops and a snapshot.

**What the spike adds.**

- `handle_put({:scroll_to, %{offset_x:, offset_y:}})`: clamps, moves the view,
  and does **not** report. A no-op when already there.
- `report_scroll/2` in `update_scene/4`: when the offsets changed and the
  update was not a `scroll_to`, send `{:scroll_to, offsets}` to each follower.
  Every user-caused scroll goes through `update_scene` (wheel, thumb drag, page
  click, caret-follow, search jump), so one comparison covers them all.

The loop is broken twice: a programmatic scroll never reports, and an equal
offset is ignored. Each field can follow the other.

**Measured** (`SCENIC_LOCAL_TARGET=glfw mix test test/spike/scroll_link_test.exs`):
two live fields in a driverless ViewPort, 5,000 lines each, 400 wheel events
alternating between them, every received message traced.

| | no decorations | 80 hunks, hatched filler |
|---|---|---|
| driven field done (render + `push_graph`) | median 3.1 ms, p95 13.8, max 16.8 | median 6.0 ms, p95 25.0, max 47.7 |
| follower done after the driven field | median 0.9 ms, p95 1.2, max 2.4 | median 2.7 ms, p95 3.2, max 4.5 |
| both done after the wheel event | median 4.0 ms, p95 14.7, max 19.1 | median 8.8 ms, p95 27.8, max 50.9 |

- `scroll_to` messages received across both fields: exactly 400 for 400 scrolls. No echo.
- Offsets equal after every event.
- The follower trails by so little because the report is sent *before* the
  driven field renders, so the two render in parallel.
- The p95 and max are render-window rebuilds, not the link.
- The two fields still make separate `push_graph` calls, so they can land in
  different frames. Not measured: this ran without a driver, so GPU time and
  frame pacing are not in these numbers.

**For production.** The spike wires followers by pid after the children start
(`{:scroll_followers, [pid]}`), which breaks if a field restarts. Use a named
scroll group instead: each field in the group publishes `{origin, offsets}` on a
user scroll and ignores its own. The loop rule is the same; only the transport
changes. Equal offsets mean equal rows only while both panes have the same row
count and line height, which is what `fill` is for.

## 4. A read-only side

**`editable: false` is wrong (Read).** It skips `request_input` for `:key` and
`:codepoint`, refuses focus on click, and starts no blink timer. Without focus
there is no Ctrl+C, no Shift+arrows, no Ctrl+A.

**Store-backed over a store that rejects edits works with no widget change
(Read).** In store-backed mode the field holds no document state, and Quillex's
buffer process already has `read_only?`, refusing a list of mutating actions.
But every keystroke still crosses to the store to be refused, and that list is a
denylist (`buffer_process.ex`, `mutating_action?/1`): a new editing action is
allowed until someone remembers to add it.

**Recommendation: both layers.**

1. `read_only: true` on the field (prototyped). It keeps focus, caret,
   navigation, mouse and keyboard selection, copy and find. One filter at the
   point where input becomes an action:
   - store-backed: `Reducer.read_only_allows?/1`, an **allowlist** applied to
     the result of `input_to_buffer_action/2`;
   - direct: the result of `process_input/2` is dropped if its lines differ
     from the current ones (exact, since the text lives in the widget), and a
     paste request is dropped by name.
2. The base buffer is also `read_only?` in the store. That is the guarantee,
   and it covers actions the host sends by `handle_put({:action, …})`, which
   do not pass the widget's filter.

Measured: typing, Enter, Backspace, Delete, Tab, Shift+Tab, Ctrl+X, Ctrl+V,
Ctrl+Z, Ctrl+Y, Ctrl+S and Ctrl+H are refused; arrows, Shift+arrows, Home/End,
Page Down, Ctrl+A, Ctrl+C, Ctrl+F, F3 and the wheel pass. In a live field, "x",
Backspace and Enter left the text alone while Down then Shift+Right moved the
caret to `{2, 2}` with a one-character selection.

## 5. Performance

5,000 lines, 80 hunks (per hunk: 3 filler rows, 3 line backgrounds, 2 ranges,
2 marks), a 700 × 720 pane, 96-row render buffer. Timings are medians.

Commands:
- `SCENIC_LOCAL_TARGET=glfw mix test test/spike/decorations_perf_test.exs`
- `SCENIC_LOCAL_TARGET=glfw MIX_ENV=test mix run --no-start test/spike/keystroke_interleaved.exs`

**(a) Projection rebuild when decorations change (Measured)**

| | wrap off | word wrap |
|---|---|---|
| `fill` changed | 5.9 ms | 5.2 ms |
| only `line_bg`, `ranges` or `marks` changed | 0 ms (cache key unchanged) | 0 ms |
| for comparison: the rebuild any one-character edit already pays | 6.2 ms | 7.7 ms |
| whole update when new decorations arrive with a new `fill` (content size + projection + redraw of the window) | 33 ms | 30 ms |

Filler does not make the projection slower; it is the same single pass. The
33 ms is mostly the redraw of the drawn window with hatching (next table).

**(b) Per keystroke: new lines, decorations shifted, content size, projection, render diff (Measured, interleaved samples)**

| | decorations absent | present, hatched filler | present, no hatching |
|---|---|---|---|
| a character typed | 10.4 ms (p95 17) | 10.7 ms (p95 17) | 10.5 ms (p95 17) |
| Enter, a line added above all 80 hunks | 15 to 24 ms | 36 ms (p95 44) | 17 ms (p95 26) |
| full redraw of the drawn window, wrap off | 10.3 ms | 13 to 24 ms | 12.7 ms |
| primitives in the graph, wrap off | 303 | 629 | 323 |
| `Decorations.shift_after_edit` alone | | 0.07 ms | |

Timings here are bimodal: the same state measured twice in one run gave 15 and
24 ms for Enter. Read differences under about 6 ms as noise. An earlier
non-interleaved run showed typing 5 ms slower with decorations; interleaving
the samples removed the difference, and a profile showed the same call counts
in both cases.

**(c) Scroll: 1,000 wheel events (Measured)**

| | absent | present, hatched | present, no hatching |
|---|---|---|---|
| wrap off | 1.02 ms per event | 2.28 ms | 1.01 ms |
| word wrap | 1.96 ms per event | 3.61 ms | 1.83 ms |

**Reading the numbers**

- Backgrounds, ranges, marks and plain filler bands are close to free.
- **Hatching is the cost.** The spike draws it as about 50 line primitives per
  filler row, and a Scenic primitive costs about 40 µs to build. It doubles the
  primitive count and accounts for nearly all of every "present" penalty above.
- The baseline is the surprise: **a keystroke in a 5,000-line file costs 10 to
  15 ms before any diff work.** The profile puts most of it in `NimbleOptions`
  validation inside `FontMetrics` width calls, about 8,000 of them per
  keystroke. A live diff has to fit beside that, and this is where to look
  first if it does not.

## 6. Intra-line ranges

Confirmed. Ranges are rectangles under the text, placed by the functions the
search-match rectangles use (`windowed_source_runs`, `segment_source_starts`,
`with_hanging_spaces`, `match_pieces`).

Measured:
- **Tabs:** a range over `bar` in `"\tfoo\tbar baz"` has the same x and the same
  size as a search match over `bar`, and starts 8 columns in (two 4-column tab
  stops).
- **Wrap:** a range over `delta epsilon` across a wrap break is two rectangles,
  one ending row 1 and one starting row 2 at the text's left edge, 7 characters
  wide.
- **Pixels:** in the screenshots the ranges sit under `wrap`/`WRAP` and
  `:old`/`:new` (the latter behind two tabs).

A range's rectangle uses `row_top/2`; a search match is drawn 2 px lower. One
of the two should move so they agree.

## 7. The data shape: confirmed, with amendments

```
%{
  fill:       %{source_line => n},     # DISPLAY rows of filler before that line;
                                       # key line_count + 1 = after the last line
  line_bg:    %{source_line => kind},
  ranges:     %{source_line => [{start, end_exclusive, kind}]},   # 0-based graphemes
  marks:      %{source_line => string},                           # one grapheme
  line_count: n                        # REQUIRED: the document this was computed for
}
```

1. **Add `line_count`** (section 2). Add a revision later if the store gains one.
2. **`kind` should be an open atom resolved through a host-supplied style map**,
   as `highlight_styles` does for token classes, not `:added | :removed |
   :changed` inside the widget. The spike hard-codes the three and eight colour
   keys; that is git vocabulary in a widget meant to know none, and it is where
   the themes plug in.
3. **Say that `fill` is in display rows,** and that it equals source lines only
   with wrap off (1.4).
4. **Marks need their own gutter column,** switched on by a setting rather than
   by the first mark arriving. The spike squeezes the mark into the gutter's
   10 px right padding (`6+`, `11~`); it reads, but it touches the number. A
   data-driven width would move the wrap width when the first change appears.
5. **Publish both panes' decorations in one snapshot** (section 2).

## 8. What I would do differently in production

- Name the row kinds: `{line, :first | :wrap | :fold_summary | :filler}`.
- Shift decorations where the lines are replaced. The spike does it in the
  store-backed snapshot handler only; direct mode does not shift.
- One snapshot for both panes; a named scroll group instead of pids.
- A style map for kinds; a real marks column.
- Draw hatching as one primitive per filler row (Guess: an image fill on the
  rectangle; not tried), or leave filler as a flat band.
- Stop rebuilding the content area more than once per update. `update_render`
  runs fifteen independent "if changed, rebuild" steps and several can fire in
  one update. The spike avoids its own second rebuild with a guard that repeats
  two other steps' conditions, which is fragile; a single "content dirty" flag
  is the proper fix and would speed up the baseline too.
- Size the content from the projection in `State.new`, not from the line count.
- Decide the fold rule (mirror or disable) and the view-restore rule on leaving
  a diff.

**Build on:** `decorations.ex`, the projection and mapping changes in
`renderer.ex` and `reducer.ex`, `read_only_allows?/1`, and the 25 tests.
**Rewrite:** the delivery and scroll-link code in `text_field.ex`, the drawing
in `render_decorations` and the gutter mark, and the colour keys.

## 9. What surprised me

- The fold summary row is not marked in the mapping at all; it is inferred.
- `:filler` is truthy, so `if is_first_of_source` numbered the filler rows.
- A keystroke already costs 10 to 15 ms at 5,000 lines, mostly option
  validation in font measurement.
- Hatching, the smallest visual detail, was the largest cost.
- The follower renders in parallel with the driven field, because the report
  goes out before the render.
- `frame.pin` does not place a field: the host must `translate` it. Two fields
  given different pins drew on top of each other.
- The fresh clone does not build with the default driver target (`cairo-gtk`
  fails to link `take_screenshot`); `SCENIC_LOCAL_TARGET=glfw` is needed.
- Wrap, not filler, is the hard part of alignment.

## 10. Not done

- No run inside Quillex (the spike was not allowed to edit it); the store-backed
  path was exercised through `Reducer.input_to_buffer_action/2` and the pure
  functions, not against a real buffer process.
- The `decoration_source` subscription is implemented but only the put path and
  the shared `apply_decorations/3` are tested.
- Scroll latency was measured without a driver: no GPU time, no frame pacing.
- Mirrored folds, wrap alignment and the scroll group are recommendations, not
  prototypes.
