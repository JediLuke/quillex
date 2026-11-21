# STATE: the baton
shift-count: 184
this-shift: 20261019-073501 (qa): DONE. B-378 FIXED (draft applied, spex 274), C-08 × unicode by MOUSE → B-379 (S4, = B-316) +
  B-380 (S3) both FIXED (spex 275, spex 269 sc.3). Next id B-381, next free spex 276. Nothing in progress.
## Next
0. C-08 leftovers (CHARTERS C-08 last line): quillex `excerpt/2` (`search_pane_model.ex:306`) still counts graphemes minus
   zero-width for a LONG pane row with emoji (S4 lead: write a long `x 👨‍👩‍👧…` line, compare its cut with the same
   visible ASCII, as spex 269 sc.2); fix = `ScenicWidgets.DisplayText.cells/1` (contrib, new: codepoints minus ZWJ/ZW/BOM/
   U+0300-036F; MEASURED this shift: family = 3 boxes, 👍🏽/flag 2, U+FE0F its own box, ZWJ + U+0301 none). Other places
   that measure by `String.length` × 0.6 em may share B-316/379 (grepped, NOT driven): core ones = tree content width
   `side_nav/state.ex:216` (sideways scroll extent), Open picker cut `file_picker/renderer.ex:570`, close prompt wrap
   `confirm_dialog.ex:379`; drive each with an emoji-heavy name first. Then the next pass-2 angle on the core.
1. Full run: half 2 ran shift 183 (LOG); next half 1 ~shift 186, half 2 ~187. 246 alone: 1/1 green (shift 184). 2. Blocked (Q-089 probes: `qa/.runtime/scratch/{type_trace.exs,tf_calltime.exs,focus_probe.sh}`; Q-088: don't re-chase): Q-094 (B-371)/Q-093/092/091/090/089/088 (B-352)/087/086/085/084/083/082/081 (B-332)/080/079 (B-308)/077/076 (B-281)/075 (B-271)/054+030 (double-click caret)/043/029/023 (B-072).
- Search caret rules now (B-375): a search starts from the selection's START (else the caret); Next from the selection's
  END (`>=`); a kept (= match) selection keeps its caret at `selection.end`; Replace leaves the caret after its text.
- The Open picker has NO type-to-filter; `qa view`'s `show_file_picker` stays false while it is up (not its flag).
- Search state lives PER BUFFER (`BufState.search_*`); the bar's query is marked in the buffer under it on every switch
  (`:mark_search`, caret kept) and cleared from the one left (B-358/359). `Quillex.Buffer.fetch(ref).search` reads it.
- **PATHS:** contrib = `…/flx/quillex-qa/scenic-widget-contrib` (an Edit to `…/flx/scenic-widget-contrib`, the USER's, succeeds silently). Background runs + patch drafts: `qa/.runtime/…`, never `/tmp/<other>` (rule 2). Wait: Monitor + `until grep -q`.
- Pane Esc is LAYERED (1st Esc closes the ⚙, 2nd the pane); the scope tree's OPEN state OUTLIVES the pane (spex: detect `mix.exs` rows).
- Exact-buffer asserts: `wait_for_lines/2` on `Quillex.Buffer.fetch(Quillex.Buffer.active())` (02, 05); a spex block is ONE test (break-test scenarios in two runs); drawn `\n` = one text PER LINE (254-256).
- `AppReset.reset!` keeps the FIRST buffer with ITS PATH (only the text is emptied): a spex needing an untitled one Ctrl+Ns. `extract_text_backdrops/0`:
  order NOT stable across a SideNav rebuild; a long tab name is CUT SHORT (spex 204). 900-wide View menu: LOG 202501. Perf + ⚙ (310,137): LOG 003501.
- A step taking `context` MUST return `{:ok, context}` (bare `:ok` raises). `Integration.*` calls count as boundary
  uses: prefer `SemanticHelpers.*` directly. Find-bar count: 06's `match_count/0` (one drawn `n/m` text). Bar toggles `:case_sensitive_toggle`/`:regex_toggle` are registered for click-by-id in REPLACE mode only (spex 266).
- Spex: next free 276 (the per-spex index 176..223 moved to LOG.md, shift 20261018-041501). Raw `screen_bounds`:
  self-registering contrib widgets (IconMenu, TabBar, SearchPane, SideNav `chevron_`/`item_text_`) = WINDOW coords;
  Scenic-compiled component ids (SideNav `row_`, picker `entry_bg_*`, scrollbars, TextField) = LOCAL. Helpers: `RealKeys.taps(key, n, mods)` (press/release pairs, NO gap: races, 236/237), `RealKeys.release/2` (button up with NO move: `Probes.mouse_up/2` sends a move first, 235); a drag HELD through a chord: `Probes.mouse_down` + `RealKeys.chord` + `Probes.send_mouse_move` + `release` (267); tree
  ring `ScriptInspector.extract_focus_ringed_texts/0` (138); band colour `extract_text_backdrops/0` (192); pill fill
  `extract_rrect_fills({w,h,r})` (193); `RealKeys.right_click/2` (194), `drag/5` (195: a press on a DIR row expands
  it); drawn caret `SemanticProbe.dump(:cursor).entry.screen_bounds` (208); match span (207); tab centre
  `screen_centre("tab_bar_<uuid>")` (204). Text x + filled rects before it: `ScriptInspector.extract_text_rects/0` (269).
  Editor pane frame `SemanticHelpers.get_buffer_frame/0`: x = open sidebar width (nav 250, project pane 360), fits the viewport after a reshape (10, 21). PURPLE bg after `qa reset`: `qa fresh` before colour checks. Project
  search's toggles + last query SURVIVE `qa reset`. `Query.text_visible?` = SUBSTRING of ALL text: never a bare digit/letter (B-284).
- **Semantic traps:** `SemanticProbe.ids(..).index` keeps a COLLAPSED folder's child ids (not "drawn": `x in
  ScriptInspector.extract_rendered_text()`); LOCAL bounds → `screen_centre/1` (`{:ok, {x, y}}`; the tree starts at y 62; a hover
  right after `qa reset` is lost: move again); tree label left = centre − width/2 of `item_text_…` (170); rename box name 5 px in.
- **Key-repeat races:** `RealKeys.key` ×N waits 30 ms per press (no race); `RealKeys.hold(key, n, mods)`
  sends press + n repeat events back to back (B-184); `qa` has no hold: `QaDriver.raw({:key, {k, 2, mods}})` (B-221..224). **`qa type '👍🏽'` sends ONE codepoint event per GRAPHEME** (GLFW sends one per codepoint): for
  joined sequences use `qa eval 'for cp <- String.codepoints("👍🏽"), do: QaDriver.raw({:codepoint, {cp, []}})'`;
  spex: `RealKeys.codepoints/1`, `RealKeys.ctrl_click/2`. The View menu stays open after a checkbox and HOLDS the keyboard: Esc.
## Environment notes (more: LOG.md shifts 043501, 230501, 233501, 022501, 035501, 050501 of 10-17)
- Odd file names: write them with python3 (a `qa files` row breaks on `\n`/`\t`); NEVER `open(p,'w').write(open(p).read())` (truncates first).
- `qa fresh` WIPES /tmp/quillex_qa: cropper `qa/.runtime/tools/crop.py`, pixels `python3 -I qa/.runtime/tools/px.py PNG x,y …`, glyph columns `cols.py PNG x0 x1 y0 y1 thresh`, crops in `qa/.runtime/scratch/`.
- `qa format FILE…` ALWAYS with files: a BARE `qa format` formats every loop-changed file in BOTH repos, incl. contrib
  `search_bar/renderer.ex` (not formatter-clean: never format it). Shift 130 did it by mistake, undid it by hand, re-checkpointed.
- Never `cmd &` in run_in_background (port 9977). Contrib = `flx/quillex-qa/…` (not `flx/scenic-widget-contrib`, the USER's). Contrib STRUCT changed: `qa compile` first.
- No clipboard owner: a copy BY THE APP then `qa restart` (B-161). `qa clip-get` ADDS a trailing newline (`echo`): not the app's. Save As backdrop = Cancel. File → dir / unreadable: python3 (restore before `qa reset`).
- `qa reset` turns Word Wrap OFF; the Tab Stops slider (View ▸ (1770,478)) PERSISTS: `qa fresh`. Wrap row = 132 cols at 2000 wide.
- `qa reset` DELETES hand-made files in /tmp/quillex_qa/files. `sleep 0.5` after `qa reset` before typing (text typed at once can be wiped by the reset: looked like data loss, shift 113501). `qa reset` keeps settings (`qa fresh` after slider/zoom checks), deletes `qa bigfile` output,
  closes the tree. `qa compile` exits 1 SILENTLY when Xvfb is down: `qa up` first.
- Tab widths cap at 200 px (= 19 cells at 13 pt): a width-comparing spex needs names ≤ 19 cells or BOTH tabs cap (275). `RealKeys.shift_click/2`; `Probes.click` ×3 = triple-click; clipboard `/tmp/quillex_test_clipboard`; drawn caret: `qa eval 'Quillex.TestHelpers.SemanticHelpers.get_cursor_position()'`.
- Project-search spex: the project is the WHOLE sandboxed cwd (worktree logs + spex sources): token =
  `System.os_time(:microsecond)` (`unique_integer` REPEATS across VMs: 215); wait for "of N" and no "searching" before
  Replace All (it takes the rows on screen); `AppReset.reset_project_root!/0` undoes spex 41's root.
- `qa scroll 0 30 X Y` = wheel UP; `qa text` lists rows OUTSIDE the view (±96). `*.ex.orig`: leave old ones (apply drafts with `patch --no-backup-if-mismatch`). Ctrl+H INSIDE the bar → replacement (by design); Ctrl+Z/Y in the bar undo the doc.
- `qa test`/`qa spex` stop the app. Focus probe: B-037's eval. No cp/mkdir/rm: python3. During a full run: no `qa compile`/`test` (shared `_build`): draft into qa/patches.
  Picker row i at (0.15W+60, 0.15H+107+30i) (spex 101); Ctrl+O, End, Enter opens unicode.txt (B-263). `qa spex A B`: RANDOM order; ordered: `qa spex --seed 0 --trace A B`.
- Keyboard spex: `RealKeys.letter("d", [:ctrl])` (a..z; capitals `[:shift]`), `chord/2` (needs Ctrl/Alt/Meta),
  `shift(:key_left)`, `key(:key_kpenter)` (names: `../scenic_driver_local/lib/from_port.ex`); no `type/1` (Probes.send_text).
  Steps must return `{:ok, context}`. Text-area clicks need dx ≥ ~100 from the buffer frame's x.
- File (1878,18) ▸ New 53 / Open 81 / Save 122 / Save As 150 / Verify 191 / Reload 219 / Close 260 (x 1762); Save As Save
  (1635,990) Cancel (1535,990); Replace? Replace (941,672) Cancel (1057,672). View (1947,17) ▸ File Navigator (1769,53) / Word Wrap (1770,122). `RealKeys.key/2`: `:key_esc`. Save As name box
  text at (0.15W+28+x, 0.85H-79) (spex 122). Files a spex saves under `File.cwd!()` vanish with the sandbox.
- Hostile fixes: unit tests + `qa hostile` replay. Timed races, held drags: LOG 092501. A CLICK on a dir row EXPANDS it (spex 180: Left = collapse). Esc closes BOTH stacked pickers.
  Pane by mouse: Edit (1913,18) ▸ Replace in Project (1789,413) (▸ (17,94) only toggles the replace row of an OPEN pane), then query (192,94), Regex (336,94), replace (155,129), All (337,129), confirm (941,672).
## Baselines (setup, 2026-10-15, origin/main 4231a48 + contrib bc4dc33)
- compile: boundary 289 (main 290: shift 130 left spex 55 one Integration use fewer) / other 2; unit 871/871 (shift 073501: +3 B-378; 060501: +1 B-376; 053501: +3 B-374, +4 B-375; 042501: +2 B-373; 214501: +1 B-353; 003501: +2 B-358; 013501: +1 B-361; 021501: +2 B-363); contrib suite 196/203 (7 old; shift 192501 +4 B-344/345; +1 B-376 since, suite not re-run: search_pane tests 8/8); contrib `matching_brace_test.exs` 7/7 (+1 B-354), contrib `text_field_folding_test.exs` 19/19 (+1 B-355), contrib `text_field_reducer_test.exs` 24/24 (+3 B-227, +1 B-307, +1 B-309), `text_field_cursor_on_screen_test.exs` 3/3 (+1 B-254, +1 B-257), contrib side_nav tests 15/15, contrib `display_text_test.exs` 3/3 (B-338), contrib `tab_bar_overflow_test.exs` 6/6 (+1 B-379), `search_pane_match_band_test.exs` 6/6 (+2 B-380), `text_field_wrapping_test.exs` 9/9 (+3 B-325, +1 B-326); `settings_file_test.exs` 7/7, `test/utils/cli_target_test.exs` 1/1. `qa compile` FAILS on a violation main lacks.
- LAST full run = HALVES (Q-078): half 1 shift 182 (06:25-06:45 10-19) 206/206 green, 1147 s (`head -n 117`: 01..19_*,
  100..199); half 2 shift 183 (06:55-07:28 10-19) 213/219 +1 skipped, 1900 s (`tail -n +118`), red = baseline 60_demo, 82, 89, 94 +
  41 "Skipped…" (B-289) + 246 (WATCH). Next: half 1 ~shift 186, half 2 ~187.
## Known-flaky tests and spex
- WATCH (also 22's B-120; half 1, shift 163): 12 "Escape Closes Replace Bar" (bar still drawn after Esc; 3/3 alone); 136 setup "no result
  counter" (project search of `needle` still "searching…": the worktree's 373 MB `qa/.runtime` is searched, Q-087; 1/1 alone).
- WATCH: 246 "no message said the settings could not be saved" (half 2, shifts 164 AND 183; 1/1 alone shift 184) and 206 "setup: the deletion was never noticed" (half 2, shift 151): 1/1 alone each.
- WATCH: 41 "Results open into one reusable preview tab" red after `--seed 0 41 27` and in a 41 + 174 + 212 run (with "Skipped matches…"; 7/7 alone ×2, shift 013501). 149 red once in a random 3-file run. Spex 24 + 57 are HOST-LOAD sensitive (24: 19.0 ms red then 7.2 ms green, load 7). 58: a logged TextField-init :shutdown error fails it (run 90).
- WATCH: spex 22's B-120 (1.5 s bound, 100k file; red 1 of 4 runs shift 212501, green in `--seed 0` after B-351's). contrib tests 182/189 (shift 122; 7 old: IconMenu ×2, MenuBarSimple ×4, ConfirmDialog "source file calls send_parent_event"). Unit external_file_sync flakes: "clean active buffer reloads" (2×; alone 8/8), "never overwrites a dirty buffer" (shift 234501; 15/15 alone ×3), ":75 undo back to saved" (shift 147, 15/15 alone ×3).
- Flaky in full runs: 11 "Verify File… deleted" (6/6 alone ×3, shift 125), model_conformance, scrollbar Shift+Scroll, 60_demo, 116, 41 "Skipped…" (= B-289, red ALONE 1/4 shift 129), 82 (Esc timing),
  89 sc.2 (order; IconMenu captures keys only, not clicks); 27 sideways = B-187; 27 "scrolls under the wheel" (likely B-279: setup clicks wrong rows; red run 104, 3/3 alone shift 115). 04: order-dep. 23 ClickCursor (order; green alone 111).
