# QA shift log

Append-only, newest last. Each shift adds one entry in this shape:

```
## <shift id> — <charter or bugs>
- kind: qa | feature
- did: …
- found: B-…   fixed: B-…   questions: Q-…
- tests: unit N/N · compile: B boundary / O other warnings · spex: (files) result
- checkpoints: <ids, one per fix> or "none"
```

## setup — 2026-10-15 (interactive session, not a shift)
- kind: setup
- Ported TodoMe's loop (`~/workbench/flx/dateme_todome_dumpme/qa`). Made
  `workbench/flx/quillex-qa/`: worktrees of quillex and contrib on `qa/loop`
  (from origin/main 4231a48 and its contrib pin bc4dc33), and detached
  worktrees of scenic, scenic_driver_local, spex and scenic_mcp_experimental
  at main's pins. Built with `QUILLEX_LOCAL_DEPS=1 SCENIC_LOCAL_TARGET=glfw`.
- One setup change to Quillex itself: `config/test.exs` reads
  `SCENIC_MCP_TEST_PORT` (as the user's main checkout does, uncommitted), so
  the QA instance uses port 9977.
- Harness: `qa/bin/qa` (a bwrap sandbox for everything that runs Quillex
  code; Xvfb `:78`; node `quillex_qa@127.0.0.1`; real-keyboard input and
  modifier-carrying mouse; X screenshots; xclip on the QA display; fixture
  at `/tmp/quillex_qa/files`; two-repo checkpoints) and `qa/bin/cron.sh`
  (flock, pause, back-off, deadline, `--strict-mcp-config`).
- Isolation proven: `qa up` passes 14 checks. Canary files outside the
  sandbox could not be seen, deleted (`File.rm`, `NavigatorOps.delete`) or
  overwritten (`File.write`, `Buffer.save_as`): `:erofs` or not found.
  Found and fixed on the way: the home tmpfs was writable (saves "succeeded"
  then vanished), `--die-with-parent` killed the app when `qa up` exited,
  and a restart race on the port.
- INVENTORY.md built by two read-only agents (app: §1–§11; text editing:
  §T1–§T10). CHARTERS.md: 15 core charters in risk order, 5 peripheral.
- Found while proving the harness: B-001 (emoji drawn as tofu).
- Spex under the sandbox: the first full run hit 12 read-only failures
  (`test/spex/screenshots`, and spex saving into the cwd). Fixed with a
  throwaway overlay for spex and test runs, with screenshots bound through.
  The second run is the baseline in STATE.md. The clipboard trio was checked
  unsandboxed too: it fails there as well (order-dependent), so it isn't the
  sandbox.
- tests: unit 705/705 · compile: 580 boundary / 2 other warnings
  (origin/main; the zero-warnings PRs are not merged) · spex: 194/207,
  1 skipped, 13 failing, 23.5 min.
- checkpoint: setup (both repos; sets refs/qa/baseline).

## 20261015-013501 (shift 1)
- kind: qa
- charter: C-01 (unsaved changes: every way to close a dirty buffer),
  §11 #1, #2, #6 first.
- found: B-002 S1 (prompt's Save wrote the ACTIVE buffer and closed the
  clicked tab unsaved; also closed untitled / failed-save buffers), B-003 S3
  (ConfirmDialog delivered every click twice), B-004 S1 (tab-menu bulk close
  dropped a deleted-on-disk buffer silently), B-005 S3 (Save As caret at the
  start of the prefilled name), B-006 S3 (Ctrl+Tab inserts `\t`), B-007 S3
  (Open picker double-click clicks through, caret lands mid-file), B-008 S4
  (raw `:eacces`). Q-001 (batch prompts lack Save).
- fixed: B-002, B-003, B-004, each test-first or break-tested (seen red for
  the right reason, then green).
- tests: unit 705/705 (one unit assertion inverted for B-004, see its entry)
  · compile 580 / 2 (baseline) · spex 16: 11/11, 12+41+49 with 16: 22/22,
  69: 4/4. Full spex NOT run (due: root scene + ConfirmDialog touched).
- checkpoints: B-003 contrib 6198fd6 (+ quillex 3602ec8, qa notes only);
  B-002 quillex 9fdf3cf (needs B-003); B-004 quillex 26e618d.
- learned: tab × positions shift when a tab goes dirty (` •`), and
  `qa clickables` keeps stale tab ids from closed buffers; re-read before
  every tab click. The icon menu's `:icon_menu` entry is the group origin;
  click `:icon_menu_file` (1877, 17).

## 20261015-015501 (shift 2)
- kind: qa
- work: STATE next-up #1, the overdue full spex run; then B-006 (S3, core)
  while C-02 could only be code-read (the run holds the app's port).
- full spex: 200/211, 1 skipped, 11 failing, 24.0 min. All 11 are in the
  baseline or known-flaky list (11_run "deleted from disk" is the flaky
  one); 04 "Cursor Preservation" and two of the 30_clipboard trio passed.
  Shift 1's root-scene / ConfirmDialog fixes added no failure.
- fixed: B-006 (Ctrl+Tab / Ctrl+Shift+Tab typed `\t`): contrib TextField Tab
  clause now ignores command-modified Tab. Spex 70 new, seen red
  (`["word\t\t"]`) then green; unit 705/705; contrib reducer 9/9; compile
  580/2; replayed by hand.
- checkpoints: B-006 quillex 19cb92a + contrib 3f561ea.
- C-02 (code read, nothing filed): ConfirmDialog takes `d` with any mods as
  the `:discard` button (Replace All, Delete, Quit/Close Without Saving);
  Enter does nothing. Drafts: /tmp/quillex_qa/b009_draft.md, q002_draft.md.
  In-app repro stalled on revealing the project pane's replacement field.
- B-007 note: Scenic sends a requested :cursor_button to the picker and the
  editor at the same moment (view_port.ex:2143-2167), so the editor sees the
  2nd press while overlay_open is still true; the caret move must come from
  something else (release? cursor_pos with a stale text_drag?). Needs an
  experiment: `qa buffers` sel after the dclick, and the editor's state.

## 20261015-023501 (shift 3)
- kind: qa
- charter: C-02 (confirm dialogs and modal keys), from STATE next-up #1.
- reproduced on :78 and fixed **B-009** (S2): Ctrl+D on the close prompt
  closed a dirty tab unsaved; Shift+D on the tree's Delete dialog deleted
  `mixed_endings.txt`. ConfirmDialog's `d` now needs no Ctrl/Alt/Meta/Shift.
  Spex 16 new scenario (red "Ctrl+D must not answer the prompt", then 12/12);
  contrib unit test break-tested; new `test/support/test_helpers/real_keys.ex`
  (real key sequences for spex, exported from Quillex.TestHelpers).
- found and fixed **B-011** (S2, the "typed text vanished" from shift 2):
  Ctrl+Shift+H / Edit ▸ Replace in Project focused a replacement field whose
  row was shut, so typing was lost. SearchPane.State.focus_field(:replace)
  now opens the row. Spex 50 +2 scenarios (red, then 3/3); spex 41 7/7.
- filed **B-013** (S1, blocked on Q-002): Ctrl+W then typing "dog" discards
  the unsaved buffer and types "og" into the next tab (bare `d`). B-010 (S3,
  Delete dialog doesn't name the file), B-012 (S3 triage, nested .gitignore
  ignored by project search). Q-002 written with the revised recommendation.
- tests: unit 705/705; compile 580/2 (baseline); spex 16 12/12, 50 3/3,
  41 7/7. No full run (none of the fixes touched TextField/stores/root/keymap).
- then **B-005** (S3): Save As filename caret now starts after the
  prefilled name (`initial_cursor` in contrib file_picker/renderer.ex).
  Spex 09 new scenario (red `["xuntitled"]`, then 6/6); spex 16 12/12.
  Selecting the stem is Q-003.
- C-02 probes: Enter, Space, y, n on the close prompt do nothing (good).
- checkpoints: B-009 quillex a245135 + contrib dd58c45; B-011 quillex
  d2a3241 + contrib 227dcb1; B-005 quillex 5d09c64 + contrib 7e01204.
- env: `qa clickables` reports file-tree rows and the tree's context menu 62
  px too HIGH (missing the nav's translate); use `item_text_<path>` ids,
  which are right, or read the y off a shot.

## 20261015-025501 (shift 4)
- kind: qa
- charter: C-03 (save, Save As, reload: the disk round trip), STATE next-up
  #3 (no INBOX items, no answered questions; B-010 deferred).
- [T1-S1] does NOT reproduce: clicking into the Save As filename box and
  typing goes to the box, not the document. Save As with `sp ace ü.txt`
  wrote 5 bytes correctly. no_newline / mixed_endings / tabs round-trip
  byte-for-byte (forced real writes). Open refuses invalid_utf8.txt and
  binary.bin with "file is not UTF-8 text".
- filed **B-014** (S1, blocked on Q-004): CRLF lines keep their `\r`; End,
  Right and a click past the end put the caret after it, so `Z` saves as
  `one\rZ\n`; Enter makes LF-only lines. Q-004 proposes normalising on load
  and restoring CRLF on save (changes how mixed files are written).
- found and fixed **B-015** (S3, [T5-S6]): Ctrl+S then typing within 500 ms
  flagged Quillex's own save "changed on disk" (`!` tab, orange bar).
  Snapshot gains `clean_lines`; ExternalFileSync treats disk == clean_lines
  as its own write. Spex 71 (red `external_change: :modified`, then green);
  29 2/2; 09+11 10/12 (11's two baseline failures, same messages as before).
  Real conflicts still flagged (replayed). Checkpoint quillex c87c4b4.
- found and fixed **B-016** (S1): File ▸ Reload from Disk after another
  program made the file binary loaded the raw bytes, dropped the unsaved
  edits, crashed TextField (UnicodeConversionError in Folding.indent) and
  the window vanished. The menu handler now reads with TextFile.read. Spex
  72 (menu clicks; red, then green). Checkpoint quillex 41b1f04.
- filed **B-017** (S2, Q-005): Reload on a dirty buffer discards edits with
  no prompt; `:set_data` skips History.push so Ctrl+Z loses the last key.
- tests: unit 705/705; compile 580/2 (baseline). Full spex: see below.
- env: changing a struct breaks `qa compile` (Mix touches dependents; the
  sandbox source is read-only); run `qa test` first, then compile is green.
- full spex (started 03:07, root scene touched): unfinished at 03:29. 14
  failures so far: the baseline ones + 04 "Word Wrap Scroll" (flaky list) +
  2 NEW unconfirmed: 04 "Line Numbers Toggle", "Word Wrap Toggle" (timing-
  based asserts; never failed before). Next shift runs 04 alone first.
- next: confirm 04; C-03 leftovers (Save As failure silent? overwrite
  unasked?), then B-010 / C-04.
- full run finished 03:31: 203/217, 1 skipped, 14 failing, 24.3 min; same
  14 as above (2 new in 04 still unconfirmed).

## 20261015-033501 (shift 5)
- kind: qa
- charter: priority 1 (shift 4's two "new" 04_view_settings failures), then
  C-03's code suspicions (no INBOX items, no answered questions).
- 04 "Line Numbers Toggle" fails alone too, but it's the spex, not the app:
  a View-menu tick box keeps the menu open, so the 2nd toggle's icon click
  closes the menu and the item click lands in the editor; the asserts were
  `text_visible?("1")`/`("2")` substrings, matched by "Ln 3, Col 19" and the
  open menu's "Text Size 24". Fixed: Escape before/after the toggle; asserts
  on ViewStore + pane `show_line_numbers`. 04 alone 4/4. Checkpoint 57e6f6c.
  Same Escape on toggle_word_wrap made "Word Wrap Scroll" run with wrap ON
  for the first time and fail 2/2 (Ctrl+End → end marker); by hand it
  works at 2000×1200 and 900×600. Edit put back; filed **B-019** (S4 triage).
- found and fixed **B-018** (S2): Ctrl+Shift+S, advertised by the File menu,
  did nothing (commands.ex shortcuts are labels; TextField binds only bare
  Ctrl+S). Root scene `route_input` clause → Save As picker. Spex 73 (red
  "did not open the Save As picker", then green); 14 green. Replayed by
  hand. Checkpoint 5c96a0a.
- filed **B-020** (S2): Save As onto readonly.txt closes the picker, writes
  nothing, says nothing (one-clause fix in the entry; no spex yet).
- filed **B-021** (S1, Q-006): Save As onto existing notes.txt overwrote 496
  bytes with "secret" at once, no prompt. Q-006 recommends a Replace/Cancel
  confirm.
- an agent swept every commands.ex shortcut (code reading, unverified):
  F3 Find Next can't fire; Ctrl+Alt+[ / ] match the wrong key atoms
  (:key_left_bracket vs the driver's :key_leftbrace); keypad +/-/Enter too.
  In STATE next-up #3.
- tests: unit 705/705; compile 580/2 (baseline); spex 04 4/4 alone, 14 and
  73 green. No full run this shift (root scene touched again: due early).
- next: Q answers; B-020 with a spex; reproduce the shortcut-sweep findings.
- late: tried B-020 (one clause: show_status on save_as {:error, _}).
  Works by hand ("Save failed: :eacces"), but no portable spex: the picker
  can't leave cwd, and Enter on a name with `/` silently does nothing.
  Code and spex 74 put back by targeted edit; tree = checkpoint 5c96a0a
  + qa notes. Details in B-020.
- filed **B-022** (S3): F3 does nothing with the find bar open (reproduced).

## 20261015-040501
kind: qa
- charter: C-03 leftovers / B-020 (STATE next-up #2), after the full spex
  run the baton asked for (B-018 had touched the root scene).
- full spex 04:05-04:30: 207/218, 1 skipped, 11 failing, 24.6 min. All 11
  in the baseline / known-flaky lists: no new failures.
- fixed **B-020** (S2): a failed Save As (read-only target) closed the
  picker, wrote nothing, said nothing, AND left the editor unfocused, so the
  next keys vanished. `save_buffer_as` {:error, _} now refocuses the buffer
  pane and shows "Save failed: …". Spex 74 (writes a mode-444 file in the
  spex sandbox's writable cwd; on_exit cleans): red "no failure message",
  then green; 73 green; unit 705/705; compile 580/2 (spex 74 first used
  Buffer.Process and added 2 boundary warnings: switched to Buffer.fetch).
  Replayed by hand on :78. Checkpoint 339945d.
- code-read B-022 (F3 with the find bar open): exact two-clause contrib fix
  written into the entry. Confirmed by code that Ctrl+Alt+[ / ] can't fire
  (driver sends :key_leftbrace, from_port.ex 430/432); not yet by `qa key`.
- next: full spex early (root scene touched); B-022; B-008 wording.

## 20261015-043501
kind: qa
- charter: full spex run (B-020 touched the root scene), then B-022 (C-10).
- full spex 04:35-05:00: 205/219, 1 skipped, 14 failing, 24.7 min. 12 in the
  baseline/flaky lists; two new names, not yet run alone: KeyboardShortcuts
  "Ctrl+N creates a new buffer", ProjectSearch "Skipped matches make Replace
  All reviewable". The run compiled before this shift's edit.
- fixed **B-022** (S3): F3 / Shift+F3 in the find bar (contrib
  search_bar.ex), only while the bar has focus: the bar hears every key, and
  with the document clicked the editor's own F3 answers (unguarded = two
  matches skipped). Spex 75, two scenarios: red with the clauses disabled
  ("caret at {1, 1}"), green after; 52_find_bar green. Not replayed by hand.
- confirmed by code: [T5-S2] regex capture group crash (S1, search.ex ≈242);
  hand repro unfinished (STATE #1). Find bar + document clicked double
  undo/redo, Shift+Enter jump (STATE #2; spex 76 drafted in /tmp). B-008
  patch written into its entry.
- found: none filed (two code-confirmed, unreproduced)   fixed: B-022
- tests: unit 705/705 · compile: 580 boundary / 2 other · spex: 75 + 52
  green; full run above
- checkpoints: B-022 quillex 1569eeb / contrib 790de93
- env notes moved here from STATE (still true):
  - Tab × positions move when a tab goes dirty; `qa clickables` also keeps
    stale ids of closed tabs. Re-read before every tab click.
  - File menu: click `:icon_menu_file` at (1877, 17), not `:icon_menu`;
    ▸ Reload from Disk (1761, 219). Edit (1912, 17); View (1947, 17) ▸ File
    Navigator (1769, 53).
  - Open picker rows (root, x≈390): crlf 585, notes 765, readonly 825,
    tabs 885 (30 px apart). B-007: a double-click moves the caret.
  - Save As: `qa key ctrl+shift+s` (B-018), then `ctrl+a` + `qa type NAME`
    + enter. `qa reset` KEEPS a buffer that Save As gave a path (re-seed then
    shows as an external change): close it by hand first.
  - The QA app's clipboard is xclip on `:78` (`qa clip-set` / `clip-get`). The
    spex use the test config's file clipboard instead.
  - A spex may write into cwd (the spex sandbox overlays the worktree): spex
    74 makes a mode-444 file there for the Save As picker; on_exit cleans up.
    Spex must use public APIs (`Quillex.Buffer.fetch`, not Buffer.Process):
    each private reference adds a boundary warning.

## 20261015-050501
kind: qa
- charter: C-10 (find in a buffer): STATE #1 regex capture group, STATE #2
  find bar + document clicked keys.
- fixed **B-023** (S1, quillex): a regex with a capture group never matched
  (0/0, action rejected) and, once a non-matching grouped query was stored,
  the edit that made it match crashed the buffer process: it came back
  empty, every keystroke lost. `search.ex` matches_in_line took exactly one
  scan tuple; now `[{start, len} | _groups]`. Two unit tests (red with
  FunctionClauseError), spex 51 new scenario (break-tested red, green).
  Project search with `(ne)edle` → 51 matches by hand (same function).
- fixed **B-024** (S2, quillex+contrib): find bar open + document clicked:
  Ctrl+Z / Ctrl+Shift+Z took two steps, Shift+Enter = newline + jump. Two
  causes: the bar's clauses ignored `focused` (guarded now, like B-022's
  F3), and any status message ("Applied undo") re-creates the bar, which
  came up `focused: true` while the root said `keyboard_owner: :buffer`.
  Root now sets keyboard_owner on show/hide search bar; the renderizer
  passes `focused:`; contrib State.new honours it (default true). Spex 76
  (drafted 043501, now in the tree): red, then half-red with the guard only,
  green after both.
- found **B-025** (S3, open): the same rebuild resets the bar's match count
  to 0/0 and draws the regex/case toggles off (search still uses them).
- found: B-023, B-024, B-025   fixed: B-023, B-024
- tests: unit 707/707 · compile 580 boundary / 2 other · spex: 51, 52, 76
  green; 06/50/51/52/53/75 20/20; 18/19/66/69×2 13/14 (19 "Scroll is
  positional…" = already failing in shift 7's full run)
- checkpoints: B-023 quillex b6dc37c; B-024 quillex 6f51a09 / contrib
  4c43896; notes-only at shift end
- env: `qa time` ran slower than wall-clock guesses; trust it, not
  estimates. A full spex run is due first thing next shift.

## 20261015-052501
kind: qa
- charter: STATE #1 full spex run (due after B-024), STATE #2 B-025 (C-10).
- full `qa spex` (pre-B-025 build): 212/221, 1 skip, 9 failing, 24.8 min.
  All 9 on the baseline list (11 modified-on-disk, input_focus scrolls,
  scrollbar_drag Shift+Scroll, side_nav wheel, 30_clipboard ×1, 58-61).
  No regression from B-023/B-024. Shift 7's "new" 23 Ctrl+N and
  project_search Skipped passed: flaky.
- fixed **B-025** (S3, quillex+contrib): a status message re-created the
  find bar at 0/0 with Match Case/Regex drawn off. Renderizer passes
  counts + `search_opts` in creation data; contrib SearchBar.init forwards
  them, State.new takes the counts. Spex 51 new scenario (break-tested:
  red "says 0/0", restored green). Hand repro clean (1/2, `.*` lit).
  Remainder by code: the replacement text is still lost on the rebuild.
- by code: fold keys Ctrl+Alt+[ / ] can't fire (root matches
  :key_left_bracket, driver sends :key_leftbrace), to reproduce next;
  zero-length regex fine (Sublime-like); `qa reset` dirty = harness.
- found: B-026 (S3, fold keys dead; reproduced at shift end, by-code root cause in entry)   fixed: B-025
- tests: unit 707/707 · compile 580 boundary / 2 other · spex 50/51/76 5/5
- checkpoints: B-025 quillex e4c9478 / contrib 39ba22b; notes-only at end

## 20261015-055501
kind: qa
- charter: STATE #1, the B-025 remainder (C-10, find/replace in a buffer),
  then the C-10 focus bugs it led to.
- found + fixed **B-027** (S2, quillex): a status message appearing, AND
  clearing by itself 8 s later, re-created the find bar: the replacement
  being typed was wiped and the fresh bar took the keyboard on its query
  field (query selected), so the next key overwrote the search. The
  renderizer's z-order rebuild now re-creates the bar only when the buffer
  pane is re-created or the zoom changes; otherwise updates it in place.
  Spex 51 new scenario (red first: "reads """; green).
- found + fixed **B-028** (S2, quillex), while writing B-027's spex: with
  the bar open and the document clicked, Ctrl+F / Ctrl+H took the keyboard
  off the document but never gave it to the bar; keys went nowhere (Ctrl+H
  variant: even a click on the document didn't recover; only Esc did).
  `do_show_search_bar` now sends the bar `:focus`; the grow-to-replace
  branch returns `grant_keyboard(…, :search_bar)`. Spex 76 new scenario
  (red first: "query is "two""; green).
- hand checks: B-027 repro replayed (same bar pid, "XYQQR", query "b");
  side pane opened with the bar up: bar still drawn above the document.
- found + fixed **B-029** (S2, quillex), suspected by code then reproduced:
  Ctrl+F from the document over a REPLACE bar: root dropped replace mode
  (frame + input gate shrink), the bar kept drawing the replacement row,
  and a click on it typed into the document. `do_show_search_bar` now sends
  the open bar `:disable_replace_mode`. Spex 76 scenario (red first).
- found **B-030** (S4, contrib): Ctrl+F from the replacement field moves to
  the query without selecting it (typing appends). Open.
- spex hygiene: 53 "Search Highlight Accuracy" failed after 51 (51's B-025
  scenario left Match Case + Regex on; AppReset doesn't reset search_opts).
  51 now turns them off and closes the bar. 53 alone 3/3; 51+52+53 5/5
  (module order not visible in the log, so not proven to be 51→53).
- tests: unit 707/707 (after each fix) · compile 580 boundary / 2 other ·
  spex: 12 find-bar files (06 12 13 14 18 50 51 52 53 66 75 76) 36/37
  after B-028 (53, order, above); 76/52/12 5/5 after B-029. Full run NOT
  done: due next shift (root scene + renderizer touched).
- checkpoints: B-027 quillex be86d3a · B-028 1a431b7 · spex 51 hygiene
  a969576 · B-029 34cd0e3 · notes at shift end

## Shift 20261015-062501
kind: qa
- charter: full spex (due after 055501's root-scene / renderizer changes),
  then B-026 from Next up; code sweep of key names (C-06 groundwork).
- full `qa spex` 06:25-06:50: 207/221, 1 skipped, 14 failing, 25.1 min. All
  baseline or known-flaky: 04 Word Wrap Scroll · 11 ×2 · 23 Ctrl+N · 27 ·
  30 ×3 · 51 · 53 · 58 · 59 · 60 · 61. 51 failed at "undo should report
  itself in the status bar" because 30's "feedback can be disabled" left
  feedback off; 51's cleanup then never ran, so 53 saw Aa .* on (1 match of
  "the" instead of 2). AppReset restores neither setting: STATE Next up #2.
- fixed **B-026** (S3, quillex): Ctrl+Alt+[ / Ctrl+Alt+] matched
  `:key_left_bracket` / `:key_right_bracket`; the driver sends
  `:key_leftbrace` / `:key_rightbrace`. Two atoms in `qlx_root_scene.ex`;
  `RealKeys.chord/2`; spex 77 (red with the old atom, green with the fix).
- found **B-031** (S3, contrib+quillex; reproduced on :78 at shift end)
  by sweeping every `:key_*` atom in lib against the driver: keypad Enter
  (`:key_kpenter`) is handled nowhere in TextField, and Go to Line / file
  finder / icon menu match `:key_kp_enter`; zoom matches `:key_kp_add`.
- B-030: fix options written into the entry (no select-only put exists).
- Q-007: Ctrl+Y redoes in the find bar but does nothing in the document.
- tests: unit 707/707 · compile 580 boundary / 2 other · spex 77 1/1.
- checkpoints: B-026 quillex 0af9250 · notes at shift end.

## Shift 20261015-065501
kind: qa
- charter: B-031 (Next up #1), then Next up #2 (AppReset hygiene).
- fixed **B-031** (S3, contrib+quillex) in two checkpoints. Keypad Enter
  now works in the document (with auto-indent), find bar, Save As name
  box, Open picker, tree open + rename, Go to Line, file finder, icon menu
  rename, popup modal. Also found + fixed: keypad digits were dead in Go
  to Line (`"key_kp_" <> d` vs the driver's `:key_kp4`). TextField renames
  `:key_kpenter` at its door (`normalize_key/1`); the other widgets match
  `key in [:key_enter, :key_kpenter]`. Left: zoom keypad +/- (S4, periph.)
  and `list_selector_dialog` (unused by Quillex). Spex 78 (3 scenarios,
  `RealKeys.key/2`); each half break-tested red.
- spex hygiene: AppReset turns Action Feedback back on (reads first; the
  store only has a toggle). 30+51+53 run: 51 and 53 green, 30 ×3 still
  red (no `/tmp/quillex_test_clipboard`). Search options can't be reset
  through a store (RootScene state): STATE Next up #2.
- found **B-032** (S3, contrib, file tree): rename box ignores Ctrl+A,
  typing appends to the old name. Lead in C-05: tree seen scrolled ~22 px
  sideways (no ▸ on top-level folders), not reproduced.
- tests: unit 707/707 · compile 580 / 2 · spex 78 3/3 · touched areas
  02 09 10 14 19 28 32 33 43 51_open 52_find_bar 69_search_filename: all
  green but 19 "newly opened scrolls" (pre-loop baseline).
- checkpoints: B-031 quillex c1b98ed + contrib b474b5c · B-031 (2/2)
  quillex d394cad + contrib 931ffc2 · AppReset cf7bd23 · notes at end.

## Shift 20261015-071501
kind: qa
- charter: full spex run (due after B-031's TextField door change), then
  B-030 (C-10 leftover, S4) by code while the run went.
- full spex: 212/223, 1 skipped, 11 failing, 25.5 min (07:15-07:41). Every
  failure is on the baseline list; 3 fewer than shift 11 (51 + 53 cascade
  gone, 30 down to ×1, 04 Word Wrap Scroll passed by luck).
- fixed **B-030** (S4, contrib): Ctrl+F inside the find bar now selects
  the query. TextField `process_action(:select_all)` (documented action,
  direct mode ignored it) + the bar puts it after focusing the query.
  Spex 79 (RealKeys), red first on the old code ("bc"), then green.
- filed **Q-008**: find options live only in RootScene, so AppReset can't
  reset them and they are lost on quit; recommend moving them into ViewStore.
- notes: B-032 scope notes (4 contrib files + test + spex); C-10 lead:
  regex replacement writes `$1` literally (by code, unconfirmed).
- tests: unit 707/707 · compile 580 / 2 · spex 79 + 52 + 75: 3/3.
- checkpoints: B-030 quillex 0e40da7 (spex 79 + shift notes) + contrib
  caa81c3 · notes at shift end.

## 20261015-074501
- kind: qa
- charter: B-032 (STATE Next up #1), then C-10 leftovers by hand, then a
  C-05 rename probe.
- fixed **B-032** (S3, contrib, file tree): Ctrl+A in the rename box now
  selects the name (new `rename_anchor`); typing / Backspace / Delete
  replace the selection, Left/Right collapse it, Home/End drop it; the
  selection is painted. Unit +6 (rename_editing_test), spex 33 scenario
  (real keys; red with the clause removed: "old-name.txtfresh.md").
  Checkpoint quillex 9fa008f + contrib 60e0135.
- fixed **B-033** (S3, contrib, find bar): clicking Next / Previous /
  Replace / Replace All blurred the field and the next keys vanished; the
  bar now hands the keyboard back (`focus_fields`). Spex 80 (red first).
  Checkpoint quillex ae0ec3f + contrib e0dc659.
- filed **B-034** (S3, Replace All mouse-only; Ctrl+Alt+Enter → Q-010),
  **B-035** (S3, side pane opening wipes the typed replacement; scope in
  the entry), **Q-009** (regex `$1` / `\1` written literally), and the
  tree rename's ":invalid_name" wording under B-008.
- by hand, fine: Replace one + undo, replace with empty + undo, Esc after
  Replace All, ▾ toggle keeps the replacement, rename onto an existing
  name refused, `../x` and `a/b` names refused.
- tests: unit 713/713 · compile 580 / 2 · spex 33 1/1 · find-bar spex 50
  51 52 53 75 76 79 80: 12/12. No full run (SideNav and SearchBar are not
  shared plumbing); due shift 18, or with B-035 (root scene).
- env: a contrib struct change fails `qa test` too (Mix touches dependent
  contrib files, read-only in the sandbox): `touch` them from outside first.
- baseline record, pre-loop full spex (13 failing; only NEW is yours):
  04 Cursor Preservation · 11 modified on disk · input_focus newly-opened
  scrolls · scrollbar_drag Shift+Scroll · side_nav_scroll wheel ·
  30_clipboard ×3 · folding · 58 · 59 · 60 · 61.
- checkpoints: B-032 9fa008f + 60e0135 · B-033 ae0ec3f + e0dc659 · notes dc397b3
  (+ this line, uncheckpointed).

## Shift 20261015-080501
- kind: qa
- charter: C-05 file tree leftovers by hand (B-035 + its full spex run
  would not fit in one shift). Then B-037, found on the way.
- by hand, fine: a file created from the shell shows in the tree in ~3 s;
  unicode rename (`café ☕ ñ.txt`; emoji draws as a box, B-001); renaming
  `dir with spaces` while its file is open and dirty re-points the tab and
  Ctrl+S writes the new path only.
- fixed **B-036** (S2, contrib, INVENTORY §11 #12): clicking the document
  mid-rename left the rename box holding the keyboard; the keys went into
  the name and Enter renamed the file. Two causes in `side_nav.ex`: the
  right-click menu took focus without `focus_taken` (so root and the
  editor never learned), and `:blur` didn't end a rename. Click-away now
  cancels (Q-011 asks commit vs cancel). Spex 33 scenario (red with the
  old side_nav.ex, green with the fix). Checkpoint quillex 2e8777b +
  contrib 4387c2c.
- fixed **B-037** (S2, quillex root): Esc on the tree's Delete prompt left
  the tree AND the document focused (`hide_nav_delete_prompt` put `:focus`
  directly); Down moved both, Enter typed a newline AND opened the file
  under the tree's invisible cursor. Now `grant_keyboard(:buffer)`. Spex 33
  scenario (red first: "Enter opened …/del-b.txt"). ~10 sibling dialog
  paths with the same direct put are listed in the entry, unchanged.
  Checkpoint quillex feadc75.
- filed **B-038** (S3): Cancel AND Delete on the Delete prompt click
  through to the document (caret jumps), like B-007.
- by hand after the fixes: tree-deleting the open dirty file keeps the
  buffer + edits (warning shown), Ctrl+S writes it back; deleting a
  non-empty folder works (prompt wording is B-010). **Q-011** (rename click-away: commit
  or cancel).
- tests: unit 713/713 · compile 582/2 (582 with B-037 reverted too: any
  rebuild of qlx_root_scene.ex says 582; contrib-only rebuild said 580) ·
  contrib side_nav_state 8/8 · spex 33 green · 10+19+27: 9/12, the
  baseline two plus 19 "Scroll is positional" (passes alone: flaky).
  NO full run: owed first thing next shift (root scene touched).
- env: `qa clickables` tree ids go stale after a folder expands (hit the
  wrong file); spex 33's B-036 scenario opens its file first because the
  earlier delete scenario left a focus desync (B-037).
- checkpoints: B-036 2e8777b + 4387c2c · B-037 feadc75 · notes 83876e1
  (+ this line, uncheckpointed).

## Shift 20261015-083501
- kind: qa
- charter/work: the owed full spex run (B-037 touched the root scene),
  then B-038; C-05 code reading while the run held the app.
- full run 08:35-09:01 (26 min, after B-037): 214/225, 1 skip, 11 failing,
  all baseline; 30 "keyboard copy and paste" is a cascade of 30's known
  "feedback can be disabled" flake (feedback left off); 23 Ctrl+N passed.
- fixed **B-038** (S3, quillex root): Cancel/Delete on the tree's Delete
  prompt also clicked the document (caret jumped). The editor requests
  `:cursor_button` globally; the prompt opener only `:blur`red it, never
  set `{:set_overlay_open, true}` (the picker, Go to Line, finder and tab
  menu do). One put added. Spex 33 scenario: red with the fix removed
  ("the Cancel click reached the document: caret at {4, 1}"), green with
  it; by hand: caret stays {1, 1}, notes.txt kept, the next click and
  typing reach the document (gate lifted). 7 sibling openers listed in
  the entry, unchanged (none set the gate).
- filed **B-039** (S1, triage, quillex): drag-moving two same-named files
  (twins/left + twins/right) onto one folder: `validate_moves` checks only
  pre-existing destinations, so the second `File.rename` overwrites the
  first. From code; unit test drafted in /tmp/quillex_qa; not driven.
- tests: unit 713/713 · compile 582/2 (root-scene baseline) · spex 33 green.
- checkpoints: B-038 quillex 0fe8f7d (contrib unchanged) · notes after it.

## interactive session after shift 16 (2026-10-15, not a shift)
- The user reviewed shifts 1-16 with an interactive session and answered
  all 11 questions (QUESTIONS.md `ANSWER:` lines; order in STATE Next up).
- Rules changed (PROMPT §2, §6): at most two shifts per charter in pass 1,
  then `explored` with leads filed; an unexplored charter (item 6) before
  core S3s (item 7); mouse as much as keyboard, said in each LOG entry;
  full spex every 4 shifts, sooner only for TextField/store/keymap fixes
  (at most once per 2 shifts), not for a root-scene change alone. C-05 and
  C-10 set to `explored`.
- Harness: `qa clickables` rewritten on the viewport's input lists (was
  scenic_mcp's semantic table: own translate only, entries never deleted);
  `qa reset` discards every buffer for one clean "untitled"; `qa compile`
  and the overlay now cover the contrib worktree too (Mix's File.touch! on
  dependents of a changed struct failed read-only).
- Unexplained, for a later look: `qa compile` reports 582 boundary
  warnings (setup baseline 580); shift 080501 found 582 with B-037
  reverted too, so it is not that fix. Treat 582 as the baseline.

## Shift 20261015-195501
- kind: qa
- charter/work: B-039 (S1, Next up #1); U-001 arrived mid-shift (priority
  1); then Q-006 → B-021 (S1); C-05 leads by mouse; Q-011 → Resolved.
- **B-039** fixed (S1, quillex): reproduced BY MOUSE (expand twins, click
  left, Ctrl+click right, drag onto many/): "left twin" gone, status
  "Moved 2 entries", and the open left-twin buffer repointed at
  many/same_name.txt (= "right twin" on disk). `validate_moves` now
  refuses duplicate destinations; "Move failed: two selected entries are
  both named …". Unit test (red → green) + spex 81 (drag through the
  viewport; break-test red). Hand replay: both files intact.
- **U-001** applied: spex 33's B-036 scenario read
  `BufferManager.get_state()`; now `Quillex.Buffer.fetch(root_state()
  .active_buf)` → `snapshot.ref.path`. `qa compile` 290 (main 290) / 2.
- **B-021** fixed (S1, quillex, Q-006): Save As onto another existing file
  asks "<name> already exists. Replace it?" (Replace / Cancel; Esc and
  Cancel go back to the picker in that folder with the name kept; own file
  saves without asking). Enter on it does nothing until Q-002's default-
  button work. Spex 82 (break-test red); spex 74 now clicks Replace first.
  By hand: keyboard (Ctrl+Shift+S, Enter, Esc) and mouse (Replace click).
- filed **B-040** (S4, contrib): Ctrl+click on an open directory also
  collapses it. **B-041** (S3, quillex): with the tree's Delete prompt up,
  tab clicks switch the buffer behind it and the File menu opens under the
  scrim (`qa clickables` shows them uncovered). Both by mouse.
- checked by mouse, fine: dir + inner file dragged together (moves the dir
  once); deleting a selection holding the open clean file keeps the buffer
  (`:deleted`) and Ctrl+W on it asks.
- tests: unit 714/714 · compile 290/2 · spex 81, 33(+81), 82, 73+74+82
  green; 09+16+73+74+82 had 2 order-only failures (09 leaves a file buffer
  active), fixed in 82 (Ctrl+N), 74 passes after 73 as in the full run.
- probe (B-040): `r = :sys.get_state(Process.whereis(Quillex.RootScene));
  {:ok, c} = Scenic.Scene.child(r, :file_nav); s = :sys.get_state(hd(c))
  .assigns.state; {s.selected_ids, s.expanded}` via `qa eval`.
- checkpoints (quillex; contrib unchanged 4387c2c): B-039 deca1ef ·
  U-001 0368e7e · B-021 2fe2419 · notes after it.

## Shift 20261015-202501
- kind: qa
- charter/work: answered questions (priority 4): Q-002 → B-013 (S1), then
  Q-003 → B-005; B-021 step 6 (STATE Next #3) checked.
- **B-013** fixed (S1, contrib+quillex, Q-002's answer): ConfirmDialog has
  no letter keys any more (`s`/`d` clauses gone); optional `:default`
  (validated) is fired by Enter / keypad Enter (no Ctrl/Alt/Meta/Shift)
  and drawn with a ring. Quillex: `default: :save` on the single-file
  close prompt, `:cancel` on quit, batch close, tree Delete, project
  Replace All, Save as Default, Save As Replace?. 13 spex sites +
  integration.ex answered with a bare `d`: now click the named button.
  Spex 16 + "type dog after Ctrl+W" (break-test red, restored), "press S"
  → Enter; spex 82 + Enter on Replace? = Cancel. By hand (keyboard + MOUSE
  route to the tree Delete prompt): `dog` keeps the prompt and the draft;
  Enter on Delete cancels, file kept, ring visible on Save / Cancel.
- **B-021 step 6** checked BY MOUSE, fine: × on an inactive dirty untitled
  tab → Enter (Save) → picker → existing name → Replace? → click Replace
  writes THAT buffer; the other is untouched.
- **B-005 / Q-003** fixed (contrib): Save As selects the stem
  (`notes` of `notes.txt`; all of an extensionless name). TextField
  `initial_selection` gains a `{anchor, head}` form (`:all` unchanged).
  Reducer unit test; spex 09 B-005 scenario rewritten (break-test red
  `["untitled-2x"]`, restored). By hand: `probe_q3` highlighted, "m" +
  Enter wrote m.txt.
- filed **B-042** (S3, quillex): Save As on a clean, empty untitled buffer
  keeps the tab label "untitled" until the next keystroke (fine when the
  buffer has text, and with two tabs).
- tests: unit 714/714 · compile 290/2 · contrib confirm_dialog 9/10 (known
  send_parent_event path failure) · reducer 10/10 · spex 16 12/12 ·
  33+49+69+82 7/7 · 09 6/6 · 73+74+82 3/3.
- checkpoints: B-013 contrib 7f447d9 + quillex 45ce94e, spex 82 quillex
  75a1951 · B-005/Q-003 contrib a2b1064 + quillex 87836b1 · notes after.

## Shift 20261015-204501
- kind: qa
- charter/work: answered questions (priority 4), one checkpoint each:
  Q-004 → B-014 (S1), Q-005 → B-017 (S2), Q-007 (Ctrl+Y), Q-010 → B-034.
- **B-014** fixed (S1, quillex): `TextFile.split/1` (splits on `\r\n` and
  `\n`, reports the FIRST ending) / `join/2`; `BufState.line_ending`,
  `Snapshot.line_ending`, reducer `{:set_line_ending, e}`; every
  load/save/reload/compare site uses them (supervisor, FileAPI, Buffer API,
  buffer_process, external_file_sync, root reload). Mixed files normalise to
  the first ending on save (as Q-004 approved). Spex 83 (keyboard End/Enter,
  MOUSE click past the end, pure CRLF + LF byte-for-byte); unit split/join.
  By hand: picker double-click (mouse) → End/click → `oneZQ^M$`, `new^M$`.
- **B-017** fixed (S2, quillex): reducer `{:revert_to_disk, lines}`
  (History.push first); File ▸ Reload (MOUSE, menu) and FileAPI.reload use
  it; dirty reload status "Reloaded X from disk; Ctrl+Z restores your
  edits". Spex 84 (break-test red with B-017's `"undef tabbed():"`).
- **Q-007** done (contrib+quillex): TextField Ctrl+Y → `:redo`; Commands
  `also: ["Mod+Y"]` prints a second Help line. Spex 85; unit tests.
- **B-034** fixed (S3, contrib+quillex): search bar Ctrl+Alt+Enter / KP
  Enter = Replace All while focused in replace mode; tooltip says so; Help
  lists it (menu-less `:replace_all`). Spex 86 (both fields, both Enters).
- **B-044** found + fixed (S1, quillex): pasting CRLF text left `\r` in
  each line (B-014 by the clipboard route). `Editing.insert_multi_line_text`
  splits on `\r\n` and `\n`. Unit test written first (red, then green);
  by hand pasted into crlf.txt → pure CRLF on disk. No spex (clipboard).
- filed **B-043** (S4, Help, peripheral): a heading split from its rows
  across the Keyboard Shortcuts columns. Asked **Q-012**: undo is per
  keystroke (100-keystroke cap); recommend Sublime-style typed-run groups.
- tests: unit 717/717 · compile 290/2 · contrib reducer 10/10 · spex
  09+29+71+72+82+83 12/12 · 29+72+83+84 5/5 · 05+85 8/8 ·
  50+51+79+80+86 7/7. Every new spex break-tested (red for the right
  reason, restored by targeted edit).
- checkpoints: B-014 quillex 393ec3a · B-017 quillex 9d564a0 · Q-007
  quillex e97f24b + contrib 59fa4a0 · B-034 quillex 8f26fbd + contrib
  ae303d8 · B-044 quillex a7af2ed (with the shift's notes).

## Shift 20261015-211501
- kind: qa
- charter/work: scheduled full spex run (priority 1 check) + answered
  question Q-009 (priority 4), read during the run.
- **Full run** 21:17-21:43: 215/231, 1 skip, 15 failing, 26.8 min. Baseline
  failures as in shift 16 plus known-flaky 04/19. NEW: 14 "Ctrl+N creates
  a new buffer", 41 "Skipped matches make Replace All reviewable" (green
  alone, with 12 and the Q-009 code), 82, 83, 84 (loop spex, green alone
  last shift: suspect order). Not triaged yet (STATE Next up #2).
- **Q-009** core: `Search.replacer/4` (regex on: `$n`, `\n`, `$0`, `$$`;
  off: literal), captures from `Regex.run(…, offset:)` at the match in its
  own line, all replacement texts computed before splicing. Buffer
  Replace/Replace All/`replace_matches/4`; reducer + buffer_process
  4-tuple `:replace_matches`; Project.replace_all (disk) and
  replace_matches (disk + open buffers); store passes `{query, opts}`.
  Contrib search bar publishes `:regex_toggle` / `:case_sensitive_toggle`
  semantic elements (replace mode). Unit: search_test 6, project 2.
  Spex 87 failed first (by hand: Ctrl+H seeds the query, the toggle
  click drops its selection, typing appended → filed **B-045** S4); with
  Ctrl+A first it passes, and goes red with the expansion disabled.
- filed **Q-013** (find bar has no keyboard route to Match Case / Regex;
  recommend Alt+C / Alt+R, swallow the X11 codepoint).
- **B-042** root cause found by reading (tab diff ignores names); outline
  in the entry.
- tests: compile 290/2 · unit 727/727 · spex 12+41 green alone · 87+51
  green. Mouse: regex toggle clicked by hand and by spex.
- checkpoints: Q-009 quillex 5bcc121 + contrib bbd0022 · spex 87 + B-045
  quillex 98ab262.

## Shift 20261015-215501
- kind: qa
- charter/work: priority 1, triage of shift 20's NEW full-run failures
  (14, 82, 83, 84), each run in suite order first.
- **82/83/84:** `qa spex 81 82 83 84` → 1/4: typing lost after 81. Found
  **B-046** (S3, quillex, fixed): closing the file navigator by any route
  but a click on it (View ▸ File Navigator by MOUSE, drag shut, the store,
  hence AppReset) left `keyboard_owner: :side_pane`; keys went nowhere.
  Repro by hand (mouse: View menu, tree row click). Fix in the root
  scene's `:radix_view` handler. Spex 88 (mouse menu + row click, real
  keys), red "typing went nowhere: [\"\"]", green after; 10+81..84+88 9/9.
- **14:** 13+14 → 8/9 (fails after 13, green alone). Not reproduced by
  hand (Ctrl+N works after a hand replay of 13 + 14's setup). On the way
  found **B-047** (S3, open): clicking the Open picker's backdrop over a
  tab (spex 13 does, at (20,20)) also switches to that tab. Root cause
  read: TabBar's non-positional `request_input` (contrib tab_bar.ex:106),
  same as B-041. A temporary print in 14 (removed) showed a clean state
  at Ctrl+N and made 13+14 pass: a spex timing race, not a modal; by hand
  Ctrl+N straight after File ▸ Close works 3/3 (STATE Next up #1).
- **B-048** (S3, contrib, fixed): a click below the last line put the
  caret at column 1 (X measured against the empty row under the text);
  `State.click_to_cursor` clamps the row first. Spex 23's scenario
  asserted only `{2, _col}`: tightened to `{2, 5}` / `["alpha","beta!"]`
  (red "got {2, 1}", green after). Mouse throughout.
- tests: compile 290/2 · unit 727/727 · contrib reducer 10/10 · spex
  10+81+82+83+84+88 9/9 · 23+56+44 7/7 · 14 alone 5/5 · 13+14 8/9
  (9/9 with the diagnostic).
- checkpoints: B-046 quillex edf2ab6 · B-048 quillex 9d816f1 + contrib
  22b3ebc · shift notes (this entry).

## Shift 20261015-221501
- kind: qa
- charter/work: STATE Next up #1-#2 (spex 14 race; B-047 + B-041), #3
  (B-042), then C-04 project search/replace pass 1 (shift 1 of 2).
- **B-047** (S3, fixed, contrib+quillex): TabBar requested `:cursor_button`
  non-positionally, so it heard clicks under every modal. Now its
  background rect is hit-tested (`input: :cursor_button`), presses that
  start a drag capture the button until release, and right-click is a
  new `{:tab_right_clicked, id, point}` event, replacing the root's
  `:tab_strip_hit` rect (re-appended above the bar each render, it would
  have shadowed it). Spex 89 (mouse: backdrop click over a tab): red with
  the old `request_input` ("active is \"behind.txt\""), green after. By
  hand (mouse): backdrop, tab click, ×, right-click menu, drag released
  off the bar then typing. **B-041**: tab part fixed by the same change
  (tab bar now "covered by :nav_delete_prompt_overlay"); icon menus left.
- **Spex 14** "Ctrl+N" after 13: green now (13+14+69+89 14/14). 13's
  backdrop click had been switching tabs (B-047). Next-up #1 closed.
- **B-042** (S3, fixed, quillex): `needs_tab_bar_recreation?/2` compares
  names too. Spex 90 (real Ctrl+Shift+S): red "the tab still reads
  [\"untitled\"]", green after; by hand the tab renames at once.
- **C-04** (all mouse): Find in Project 51/7 files; literal `needle.needle`
  1 of 1; invalid regex message overflows the status line into the
  buttons and past the pane (**B-049**, S4, open, contrib). Replace All
  with alpha.txt open + dirty: buffer replaced in place, user edit kept,
  file untouched; unopened files right on disk; one Ctrl+Z undoes it. The
  caret jumped: **B-050** (S3, fixed): the prompt's button click reached
  the document (B-038's sibling: opener never set the overlay gate). Spex
  91: red without the gate ("caret at {3, 6}"), green with it.
- tests: compile 290/2 · unit 727/727 · contrib tab_bar 5/5 · spex
  13+14+69+89 14/14 · 04tab+34+38+52+70 11/11 · 90+73+82+09 9/9 ·
  41+50+91 11/11. No full run (due shift 24).
- checkpoints: B-047 quillex f71f200 + contrib 7088d0b · B-042 quillex
  9366780 · B-050 quillex e51f9c8 · shift notes (this entry).

## Shift 20261015-224501
kind: qa
- Charter/work: Q-008 (answered: find options into ViewStore), then C-04
  project search & replace, pass-1 shift 2 of 2 → explored.
- **Q-008** done: ViewStore `search_opts` + `set_search_opts/1` +
  `reset_search_opts/0` (not in the settings file); the bar's toggle
  casts to the store, RootScene mirrors it from the snapshot (`@view_keys`)
  and re-runs an open bar's search when it changes; AppReset
  `reset_display!` resets them. Spex 92 (Regex on, bar closed, AppReset,
  replace `a.c` → `X` in `abc a.c`): red before (`["X X"]`), green after;
  view_store_test +1; 51+87+92 3/3. By hand (mouse): toggles re-run the
  live search, Regex survives close/reopen.
- **C-04** keyboard: Ctrl+Shift+F / Ctrl+Shift+H work; no key reaches a
  result (**B-051**, S3, Q-014: F4/Shift+F4 recommended). Mouse: replace-
  mode rows hid deep matches (**B-052**, S3, fixed: contrib renderizer
  `fit_match/3`, spex 93, break-tested); counter `2 of 4` / `5 of 4` with a
  filename hit (**B-053**, S4, fixed: model `navigable?: false` + contrib
  counter filter, spex 94, break-tested `3 of 309`). Two quick row-Replace
  clicks: list shifted, 2nd click hit alpha.txt's per-file Replace →
  whole file rewritten on disk, no prompt, no undo (**B-054**, S2,
  Q-015). Empty replacement and regex `$2-$1` right on disk.
- tests: compile 290/2 · unit 728/728 · contrib search_option_spacing
  2/2 · spex 51+87+92 3/3 · 41+63+64+93+94 11/11. No full run (due 24).
- checkpoints: Q-008 quillex 09d9057 · B-052 contrib e14b230 + quillex
  9168706 · B-053 quillex c104655 + contrib 6143cb2 · shift notes quillex 42ea142.

## Shift 20261015-230501
kind: qa
- Charter/work: scheduled full `qa spex` run (shift 24); C-06 keyboard
  routing pass-1 shift 1 (code read while the suite held the port, then
  hand repro).
- **Full run** (shift 24, 23:05-23:32): 225/239, 1 skip, 14 failing,
  27.4 min. 11 baseline failures as in shift 20 (41 passed this time).
  NEW: 14 Ctrl+N (no 2nd tab), 82 "Esc did not return to the picker", 90
  `refute buf.ref.dirty?` — rerun alone next; 82 starts with Ctrl+N.
- **C-06** by code: the root's `dispatch_to_active_buffer` guard
  (`qlx_root_scene.ex` ≈849) gates Ctrl+Home/End, PgUp/PgDn, Ctrl+D on
  what is on SCREEN (`show_search_bar`), never on `keyboard_owner`:
  **B-055** (S3, find bar open + document clicked: PgUp/PgDn/Ctrl+D dead,
  Ctrl+Home/End fall to TextField's End/Home = current line) and **B-056**
  (S1, [T2-S6]: SearchPane only `request_input`s `:key`, so Ctrl+D typed
  in the project pane deletes a document line). B-056 reproduced by hand on :78 (`one/two/three`, Ctrl+Shift+F,
  `needle`, Ctrl+D → `two/three`; Ctrl+End → document caret {2,6}).
  Spex 95 written (both scenarios). Fix (one line, in STATE) not applied: no
  time left after the full run. No mouse work this shift (keyboard only).
- tests: compile 290/2 (spex 95 compiles; not run). No unit run (only a
  spex file changed).
- checkpoints: shift notes quillex 48722db (holds spex 95, red, awaiting
  the B-055/B-056 guard fix; the notes' own last edit is after it).
- Environment notes moved out of STATE:
  - Picker rows (Ctrl+O): crlf.txt (390,585), tabs.txt (390,885); Reload (1762,219).
  - Semantic index keeps a closed component's ids (stale tree `item_text_*`):
    spex check open/closed with `Query.text_visible?` (spex 88).
  - TabBar (221501): clicks hit-tested; right-click = `{:tab_right_clicked,…}`.
  - contrib confirm_dialog_test "send_parent_event" fails via `qa test ../…`;
    a full `qa spex` compiles once at start (later edits don't reach it).
  - ConfirmDialogs (since 202501): Enter = `:default` (ring drawn), Esc =
    cancel, NO letters. Spex answer with `click_element("<id>_btn_discard")`.
  - Buffers never hold a line-ending `\r` (`TextFile.split/join`, `line_ending`).

## Shift 20261015-233501
kind: qa
- charter/work: STATE In progress (B-055 + B-056 fix), STATE Next up #3
  (new full-run failures 14 / 82 / 90), C-06 pass-1 shift 2 (hands-on,
  keyboard only; no mouse probes this shift except tab/row clicks).
- **B-055 (S3) + B-056 (S1) FIXED** (quillex): `dispatch_to_active_buffer/2`
  gates on `state.keyboard_owner != :buffer` instead of `show_search_bar`.
  Spex 95 red before (`Ctrl+End: caret at {1, 6}`), green after.
  76+14+17+88+33 13/14 (14 Ctrl+N red: see B-057, not this fix). By hand:
  find bar + document clicked: Ctrl+End/PageDown/Ctrl+D/Ctrl+Home work;
  project pane typing + Ctrl+D: document untouched; tree row focused +
  Ctrl+D / Ctrl+End: document untouched.
- **B-057 (S4, spex honesty) FIXED**: spex 14's Ctrl+N failure = order
  inside 14 (Ctrl+D spex leaves the buffer dirty → Ctrl+W on the last
  buffer raises the Unsaved prompt and leaves it → Ctrl+N into the
  modal). Helper presses Escape first. Break-tested (forced order: 5/5
  with, 3/5 without, full-run message).
- **B-058 (S4, spex honesty) FIXED**: spex 90's GIVEN failed because
  `AppReset.reset!` empties the kept buffer, leaving it dirty. Local
  `fresh_untitled_buffer!/0` (Quillex.Buffer.new + discard others).
  Break-tested; 73+82+90 3/3. 82 green 2/2 (unconfirmed full-run flake).
- **C-06 hands-on**: [T2-S1] on 6 lines 3/3 right. On a 100k-line file:
  **B-059 (S1, open)**: `xyz` typed at the end of line 100000 then
  Ctrl+Home → arrives seconds later at the END OF LINE 1 (queued Up/End/
  inserts overtaken by the root's direct call). **B-060 (S2, open)**:
  1st key 153 ms, 4 fast keys 6.5 s to reach the buffer. [T2-S9] (type,
  click the other tab at once): no misroute. C-06 → explored.
- **B-060 FIXED (contrib)** in the last 15 min: TextField scene mailbox
  22-26 deep during a burst, stack in `MatchingBrace.find/2`, which
  tokenised the whole document every render. Early return when no brace
  is beside the caret. Unit test red (`String.graphemes(:never_read)`),
  green after. 4 fast keys on 100k lines: 6527 → 294 ms. B-059 still
  reproduces (structural race).
- tests: format ok; compile 290/2 (exit 0); unit 728/728 (after B-060);
  contrib text_field 6/6 + reducer/folding/wrapping 25/25; spex 95 1/1,
  14 5/5, 90 1/1, 73+82+90 3/3, 37 5/5. Full run due next shift (TextField).
- checkpoints: B-055+B-056 quillex 9fe7be9 (guard only vs 48722db);
  B-057 quillex 04a180d (spex 14 helper); B-058 quillex c3b2c9c (spex 90);
  B-060 contrib 977277d (fix + test alone; quillex 71b8606 = notes only);
  shift notes: the final checkpoint after this entry.

## Shift 20261016-000501
kind: qa
- charter/work: STATE Next up #1 (full spex run, due after B-060's
  TextField fix) + #2 (B-059, S1): code traced and fixed while the run
  held the port.
- **Full run** (00:05-00:33, code before this shift's edits): 230/240,
  1 skip, 10 failing, 27.6 min. All on the baseline list, plus 82 (Save As
  replace prompt) for the 2nd full run running: green alone, so an order
  bug in the spex is likely. 11 deleted and 30 copy/paste passed this time.
- **B-059 (S1)**: root cause confirmed: the root's `dispatch_to_active_buffer`
  did a synchronous `call_buffer`, overtaking keys still queued in the
  TextField → PaneStore cast path. Fix: `put_child(:buffer_pane,
  {:action, a})` (TextField's `handle_put` forwards in order) + named
  `{:select_to, :doc_start | :doc_end}` for Ctrl+Shift+Home/End. Spex 96
  (100k-line file, RealKeys): green with the fix, red with the sync call
  put back (`"qui"` on the last line, `"llex"` prefixed to line 1).
  Unit: 2 new reducer tests green; 2 OLD tests
  (`escape_clears_selection_test.exs` :97 :122, fake scene map) fail with
  the fix (`put_child/3` FunctionClauseError). Out of time: the dispatch
  edit is reverted and saved as `qa/patches/B-059-root-dispatch-through-pane.diff`;
  the named targets and spex 96 stay (96 red until the patch lands).
  Also seen: 96 then 95 in one run → 95 scenario 1 red (`{1, 1}`); 95
  alone green.
- C-07 code read only (CHARTERS C-07): [T3-S1] and [T4-S1] mechanisms
  hold in code; nothing filed until reproduced.
- No mouse work this shift (full run held the app).
- tests: format ok; compile 290/2 (exit 0); unit 730/730 (after revert);
  spex 96 1/1 with fix, 0/1 without; 95 1/1 alone; 96+95 1/2.
- checkpoints: quillex 1d4bec9 (named targets + 2 unit tests + spex 96 +
  notes; patch NOT applied); final notes checkpoint after this entry.

## Shift 20261016-004501
kind: qa
- charter/work: STATE In progress (B-059, S1) finished; then C-07 pass 1
  (shift 1 of 2): [T3-S1] and [T4-S1] reproduced by hand and fixed.
- **B-059 (S1) fixed**: patch applied; the 2 escape unit tests now use a
  real `%Scenic.Scene{}` with the test process as the `:buffer_pane` child
  (`assert_receive` the put, forward it; `refute_received` in the no-op
  cases). Break-test red → restored green. 95 red again in the 96→95
  order: the pane was still drawing 96's 100k-line file (even 95's setup
  click unprocessed). 96 now waits for the drawn caret to equal the
  buffer's before ending; 96→95 then 2/2. Hand replay right.
- **B-061 (S1) found + fixed**: Enter over a selection kept the text and
  the selection; the next key replaced the stale range on another line
  (also Ctrl+Backspace / Ctrl+Delete). Found by MOUSE (double-click).
  Spex 97 (mouse + keyboard scenarios), 7 unit tests.
- **B-062 (S2) found + fixed**: Ctrl+Backspace / Ctrl+Left at end of
  line skipped a 1-char last word (clamp to max_col, not max_col + 1).
  Spex 15 +2 scenarios (RealKeys), 3 unit tests.
- **B-063 (S2) found, open**: Tab over a multi-line selection deletes the
  lines; Shift+Tab unindents only the caret line, stale selection end
  (README promises indent/unindent). Q-016 raised (Enter with the caret in
  the indent).
- mouse this shift: double-click word selection (B-061 repro and spex 97).
- tests: format ok; compile 290/2 (exit 0); unit 740/740; spex 96, 95,
  69 escape, 17, 14, 15, 97, 04 tab handling, 40: all green (95 red once
  before 96's drain wait, see above).
- checkpoints: quillex 7b80ddb (B-059), eb7dea5 (B-062), 80f78f4
  (B-061); final notes checkpoint after this entry.

## Shift 20261016-010501
- kind: qa
- work: Q-001 (answered, never started): slice 1, filed as B-064. Took it
  ahead of C-07 shift 2 (answered questions outrank charters).
- **B-064 (S3) fixed**: the close prompt's Save on an untitled buffer opened
  Save As and then left the tab open after the write. Now
  `close_after_save_as` (root state) closes it once the write lands. Picker
  cancel/Esc/backdrop, a failed write, or Replace? ▸ Cancel then Esc keep
  it open, and a later Save As doesn't close it. Spex 100 (2 scenarios;
  both proven red).
- **B-065 (S2) found + fixed (contrib)**: every press reached the
  Open/Save As picker twice (backdrop `input:` plus `request_input`), so
  one click was a double-click. A click on a file in Save As opened it and
  dropped the save; a double-clicked folder opened the file under the
  pointer inside it. Found by mouse while replaying B-064; proven with
  `:erlang.trace` on the picker pid via `qa eval`. Spex 101 (proven red).
- Q-017 raised: in Save As, should a click on a file fill in the name
  and a double-click save onto it (via Replace?)? Today a double-click opens it.
- Audit: ConfirmDialog/PopupModal request only :key (fine). Root's Go to
  Line buttons mix input:+request_input but behave (Go, End of file
  checked by mouse, no errors).
- mouse this shift: tab ×, close-prompt Save/Replace buttons, picker rows
  (click/dclick), Up/Cancel buttons, backdrop, Go to Line buttons.
- tests: format ok; compile 290/2; unit 740/740; spex 100+16+82 14/14;
  51+73+74+82+89+90+100+101 9/9.
- **B-066 (S3) found + fixed** (C-07 probe, keyboard): a tab was not a
  word break; Ctrl+Backspace at the end of `foo<TAB>bar` emptied the line.
  `blank?/1` in buffer_utils.ex; +4 unit (red first), spex 15 +1 scenario
  (real Tab key; proven red). Q-018 raised: should punctuation break words
  (Sublime's three classes)?
- tests after B-066: compile 290/2; unit 744/744; spex 15 4/4.
- checkpoints: quillex 7575d4b (B-064); quillex 1c32c3c + contrib cee0faa
  (B-065); quillex 56bdc7b (B-066); final notes checkpoint after this entry.
- moved out of STATE.md (find bar / project pane notes, verbatim):
  - Find-bar Match Case / Regex outlive the bar but AppReset now resets
    them (Q-008, `ViewStore.reset_search_opts`). The PROJECT pane's
    toggles live in ProjectSearchStore and are NOT reset: turn them off.
    In replace mode the find-bar toggles are `click_element("regex_toggle")` / `"case_sensitive_toggle"`;
    the click drops the seeded query's selection (B-045): Ctrl+A first.
  - Find bar: query (1650,66), regex (1795,66), ▾ (1528,66), → (1926,66),
    replacement (1700,104), Replace (1926,104), All (1962,104); spex 79/80/86.
  - Project pane: Edit ▸ Replace in Project (1789,413) or Ctrl+Shift+H →
    keys in replacement (Shift+Tab to query); query (192,94), regex (336,94),
    All (337,129), prompt All (942,672) / Cancel (1066,672); ‹ › at y 137
    (find mode) / 172 (replace mode). Spex env pane is wider than :78's.

## Shift 20261016-012501
- kind: qa
- charter: C-07 caret/selection/editing, shift 2 of 2 → **explored**.
- checked OK: Up/Down and PgUp/PgDn keep the sticky column (col 25 →
  clamped 5 → back to 25); drag-select by mouse; double-click a word by
  mouse; find-next + Esc leaves no stale selection (it selects nothing;
  typing inserts at the match start — unlike Sublime, not filed).
- **B-067 (S3) found + fixed** (keyboard; file opened by mouse in the
  picker): Backspace at 1:1, Delete at the end, Ctrl+D / Ctrl+A Backspace
  on an empty buffer marked a saved file unsaved (★, Ctrl+W prompt) and
  cleared redo. `unless_unchanged/2` in buffer_reducer.ex; spex 102 (red
  first; redo scenario by break-test).
- **B-068 (S3) found + fixed** (keyboard): Left at col 1 / Right at EOL
  did not cross the line break; Shift+arrows couldn't select across it.
  `move_cursor_with_bounds/4` in editing.ex; spex 103 (red first; Shift
  scenarios by break-test); `RealKeys.shift/1` added.
- **B-069 (S3) found, patch parked** (mouse): Shift+click = plain click.
  Contrib fix works (spex 104) but makes spex 23 lose a click when run
  after 104; backed out, `qa/patches/B-069-…diff`.
- **B-070 (S3) found** (mouse): triple-click selects nothing.
- Q-019 (smart Home), Q-020 (Left/Right over a selection move one past
  the edge; a unit test pins it) raised.
- tests: compile 290/2; unit 744/744; spex 102+14+85+97 8/8;
  103+102+14+15+17+97 18/18; 02+08+56 10/10; 103+102 after parking green.
- checkpoints: quillex bcd5309 (B-067); quillex d46aa91 (B-068); final
  notes checkpoint after this entry. Contrib unchanged (cee0faa).

## Shift 20261016-015501
- kind: qa
- work: scheduled full spex run (shift 30) + code reading while it held
  the app; B-069 experiment after it (see below).
- full run: 235/246, 1 skipped, 11 failing in 28.2 min (01:55-02:23); none new (82 is baseline, 3rd full run in a row; scrollbar_drag Shift+Scroll known flaky; 04 Word Wrap Scroll passed). 102 + 103 passed.
- code read, written up for the next shifts (nothing reproduced by hand;
  the app port was held by the run):
  - B-069: the parked diff is the DISABLED variant (`and false`); spex 23
    lost a click only in runs where 104 passed, i.e. closed its buffer with
    a selection in it. Hypothesis + next experiment in the B-069 entry.
  - B-070: fix design (click count in TextField State) in its entry.
  - B-063: quillex-only fix design (Tab-insert over a multi-line selection
    → `{:indent, :selection}` in the buffer process; paste unaffected).
  - C-08: five leads in CHARTERS (empty paste likely dirties a clean file;
    multi-line / CRLF paste into single-line fields); Q-021 raised (copy /
    cut with no selection: Sublime copies the line).
  - Checked and dropped: a status message does NOT recreate the buffer
    pane (`update_or_create_buffer_pane`), so it is not a lost-input path.
- B-069 experiment NOT run: the full run ended 02:23, too late to verify a contrib fix. Spex 104 + `RealKeys.shift_click/2` were staged in the tree during the run, then removed again; everything is still in the parked patch.
- checkpoints: quillex 1aaa50f (notes only; no code changed; contrib unchanged at cee0faa).

## Shift 20261016-022501
- kind: qa
- work: baton next-up 1-3 (B-069, B-070, B-063), then charter C-08
  clipboard, pass 1 shift 1 (keyboard only; mouse/menu routes not yet).
- **B-069 (S3) fixed** (mouse): Shift+click extends the selection. Parked
  patch applied with the Shift branch on; the 104→23 failure did not
  reproduce (5 runs, 5 random module orders, all green). Contrib unit test
  + spex 104. Checkpoint quillex 899e080, contrib bdec2be.
- **B-070 (S3) fixed** (mouse): triple-click selects the line with its
  break (click count in TextField State). Contrib unit test + spex 105.
  Checkpoint quillex 23e5add, contrib 05b091e.
- **B-063 (S2) fixed** (keyboard): Tab / Shift+Tab over a selection
  spanning lines indent / unindent every line, one undo step, selection
  kept; quillex only (`{:indent, :selection}`; pastes unaffected). Unit
  test block_indent_test.exs + spex 106. Q-022 (indent empty lines?).
  Checkpoint quillex 8caccd7.
- **B-071 (S3) found + fixed** (C-08, keyboard): Ctrl+V with an empty
  clipboard marked a clean file unsaved and said "Pasted ''". Spex 102
  scenario. Checkpoint quillex f9b305f.
- **B-072 (S2) found** (C-08, keyboard): a multi-line paste into a
  one-line field overprints the lines (find bar, Save As name); Save As
  then wrote `two<LF>lines.txt` to disk. Q-023 asks flatten-to-space vs
  drop; not fixed.
- C-08 by mouse (end of shift): double-click `beta`, Edit ▸ Copy (clip
  "beta"), End, Edit ▸ Paste → "alpha betabeta"; Edit ▸ Paste with an empty
  clipboard → no change + the new status; Edit ▸ Cut → "alpha ". All right.
- every break-test done by targeted edits (`… and false`), all restored.
- tests: compile 290/2 throughout; unit 744 → 749/749; contrib reducer
  11 → 12/12; spex 104+23 ×5 green; 20+56+97+104+23 8/8; 105+104+56+23+
  20+97 9/9; 66+101 2/2; 106+40+70+15+97 13/13; 102 green; 30 6/7 (the
  baseline ":231 feedback" flake).
- environment notes moved out of the baton:
  - After a 100k-line file the pane draws seconds behind the buffer: a spex
    that opens one must wait for `SemanticHelpers.get_cursor_position/0` to
    equal the buffer cursor before ending (spex 96 does), or the next spex's
    clicks queue behind it. Root document shortcuts now go through the pane
    (B-059): unit tests of them need a `%Scenic.Scene{}` with a
    `:buffer_pane` child (see escape_clears_selection_test.exs).
  - Spex order: 09 leaves `existing_file.txt` active (a spex needing an
    untitled buffer starts with Ctrl+N, as 82 does); 81 leaves a red status
    for 8 s (33 asserts none: fine in sorted order, not if 81 runs first).
- final checkpoint: notes (CHARTERS, STATE, LOG, B-072, Q-022/023).

## Shift 20261016-025501 (shift 32)
kind: qa
- **Charter:** scheduled full spex run (TextField click handling changed in
  shift 31) + C-08 clipboard by code reading while it held the app.
- **Full spex** (02:55-03:24, 28.5 min): 238/249, 1 skip, 11 failing, NONE
  new against the baseline. Spex 30's two extra failures ("keyboard copy
  and paste", "Undo and redo report") are the known cascade from 30
  "feedback can be disabled" (:231): spex 30 alone 5/6, only that one red,
  so B-071's paste change is not implicated. Spex 82 passed (failed in the
  3 previous full runs); 19 "Scroll is positional" and scrollbar_drag passed.
- **B-072 / Q-023:** ready patch `qa/patches/B-072-single-line-paste.diff`
  (contrib `reducer.ex`: line breaks → spaces in `mode: :single_line`
  pastes). All three contrib one-line TextFields set that mode. NOT
  applied: waits on Q-023's answer. Noted in B-072 and Q-023.
- **C-08 leads (code read, none reproduced: the app was held all shift):**
  tree rename box has no paste (hand-rolled, no `:key_v` clause); an
  invalid-UTF-8 clipboard likely crashes the editor (no `String.valid?` at
  the clipboard boundary; FontMetrics raises), possible S1; right-click in
  the text does nothing (Q-024 drafted). Ready patches, staged spex and the
  Q-024 draft in `qa/patches/C-08-lead-*`; repro lines in CHARTERS C-08.
- **B-073 (S1) found** in the last minutes (keyboard): `qa clip-set` with
  invalid UTF-8, Ctrl+V → UnicodeConversionError in contrib
  `folding.ex:143`, the pane dies, the bytes stay in the buffer, the screen
  shows the old text. Fix ready (`qa/patches/C-08-lead-invalid-utf8-paste.diff`),
  not applied: next shift's first job.
- Mouse: none (no hands-on time). No code changed. tests: full spex
  238/249; spex 30 alone 5/6.
- Spex 82 code read: ConfirmDialog (Esc on press, captures `:key`) → cancel
  → `show_file_picker_save`; the save-mode picker does NOT capture input
  (`file_picker.ex:97`, open mode only). No cause found for its full-run
  failures; it passed this time.

## Shift 20261016-033501 (shift 33)
kind: qa
- **Charter:** B-073 (S1, priority 5), then C-08 clipboard pass 1 shift 2
  by hand (→ explored), then C-09 undo/redo pass 1 shift 1.
- **B-073 FIXED** (S1, invalid UTF-8 paste crashed the document pane):
  `ClipboardAdapter.paste_result/0` refuses non-UTF-8 → red "Paste failed:
  the clipboard does not hold UTF-8 text". Spex 102 scenario red first
  (bytes in the buffer, 319 crash lines: the TextField crash-looped in
  init), green after. Checkpoint quillex 2a8842b.
- **B-075 FIXED** (S3, contrib: tree rename box had no paste): Ctrl+V
  clause in `side_nav.ex`, line breaks → spaces (Q-023's recommendation),
  clipboard errors leave the name alone. Spex 33 scenario red first ("not
  renamed"), spex 33 green. By MOUSE: View ▸ File Navigator, right-click ▸
  Rename, two-line paste → `from clip.md` on disk. Checkpoint quillex
  6418354 + contrib 68eef88.
- **Found:** B-074 (S4, refused paste silent in contrib fields), B-076
  (S3, a pasted query ending in a line break finds nothing, find bar and
  project pane; refines Q-023), B-077 (S4, project Replace All's message
  counts in-memory-only files; fix plan in the entry), B-078 (S3, no
  keyboard route between tabs; Q-027). Questions raised: Q-024 (right-click
  menu, confirmed), Q-025 (Ctrl+Z/Ctrl+Y in the find bar edit the
  DOCUMENT, by design), Q-026 (Tab is always `\t`), Q-027 (tab keys).
- **Verified correct:** unicode paste; 108 KB paste (0.5 s) + undo/redo;
  Ctrl+V goes only to the focused field; undo across save; one-step undo
  of cut / type-over / Tab block / auto-indent Enter / Replace All /
  project replace into an open buffer (clean or dirty); per-buffer
  history; undo scrolls to an off-screen edit; 100-step cap (Q-012).
- **Mouse:** tree open/rename, Edit ▸ Undo / Redo, find field click, project
  pane Replace All + prompt, right-click in text. Keyboard for the rest.
- **Tests:** compile 290/2; unit 749/749; spex 102 1/1; spex 33 green.
  No full run (next due shift 36; B-075 touched SideNav, not TextField/
  store/keymap).
- **Checkpoints:** 2a8842b (B-073), 6418354 + contrib 68eef88 (B-075),
  8afc1d6 (docs), plus the end-of-shift docs checkpoint.

## Shift 20261016-035501 (shift 34)
kind: qa
- **Charter:** C-09 undo/redo pass 1 shift 2 (→ explored), then C-11 mouse
  in the editor pass 1 shift 1 (mouse only).
- **B-079 FIXED** (S3, quillex): Ctrl+D over a multi-line selection deleted
  only the caret's line; undo lost the selection (cleared before
  `History.push`). Now every line the selection covers (column-1 end
  excluded, the Tab rule). Spex 107 red first; unit test with a bogus
  `finish:` selection key corrected + 2 new. Mouse route: drag-select,
  Edit ▸ Delete Line, Edit ▸ Undo. Checkpoint quillex 1739cff.
- **B-082 FIXED** (S3, contrib): double-click on `ï`/`é`/CJK selected part
  or nothing (`word_char?` was ASCII `\w`; now `~r/\w/u`). Contrib unit
  test + spex 108 red first. Checkpoint quillex 7728034 + contrib 4a2a18e.
- **B-083 FIXED** (S3, contrib, [T6-S1]): right-click on the first tab's
  left edge also opened the gutter fold menu (x-only guard), which
  survived Esc and ate the next click. y bound added; spex 109 red first;
  35/69/77 green. Checkpoint quillex 454b9d3 + contrib 9623247.
- **Found, open:** B-080 (S4, a status message covers the bottom row),
  B-081 (S3, drag past the bottom edge: no auto-scroll), B-084 (S3, a
  LEFT click on the first tab's edge folds line 1: same x-only guard,
  plan in the entry). Questions: Q-028 (auto-reload of a clean file
  wipes undo history, by design), Q-029 (rename box pre-select, left by
  B-032), Q-030 (double-click caret at the word START, by design; Shift+
  End then drops the word); Q-020 got the double-click + Left case.
- **Verified correct (C-09):** empty-history Ctrl+Z/Y silent; reload
  (menu) of a dirty externally-changed file undoable + redoable; Save As
  and tree rename keep history, Ctrl+S writes the new path; Ctrl+Z in
  the Save As / rename boxes touches nothing; Ctrl+Backspace/Delete one
  step each; 100k file: 10 rapid Ctrl+Z in ~4 s, correct, screen in sync.
- **Verified correct (C-11):** double-click splits at punctuation; click
  after a wheel scroll is exact; gutter left-click on an unfoldable line
  does nothing (gutter = folds).
- **Mouse:** picker double-clicks, File ▸ Reload, View ▸ File Navigator,
  tree right-click ▸ Rename, Edit ▸ Delete Line / Undo, every C-11 probe.
- **Tests:** compile 290/2; unit 751/751 (one external_file_sync flake
  once, green on rerun); contrib reducer 13/13, folding 11/11; spex 107,
  108, 109, 102, 104, 105, 106, 69, 77, 35 green. No full run (due 35).
- **Checkpoints:** 1739cff (B-079), 7728034 + contrib 4a2a18e (B-082),
  454b9d3 + contrib 9623247 (B-083), plus the end-of-shift docs one.
- Environment notes moved out of STATE:
  - Double delivery: trace the pid (B-065). Picker up? trust a shot, not `qa view`.
  - Break-test restore: targeted edits or `patch -R` of your own diff.
  - Find bar / project pane click coordinates: LOG.md, shift 010501. Find
    field ≈ (1650, 66); project pane: Replace All button (336, 128), its
    prompt's Replace All = `:project_replace_prompt_btn_discard` (942, 672).
  - `qa reset` keeps the project query; Ctrl+Shift+H focuses the REPLACEMENT
    field (deliberate). View ▸ File Navigator is a TOGGLE: check `qa view |
    grep show_file_nav` before clicking it; the tree re-collapses on re-open.
  - Spex 33's rename helpers: `right_click(path)`, `choose_context_action(0)`.
- The zlib PNG cropper (`/tmp/quillex_qa/tools/crop.py`; `/tmp` may be
  wiped, so here is its source):
  ```python
  import sys, zlib, struct
  src, dst, x0, y0, x1, y1, scale = sys.argv[1], sys.argv[2], *map(int, sys.argv[3:8])
  d = open(src, 'rb').read()
  pos = 8; idat = b''; w = h = None
  while pos < len(d):
      ln, = struct.unpack('>I', d[pos:pos+4]); t = d[pos+4:pos+8]; body = d[pos+8:pos+8+ln]; pos += 12 + ln
      if t == b'IHDR': w, h, bd, ct = struct.unpack('>IIBB', body[:10])
      elif t == b'IDAT': idat += body
  bpp = {2: 3, 6: 4}[ct]
  raw = zlib.decompress(idat); stride = w * bpp; rows = []; prev = bytearray(stride); i = 0
  for y in range(h):
      f = raw[i]; line = bytearray(raw[i+1:i+1+stride]); i += 1 + stride
      for x in range(stride):
          a = line[x-bpp] if x >= bpp else 0; b = prev[x]; c = prev[x-bpp] if x >= bpp else 0
          if f == 1: line[x] = (line[x] + a) & 255
          elif f == 2: line[x] = (line[x] + b) & 255
          elif f == 3: line[x] = (line[x] + (a + b) // 2) & 255
          elif f == 4:
              p = a + b - c; pa, pb, pc = abs(p-a), abs(p-b), abs(p-c)
              line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
      rows.append(line); prev = line
  out = b''
  for y in range(y0, y1):
      r = bytearray()
      for x in range(x0, x1):
          r += rows[y][x*bpp:x*bpp+3] * scale
      out += (b'\x00' + bytes(r)) * scale
  ow, oh = (x1-x0)*scale, (y1-y0)*scale
  def chunk(t, b): return struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t+b) & 0xffffffff)
  open(dst, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', ow, oh, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(out)) + chunk(b'IEND', b''))
  ```

## Shift 20261016-042501 (shift 35)
kind: qa
- **Charter:** the scheduled full spex run (TextField + buffer reducer
  changed in shift 34), code reading for C-11/C-12 while it held the app,
  then B-085 (S1, found by that reading).
- **Full spex** (04:25-04:54, 28.7 min): 240/252, 1 skip, 12 failing, all
  on the baseline or known-flaky list EXCEPT 41 "The pane's header steers the
  search" (`click_element("search_pane_toggle_case_sensitive")`: element
  not found; the id still exists in contrib `search_pane.ex:1020`; 41 has
  failed by order before, shift 211501) and 82 "Save As onto an existing
  file asks" (failed in 3 runs before shift 32). Neither touched by shift
  34's fixes; not yet run alone (STATE Next up #1). 04 passed.
- **B-085 (S1) found by code reading:** `PathIdentity.canonical/1`
  expands a relative symlink target against the VM's cwd (open and Save As).
  FIXED: `Path.expand(target, Path.dirname(link))`; unit test in
  `test/api/file_api_open_test.exs` red (landed on `<worktree>/../real.txt`)
  then green; unit 752/752, compile 290/2; by hand via the picker after
  `qa hostile`: `links/notes_link.txt` opens files/notes.txt (18 lines).
  Checkpoint quillex 67abeae.
- **B-084:** fix + spex staged as `qa/patches/B-084-staged.diff`, not run.
- **Leads (code reading, unreproduced):** drag-select into the gutter over
  a foldable line stops extending (C-11); a symlinked DIRECTORY mid-path is
  not resolved (two buffers for one file?) and opening a search result /
  Ctrl+P file that is already a normal tab turns it into the preview slot,
  so the next result closes it (C-12). Recorded in CHARTERS.
- Mouse: the B-085 replay (picker double-clicks). Nothing else hands-on.

## Shift 20261016-050501 (shift 36)
kind: qa
- **Charter:** triage of the last full run's two new failures (41, 82),
  B-084 from the staged diff, then C-11 mouse pass 1 shift 2 (now explored).
- **Spex 41 "pane's header steers the search":** failed ALONE once, passed
  the next run. Cause found (B-086, S4 spex honesty, contrib): the search
  pane's `register_semantic_elements/2` match_deleted every `{:search_pane, _}`
  entry, then re-inserted one at a time, on every redraw; a lookup in between
  found no Aa toggle (probe: 74 of 512k lookups missed during 8 re-searches).
  FIXED: one list insert per table over the old entries, then prune only the
  undrawn ones (deduped through a map). Spex 110 (real keys, lookup loop):
  red 3126/8.4M misses → green. 41 + 69_search_filename + 110: 10/10.
  Checkpoint quillex 699794d + contrib af17c85.
- **Spex 82 "Save As onto an existing file asks":** passed alone. The full
  run failed at "Esc did not return to the picker" (Esc sent by
  `Probes.send_keys` right as the prompt appears). By hand Enter+Esc in one
  `qa key` returns to the picker with the name kept (root state: picker
  true, prompt false). Timing flake, not a product bug. Note: `qa view`'s
  `show_file_picker` is a ViewStore field that stays false while the picker
  is up (root state is the truth).
- **B-084 FIXED** (S3, contrib): spex hunk red (`caret {1, 15}`), contrib
  hunk green; 109/35/77 green; by hand (mouse) not folded, gutter fold OK.
  Checkpoint quillex 1416953 + contrib 6aebfbe.
- **C-11 by mouse:** B-087 (S3, contrib) drag released in the gutter
  beside blank line 3 of hello.ex selected to line 4 (the fold hover ate the
  drag's moves; `foldable?` is true for blank lines 3 and 7). FIXED: no fold
  hover during a text/scrollbar drag; spex 111 red `{4, 7}` → green; 35, 77,
  109, 56, 22 green. Checkpoint quillex 354fc6f + contrib f024d92; B-081 top-edge twin; OK: click in doc with the find
  bar open, double-click 漢字, gutter fold click. Emoji double-click selects
  nothing (left as a pass-2 question).
- Tests: unit 752/752; compile 290/2; contrib text_field 6/6. TextField
  changed twice this shift (B-084, B-087): the full run (due shift 39) covers it.

## Shift 20261016-052501 (shift 37)
kind: qa
- **Charter:** C-12 tabs and buffers, pass 1 shift 1 (mouse + keyboard).
- **B-088 FIXED** (S2, quillex): an open notes.txt tab, Ctrl+P `notes`
  Enter → it became the preview; Ctrl+P `README` Enter closed it. Same for
  a project search result click (mouse). `take_preview_slot/2`: an
  already-open buffer is only switched to. Spex 112 (real keys) red
  `[nil, ".../README.md"]` → green; 112 + 41 + 69: 10/10. By hand: keyboard
  and mouse routes. Checkpoint quillex 529308c.
- **B-089** (S3, open): `links/nested_link/shallow.txt` and
  `nested/shallow.txt` open as two buffers (PathIdentity resolves only the
  last component); with both edited, the second Ctrl+S drops the first
  save. Fix deferred: buffer paths would turn physical while the tree's
  rename/delete matching stays logical.
- **Q-031:** Ctrl+S on a dirty buffer whose file changed on disk (`!`,
  orange status) overwrites silently. **Q-032:** middle-click a tab,
  double-click the empty bar, "Close" in the tab menu: all missing.
- **B-090 FIXED** (S4): Close All Tabs (and B-091's last close) left
  `untitled-2`; the clean slate is now named `untitled`. Spex 113 3rd
  scenario red → green. Checkpoint quillex 8b3df2a.
- **B-091 FIXED** (S3, quillex): the only tab, a file, could not be closed
  (Ctrl+W, ×: silent no-op). The single close now opens a fresh buffer
  first, as Close All does (a clean untitled stays a no-op); the ×
  needed contrib too (TabBar reducer refused to report the last tab's
  close). Spex 113 (Ctrl+W + ×), each red → green. Checkpoint quillex
  72be0b2 + contrib 3116076.
- **OK:** 33 tabs (picker keyboard route), wheel-scrolling the bar, Close
  Tabs to the Right on 30 tabs, Close All with a dirty tab, "to the Right"
  disabled on the last tab, × on a non-active tab, drag-reorder, closing
  the active middle tab (right neighbour takes it and the keyboard).
- Tests: unit 752/752; compile 290/2; contrib tab_bar_overflow 5/5; spex
  112 + 41 + 69: 10/10; 113 + 03 + 16 + 109 + 112: 20/20. No full run
  (due shift 38/39; contrib TabBar reducer changed this shift).

## Shift 20261016-055501
kind: qa
Charter: C-12 tabs and buffers, pass 1 shift 2 (cap reached → `explored`),
plus the scheduled full spex run (shift 38).
- **Full spex run** (TextField changed in 36, contrib TabBar in 37): 243/257, 1 skip,
  14 failing in 29 min. New vs shift 35: 35_folding "responsive and visible"
  (`fold_hover_line` nil, :67) and 41 "Skipped matches make Replace All
  reviewable" (:629); both pass alone (35 + 41: 8/8),
  so order/timing flakes. The rest is the baseline/flaky list.
- **B-092** (S2, quillex): Ctrl+P / Ctrl+G / Ctrl+O from a focused tree
  hand the keyboard back to the document without blurring the tree: Down
  moves both, Enter splits the line AND opens the tree's row. Found by code
  reading B-037's unchecked sibling list. OPEN: 3 scenarios in spex 33;
  Ctrl+P one RED for the right reason (`Enter opened …/pickdir/child.txt
  from the tree`), the other two not reached; fix staged in /tmp/quillex_qa/b092_fix.py, not
  applied. No code changed in lib/ this shift.
- **Q-033:** Ctrl+O always starts at the cwd (Ctrl+P at the tree root);
  recommend the active file's folder.
- Code-read leads (C-12 entry): Ctrl+V ignored in the Ctrl+P popup and Go
  to Line; Go to Line ignores Backspace repeat; a stale-ref close race in
  `close_stale_preview`.
- Tests: no lib change; compile 290/2 (exit 0). Spex 33 edited (red
  by design until the fix). Checkpoint quillex b79f66f (shift notes + B-092 spex; no fix). Mouse: none (no app
  time; the full run held the port).

## Shift 20261016-063501
kind: qa
Work: resumed B-092 (priority 2), then its siblings (B-094), from C-12.
- **B-092** (S2) FIXED, checkpoint quillex 00a4b49: applied the staged
  fix (3 hunks: `hide_goto_line`, `hide_file_finder`, `hide_file_picker`
  → `grant_keyboard(:buffer)`). The Ctrl+G scenario was VACUOUS: Ctrl+G
  never opens Go to Line from a focused tree (→ B-093), so it stayed green
  with its hunk reverted. Rewritten to the mouse route (click the status
  bar's caret position); the helper now asserts the popup opened.
  Break-tests: Go to Line and Open picker hunks each reverted alone → RED
  for the right reason; restored → green.
- **B-094** (S2) FIXED, checkpoint quillex 1299929: the same bare
  `put_child(:buffer_pane, :focus)` in `hide_unsaved_prompt`,
  `hide_quit_prompt`, `hide_tab_context_close_prompt`, About / Shortcuts
  dismiss. Reproduced by mouse (tab × on a dirty tab + Esc; Help ▸ About +
  Esc): `{tree true, doc true, :side_pane}`. New spex 33 scenario (Help ▸
  About by mouse, `click_id/1`); break-test RED → restored green.
- **B-093** (S3, open): Ctrl+F / Ctrl+G / Ctrl+S do nothing while the tree
  is focused (they live only in TextField); fix direction in the entry.
- Tests: compile 290/2 exit 0; unit 752/752; spex 33 green (5 runs: 2
  green, 3 deliberate RED). Mouse: tree row clicks, status-bar caret click,
  tab ×, Help ▸ About / Keyboard Shortcuts menu. Keyboard: Ctrl+G/F/S/O,
  Esc, Down/Enter.
- **B-093** then FIXED too (same shift, time allowed), checkpoint quillex
  a1ab2ad: root `route_input` clause for Ctrl+F/H/G/S gated on
  `keyboard_owner == :side_pane`, and `do_show_search_bar` blurs the tree.
  New spex 33 scenario; break-test RED (`Ctrl+g from the tree did
  nothing`) → green. Unit 752/752; spex 52 + 06 12/12.

## Shift 20261016-070501
kind: qa
Work: C-13 unicode and the text model, pass 1 shift 1 (charter order; INBOX
clear). Q-001 slice 2 (answered, priority 4) judged too big to finish green
in one shift: next shift's first item, with a sketch in STATE.
- **B-095** (S2) FIXED, checkpoint quillex 71d6808 + contrib cb1312b:
  word wrap on, an indented line long enough to wrap was drawn without its
  indent (INVENTORY [T8-S1]), so a click put a different character under
  the pointer (`woXrd01` for a click on word02). `Wrapping.word/3` now
  keeps the leading spaces on its first word. Contrib unit test (red
  first). Spex 114: the FIRST version compared click columns only and
  passed on the broken code (vacuous: x→column was never wrong, the
  drawing was); rewritten to compare the DRAWN x of the two rows via a new
  test helper `ScriptInspector.extract_rendered_text_with_positions/0`.
  Break-test RED (`x=10.0` vs `x=125.2`) → green.
- **B-096** (S3) FIXED, checkpoint quillex 7ae9992 + contrib 0201286:
  clicks on/after a mid-line tab landed up to 3 columns left ([T6-S3]):
  `find_column` measured a lone tab as a full tab width. Now tab-stop
  aware. Spex 115 (tabbed vs spaced line, same X → same column);
  break-test RED (`tabbed line 8, not 11`) → green.
- Q-034 raised: zero-width / bidi-control characters are invisible caret
  stops (Sublime draws `<0x200b>`).
- Explored ok: decomposed é Backspace, emoji/ZWJ/flag caret + selection,
  ZWSP steps, caret across tabs by keys, CRLF End + type + Enter + save
  (bytes CRLF throughout), forward Delete over clusters + undo ×3.
- Mouse: View ▸ Word Wrap menu, clicks on wrapped rows, clicks around tabs.
  Keyboard: Ctrl+P, arrows, Shift+Right, End, Backspace, Ctrl+Z.
- Tests: compile 290/2 exit 0; unit 752/752; contrib 124/131 (7 known);
  spex 114 + 40 + 44 6/6; 115 + 23 + 114 4/4.

## Shift 20261016-072501
kind: qa
Work: the scheduled full spex run (due: TextField changed in 40), and Q-001
slice 2a (answered 2026-10-15, priority 4) drafted while it ran.
- Full spex run (scheduled, started 07:25:16, log
  `qa/.runtime/spex-20261016-072516.log`): **247/259, 1 skipped,
  12 failing, 29.4 min. No new failure**: all 12 are baseline (04 Cursor
  Preservation, 11 deleted + modified, 19 opened-from-nav, scrollbar
  Shift+Scroll, side_nav wheel, 30 feedback, global search journey, 58,
  59 (no rg), 60_demo Act III, 82 Save As replace). 35_folding and 41
  :629 (new at 38) passed. Shift 38 was 243/257, 14 failing.
- **Q-001 slice 2a** (tab menu Close Others / to the Right / All ask per
  file, as Sublime does): DRAFTED, NOT applied and NOT
  verified (the run held the port; ~10 min left after it). Patch
  `qa/patches/Q-001-slice2a-batch-close-per-file.diff` (root scene +
  spex 69), dry-run clean.
  Design: `pending_tab_context_close` is now the queue of targets left;
  `advance_tab_context_close/1` closes clean heads and stops at the first
  unsaved one with the single-file prompt (Save / Discard / Cancel, id
  `:tab_context_close_prompt`). Discard closes it and carries on; Save
  writes, closes, carries on (untitled → Save As with B-064's
  `close_after_save_as`; `save_buffer_as/2` resumes the queue); Cancel,
  picker cancel or a failed write stops the batch. Close All's fresh
  buffer is now made only when the LAST buffer closes (live
  `Quillex.Buffer.list()`), so a cancelled Close All leaves no stray
  untitled tab. Spex 69's batch block rewritten (4 scenarios: cancel first
  prompt, discard ×2, Close All Save-to-disk + fresh buffer, cancel
  part-way); its old asserts on the bare tab name were vacuous (the tab
  strip draws it), now `Save changes to "<name>"`.
- **Q-001 slice 2b** (quit asks per file) DRAFTED on top of 2a:
  `qa/patches/Q-001-slice2b-quit-per-file.DRAFT-on-top-of-2a.diff`.
  `quit_dirty_buffers` is the queue; `advance_quit/1`; per-file
  `:quit_prompt` (Save / Discard / Cancel, default Cancel, message "…
  before quitting?"); empty queue → `Coordinator.discard_and_quit()`;
  Cancel / picker cancel (`hide_file_picker` → `cancel_quit_if_pending`)
  / failed save → `Coordinator.cancel()`; an untitled head stays queued
  while the picker is up and `save_buffer_as/2` pops it. Spex 26's
  "Quit Without Saving" assert updated. Needs a spex. Traps: the only
  quit route is the window close (`Quillex.App.request_close/1`); a spex
  may not name `Quillex.App`/`Quillex.RootScene` (boundary exit 3), so
  look for an export or ask; and a quit that completes runs
  `System.stop(0)` (Coordinator's `shutdown`, unset in test config), which
  would kill the spex VM.
- Code-reading leads: B-081 (drag motion never calls
  `ensure_cursor_visible`, entry updated); C-13 `Wrapping.place_word`
  eats two spaces at a break before a double space (CHARTERS C-13).
- Q-035 raised: default button of the per-file batch prompt (Q-002 says
  Cancel for batch prompts, Save for one file; draft keeps Cancel).
- Mouse: none by hand this shift (the run held the port).

## Shift 20261016-103501 (shift 42)
kind: qa
- **Charter / work:** resumed Q-001 slice 2a (work in progress from
  072501), then B-097 found on the way, then C-13 shift 2 (now explored).
- **Q-001 slice 2a** (tab menu Close Others / to the Right / All ask per
  file): patch applied clean; compile 290/2; spex 69 + 113 + 16 17/17;
  unit 752/752. By hand, MOUSE: Close All over untitled (dirty) + main.py
  (dirty) + untitled-2: prompt per file; Save on untitled → Save As picker
  (activated) → `batch_one.txt` written, tab closed, batch resumed on
  main.py; Esc stopped it (both left, keyboard back in the document).
  Close Others with readonly.txt: Discard untitled-2, Save readonly →
  `Save failed: :eacces`, batch stopped, file untouched. KEYBOARD: no Tab
  focus in ConfirmDialog, so only Enter (= Cancel) / Esc (note on Q-035).
  Added spex 69 scenario "Save on an untitled tab: Save As writes it, then
  the batch carries on" (break-tested: dropping `advance_tab_context_close`
  after Save As → red at `asks_about("dirty-c.txt")`; restored, green).
  Checkpoints quillex 100fedb (2a), dfd3a52 (spex).
- **B-097** (S3, FIXED): a click on any Unsaved Changes prompt button
  (Ctrl+W prompt, tab-menu batch prompt) also reached the document (caret
  {1,1} → {2,1}). Both openers now set the overlay gate. Spex 16 new
  scenario (red: "caret at {2, 4}"; green). Checkpoint c794351.
- **C-13 shift 2** (mouse): find over precomposed/decomposed `café`
  (codepoint semantics, as Sublime); clicks after a combining mark and
  after the emoji run land right; status bar counts graphemes. Found
  B-098 (S4, triage, upstream: combining accent drawn beside its letter),
  Q-038 (double-click on emoji selects nothing; on punctuation, the
  neighbouring word).
- **Questions raised:** Q-036 (bring each asked-about tab forward), Q-037
  (how a spex may drive Quit: blocks slice 2b), Q-038.
- **Env:** my first spex run was started with `( … ) &` inside a
  background call; it survived, and a second run collided on port 9977
  ("still open 10s after stopping it"). No harm; noted in STATE.
- **Tests:** compile 290/2; unit 752/752; spex 16 13/13, 69 4/4 (5 batch
  scenarios), 113 green. No full run (due shift 45).

## Shift 20261016-105501 (shift 43)
kind: qa
- **Charter:** C-14 hostile filesystem, pass 1, shift 1 of 2 (mouse: View ▸
  File Navigator, tree expands, project pane fields, Replace All + its
  confirm; keyboard: Ctrl+Shift+F/H, typing).
- **B-099** (S1, FIXED): one unreadable directory + opening the tree →
  `File.ls!` raised in the root scene's render, crash-looping (148
  restarts) until the driver was gone and the window dead. `file_tree.ex`
  `list_entries/1`. Unit `test/files/file_tree_test.exs` (new, red first).
  Checkpoint b1953c7.
- **B-100** (S1, FIXED, contrib): a result path past ~240 chars (16-deep
  package tree, no symlinks needed) → SystemLimitError building the pane's
  semantic atom; pane died, query lost. `SearchPane.path_atom/1` (short
  names unchanged). Contrib unit test (4, break-tested). Checkpoints
  quillex 77980a7, contrib 237d7a3.
- **B-103** (S1, FIXED): project Replace All on a file reached by two
  paths (a file symlink, or the cycle's 81 paths) re-spliced stale columns:
  `the foxglove order` → `the FOX` on disk, "Replaced 81 matches in 81
  files". `Project.replace_matches/3` writes each {dev, inode} once. Unit
  test (red first). Checkpoint 6ca7f35.
- **B-101** (S2, FIXED in 2 slices): `links/parent_link -> ..` walked 40
  levels: tree 5,161 items / poll 12.1M reductions/s → 126 / 73k; search
  81 results → 2. Ancestor {dev, inode} chain in `file_tree.ex` and
  `backend/elixir.ex`. Unit tests (both break-tested). Checkpoints e47b260
  (tree + poll), e3347e9 (search).
- **B-102** (S4, open, contrib): deep result's match row squeezed to `1 …`.
- **No spex** for these: no gesture or export points the tree/search root
  at a temp dir (noted in STATE); each replayed by hand on `qa hostile`.
- **Tests:** compile 290/2 throughout; unit 752 → 757/757; contrib 128/135
  (the 7 known); spex 63+41 8/8 (twice), 41 alone 6/7 then 7/7 (the known
  flaky "Skipped matches" scenario), 10 4/4. No full run (due shift 45).

## Shift 20261016-112501
kind: qa
- **Charter:** C-14 hostile filesystem, pass 1, shift 2 of 2 (its last; now
  `explored`). Mouse: project pane query/replacement fields, Replace All +
  confirm, Open picker rows + Open button, View ▸ File Navigator, tree
  expand, right-click ▸ Rename / Delete + the Delete prompt's button, tree
  row opens. Keyboard: Ctrl+Shift+H, Ctrl+O, Ctrl+P, Tab in the pane,
  typing, Ctrl+A/Enter in the rename box.
- **B-104** (S1, FIXED): another program edits a file after a project
  search → Replace All spliced the stored columns: `about the foxglove
  order` → `aboFOXoxglove order` on disk. `Search.found_at?/4` +
  `splice_file/5` skips moved matches, status warns "skipped N that changed
  on disk since the search", the pane re-runs. Buffer route already safe.
  Unit test (red first, plain + regex). Checkpoint c40ba60.
- **B-105** (S1, FIXED): File ▸ Open on a FIFO blocked the root scene AND
  `:file_server_2` forever: no Ctrl+P/S/O again, dirty work unsaveable.
  `TextFile.read/1` refuses FIFO/socket/device (`:not_regular_file`), open
  says "Cannot open a_fifo: not a regular file". Unit test (blocked on the
  old code; it unwedges itself with a raw writer). Checkpoint 09ff5ca.
- **B-107** (S3, FIXED): tree Delete/Rename on a dangling link or a loop
  said "no longer exists"; a rename/move onto one replaced it. `NavigatorOps`
  `present?/1` (lstat). Unit test (red first). Replayed by mouse, plus
  Delete on `nested_link` / `parent_link -> ..`: only the link goes.
  Checkpoint 2c5bbb5.
- **Filed:** B-106 (S3 triage: Ctrl+P right after a tree open showed the
  previous file's tab/text until Esc, 2 of 4 tries), B-108 (S4: tree click
  on a FIFO / dangling link / loop is silent).
- **Closed leads:** Tab from the project query reaches the replacement;
  Ctrl+P never lists a FIFO; binary.bin / invalid_utf8.txt refused with a
  message by Ctrl+P and the tree.
- **Tests:** compile 290/2 throughout; unit 756 → 760/760; spex 41 7/7,
  09 6/6, 33 1/1 (file); final unit run flaked once (external_file_sync,
  green alone + rerun). No full run (due shift 45 = next). Shift checkpoint
  54d6093 (docs after it: STATE flaky note only).

## Shift 20261016-114501 (shift 45)
kind: qa
- **Charter:** C-15 scale, pass 1, shift 1 of 2. The full spex run (due
  shift 45) held the port for ~30 min, so this shift was code reading plus
  one fix; no hands-on gestures (none by mouse, none by keyboard).
- **B-109** (S2, FIXED): deleting a multi-line selection rebuilt the
  document with `acc ++ [line]` per line outside it (editing.ex:581-591),
  n²/2 copies: two lines at the top of 100k lines froze the buffer past the
  5 s call timeout. One `Enum.split` + `Enum.drop`. Spex 116 (real
  Shift+Down ×2 + Delete on a 100k-line file, 4 s budget, then Ctrl+End).
  Green; break-test red for the right reason (get_state call timed out
  at 5 s, pane-latency 5032 ms stall). Not replayed by hand. Checkpoint 8ac20fd.
- **Filed (code reading, drafts in qa/patches/):** B-110 (S2 triage: buffer
  and project Replace All walk + copy the line list per match:
  `B-110-linear-replace-all.DRAFT.diff` + `B-110-unit-test.DRAFT.exs`),
  B-111 (S2 triage: Select All + Tab / Shift+Tab walks + copies per line:
  `B-111-linear-block-indent.DRAFT.diff`).
- **Leads for C-15 shift 2:** [T9-S4] every reduce publishes BufState WITH
  undo/redo stacks, PaneStore republishes it, `:get_state` replies with it
  (nobody outside the process reads them); [T9-S3] contrib
  `update_scroll_content_size` measures every line's width per keystroke
  (reducer.ex:1923-1950). Ctrl+D (delete_line) and multi-line paste are
  linear (checked).
- **Full spex run:** 30 min, 246/260, 1 skip, 14 failing, none new: 04
  Word Wrap Scroll + Cursor Preservation, 11 ×2, 19, 27 side_nav wheel,
  30 ×3, global journey, search loading, 60 demo, 61 streaming, 82 Save As
  replace. 35_folding and 41 :629 passed this time.
- **Tests:** compile 290/2; unit 760/760; spex 116 1/1 (twice).
- **Checkpoints:** B-109 8ac20fd; shift c623f4c (docs only).

## Shift 20261016-122501 (shift 46)
kind: qa
- **Charter:** C-15 scale, pass 1, shift 2 of 2 → **explored**. All core
  charters C-01..C-15 now explored once. Keyboard only this shift (Ctrl+P
  open, Ctrl+End, typing, Ctrl+H, Tab, Ctrl+Alt+Enter); no mouse gestures.
- **B-112** (S1, FIXED; was [T9-S4]): measured on `:78` with a 100k-line
  file: 20 keys at the end took 7.1 s to reach the buffer, stalls to
  1.9 s, VM memory 664 MB → 16.7 GB (garbage; GC → 712 MB). Every reduce
  published BufState WITH its undo/redo stacks (up to 100 document
  copies), copied into PubSub, ETS and each subscriber. Fix: publish and
  answer `:get_state` with the stacks emptied (buffer_process.ex,
  `without_history/1`). After: 40 keys 4.2 s incl. typing, no stall, peak
  3.2 GB. Spex 117 (60 real keys, 12 s budget): green; break-test red for
  the right reason (`:get_state` 5 s timeout mid-typing), restored.
- **B-113** (S2, filed, contrib): with B-112 fixed, the pane still draws
  each key ~1.2 s after the buffer (60 keys > 1 min; status bar says Col
  61 while the line shows 19 letters; caret line half cut off at the
  bottom). Measured: `update_scroll_content_size` 594 ms/key, 453 ms of it
  `string_width` over all 100k lines (contrib reducer.ex:1923).
- **B-110** replayed: Replace All of 100k matches froze the buffer 124 s
  (`[pane-latency] … 123928ms`), result correct → status open. Draft fix
  in qa/patches not applied (128-line diff; no time for spex + break-test).
- **Tests:** compile 290/2; unit 760/760; spex 05, 54, 84, 116, 117: 12/12.
- **Checkpoints:** B-112 aee2b02; shift docs e8d8aeb (this line after it).

## Shift 20261016-125501 (shift 47)
kind: qa
- **Work:** STATE items 1-2 (bugs, not a charter): B-113, then B-110 and
  B-111. Keyboard only (Ctrl+P, Ctrl+End, typing, Ctrl+H, Tab,
  Ctrl+Alt+Enter, Ctrl+A, Shift+Tab, Ctrl+Z) and one click into the text.
- **B-113** (S2, FIXED, contrib): two causes. Every snapshot measured all
  100k lines through `FontMetrics.width` (NimbleOptions per line) plus a
  fold scan with nothing folded (~600 ms), and the pane drew every queued
  snapshot in turn. Fix: `width_memo` (only new lines measured), skip the
  projection with no folds, drain to the newest snapshot. 60 keys now
  drawn 4.2 s after typing starts (was > 1 min). Spex 117 gained a `then_`
  (pane within 10 s): green 9.9 s (was 94.6 s); break-test (coalescing
  off) RED, caret drawn at col 46 of 61; restored.
  Probe idiom: `:sys.replace_state(pid, fn scene -> :timer.tc(Mod, :fun,
  [args]) … scene end)` times compiled code inside the pane process
  (`qa eval` closures are interpreted, 100x slower). Scripts:
  /tmp/quillex_qa/{pane_pid,tprobe3,tprobe4}.exs.
- **B-110** (S2, FIXED): applied the draft (`Search.splice_lines/2`).
  Unit test red first (30k: 4099 ms), green at 50k. By hand: Replace All
  on 100k matches 1.1 s (was 124 s); Ctrl+Z restores all in one step.
- **B-111** (S2, reproduced: Select All + Tab froze 147 s; FIXED): applied
  the draft. Unit test red first (30k: 2834 ms), green at 50k. By hand:
  Tab / Shift+Tab 123 ms; Ctrl+Z back to clean.
- **B-114** (S3 open, filed + reproduced on a 100-line file): caret line
  cut by the bottom edge after Ctrl+End + typing.
- **Housekeeping:** B-112's and B-109's Fix/Result lines had been filed
  under B-113 and B-111; relabelled in place.
- **Tests:** compile 290/2; unit 763/763; contrib TextField 39/39; spex
  117, 55, 35, 22, 77: 7/7.
- **Checkpoints:** B-113 quillex 15a514a + contrib 304cbe4; B-110
  62a0a7b; B-111 0b32fbe; shift docs after this line.
- **Not done:** full spex run (due; no time after the fixes) → first thing
  next shift.

## Shift 20261016-132501
- kind: qa
- **Charter/work:** full spex run (due), then B-114 (STATE next-up 2).
- **Full spex run** (13:25-13:55, 1818 s): 249/262 passed, 1 skipped, 13
  failing. Baseline/flaky: 11 ×2, side_nav wheel, 30 feedback + keyboard
  copy/paste, global journey, 58/59-style rg search spex (loading,
  streaming), 60_demo, scrollbar_drag Shift+Scroll, 82 Save As replace.
  NEW: 116 big-file multi-line delete, InputFocusRouting "Scroll is
  positional": not yet run alone. Now passing: 04, 19, 35_folding, 41.
- **B-114** (S3, FIXED, contrib): `State.ensure_cursor_visible/1` stopped
  following at the row's baseline; the caret foot (+4 px) and descenders
  were under the window edge. Now follows to the content's own half-line
  bottom air (multi-line only; capped at the row top for tiny views), so
  Ctrl+End lands on the bottom of the scroll range. Tests: contrib reducer
  test (2 new, 15/15; break-test RED), spex 118 via the semantic scroll
  oracle (green; break-test RED). Code was written while the full run held
  the port; a single `mix spex` invocation doesn't recompile mid-run.
- **Tests:** compile 290/2; unit 763/763; contrib reducer 15/15; spex 118.
- **Checkpoints:** B-114 quillex 08037b9 + contrib 17afd92; shift docs after.
- **Not done:** B-114 hand replay + area spex (17, 55, 44, 22); the two new
  full-run failures alone.

## Shift 20261016-140501
- kind: qa
- **Charter/work:** STATE next-up 1-3: the two new full-run failures alone,
  B-114 + B-109 hand replays, then B-081 (S3 contrib, mouse); then B-010
  (S3 quillex, tree).
- **Full-run failures alone:** 116 big-file delete 1/1 (not reproduced).
  Routing file 19: "Scroll is positional" PASSED alone; a different
  scenario failed alone, "A newly opened file scrolls without activation"
  (`ensure_file_nav_visible`: "file navigator did not become a live
  component", seed 902689); it is the baseline's "19 opened-from-nav", but
  the flaky note said it passes alone: today it did not. Re-run alone
  twice at the end: failed both times, once on that scenario, once on
  "Scroll is positional" (seed 478971, :213 Ethics top not drawn after
  Ctrl+Home). Root cause found by hand and FIXED as B-116 (spex only):
  the View menu stays open after a tick box and eats the next Ctrl+Home /
  click; a nav left focused eats Ctrl+Home (B-056). Esc after the toggle,
  click the document before Ctrl+Home: 19 alone 4/4 (was 0/3).
- **B-114 verified:** spex 17/55/44/22/118 13/14 (22 Shift+Scroll known
  flaky, 2/2 alone); hand replay on :78 short file wrap off + wrap ON (View
  menu by mouse) + 100k-line file: last row whole with air.
- **B-109 verified by hand:** big_100000, mouse click line 1, Shift+Down ×2,
  Delete + Ctrl+End: instant, correct.
- **B-081** (S3, FIXED, contrib): the drag-motion clause never followed the
  cursor, and the store's echo carries the same cursor, so nothing
  scrolled. Now `State.ensure_cursor_visible/1` on each motion. Contrib
  reducer tests (2 new, RED first, 17/17); spex 119 (real press + moves
  past the window bottom; break-test RED). By mouse on :78: bottom and top
  edges both follow. Held-still auto-scroll filed as B-115 (S4).
- **B-010** (S3, FIXED, quillex): the Delete prompt names its targets;
  spex 33 asserts `"doomed.txt"` is rendered (break-test RED). By mouse on
  :78: right-click `nested` ▸ Delete… → `"nested/"`; Esc, nothing deleted.
- **Seen, not filed:** View menu stays open after a toggle (by design,
  INVENTORY :1092) and keys typed while it is open go nowhere: peripheral
  (C-16), note only.
- **Tests:** compile 290/2; unit 763/763; contrib reducer 17/17; spex 119,
  111, 20, 56, 99, 23: 9/9; spex 33 1/1.
- **Checkpoints:** B-081 quillex db9ce66 + contrib e2a6867; B-010 quillex
  6740389; B-116 quillex 95148f6; shift docs after this line.
- **Mouse this shift:** View-menu toggles, drag-selects (both edges), tree
  right-click + context menu Delete…, line-1 click in the big file.

## 20261016-143501 (shift 50)
- kind: qa
- **Full spex run** (scheduled): 249/264, 1 skip, 15 failing, 30.5 min.
  All known flaky/baseline (04 ×2 incl. B-019 Wrap Toggle, 116, 11 ×2,
  scrollbar Shift+Scroll, model_conformance, side_nav wheel, 30 ×2, 41
  Skipped matches, global journey, 60_demo, SearchLoadingState and
  SearchStreaming: no `rg`, alone-check if they persist). 19 and 119 pass.
- **B-007** (S3, open): code read while the suite ran. Hypothesis: the
  root's `handle_regular_left_press` clears the editor's overlay gate and
  grants it the keyboard on any body click, picker or not (its dialog list
  lacks `show_file_picker`). Wrote spex 120 + a `modal_owns_pointer?`
  gate, but the break-test PASSED on the old code, so the fix was reverted
  in full (compile 290/2). Spex 120 kept (green, asserts the right thing).
  Unverified sibling suspicion: Save As typing lands in the document after
  a list click (entry has the repro). No hands-on this shift (suite held
  the port), so no mouse work.
- **Tests:** compile 290/2; unit 763/763; spex 120 1/1 (on main code).
- **Checkpoints:** quillex 81afbb2 (`refs/qa/latest`; shift docs + spex 120
  only, no code fix; taken twice by mistake, identical content).

## 20261016-151501 (shift 51)
- kind: qa
- **B-007** (S3): reproduced by hand per STATE: does NOT reproduce
  (dclick spinoza/tabs/notes, slow double-click, click-then-dclick: caret
  {1, 1} every time, typed key on line 1). Closed as fixed (most likely
  by B-065); spex 120 is the guard. Its "Save As typing edits the document"
  suspicion is refuted, but it led to:
- **B-117** (S3, NEW, FIXED, contrib): Save As, any click in the file list
  → keyboard dead (typing, arrows, Enter, Esc). The name box blurred and
  FilePicker dropped `{:focus_lost, :filename_input}`; now re-focuses it.
  Spex 121 (break-tested).
- **B-118** (S3, NEW, FIXED, contrib): one-line fields (find bar, Save
  As name) had no mouse selection. Double/triple-click (`click_select/2`)
  and drag (direct-mode `text_drag` clauses) in TextField `:direct` mode,
  two checkpoints. Spex 122, 3 scenarios, each break-tested. TextField
  change → full spex run due at shift 52.
- **B-119** (S2, NEW, FIXED, contrib SideNav): a click on the tree's
  rename box reached the row under it: the file opened, the rename ended,
  the keys meant for the name went into the document. The row being
  renamed now ignores its own clicks. Spex 33 scenario (break-tested; 33's
  timeout raised to 180 s). Caret-by-click in that box: S3 lead, open.
- **Mouse this shift:** tree right-click ▸ Rename, clicks in the rename box,
  picker double-clicks, Save As list clicks, Save As
  into a subfolder by dclick, Up / Home / Project root, list wheel, Save
  button, Replace prompt Cancel + Replace onto read-only (B-008 wording
  only), Open by click + Open button, find bar double/triple-click + drag.
- **Tests:** compile 290/2; unit 763/763; contrib 132/139 (known 7);
  spex 121, 122 (3 scenarios), 33, 101, 120, 82, 74, 76, 79, 80 all green.
- **Checkpoints:** B-117 quillex 4273d5f + contrib 90f9eab; B-118 clicks
  quillex d377764 + contrib 282165d; B-118 drag quillex c515e0a + contrib
  58f2f30; B-119 quillex 05a9e09 + contrib 5d67fcc; shift docs after.

## 20261016-154501
- kind: qa
- **Full spex run** (due after 151501's TextField + SideNav changes):
  255/267, 1 skip, 11 failing in 30.8 min, all on the baseline/flaky
  list (116, 11, 22, 25, 27, 30, 58, 59, 60, 61, 82). Nothing new.
- **B-041** (S3, contrib, icon part): with a modal up (tree Delete prompt,
  Open picker) a click on File/Edit/View/Help still opened its menu under
  the scrim. IconMenu requested `:cursor_button` window-wide; now its
  background rect is the bar's hit area while every menu is shut, and it
  requests clicks only while a dropdown is open (the background then drops
  its input so bar clicks aren't delivered twice). Spex 89 new scenario
  (Open picker backdrop over the File icon). Format, compile
  290/2, unit 763/763 green; spex 89 scenario 2 RED at its given (picker
  did not open the 2nd time; maybe a regression). UNVERIFIED, no fix
  checkpoint; next shift starts there.
- **Mouse this shift:** none by hand (the full run held the port all shift).
- **Checkpoints:** shift docs + B-041 WIP snapshot, quillex fb5c202 + contrib f394c3e (WIP, do not PR).

## 20261016-162501
- kind: qa
- **B-041 finished** (S3, contrib): last shift's red spex 89 sc.2 was a REAL
  regression in the draft. Scenic's `request_input` adds to a pid's
  requests, so closing a menu never dropped `:cursor_button`; afterwards
  every bar click arrived twice and the menu opened and shut at once. Close
  now `unrequest_input(:cursor_button)`. Break-test (old input setup) red
  "the click under the backdrop opened the File menu"; green after.
- **B-089 fixed** (S3, quillex): `PathIdentity.same_file?/2` resolves every
  component; the three "already open?" lookups (BufferManager, FileAPI.open,
  save_as guard) use it; stored paths stay as opened. Unit test first (red:
  two uuids).
- **C-15 pass 2, mouse angle:** found and fixed **B-120** (S3, contrib):
  thumb drag in a 100k-line file lagged ~4.3 s (every queued move drawn,
  ~0.3 s each). TextField now applies only the newest LEADING queued
  `:cursor_pos` during a scrollbar drag. Spex 22 new spex, red first. Wheel,
  drag-select (~1 s lag, lead), type-over + undo OK.
- **Mouse this shift:** File/View icons + items, picker backdrop, tree
  right-click ▸ Delete, Word Wrap tick, Text Size slider drag, Zoom +,
  picker double-clicks through `links/nested_link`, big-file wheel,
  scrollbar drag, drag-select. Lead: clicking another icon while a menu is
  open closes it (pre-existing, C-16 lead).
- **Tests:** compile 290/2; unit 764/764; spex 89+13 5/5, 03+09 10/10, 22 3/3;
  contrib icon_menu 24/26 (2 known LayoutTest failures).
- **Checkpoints:** B-041 contrib ce09a5e (+ quillex 0148b6c docs); B-089
  quillex b9ed546; B-120 contrib 1130474 + quillex 2df223d; shift docs after.


## 20261016-164501
- kind: qa
- **Full spex run** (due after B-120's TextField change): started 16:45,
  log `qa/.runtime/spex-20261016-164529.log`. 256/267 in 30.7 min, 11
  failing: 04 ×2, 11 modified, side_nav wheel, 30 feedback, global journey,
  59, 60_demo, 58 streaming, 82 Save As replace (all baseline) and NEW:
  89 sc.2 :100 "the backdrop click should cancel the picker" (B-041's
  scenario from shift 53; passed alone then; order?). Next shift: first.
- **B-121 filed** (S4, spex honesty): spex 30 "feedback can be disabled"
  sends Ctrl+C into the open View menu (IconMenu captures keys), so it
  copied nothing (the run's left value: "copy", an earlier scenario's).
  Esc added after both ticks; spex 30 alone 6/6 green.
- **Tests:** format ok; compile 290/2; unit 764/764; spex 30 6/6.
- **Checkpoints:** B-121 quillex 2164416 (+ shift docs, B-035 draft patch).
- **B-035 fix drafted, not applied** (S3, quillex+contrib): written during
  the run, against copies in `/tmp/quillex_qa/b035`, so the suite didn't
  pick up half-done edits. `qa/patches/B-035-draft.diff` = 6 files + spex
  123 (`patch --dry-run` clean). Design in the B-035 entry: the bar casts
  its replacement + focused field up; root keeps them; the renderizer seeds
  a re-created bar with them and `query_selected: false`.
- **B-019 lead** (code reading, spex honesty sweep): spex 04's
  `toggle_word_wrap` leaves the View menu open, which eats the Ctrl+End of
  "Word Wrap Scroll" (B-116's mechanism). Sweep of every View-menu tick in
  the spex: 04 (word wrap), 26, 30, 40_word_wrap, 42, 44 tick without an
  Esc; 26/30/40/42/44 then don't send keys straight into the menu (unchecked
  by running), 04 does.
- **Mouse this shift:** none by hand (the full run held the port).

## 20261016-172501
- kind: qa
- **Item 0, spex 89 sc.2 (full-run-only failure): a REAL bug, B-122** (S3,
  quillex). 89 passed alone; by hand: a status message clearing while the
  Open picker is up re-adds `:icon_menu` / `:cursor_pos_label` at the END
  of the root graph (renderizer z-order path), above the picker's
  backdrop: a click on the File icon opened the File menu OVER the picker.
  Fix: re-add them only when no modal is up (`modal_open?/1`). Spex 89
  sc.3, red first. Leads: the status strip (no input) and the file nav's
  resize handle (input; re-added on every render) still land above modals.
- **B-035 applied → verified in part → REVERTED** (patch -R). Spex 123 red
  on old code as predicted; with the draft the replacement survives
  (and the zoom route keeps replacement + focus, by keyboard), but 123
  stayed red: the View ▸ File Navigator row lies over the find bar and
  clicked its query field → **B-123** (S3, contrib+quillex), confirmed
  independently (View ▸ Line Numbers over the replace row moves the
  keyboard to the replacement). Fixed: root forwards dropdown open/close
  to the bar; the bar + fields ignore clicks while a menu is open, and
  refocus the current field when it closes (the icon click had already
  blurred it). Spex 124, red first (`abc abc abc`), then `aZc` mid-fix.
- **Mouse this shift:** File icon + Open, File icon under the picker
  backdrop, View icon + Line Numbers / File Navigator rows over the find
  bar. Keyboard: Ctrl+Z status, Ctrl+H bar, chrome zoom Ctrl+-/Ctrl+0.
- **Format gotcha:** `qa format` reformatted unrelated lines of contrib
  `search_bar/renderer.ex` while the B-035 patch touched it; restored by
  targeted edit (STATE env note).
- **Tests:** compile 290/2 throughout; unit 764/764 (one run 763: the
  known external_file_sync flake, 8/8 alone ×2); spex 89 3/3, 13+68+51+82
  7/7 (B-122); 123 red/red (B-035, reverted); 124 1/1, 51+52+86+13+68
  12/12 (B-123).
- **Checkpoints:** B-122 quillex 86c4b51; B-123 quillex 3bd2e51 + contrib
  3194f26; shift docs after.
- **B-035 FIXED (late, same shift):** draft re-applied on top of B-123;
  spex 123+124+51+52+79+86 10/10 (123 had been red on old code); unit
  764/764; hand check by mouse (View ▸ File Navigator keeps `X` + :replace).
  Checkpoint quillex 93350f7 + contrib e03efb5. Full spex run due next.

## 20261016-175501
- kind: qa
- **Item 2 (STATE next-up 1), B-123's re-create lead: NOT a bug.** A bar
  re-created by View ▸ File Navigator with the menu still open has
  `overlay_open: true`: the re-created IconMenu re-sends
  `{:dropdown_opened, …}`. By hand (mouse) a 2nd tick over the new bar's
  replace row toggled Line Numbers and `q` then went into the query.
- **B-124 found on the way** (S3, quillex): a bar opened by Ctrl+F / Ctrl+H
  is added at the END of the root graph (renderizer incremental path), so it
  was painted over the File/Edit/View menus (New/Open, Undo/Redo, File
  Navigator/Line Numbers/Word Wrap hidden) until the next status message
  re-raised the icons. Fix: delete `:icon_menu` before the bar is added (no
  modal up), so `render_top_bar` re-adds it last. New TestHelpers fn
  `ScriptInspector.extract_rendered_text_in_paint_order/0`; spex 125, red
  first (paint order), green after.
- **B-019 (STATE next-up 2):** Esc added around spex 04's `toggle_word_wrap`;
  04 alone 3/4, "Word Wrap Scroll" still red and REAL → **B-125** (S3,
  contrib, open): wrap ON pushes the caret below the view, Ctrl+End at the
  end does not scroll (typing does). Suspects read, file:line in the entry.
- **Mouse this shift:** View/File/Edit icons and rows over the bar, File ▸
  Open + backdrop click on the File icon, View ▸ Word Wrap. Keyboard:
  Ctrl+F/H, Esc, Ctrl+End/Home, typing, Ctrl+V.
- **Format gotcha again:** `qa format` re-flowed contrib `search_bar/renderer.ex`
  (arrow `line` calls, a blank line); restored by targeted edit.
- **Tests:** compile 290/2; unit 764/764; spex 125 red→green;
  125+124+123+52+51+89 5/6 (89 sc.2 red in that random order; 89 alone 1/1;
  125+89+52 3/3); 04 alone 3/4 (B-125).
- **Checkpoints:** B-124 quillex d950046; B-019 quillex 5f3e7a4 (contrib
  unchanged, e03efb5); shift docs d0bb62f.

## 20261016-181501
- kind: qa
- **B-125 (STATE next-up 1) FIXED** (S3, contrib): `TextField.handle_put({:update_settings, …})`
  rebuilt the layout but never looked at the caret, so wrap ON (a row per
  long line above it) pushed a visible caret below the view. New
  `State.cursor_on_screen?/1`; a caret on screen before the reflow and off
  it after is brought back (`ensure_cursor_visible`). Refined the same shift
  to "only if the reflow pushed it off" (hosts resend settings on renders
  that change nothing; the first version could nudge the view by the
  half-line air / pull a sideways-scrolled view back).
- **B-126 found + FIXED** (S3, contrib, split from B-125): a motion key that
  leaves the caret in place (Ctrl+End at the end, End at a line end) after a
  wheel scroll did nothing. TextField now flags a forwarded caret motion
  (`reveal_caret_on_next_snapshot`) and the store's answer reveals the caret
  even unchanged; a buffer switch still never reveals. Root already routes
  Ctrl+Home/End through the pane, so no Quillex code changed. Spex 126 (new),
  break-tested red → green.
- **Mouse this shift:** View ▸ Word Wrap by mouse; wheel scrolling. Keyboard:
  Ctrl+V, Ctrl+End, End.
- **Hand checks (:78):** wrap toggled by mouse with the caret on the last
  line → caret stays in view; wheel to top + Ctrl+End / PageDown at the end
  → view returns to the caret; `qa errors` clean throughout.
- **Tests:** compile 290/2; unit 764/764; contrib TextField 29/29 (incl. new
  `text_field_cursor_on_screen_test.exs`); spex 04 3/4 → 4/4; spex
  126+36+17+04 12/12; final code 04+126 5/5. Spex 126 break-tested.
- **Checkpoints (one fix each):** B-125 contrib 7578ca5 + quillex f066e44;
  B-125 follow-up contrib beefe49 + quillex 5782a13 (split by writing the
  7578ca5 file versions + the follow-up hunk, checkpointing, restoring);
  B-126 contrib 7ce252e + quillex 38d3d8f; shift docs: see refs/qa/latest.
- **B-127 found + FIXED** (S3, quillex, STATE next-up 2 lead, by MOUSE): a
  status message clearing under the Open picker re-added the file nav resize
  handle above the backdrop; a drag on it resized the tree under the modal
  (250 → 500). Renderizer now keeps the handle in place while `modal_open?`
  (z-order and incremental paths), like B-122's icons. Spex 127 (new),
  break-tested red ("navigator 250 → 500") → green; 127+89+31 3/3; unit
  764/764. Checkpoint quillex bfb21e7.
- **Gotcha:** `cp` of a /tmp copy back over a source file is permission-denied;
  restore break-tests with the reverse targeted python edit (assert counts).
- **Next:** the full spex run is due (shift 58, TextField changed twice).

## Shift 20261016-184500
kind: qa
- **Charter / work:** the scheduled FULL spex run (due: TextField changed twice in shift
  57); the app's port was held all shift, so the rest was code reading.
- **Full run (18:45:18, 1925.7 s, `qa/.runtime/spex-20261016-184518.log`):** 261/273,
  1 skipped, 12 failing. Baseline/flaky (10): 11 modified, scrollbar_drag Shift+Scroll,
  model_conformance, side_nav wheel, global journey, 58 streaming, 59 loading, 60_demo,
  82 Save As replace, 89 backdrop. NEW (2, not yet run alone): BigFileMultilineDelete
  (B-109) and ProjectSearch "Skipped matches make Replace All reviewable". Scroll watch
  list (04, 17, 35_folding, 36, 111/115) all green.
- **B-122 family (STATE next-up 2): closed by code read.** Tab bar is updated in place
  (`render_tab_bar` messages the survivor); search bar re-created only on a side-pane
  toggle / chrome zoom, side pane only on a toggle, and a modal's `capture_input(:key)`
  blocks both. Only the display-only status strip still paints over a backdrop (S4
  lead already in B-122; not filed).
- **Spex honesty, menu ticks:** 37 and 39 clean (no keys after a tick); File/Edit/Help
  hold only Items, which close on click. Sweep DONE (CHARTERS pass-2 note).
- **B-128 filed (triage, S1 if it reproduces):** project Replace on a mode-444 or
  since-deleted result file raises `File.write!`/`read!`/`stat!` inside
  `ProjectSearchStore.handle_cast`; the store restarts empty with no message after
  earlier files were rewritten. NOT reproduced (no app this shift): repro commands,
  fix idea and a ready unit test are in the entry.
- **Mouse this shift:** none (no hands-on testing: the run held the port).
- **Tests:** no code changed. compile 290/2 at shift start.
- **Checkpoints:** shift docs only (see refs/qa/latest).
- **Next:** reproduce + fix B-128 (STATE next-up 1).

## Shift 20261016-192502
kind: qa
- **Charter / work:** STATE next-up 0 (the 2 new full-run reds) and 1 (B-128, S1).
- **Next-up 0:** 116 big-file multiline delete alone 1/1; 41 project search alone 7/7:
  both flaky-in-full-run, not regressions (STATE updated).
- **B-128 reproduced and FIXED (S1, quillex):** by mouse on :78 (pane query, ▸ caret,
  replace field, Replace All, prompt button): `File.Error ... readonly.txt: permission
  denied` killed `ProjectSearchStore`; results gone, no message. Now the disk is a
  boundary in `Project.replace_matches` (stat/read/write → `failed: [{path, posix}]`),
  and `do_replace` shows an `:error` status naming the file and reason; other files
  are still replaced, the pane keeps its results. Deleted-file variant replayed too.
  Unit test red first; spex 128 by mouse; break-test red → restored.
- **Spex lessons:** a spex's project is the whole sandboxed cwd (logs + spex sources):
  a fixed token matched the spex's own source; Replace All mid-walk took only the rows
  already on screen. Run-time token + wait for "of 2" with no "searching". Spex 41
  leaves the project rooted at its temp dir: new `AppReset.reset_project_root!/0`.
- **Format gotcha hit again:** `qa format` re-added the 2 unrelated hunks in contrib
  `search_bar/renderer.ex`; restored by targeted edit (contrib diff back to before).
- **Mouse this shift:** the whole B-128 repro + both hand replays + spex 128.
- **Tests:** unit 765/765; compile 290/2; spex 41+91+128 9/9 twice (random orders); 74 1/1.
- **Checkpoints:** B-128 quillex 08cbeb5; B-008 quillex 6a4f085 (contrib unchanged 7ce252e); docs after.
- **Debounce lead (old rows + new query in the 150 ms window):** by mouse, Regex on,
  `needle` → type `(` then click a row's Replace: 399 ms apart (qa's floor), no crash,
  file untouched. Not humanly reachable (keyboard→mouse, or toggle→row, inside 150 ms).
  Left as a code hazard (`regex_at?` `{:ok, _} = compile(new_query)`), not filed.
- **B-008 FIXED (S4, core, same theme):** the entry's ready patch, `save_failed/1` at the
  4 save-error sites → "Save failed: permission denied". Spex 74 tightened (break-test
  red "Save failed: :eacces" → restored). Replayed by keyboard (Ctrl+S) and mouse
  (File ▸ Save). Formatted with `qa format FILE…` (only my files: no contrib hunks).
  Checkpoint quillex 6a4f085. Rename wording ("Rename failed: :invalid_name") left open.
- **Next:** C-10 NOT-yet, then pass 2 on the core (STATE).

## Shift 20261016-194501
kind: qa
- **Charter / work:** STATE next-up 2, C-10 NOT-yet: the Help menu and zoomed chrome over
  the find bar; F3 + highlight on zero-length regex matches.
- **Checked fine:** Help menu draws over the bar (100 % and 150 % zoom); a click on
  Help ▸ About over the bar's × does not reach the bar; keys typed WHILE About is up go
  nowhere; `^` (Regex on) matches draw as a thin mark, F3/Enter step and wrap.
- **B-129 FIXED (S3, quillex):** About / Keyboard Shortcuts opened from the find bar
  closed with the keyboard on the DOCUMENT (next keys edited the file). Now
  `help_dialog_return_owner/1` gives it back to the bar when the bar owned it; the
  tree still goes to the document (B-094, spex 33 green) → Q-039 asks about the tree.
  Spex 129 red first, break-test red, restored. Checkpoint quillex 613cff6.
- **B-130 FIXED (S4, contrib):** Ctrl+H inside the bar moves to the replacement (by
  design) but did not select it; now selects, like Ctrl+F (B-030). Spex 130 red first.
  Checkpoints contrib fbbb9ce, quillex 4b8fb15.
- **B-131 filed (S4, open, peripheral):** at 150 % chrome zoom the bar's box grows but
  its fields/toggles/text don't.
- **B-132 FIXED (S3, contrib):** Shift+F3 did nothing with the document clicked (only
  the bar bound it). One TextField `input_to_buffer_action` clause → `:find_prev`.
  Spex 132 (real key events) red first. Checkpoints contrib ed62928, quillex 0c4e525.
- **B-133 FIXED (S3, quillex), from the zero-length lead:** F3/Shift+F3 stepped the
  stored match index, ignoring the caret: click line 3, F3 → line 2. `Search.next/1` /
  `previous/1` now start from the cursor. 3 unit tests red first; 2 reducer tests that
  set the index without the caret updated; spex 132 scenario (break-test red
  `F3 went to {2, 2}`). Unit 768/768. Checkpoint quillex 11fa7e8.
- **Mouse this shift:** Help icon + rows, regex toggle, document clicks, spex 129 by mouse.
  Keyboard: Ctrl+F/H, Tab/Shift+Tab, F3/Shift+F3, Ctrl+Alt+Enter, zoom keys.
- **Tests:** unit 765/765 (×3), 768/768 after B-133; compile 290/2; spex 132+06+12+79 green; spex 129+124+33 3/3; 79+86+12+50+123+130
  10/10; 132+06+51 green. No full run (due shift 62).
- **Checkpoints:** quillex 613cff6, 4b8fb15, 0c4e525, 11fa7e8; contrib fbbb9ce, ed62928; docs after.

## Shift 20261016-201501
kind: qa
- **Charter / work:** STATE next-up 1, the B-133 lead: find-bar Replace (one) vs the
  caret (C-10); then pass-2 mouse checks on the project pane fields.
- **B-134 filed (S2, BLOCKED):** caret on line 3, the bar's Replace (icon or Enter)
  rewrote line 1's match (the stored index). Fix written (`Search.replace/2`: the
  match at the cursor, else `next/1`, no edit), 2 unit tests red → green. By mouse
  it failed: B-136 makes each Replace click also click the document, so the press
  only ever "went to the next match". Reverted (byte-exact vs refs/qa/latest), held
  in `qa/patches/B-134-replace-at-caret.HELD.txt`.
- **B-136 filed (S3, blocked Q-040):** with the document focused, a click on any bar
  button also clicks the document: × moves the caret to line 2's end; → / ← step
  from the row under the button (since B-133). Fix needs a TextField click-only
  exclusion area (public API) → Q-040 with a recommendation.
- **B-135 FIXED (S4, contrib):** the semantic layer registered the Replace button
  21 px left of its icon (stale hand-laid geometry); now from `State.widgets/1`.
  Spex 135 red first (`["cat dog cat"]`), green; spex 12 green.
  Checkpoints contrib a66b7f9, quillex 9b1042b.
- **Checked fine:** project pane query + replace fields by double-click and drag
  (typing replaces the selection); PageUp on line 1 after a wheel scroll; File/Edit
  menus at 900x600 with the project pane open (fit, clear of the pane).
- **B-137 filed (S4, open, contrib):** a long query runs under the Aa / .* toggles
  (end + caret hidden). Same cause as B-045 (re-reproduced; cause added to its entry).
- **Mouse this shift:** bar Replace/All/→/× icons, document clicks, pane ▸ caret,
  field double-click + drag, wheel. Keyboard: Ctrl+H, Tab, Enter, Ctrl+Z/Shift+Z, PageUp.
- **Tests:** unit search+reducers 286/286 (with B-134, then reverted); unit 768/768;
  compile 290/2; spex 135+12 4/4. No full run (due shift 62).
- **Checkpoints:** contrib a66b7f9, quillex 9b1042b; docs after.

## Shift 20261016-203501
kind: qa
- **Charter / work:** the scheduled FULL spex run (shift 62; B-132 touched a TextField
  keymap clause); the app's port was held all shift, so the rest was code reading.
- **Full run (20:35:21, 1959 s, `qa/.runtime/spex-20261016-203521.log`):** 267/278, 1 skipped,
  11 failing. Baseline/flaky (10): 11 modified, side_nav wheel, scrollbar Shift+Scroll, 116,
  global journey, 58 streaming, 59 loading, 60_demo, 82 Save As Esc, 89 backdrop. NEW (1):
  75 "F3 after clicking back into the document" red ALONE too (6 s): the spex expects
  index stepping; B-133 made F3 go from the caret. Stale spex, not a product bug: update it.
- **B-045 + B-137 (S4, contrib): fix DRAFTED, not applied:**
  `qa/patches/B-045-B-137-query-stops-before-toggles.DRAFT.diff`. `:search_field` stays
  the box (spacing test, hit test unchanged); only the query TextField's frame narrows to
  stop before Aa (`border_sides: [:top, :bottom, :left]`), the chrome draws the box's end
  round the toggles, and a toggle click hands focus back (TextField blur/focus keep the
  selection). A first design narrowing the widget itself would have broken
  `search_option_spacing_test`. SearchPane has the same layout (state.ex:339): to check.
- **Code lead (possible S1/S2, project search; NOT reproduced, no app):** a pane Replace
  splices the rows on screen with the query IN THE BOX (`do_replace` → `view.query`), but
  for 150 ms after each keystroke (and until the new search's first partial) the rows
  answer the previous query. Regex on: an invalid new query → MatchError in the store;
  a valid one that misses the old spots → `Search.expand` MatchError in the BUFFER process
  for an open file. Sibling: open-buffer splices skip B-104's `found_at?` check, and rows
  refresh only 400 ms after a buffer edit. Draft fix + draft unit test + repro plan:
  `qa/patches/project-replace-stale-query.DRAFT.diff`.
- **Mouse this shift:** none (no hands-on testing: the run held the port).
- **Tests:** no code changed in the worktrees (drafts live in qa/patches only).
- **Checkpoints:** shift docs only.
- **Next:** reproduce the stale-query lead (unit test is deterministic), then B-045/B-137.

## Shift 20261016-211501
kind: qa
- **Charter / work:** priority 1 (spex 75 stale after B-133), then the project-replace
  stale-query lead (C-04), then B-140 found on the way.
- **Spex 75:** 3rd scenario now follows B-133: assert the click lands between the first two
  matches (col 2..6), F3 → {1,7} (stored index or a doubled F3 both give {1,13}). Green alone.
  Checkpoint quillex 06f3d1c.
- **B-138 (S1, FIXED):** Replace after a query change ran the box's NEW query over the OLD
  rows → `ProjectSearchStore` MatchError crash (invalid regex on disk files; a different
  regex through an open buffer's `{:action_failed, …}`). Store keeps `raw_search` (the
  rows' {query, opts}); `do_replace` + `refresh_dirty` use it. 2 store unit tests, red
  first. Not reachable by hand on :78 (one `qa` call ≈ 400 ms > the window). Q-041 asks
  whether stale "searching…" rows should act at all. Checkpoint quillex 889bbee.
- **B-142 (S1, FIXED):** B-138's sibling: an open buffer's matches were spliced blind;
  insert `X` then Replace before the 400 ms row refresh → `Xand yetae`. `splice_buffer`
  now filters with `Search.found_at?` like the disk path (B-104). Unit test red first.
  Spex 128, 87, 41 green. Checkpoint quillex 1f583db.
- **B-140 (S3, FIXED, contrib):** a click on the search pane's › / ‹ or its empty
  background left the keyboard nowhere (the query blurs itself on an outside click;
  the pane ignored `{:focus_lost, …}`). The pane re-focuses its current field while it
  holds the keyboard. Spex 136 red first, green after.
- **Filed:** B-139 = duplicate of B-049 (regex error overflow, still open); B-141 (S4
  triage, contrib: bracket-match boxes in the pane's replace field, even unfocused;
  blocked on Q-042: a TextField default).
- **Mouse this shift:** pane toggles Aa/.* (keep the keyboard: they sit inside the query's
  frame, B-137), › Next, row Replace, empty pane background; keyboard: Ctrl+Shift+F, typing.
- **Tests:** unit 771/771 (768 + 3); compile 290/2; spex 75, 136, 128, 87, 41 green.
- **Checkpoints:** quillex 06f3d1c (spex 75), 889bbee (B-138), 1f583db (B-142),
  contrib 35e623f + quillex 62b8dd7 (B-140); docs after.
- **B-045 + B-137 (S4, FIXED, contrib):** draft patch applied as is; spex 87 new scenario
  red first (`["a=1, b=2"]`), green after; long-query shot ends before Aa. Spex 12, 86,
  130, 135 green; contrib search tests 6/6. Checkpoint contrib 6a73801 + quillex cdd4d98.
- **B-141 → Q-042** (one-line fields: TextField default `show_matching_brace`).
- **Next:** B-045's unchecked bits (zoom shot, SearchPane query same layout), then pass 2.

## Shift 20261016-213501
- **kind: qa** · Charter: STATE next-up #1, B-045/B-137 follow-ups (C-10 / C-04, mouse),
  then pass-2 keyboard-after-mouse on the tree (C-05, B-140's twin).
- **B-143 (S3, FIXED, contrib):** the project pane's query had the find bar's layout: a
  long query ran under Aa / .*, and a toggle click was a click in the text (caret under Aa;
  Ctrl+A, click Aa, `zz` → `…0123456zz789`). Same treatment as B-137: the TextField's frame
  stops before Aa, `border_sides` drops the right edge, `query_box_end/2` draws the box round
  the toggles; B-140's focus_lost handler hands the keyboard back. Spex 137 new, red first
  (`seed4100typed4164`), green after; 136, 64, 110 green; 41 alone 7/7 (its "Skipped…" flake
  showed when run with 110). Gap clicks between/after the toggles keep the caret.
- **B-144 (S4, filed, READY patch):** any zoom step re-creates the find bar's fields; a long
  query is then drawn from its start with the caret out of sight (TextField init never
  calls `ensure_cursor_visible`). One-hunk patch checked by hand, then PUT BACK (touches
  every direct field's init; needs a black-box spex). `qa/patches/B-144-…diff`.
- **B-145 (S2, filed, contrib side_nav):** after a click in the tree, Down/Up move
  `focused_id` but the ring stays on the clicked row; Enter opened the invisible row
  (`data.json` while the ring sat on `code`). With the 250 px pane each Down also sets
  `scroll.offset_x` (22.6) and the rows drift right, chevrons clipped. Cause read only.
- **Not a bug:** the tree's empty-area click keeps the keys with their owner (doc or tree);
  the purple editor background is the default `:medium_slate_blue` (`theme.ex:30`).
- **Mouse this shift:** pane toggles, gap clicks, tree rows, tree empty area, the sidebar
  resize handle (drag), View ▸ File Navigator. Keyboard: Ctrl+Shift+F, Ctrl+F, Ctrl+A,
  Ctrl+= / Ctrl+0, Home, Down, Enter, typing.
- **Tests:** unit 771/771; contrib search tests 6/6; compile 290/2; spex 137, 136, 64,
  110, 41 green.
- **Checkpoints:** contrib 4e565ca + quillex f7e1299 (B-143); docs after.
- **Next:** B-145 (S2), then B-144's patch with a spex, then pass 2.

## Shift 20261016-215501
- **kind:** qa
- **Work:** B-145 (S2, core: file tree keyboard after a mouse click), first on the baton.
  No new INBOX items; Q-040/041/042 still unanswered.
- **B-145 (S2, FIXED, contrib side_nav):** two causes, each pinned by a unit test that failed
  first (`test/components/side_nav_keyboard_focus_test.exs`, 3 tests). The ring is drawn only
  by the full render, and `update_render/3` restyled row fills on a focus move (and on a
  focus move that also scrolled, only moved the scroll transform): a `focused_id` change is
  now a full re-render, ahead of the scroll branch. `auto_scroll_to_item/2` scrolled
  sideways because row bounds are a fixed `280 - x` wide (wider than the 250 px pane), and
  only indented rows drifted (a depth-0 row clamps to 0): it now keeps `offset_x`.
  Spex 138 (click `config/` by its row text, RealKeys Down ×2 → ring on `dev.exs`, Up →
  `config.exs`) via new `ScriptInspector.extract_focus_ringed_texts/0`; break-tested red
  ("ringed [\"config\"]") and restored by targeted edit. Live replay on :78 good (ring on
  `empty_dir` after 2 Downs, offset_x 0; Up + Enter opened `file with spaces.txt`).
- **Spex gotchas learned:** tree row GROUP ids have zero screen bounds (use the
  `item_text_<path>` id to click); a View-menu toggle row leaves the menu open (Esc it);
  Scenic compiles a `fill: :clear` + stroke rect to `{:draw_rect, {w, h, :fill_stroke}}`;
  the rect module is `Scenic.Primitive.Rectangle`.
- **Mouse this shift:** View ▸ File Navigator, tree row clicks. Keyboard: Down, Up, Enter, Esc.
- **Tests:** unit 771/771; contrib side_nav 11/11; compile 290/2; spex 138, 10 green; 27's
  thumb-drag scenario red with and without the fix (baseline "side_nav wheel").
- **Checkpoints:** quillex 0ecd1c1 + contrib 392f78f (B-145).
- **Pass 2 on C-05 (keyboard after a click):** Right on an open folder enters it, Right on a
  closed one opens it, Left closes / goes to the parent, Home/End scroll and ring correctly.
  **B-146 (S4, FIXED):** End left the last row half under the horizontal scrollbar (auto-scroll
  margin 4 px, the bar covers ~16): `State.bottom_clearance/1` + unit test (red 392 vs 408);
  no spex (needs absolute script positions). Checkpoints quillex 4a409ab + contrib 6ed154d.
  **B-147 (S4, filed):** PageUp/PageDown do nothing in the tree (no leak to the document).
- **Q-043 (new):** the tree has no keyboard rename/delete (F2/Delete bound only inside the
  rename box); the context menu's Delete acts on the click selection, not the ring. Asked.
- **B-148 (S4, filed):** Shift+Down/Up in the tree move the ring, never extend the selection.
- **Docs checkpoint:** quillex 967f707. **Next:** full spex run (due shift 66), B-144, Q-043.

## Shift 20261016-221501
- **kind: qa** · Full spex run (due shift 66) + C-05 pass 2 (tree keyboard), code while it ran.
- **Full spex run** (221522, 33.1 min): 270/281, 1 skipped, 11 failing. All baseline except
  **136**: spex 128 leaves its token query in the project search pane (survives
  `AppReset.reset!`), so 136's "needle" became "qbx77250tokneedle" → no matches. Ready patch
  `qa/patches/spex-136-select-query-before-typing.diff` (Ctrl+A before typing, as 137 does).
  58 and 82's flake passed this time.
- **B-147 (S4, fixing):** tree PageUp/PageDown move the focus a page (view rows − 1), clamped,
  auto-scrolled (`reducer.ex` + `side_nav.ex` clauses); unit test added, 5/5; compile 290/2.
  Hand replay and spex 10/138 NOT done (time). Checkpoint quillex 5bb1762 + contrib e178b32.
- **B-148:** ready patch `qa/patches/B-148-tree-shift-arrows-extend-selection.diff` (unit test in
  its header), not applied. **B-144:** spex draft `qa/patches/B-144-spex-139-draft.exs`, not run.
- **Lead (code only):** the tree gets the keyboard only from a click / `focus_taken`; View ▸
  File Navigator just shows it. Reproduce keyboard-only next, then ask (with Q-043).
- **Mouse this shift:** none (the port was held by the run). **Tests:** unit 771/771; contrib keyboard
  test 5/5; compile 290/2.

## Shift 20261016-225501
- **kind: qa** · Priority 2 (WIP): finish B-147; then the queued B-148 and B-144 (C-05/C-10 pass 2).
- **B-147 (S4, FIXED):** hand replay on :78: PageDown code → many/file_30.txt → no_newline.txt
  (scrolls, ring above the h-scrollbar), PageUp back to code, clamps; document untouched; spex
  10 + 138 green. Checkpoint (from last shift) quillex 5bb1762 + contrib e178b32.
- **Spex 136 honesty:** applied `qa/patches/spex-136-select-query-before-typing.diff` (Ctrl+A
  before typing); 128 + 136 green together (order unlogged). Checkpoint quillex 6e0461a.
- **B-148 (S4, FIXED):** the ready diff was malformed (hunk counts), applied by targeted edits:
  `Reducer.handle_key_down/2`, `handle_key_up/2` + Shift → `State.select(…, [:shift])`; side_nav
  passes mods. Unit red→green (6/6). Spex 138 gained "Shift+arrows in the tree extend the
  selection" (right-click ▸ Delete must say "Delete 3 entries?"; Esc before asserts); break-test
  red ("Delete 1 entry?"), restored → 10 + 138 6/6. Replay by MOUSE + keys: click, Shift+Down ×3,
  right-click ▸ Delete names 3 rows. Checkpoint quillex e58c179 + contrib d8c856e.
- **B-149 (S4, filed):** the tree context menu's semantic bounds are child-local (62 px high).
- **B-144:** spex draft v2 (`qa/patches/B-144-spex-139-draft-v2.exs`) ran: lookup fixed (bar origin
  + field offset), setup fixed; red for the WRONG reason, B-150. Patch still NOT applied.
- **B-150 (S3, FIXED):** at 110 % chrome zoom a click 8 px inside the drawn query box went
  through: the next key typed into the document. Cause: the root re-sent the bar's overlay rect
  to the editor pane only on open/replace-row/keyboard, not on a zoom. Fix: one hunk in the
  view-snapshot handler. Spex 139 (red without, green with); 139+123+52+12 6/6. Checkpoint
  quillex 208ba08.
- **Mouse this shift:** View menu, tree clicks, right-click menu, find-bar field clicks.
- **Tests:** unit 771/771; contrib keyboard 6/6; compile 290/2; spex 10, 138, 128, 136, 139, 123, 52, 12 green.

## Shift 20261016-232501
- **kind: qa** · Priority 2 (queued WIP): B-144; then STATE's leads: C-05 keyboard-only tree
  reach, B-150's resize sibling; then item 7 (core S4): B-108.
- **B-144 (S4, FIXED):** spex 140 from draft v2, RED for its own reason ("Q first"); ready patch
  applied by hand to contrib `text_field.ex` init (`ensure_cursor_visible` for a `:direct` field
  given `initial_cursor`) → green; 140 + 122, 12, 137, 86, 87, 33 green; contrib text_field
  reducer tests 17/17. Hand replay at 110 % and 100 %; Save As box still selects the stem.
  Checkpoint quillex 7dadc43 + contrib 399793f.
- **B-151 (S3, filed, blocked Q-044):** keyboard only, the tree can't be reached (no key shows
  or focuses it; View ▸ File Navigator leaves the keyboard in the document) and Esc doesn't
  leave it. Recommendation VS Code's Ctrl+Shift+E / Ctrl+B / Esc (Sublime's Ctrl+0 is zoom reset).
- **B-152 (S3, FIXED):** a window resize left the open find bar at its old place (off a
  narrowed window) and its click-exclusion rect stale. Fix: renderizer moves the bar node's
  translate on update; `resize_viewport` refreshes the overlay rect. Spex 141 red first; break-test
  of the rect hunk alone red; 141, 139, 21, 12, 07, 123, 140 green. Checkpoint quillex a240f36.
- **B-108 (S4, FIXED):** a tree click on a FIFO / dangling link / link loop now says why
  (File ▸ Open wording for non-regular files); folders stay silent. Spex 142 (break-test red);
  142, 138, 33 green; `qa hostile` replay. Checkpoint quillex 7baf6c8.
- **Mouse this shift:** View menu toggles, tree row clicks (FIFO, links, folders), find-bar query
  clicks after zoom and after resize. Keyboard: Ctrl+B / Ctrl+Shift+E / F10 / Ctrl+K probes.
- **Tests:** compile 290/2; unit 771/771; spex 140, 141, 142 new; no full run (due shift 69).
- **After the fixes (by hand):** replace row open + resize to 1000 and 900 wide: bar follows
  (left 508 / 408), a click in the replacement takes `R`, document clean (`scratch/rs900.png`);
  project search pane at 900x600 lays out cleanly (`scratch/ps900.png`). No errors.

## Shift 20261016-234501
- **kind: qa** · STATE item 1: the scheduled FULL spex run (due: shift 68 changed contrib
  TextField init, B-144). Started 23:45:22; result below. App held, so code reading only.
- **Full run (234522, 2014.6 s):** 276/286, 1 skipped, 10 failing: 116, 11, scrollbar
  Shift+Scroll, side_nav wheel, journey, 59, 60_demo, 61, 89, 82: all on the baseline list, no
  new failure from shift 68's TextField init change (B-144). Save-race repro NOT run (time).
- **Code reading (no code changed):** B-149 re-diagnosed: Scenic's SSM compiler stores the tree
  context menu's rects component-local by design (`Semantic.click_element` projects them through
  the scene chain); raw `screen_bounds` readers (SemanticProbe, element_at_point) are what is
  wrong → fix in test/support. B-115 plan (replay the last drag pointer on a 50 ms tick: the
  existing motion clause already autoscrolls). B-077 exact hunks. B-074 root cause corrected:
  the event never reaches the root (contrib SearchBar/SearchPane catch-alls swallow it); no
  honest status reader exists, so its spex reads the drawn status text. **Q-045** filed (B-080's layout choice: permanent
  status bar recommended) → B-080 blocked. **B-153** filed (S4: the disk watcher says
  "Cannot read x: :binary_file", raw atoms; seen in B-016's repro, wording never filed).
  Lead for STATE next-up 0: Ctrl+S / Ctrl+G in the find bar likely dropped (not reproduced).
- **Save race lead (possible S1, code read):** `Buffer.save/1` writes a snapshot, then
  `:mark_clean` sets clean_data to the CURRENT data; keys reach the buffer via PaneStore, not the
  root, so keys typed during a big file's write are marked clean, not on disk, and the watcher
  then reloads them away. Repro script + fix draft in `qa/.runtime/scratch/save_race_*`.
- Moved from STATE (env): status message under a modal: `qa type x; qa key ctrl+z`;
  zoom keys `qa key ctrl+key_minus`, `ctrl+key_0`.

## Shift 20261017-002501
- **kind: qa** · STATE next-up 00 (save-race repro), 0 (find bar Ctrl+S/G), 1 (B-077).
- **B-154 (S1, FIXED):** reproduced on :78 with `qa eval 'QaDriver.key("ctrl+s"); Process.sleep(30);
  QaDriver.type("k")'` on a 6 MB file: the `k` vanished, buffer clean (lost at 30 and 60 ms in
  the first sweep; timing-dependent). Fix: reducer `{:mark_clean, written}`; `Buffer.save/1`,
  `save_as/2` and `FileAPI.save/0`, `save_as/1` pass the lines they wrote (FileAPI also marks the
  buffer it wrote, not the active one). Unit test red first; spex 143 (8 delays) red on the old
  `save/1`, green after. Checkpoint quillex 44e235d.
- **B-155 (S3, FIXED, contrib+quillex):** Ctrl+S / Ctrl+G in the find bar did nothing (SearchBar's
  catch-all dropped the field events). SearchBar casts them on; root `handle_cast` → `do_save` /
  `show_goto_line`. Spex 144 red first (both halves), green. Checkpoints quillex 947996a, contrib
  963a932. Project pane already passes both (checked by hand).
- **B-077 (S4, FIXED):** the drafted hunks + draft spex (now 145): red first, green; message
  "…; 1 open file changed in its tab, not saved" drawn in full. Checkpoints 8b6f0ef + a15f7ce.
- **Mouse this shift:** project-pane Replace All + confirm clicks (B-077 replay). The rest keyboard.
- **Tests:** compile 290/2; unit 772/772; contrib 139/146 (the 7 old failures); spex 143, 144,
  145 new; area spex 09/29/54/71/73/100, 06/123/129/141, 128/91/87 all green. No full run (due 73).

## Shift 20261017-004501
- **kind: qa** · STATE next-up 1 (B-149), 2 (B-153, B-115), 3 (leads: close prompt's Save race,
  Ctrl+S in the other boxes).
- **B-149 (S4, FIXED, test/support):** runtime-confirmed: the tree menu's raw centre (171, 58.5),
  projected through its scene transform (171.0, 120.5) = hit-test. New
  `SemanticProbe.screen_centre/1`; `click_target/2` uses it; spex 138 clicks Delete through it.
  Break-test (no projection) red, restored green. Checkpoint quillex 56eaac0.
- **B-156 (S4, filed, contrib SideNav):** after a right-click the rows' `item_text_*` index points
  at Scenic's compiled entry (local, text-baseline bounds), so `click_element` on a row lands on
  the NEXT row (seen: ring on app.js for `code/`). SideNav re-registers after only some pushes.
- **B-153 (S4, FIXED):** `TextFile.describe_error/1`; watcher "Cannot read x: file is not UTF-8
  text" / "permission denied"; Reload's catch-all "Cannot reload x: permission denied". Spex 29
  new spex red first (":binary_file" drawn), green. Checkpoint quillex 08fe4e1.
- **B-115 (S4, FIXED, contrib TextField):** the drafted 50 ms autoscroll tick applied as written;
  spex 119 scenario 2 red first (end line 54), green. Checkpoints quillex 953ef6e, contrib 869ed13.
  TextField changed → full spex run due next shift (72).
- **Leads:** close prompt's Save uses `Buffer.save/1` (B-154-safe) → closed. Ctrl+S is swallowed
  by Go to Line (documented "owns the keyboard") and the tree rename box → **Q-046** (not a fix).
- **Mouse this shift:** tree right-click menus, View ▸ File Navigator, File ▸ Reload from Disk,
  drag-hold via Probes (B-115 replay). Keyboard: Ctrl+O/P/G/S, rename typing.
- **Tests:** compile 290/2; unit 773/773; contrib components 97/98 (old ConfirmDialog path test);
  spex 138+33 3/3, 29/72/84 5/5, 119 + 111/99/22 all green. No full run (due 72).
- Env: this OTP's `:file.format_error(:unknown)` → "unknown POSIX error: unknown" (so
  `save_failed/1`'s `~c"unknown POSIX error"` clause in the root scene never matches; harmless).

## Shift 20261017-010501
- **kind: qa** · STATE next-up 1 (full spex run, due 72), 2 (B-074), 3 (B-156 code read).
- **Full spex run** (01:05–01:39, 34.1 min): 278/290, 1 skipped, 12 failing. Baseline: 11 (2 tests) ·
  116 · 22 Shift+Scroll · 27 wheel · 58 journey · 59 · 60_demo · 61 · 82 · 89. NEW: **143** (setup:
  "the setup key did not reach the open file", 100k file + fixed 3 s sleep): run it alone next.
- **B-074 (S4, fix applied, spex NOT yet run):** contrib SearchBar (`cast_parent`
  `{:clipboard_error, id, op, reason}`), SearchPane (`{:search_pane, :clipboard_error, …}`),
  SideNav rename Ctrl+V (`{:sidebar, :clipboard_error, :paste, reason}` on `{:error, _}`);
  root `clipboard_failed/3` shows the document's words ("Paste failed: <reason>"). Spex 146 (bar +
  pane) and a spex 33 scenario (rename box) written; the full run held the app, so neither has
  run. No checkpoint yet (next shift: run, red-check, checkpoint).
- **B-156 (code read):** the row text PRIMITIVE's id is only used by `renderizer.ex:539`'s
  recolour; renaming it to `item_label_<path>` ends the collision. Draft
  `qa/patches/B-156-row-label-id.DRAFT.diff` (dry-run clean), not applied.
- **Lead (C-08, code read):** Edit ▸ Cut/Copy/Paste/Select All always go to `:buffer_pane`
  (`qlx_root_scene.ex:1751-1765`), even with a find-bar field focused. Not reproduced.
- **Mouse this shift:** none (no app time). **Tests:** compile 290/2; unit 773/773 (with B-074
  applied); spex 146 + 33 not run.
- **Checkpoints:** end-of-shift snapshot quillex c526fa5, contrib d1748f7 (B-074 only, UNVERIFIED by
  spex; next shift re-checkpoints it as "B-074: …" once 146/33 pass).

## Shift 20261017-014501
- **kind: qa** · STATE next-up 1 (finish B-074; spex 143 alone), 2 (B-156), 3 (C-08 Edit-menu lead);
  then C-04 pass 2 (stale splice, keyboard Replace All, Ctrl+P) and C-08 (popup paste).
- **B-074 (S4) FIXED:** spex 146 1/1 + 33 1/1; red-checked (root `clipboard_failed/3` emptied: 146
  and 33 both red for the right reason, hunk restored byte-identical); hand replay. Checkpoint
  quillex 02dab96 (contrib half in d1748f7).
- **Spex 143:** passes alone (17.9 s); its full-run failure was a fixed 3 s sleep on a 100k file.
  Setup now waits for the file to be the active, loaded buffer and for the key; the failure
  message names where the key went. Checkpoint quillex c513d05.
- **B-156 (S4) FIXED:** draft patch applied (row text primitive id `item_label_<path>`); spex 147
  red ("opened dev.exs, the next row") then green; tree spex 138/142/88/33 green. Checkpoints
  quillex b082ddb, contrib 8d9a62d.
- **B-157 (S3, NEW, blocked Q-047):** by mouse, Edit ▸ Paste / Select All / Copy act on the
  document while the find bar's or the project pane's query, or the tree rename box (paste
  lands in the open file), has the keyboard. Fix needs new
  direct-mode TextField actions + SearchBar/SearchPane puts → Q-047.
- **B-158 (S3, NEW, FIXED):** Ctrl+V did nothing in the Ctrl+P finder and Go to Line. Root scene
  only; spex 148 (red-checked per scenario); 78/112/144 green. Checkpoint quillex b36975b.
- **C-04 pass 2:** INVENTORY S1 "stale splice" REFUTED by mouse (row Replace + Replace All on a
  file edited after the search: skipped with a message, disk untouched, pane re-searched).
  Keyboard: Ctrl+Shift+H → Tab → Enter in the replacement = the prompt, Enter = Cancel, focus
  back to the replacement. Ctrl+P: twins/unicode/spaced names fine. **Q-048** raised (regex `\n`
  written literally in a replacement). B-001 extended: CJK is tofu in the document and in tabs.
- **Mouse this shift:** Edit menu (Paste, Select All, Copy), pane row Replace, Replace All +
  prompt, ▸ replace caret, regex toggle, tree right-click (B-156 replay). Keyboard: Ctrl+P,
  Ctrl+G, Ctrl+Shift+F/H, Tab/Enter in the pane, Ctrl+V in popups.
- **Tests:** compile 290/2; unit 773/773; spex 146, 33, 143, 147, 138, 142, 88, 148, 78, 112, 144
  all green. No full run (due 76).

## Shift 20261017-021501
- **kind: qa** · STATE next-up 2: C-08 pass 2, copy/cut FROM fields (find bar, Save As name,
  project pane, tree rename box).
- **B-159 (S2, NEW, FIXED):** Ctrl+X in a one-line field never sent `:text_changed`: the find bar
  kept searching the old query (field `wo`, `world` highlighted, 1/1), and Save As's Save BUTTON
  wrote the pre-cut name (`notes-old.txt` under a box reading `notes.txt`, skipping the Replace?
  prompt). Contrib TextField, 4 lines; spex 149 red for the right reason, then green; 121/122/
  146/148 green; hand replay (Save → Replace? prompt; project pane re-searches after a cut).
  Checkpoints quillex f2a5c23 + contrib acbea56.
- **B-160 (S3, NEW, FIXED):** Ctrl+C / Ctrl+X did nothing in the tree's rename box. Contrib
  SideNav (reducer helper + one clause); spex 150, red-checked (clause removed → "Ctrl+C copied
  nothing"; restored, `cmp` identical); 147/138/33 green. Checkpoints quillex dcb682e + contrib
  49011a6.
- **Verified fine:** Ctrl+C from the find bar query copies; project search "no matches" for
  `Spinoza` is right (no file holds it).
- **Code read:** a crash via a tuple clipboard-error reason is refuted (string errors), but a
  failing tool's reason is its STDOUT, likely empty → "Paste failed: " (C-08 lead, repro idea).
- **B-161 (S3, NEW, blocked Q-049):** with no clipboard owner (app copy, then `qa restart`), Ctrl+V
  in the document and the find bar shows a red "Paste failed: " with no reason (the tool's empty
  stdout). Fix waits on Q-049 (paste nothing quietly vs say so).
- **Q-050 raised:** a click outside the Save As picker cancels it and drops the typed name (so no
  mouse route to paste into the name). Save As box: Ctrl+Z does nothing (fine).
- **C-08 pass 2 DONE** but for answers. End-of-shift checkpoint quillex 52b050e.
- **Mouse this shift:** Save As Save button; View ▸ File Navigator; tree right-click ▸ Rename;
  Edit icon over the Save As picker (→ Q-050).
  Keyboard: Ctrl+F, Shift+Left, Ctrl+A/C/X in the find bar, Save As name, project query, rename
  box; Ctrl+Shift+F.
- **Tests:** compile 290/2; unit 773/773; contrib TextField 17/17, SideNav 6/6; spex 149, 150,
  121, 122, 146, 148, 147, 138, 33 all green. No full run (due 76).

## Shift 20261017-023501
- **kind: qa** · STATE next-up 2: B-152's leads (find bar × resize with the REPLACE row open / zoomed;
  the project pane on resize) and B-115's (a drag held ABOVE the view, past the left/right edge).
- **Verified fine:** replace row + resize to 1000 (both fields take clicks at their new place);
  zoomed 120 then resized to 1400; a status message ("Applied undo") mid-replacement keeps the
  caret; the project pane at 900×600 (divider bubble at 90 % height, by design); a drag held
  above the view (sel 169 → 86 in 1.5 s) and past the right edge (18 → 387).
- **B-164 (S4, NEW, FIXED):** a drag held in the gutter (the left edge with no side pane) never
  scrolled a long line left. Contrib TextField `past_text_edge?/3` (outside the frame OR left of
  `text_x_offset`); spex 119 scenario 3, red for the right reason ("stayed near column 3353")
  then green; 111/23/56 green. Checkpoints quillex a5c0df2 + contrib d7f1773.
- **B-165 (S3, NEW, FIXED):** in a narrow window with a side pane open the find bar kept its full
  width and spilled over the pane: the pane's ×/regex toggle clicks hit the bar's ▾ (replace row
  folded). Quillex renderizer `search_popup_width/2` clamp (2 call sites). Spex 151: v1 (× closes
  the pane) passed on the BROKEN code (the click reaches both); v2 asserts the replace row
  survives → red, restored → green; 139/140/141/21/12/07 green. Checkpoint quillex dd29c78.
- **B-163 (S4, NEW, open):** a zoom step re-creates the find bar with the caret at each field's end
  (`XSYZ` + Q → `XSYZQ`); the bar can't know the caret (no TextField caret event) → a question.
- **B-162 (S4, NEW, peripheral, open):** zoom in → resize → zoom out leaves a black gap in the top
  bar (`render_tab_bar` sends `:update_frame` only on a WINDOW frame change).
- **B-001 → Q-051:** one font family (IBM Plex Mono, 2.8 MB); the pinned driver never calls
  NanoVG's `nvgAddFallbackFont`, so CJK/emoji need an upstream driver change plus a bundled font.
- **Mouse this shift:** clicks into both bar fields after resizes; held drags (above, right edge,
  gutter) via `QaDriver.raw`; pane regex toggle / × under the bar. Keyboard: Ctrl+H, Tab, Home,
  Ctrl+= / Ctrl+- / Ctrl+0, Ctrl+Shift+F, Ctrl+P, End.
- **Tests:** compile 290/2; unit 773/773 (×2); spex 119 (3/3), 111, 23, 56, 151, 139, 140, 141, 21,
  12, 07 all green. No full run (due 76).
- **B-166 (S4, NEW, open):** after B-165, an editor ~280 px wide (640 window + pane) floors the
  find bar's query at 60 px: the query is hidden under its toggles, `.*` overlaps ←. Contrib layout.


## Shift 20261017-025501
- **kind: qa** · STATE next-up 1: the scheduled full spex run (shift 76), with code reading while it
  held the app: C-12 pass 2 (hostile timing), open core S3/S4s (B-163, B-040, B-049, B-012, B-102).
- **B-167 (S1?, NEW, triage, code read):** `close_stale_preview/2` closes the old preview from the
  scene's cached Ref (`dirty?` arrives by an edge-cast hop), while every other close path
  (Ctrl+W, the batch close, reload-if-clean) fresh-reads the buffer first. A preview typed into
  and replaced at once (Ctrl+P / next result) could lose the typing. Ready patch
  `qa/patches/B-167-preview-close-fresh-read.diff`; repro plan in the entry.
- **B-168 (S3?, NEW, triage, code read):** `Search.Filename.walk_files/5` (Ctrl+P's listing, the
  pane's name matches) has no visited set: B-101 fixed the tree and the text-search walker, not
  this one, so `parent_link -> ..` is walked ~40 levels. May be B-106's cause (its repro runs
  `qa hostile`). Ready patch `qa/patches/B-168-finder-walk-cycle.diff`.
- **B-163:** no question needed after all: TextField answers `Scenic.Scene.fetch_child/2` with its
  state and `initial_selection` takes a range; plan + draft `qa/patches/B-163-find-bar-keeps-caret.DRAFT.diff`.
- **B-040:** traced to contrib `side_nav.ex` `handle_row_click/5` (toggles a folder whatever the
  mods). **B-049:** both error clauses of `status_line/1` skip `clip/3`. Plans in the entries.
- **Questions:** Q-052 (B-012: honour nested .gitignore always / git-only / never), Q-053
  (B-102: fold one-child folder chains in the results tree / cap the indent).
- **Leads (CHARTERS C-12, C-05):** twins tabs carry only the basename, no tooltip/path anywhere
  (draft `qa/patches/twins-tab-labels.DRAFT.diff`); Go to Line ignores key repeat; a tree
  rename/move racing an ExternalFileSync poll can leave a stuck `:deleted` `!` tab (~1 ms window).
- **Mouse / keyboard:** none by hand (the run held port 9977 the whole shift). Checkpoints: none
  (no code change left in the tree).
- **Spex 119 sc. 3 (the loop's, B-164) failed in the full run: a word-wrap LEAK, not B-164.**
  "selection {1,59}..{1,1} stayed near column 1", view content_width 1952 = viewport, content_height
  684 = the 400-word line wrapped into 28 rows. Spex 40 turns Word Wrap on (:44, :88) and never off;
  `AppReset.reset_display!` reset zoom/size/modifier/search opts/Action Feedback but not wrap. Ready
  patch (test support only, applied then reverted): `reset_display!` turns wrap off when on (read first, as for Action
  Feedback). Callers checked: 04/40/46/60/114 reset before toggling, 44 idempotent, 55 in pairs.
- **B-169 (S4, NEW):** the leak above, filed as spex honesty. Sibling: 40_view_guides leaves the
  line/column highlight on (CHARTERS pass-2 note; the View-toggle leak sweep is otherwise done).
- **Full spex run:** started 02:55:17 (`qa/.runtime/spex-20261017-025517.log`), finished
  03:30, 12 failing: baseline 11 · 116 · 22 Shift+Scroll · 27 wheel ·
  58 · 59 · 60_demo · 61 · 82; NEW 119 sc. 3 (B-169, the wrap leak) and 23 "Clicking past the
  text" ({3,3}; suspect its `our_buffer_cursor` falls back to the 1st spex's "Line two here"
  entry). A 12th at 03:29: 89 (baseline). FINAL: 284/296, 1 skipped, 12 failing, 35.0 min;
  143 passed (watch item cleared).
- **Tests:** none run. The B-169 AppReset edit was applied at 03:12 and REVERTED at 03:21 by targeted
  edits (no time left to format/compile/test/spex it); the patch is in `qa/patches/`. No code
  change remains, so no checkpoint.

## Shift 20261017-033501
- kind: qa
- work: priority 1 (the full run's 2 new failures), then STATE's next items: B-167 repro,
  B-168 fix, B-106 replay.
- **B-169 (S4, FIXED):** the ready patch applied (`AppReset.reset_display!` turns Word Wrap off).
  `qa spex --seed 0 --trace FILES` runs the files IN THE ORDER GIVEN: without the hunk, 40 → 119
  went red with the full run's exact message; with it, 40 → 119 → 23 5/5. 04_view_settings, 44,
  114, 55 10/10. Checkpoint quillex 6562fa0.
- **B-170 (S3?, NEW, triage):** 23's `{3,3}` = the caret of the spex's own focus click: the click
  after it was lost (3rd sighting; B-069 saw it after 104). NOT the wrap leak (40 → 23 green
  without the fix), NOT 23's internal order (seeds 1–3 both orders green), NOT 104 → 23 (green).
  Leads in the entry (a single 400 ms read, no polling; the helper anchors on the 1st spex's text).
- **B-167 (S1? → S3, NOT reproduced):** 4 tries kept the edited preview: QaDriver burst, raw
  no-gap burst, 100k-line preview + Ctrl+P at 30 ms/key, 100k preview + 0 ms tree click. Side
  finding: a 0 ms type-ahead after Ctrl+P lands in the DOCUMENT (40 ms: in the finder). Patch parked
  (no red test).
- **B-168 (S3, FIXED):** reproduced with `qa hostile` (finder "First 8 of 81", `list_files` 4097
  paths, notes.txt ×41, 309 ms). Ready patch applied (ancestor `{device, inode}` chain in
  `Search.Filename.walk_files/5`); unit test red first (86 paths for 6 files). By hand: "2
  matching files", 100 paths in 4 ms; the pane's name group clean. Checkpoint quillex 153d2d3.
- **B-106:** replayed 5× after B-168: all correct (was 2 of 4 wrong). Break-test (B-168's guard
  off): 0/4 stale tab bar, so the link is NOT proven; triage, not reproduced.
- **B-171 (S2, NEW, FIXED):** found by that break-test: on a 30,000-file project (walk 349 ms),
  "spinoza" typed at 80 ms/key after Ctrl+P put "spinoz" INTO THE DOCUMENT. `show_file_finder/1`
  walked before it blurred + captured; now it captures first. Spex 152 (new) red on the old
  order (`["mix"]`), green after; 152+148+69 4/4, 47+95 4/4. Checkpoint quillex e165c58.
- **Mouse / keyboard:** mouse: View ▸ File Navigator, tree row clicks (crlf.txt, notes.txt by raw
  click); keyboard: Ctrl+P, typing, Esc, Ctrl+Shift+F.
- **Tests:** compile 290/2; unit 774/774; spex 40+119+23 5/5 (ordered), 04+44+114+55 10/10,
  69+148 3/3, 104+23 3/3, 152+148+69 4/4, 47+95 4/4.
- **Checkpoints:** quillex 6562fa0 (B-169), 153d2d3 (B-168), e165c58 (B-171), notes 6e7f266 + a
  final notes checkpoint.

## Shift 20261017-040501
- kind: qa
- work: STATE next-up 1 (B-163, draft plan), then two siblings found while verifying it
  (INVENTORY [T1-S5], never filed). C-10 find bar, pass 2 on its one-line fields.
- **B-163 (S4, FIXED):** the shift-025501 draft applied as written (contrib SearchBar
  `handle_fetch` returns each field's `{cursor, selection}`; `carets:` seeds the new bar's
  `initial_cursor` / `initial_selection`; the root's z-order rebuild fetches before deleting).
  Spex 140 scenario 2 red first (`XSYZQ`), green after (`XSQYZ`); 123, 51, 139 green. By hand: a
  Shift+Left×2 selection survives the zoom. Checkpoint quillex 0ffeef6, contrib 2703d2a.
- **B-172 (S3, NEW, FIXED):** Shift+Home / Shift+End did nothing in any one-line field (find,
  replace, Save As name): direct-mode clauses matched only `[]` mods. Two clauses with
  `move_cursor_with_selection`. Spex 153 red first (`abcdW`); contrib unit test. By hand: find
  `W`, replacement `WZ`, Save As `kept.txt`. Checkpoint quillex 0fe501f, contrib 5aef29e.
- **B-173 (S3, NEW, FIXED):** Ctrl+Left/Right moved one character in a one-line field; now word
  steps by the field's own Ctrl+Backspace boundaries (= the document's), Ctrl+Shift selects.
  Spex 154 red first ("Ctrl+Left did not step a word"); my first matcher was wrong for
  scenario 2 (`foo Qbar baz` has no `foo ba`), fixed before green. Contrib unit test. By hand:
  all three repros. Checkpoint quillex 69be86a, contrib f332f4d.
- Dead lead: NumLock as a hidden modifier breaking `@home_key` matches: the GLFW driver never
  enables `GLFW_LOCK_KEY_MODS`, so lock mods never reach `mods`.
- **Mouse / keyboard:** keyboard only this shift (Ctrl+F/H, Tab, Home/End, Shift/Ctrl arrows,
  Ctrl+= / Ctrl+-, Ctrl+Shift+S); no mouse route: these are keyboard-only gestures.
- **Tests:** compile 290/2; unit 774/774; contrib reducer test 19/19; spex 140 (2 sc.), 123+51+139
  3/3, 153+154 2/2, 153+122 green; 149 red ONCE in a random 3-file run, green alone, in order
  and on the same seed (flake, noted in STATE WATCH).
- **Checkpoints:** as above, plus a final notes checkpoint. Full spex run due shift 79.

## Shift 20261017-042501
- kind: qa
- work: STATE next-up 0, the scheduled FULL spex run (shift 79), with code reading while it held
  the app: drafts for next-up 1 and 4 (B-040, B-049, view guides), then INVENTORY suspicions
  that no bug ever referenced, read against the current code (C-07 / C-13 / C-10 pass 2).
- **Full run:** `290/299 passed, 1 skipped, 9 tests failing` in 2114.8s (`qa/.runtime/spex-20261017-042518.log`). Failing: 11 "Verify File with a modified file does no"; 25 "Random operation batches converge to the"; 27 "Overflowing directories reveal their scr"; 58 "narrowing the search with the scope tree"; 59 "the very first search, with nothing to s"; 60 "Act III — selecting, and the clipboard"; 61 "watching a big project be searched"; 82 "Save As an untitled buffer onto an exist"; 89 "The Open picker's backdrop is clicked ov". None new.
- **Filed (by code read; the `qa` repro in each entry is still to replay on :78):**
  B-174 (S4, spex 15's 22 "Ctrl+Shift+Zight" names, on main since #11), B-175 (S3, word moves and
  Ctrl+Backspace / Ctrl+Delete never cross a line break), B-176 (S3, Shift+PageUp/Down drop the
  selection, [T3-S5]), B-177 (S3, typing a skin tone / flag / ZWJ / combining mark mid-line puts
  the caret one grapheme too far, doc + one-line fields, [T4-S7]), B-178 (S4, regex Replace with
  an empty-preferring pattern refused; project replace skips its matches; checked with a
  stdlib-only `elixir -e`), B-179 (S3, a fold keeps its absolute line number after an edit above
  it, [T9-S2]), B-180 (S4 spex honesty: spex 25's oracle predates B-068's line-crossing Left/Right
  and the sticky column; the run's seed-163329 divergence worked by hand: the GUI was right),
  B-181 (S4 spex honesty: spex 27 pins the tree scrollbar at x 236, a 250 px tree; it is 360),
  B-182 (S4 spex honesty: spex 11 expects "modified on disk" but a clean buffer auto-reloads),
  B-183 (S4 spex honesty: 58 waits for a renamed label, 59 and 61 for an "N in M files" status gone since Aug), B-184 (S3,
  word wrap on: a 2nd Up/Down inside one snapshot round trip is lost, [T3-S4]; 116's run-76 failure).
- **Baseline triage (lesson):** most of the "known-flaky" full-run failures are explained and are
  not app flakiness: 11 = B-182, 25 = B-180, 27 x-pos = B-181, 58 scope / 59 / 61 = B-183, 60 = Q-054,
  116 = B-184 under the old wrap leak. Fixing those spex shrinks the baseline to real flakes.
- **Question:** Q-054 (double-click puts the caret at the word's START on purpose; Sublime puts it
  at the end; spex 60's baseline failure is that disagreement).
- **Refuted by code:** [T5-S3] (no-op edits stay clean: `unless_unchanged/2`), [T2-S8] (Scenic's
  `handle_capture` dedupes a pid). Already questions: [T5-S4] (Q on undo coalescing).
- **Drafts in qa/patches (NOT applied, NOT compiled):** B-040 (contrib + quillex spex 155),
  B-049 (contrib + spex 156), view-guides-reset, B-175, B-177 (quillex + contrib),
  B-180 (oracle), field-ctrl-home-end.
- **Mouse / keyboard:** neither: no hands-on testing this shift (the full run held :78).
- **Tests:** no code changed in either worktree; compile/unit not re-run (nothing to verify).
- **Process slip:** the run's console copy went to /tmp/quillex_qa_fullrun_079.txt, outside
  /tmp/quillex_qa (rule 2); removed at end of shift. Use qa/.runtime/ (the run logs there anyway).
- **Checkpoints:** a notes checkpoint (qa/ files only).

## Shift 20261017-050501
- **kind: qa.** Charter: C-07 / C-13 open core S3s (STATE next-up 1). Three related caret bugs,
  each reproduced on :78 first, red spex before the fix, one checkpoint each.
- **B-175 FIXED** (Ctrl+Left at col 1, Ctrl+Right at EOL, Ctrl+Shift+Right, Ctrl+Backspace /
  Ctrl+Delete at a line's edge did nothing): the shift-79 draft applied clean. Spex 15 + 5
  scenarios (red 4/5 → green 5/5), units +5. Checkpoint quillex 860ee86.
- **B-177 FIXED** (a skin tone / flag / ZWJ / combining mark TYPED mid-line put the caret one
  grapheme too far, doc + find bar): `qa type '👍🏽'` does NOT reproduce it (QaDriver sends a
  grapheme as one codepoint event; GLFW sends one per codepoint); raw `QaDriver.raw` events do.
  Contrib draft missed `insert_char/2` (the typing path of every one-line field). New contrib
  test `test/text_field/joined_grapheme_caret_test.exs`, quillex reducer test, spex 157 with new
  `RealKeys.codepoints/1`; break-tested (units 3 red, spex red in doc and query). Checkpoint
  quillex 812547f + contrib 28751a4.
- **B-176 FIXED** (Shift+PageUp/Down dropped the selection): root scene dispatches
  `{:select_text, :up|:down, page_size}` with Shift held. Spex 17 + 2 scenarios (red → 7/7).
  Hand: extends, contracts, cancels at the anchor, keeps the column; wrap ON too. Checkpoint
  quillex c5e6d93.
- **Mouse / keyboard:** keyboard (all three are key bugs); View ▸ Word Wrap by mouse. Lesson: the
  View menu stays open after a checkbox and holds the keyboard until Esc (not a bug).
- **Not a bug:** Left over a cross-line selection lands one past its start = Q-020 (asked).
  Incremental find moves the doc caret to the first match (expected).
- **Tests:** unit 780/780; contrib 143/150 (the 7 old); compile 290 / 2; spex 15, 17, 157, 28,
  52 green. No full run (due shift 83; B-177 touched TextField → batch it then).
- **Checkpoints:** 860ee86 (B-175), 812547f + contrib 28751a4 (B-177), c5e6d93 (B-176), fcef354 (B-174 FIXED: spex 15's 22 "Ctrl+Shift+Zight" → "Ctrl+Right", text only, 5/5 green), end-of-shift notes.
- **Baton notes moved here from STATE (shift 20261017-050501, still true):**
  - Semantic `screen_bounds` of a component's auto-compiled child are COMPONENT-local: use
    `SemanticProbe.screen_centre/1` (projects, B-149).
  - Tree rows in spex: click `"item_text_<abs path>"` (group ids: zero bounds); ring: spex 138;
    context menu item: `SemanticProbe.screen_centre({:context_action, :rename})` (spex 150).
  - Find bar buttons (1x, 2000-wide window): → (1926,66), × (1962,66), Replace (1926,101),
    All (1962,101). With the DOCUMENT focused each click also clicks the document (B-136):
    click a bar field first if a repro must not move the caret.

## Shift 20261017-052501
- **kind: qa** · priority 5/7 (open core S3s from STATE's next-up #1): B-184, then B-179. Both
  reproduced on :78 first; red spex before the fix (break-tested by targeted edits); one checkpoint each.
- **B-184 FIXED** (contrib; word wrap ON: an Up/Down pressed before the buffer answered the last
  one was lost: Down ×5 → line 3, Shift+Down ×2 → one line). The entry's plan (optimistic local
  cursor) was not enough: snapshots arrive MID-burst and reset the mirror. Fix: `Reducer.
  begin_display_move/2` + `settle_display_moves/2`, new State field `display_moves_in_flight`.
  Contrib unit `text_field_display_move_test.exs` (4); spex 158 (100k lines, View menu wrap).
  Lesson: `RealKeys.key` ×N does NOT race (30 ms per press; spex passed against the old code on
  30k lines); new `RealKeys.hold(key, repeats, mods)` sends key-repeat events (state 2) back to
  back: red "caret at {2, 1}, expected {6, 1}" on the old code. Checkpoint quillex 11ef00d +
  contrib ec13a29.
- **B-179 FIXED** (contrib; a fold kept its line number: Enter ×3 above `def greet` folded the
  whole module). `Folding.shift_after_edit/3` (prefix/suffix diff) applied in the snapshot
  handler on same-buffer line-count changes, persisted to PaneStore. Contrib folding tests +2;
  spex 159 (placeholder "… 1 lines" vs "… 7 lines"; red on old code). Hand replay with a MOUSE
  fold: +3, −2 lines, Ctrl+Z ×5: fold follows each time. Checkpoint quillex 867c532 + contrib afd090e.
- **Mouse / keyboard:** View ▸ Word Wrap and the fold gutter triangle by mouse; moves by keyboard.
- **Probe after the fixes:** folds follow a reload from disk and a Backspace that joins the header
  up (OK). **B-185 filed** (S4: Enter at a folded header's end puts the caret inside the fold).
- **Tests:** unit 780/780; compile 290 / 2; contrib components 103/104 (ConfirmDialog, old);
  spex 158, 159, 44, 40, 116, 35, 77 green. No full run (due shift 83; both fixes touch TextField).


## Shift 20261017-054501
- **kind: qa** · priority 7 (STATE next-up 1: apply + verify the S4 drafts), then spex-honesty S4s.
  Each fix red before green; one checkpoint each.
- **B-040 FIXED** (contrib; Ctrl/Shift+click on an open tree folder collapsed it). Reproduced by mouse
  on :78 first. The drafted spex 155 PASSED on the old code: `SemanticProbe.ids(..).index` keeps a
  collapsed folder's child ids. Oracle switched to the rendered text → red ("config.exs … no longer
  drawn"), then the contrib draft (`State.click_group/3`). Replayed by mouse. quillex f511e20 + contrib e7cb56e.
- **B-049 FIXED** (contrib; the project pane's invalid-regex error ran through ‹ › ⚙ ⊘): spex 156 red
  (43 chars drawn whole), one `clip/3`; regex toggle by mouse on :78 → "missing closing parenthes…".
  quillex dc7ba6d + contrib 76bacae. B-139 (dup) closed with it.
- **View-guides leak FIXED** (B-169 sibling): `reset_display!` sets line/column highlight off;
  40_view_guides → 04_view_settings 10/10. quillex cf6d2ef.
- **B-180 FIXED** (spex 25's oracle): `qa spex --seed` cannot replay 25 (ops from `SPEX_SEED`, not
  passed into the sandbox), so a new unit test `test/test_helpers/oracle_test.exs` encodes the
  divergence: red on the old oracle, green with the draft. 25 green ×2. quillex dc2e7d0.
- **B-181 FIXED** (spex 27 pinned x 236): asserts `{nav_width - 14, 2}`. quillex 00f1b60.
- **B-186 NEW + FIXED** (spex 27 thumb drag + track click): component-local bounds + a fixed 40 px
  top bar (tree starts at 62) pressed above the thumb; the track click hit the thumb. Both by hand
  work (shots). Now `SemanticProbe.screen_centre/1`; 27 3/3 green. quillex 44d2291.
- **B-182 FIXED** (spex 11: clean buffer auto-reloads before Verify): the step types `x` first;
  6/6; break-test 5/6 ("File is unchanged on disk"). quillex 75dabc7.
- **Mouse:** tree Ctrl+clicks, the regex toggle, scrollbar thumb drag and track click by mouse.
- **Tests:** unit 782/782 (+2 oracle_test); compile 290 / 2; contrib side_nav_state 9/9; spex 155, 156,
  81, 10, 64, 137, 110, 40_view_guides, 04_view_settings, 25 (×2), 27, 11 green. No full run (due shift 83).

## Shift 20261017-060501
- **kind: qa** · STATE next-up 0: the scheduled FULL spex run (shift 83; B-177, B-184, B-179, B-040,
  B-049 touched contrib since the last one), with code reading while it held :78.
- **Full run:** (`qa/.runtime/spex-20261017-060523.log`, seed 735141): **298/306 passed, 1 skipped, 8
  failing, 2168.2 s**. Failing: 82 + 89 (known order flakes), 27 (sideways wheel: NEW **B-187**, spex-side, filed), 41 "Skipped…" (known), 58 + 59 + 61
  (B-183, the draft matches what was drawn), 60 demo (known). 11 and 25 GREEN (B-182 / B-180 hold); 27's
  B-181/B-186 scenarios passed. None caused by app code.
- **Drafts (qa/patches, NOT applied, NOT compiled, nothing run):** B-183 (spex 58/59/61 to the pane's
  real "i of N" status and the "Choose search scope" label), B-178 (`run_at/4` with
  `:notempty_atstart` in `search.ex` + 2 unit tests; the `:re` call checked with stdlib `elixir -e`),
  B-185 (contrib snapshot handler opens a fold the caret was moved or edited into; + spex 160 draft).
- **Spex-honesty sweep (code):** all 98 drawn-text literals in the spex exist in lib/contrib except
  B-183's; `.index` and `@top_bar_h` traps: nothing vacuous; direct `screen_bounds` readers listed in
  CHARTERS pass 2 for an app-side check.
- **Mouse / keyboard:** neither: no hands-on testing (the full run held :78).
- **Tests:** no code changed in either worktree; compile/unit not re-run.

## Shift 20261017-064501
- **kind: qa** · STATE next-up 1 + 2: apply and verify the three drafts written during shift 83's full
  run, then replay INVENTORY [T9-S1] (folds).
- **B-183 FIXED** (spex honesty): draft applied; 59's "of 24" checked against its fixture; 58, 59, 61
  `--seed 0`: 3 passed (all three were baseline failures). quillex **e6bdbf1**.
- **B-178 FIXED** (regex `x*?` / `|x`): replayed first by MOUSE (Replace All silent no-op, log
  `no match of right hand side value: [{1, 0}]`); unit tests red → draft's `run_at/4` → still red
  (`-a-x-x-b-`): a 2nd cause, `splice_lines` applied an empty match before the real one at the same
  column; sort key `{col, byte_size}` desc. Spex 87 scenario (break-test: `got ["axxb"]`). Replay
  after: buffer `-a-----b-`, undo one step; project pane (mouse) writes `a--b` / `keep -- here`.
  quillex **a999505** (carries a stray `search.ex.orig`, deleted in the next checkpoint: ship with
  `':!*.orig'`).
- **B-185 FIXED** (Enter at a folded header): spex 160 red ("… 2 lines") → contrib draft → green +
  159 + 35; contrib TextField tests 45/45. Replay: caret drawn on the new line. Draft's risk (Set Fold
  Level over a resting caret + tab switch) does not occur. Go to Line and Ctrl+F into a fold now
  open it. contrib **cf8bf94** + quillex **6ef1f5c**.
- **New:** **B-189** (S3, contrib: a fold made over the caret leaves it hidden: drawn on line 1, Down
  jumps to line 2; [T9-S1]'s S1 "typing edits hidden text" REFUTED: the key opens the fold, nothing
  lost). **B-188** (S4, contrib: "… 1 lines") filed and FIXED: spex 160 scenario red → contrib
  renderer + reducer; spex 159's `folded?(1)` had encoded the bug (looked for "… 1 lines"). contrib
  **2f1c3ed** + quillex **e03005e**.
- **Mouse:** find bar regex toggle, fields, Replace / Replace All / Next buttons; project pane
  caret, toggle, fields, Replace All, confirm; gutter fold triangle; View ▸ Set Fold Level dropdown;
  tab clicks; text clicks. Keyboard: Ctrl+H, Ctrl+P, Ctrl+Alt+[ / ], Ctrl+G, Ctrl+F, End/Enter/Down.
- **Tests:** unit 784/784 (+2); compile 290 / 2; contrib TextField 45/45; spex 58 59 61, 87 86 52,
  160 159 35 green (×2: after B-185, after B-188); contrib components 106/107 (old ConfirmDialog).
  No full run (due 87; B-185 + B-188 are TextField fixes: batch B-189 first).

## Shift 20261017-070501
- **kind: qa** · STATE next-up 1 (B-189), then the fold bugs it uncovered, then next-up 2
  (Ctrl+Home/End in one-line fields). Charter C-07 (folds), C-10 (one-line fields).
- **B-189 FIXED** (fold over the caret): spex 161 red ("stayed inside the fold: {5, 7}") → contrib
  `Folding.hiding_header/3` + `TextField.move_caret_out_of_folds/1` in all three fold paths
  (store-backed: `set_cursor` cast AFTER the `:view_state` folds, same process, so ordered) → green.
  contrib **205476c** + quillex **c790931**.
- **New + FIXED B-190** (S3): the "… N lines" row is its own display row mapped to the header, so
  one Down from a folded header went nowhere (widget probe: `goal_display_col {{4,42},{5,42}}`).
  Spex 162 red ("{4, 42}") → `Renderer.fold_placeholder_row?/2` + `Reducer.step_over_fold_summary/3`
  (store-backed and direct moves) → green; 2 contrib unit tests (break-tested). **676b169** + **855acd3**.
- **New + FIXED B-191** (S3): Toggle Fold (Ctrl+Alt+[ AND View ▸ Toggle Fold by mouse) from a body
  did nothing. `Folding.enclosing_header/3` (linear) + `host_fold_target/2` in `handle_put` (gutter
  stays exact). Spex 163 written after; red with the fix disabled. **5e46233** + **db8777f**.
- **New + FIXED B-192** (S4): Ctrl+Home/End (± Shift) matched no direct-mode clause. One clause +
  `:text_start/:text_end`. Spex 164 written after; red disabled ("abcdefx"). **3ffe446** + **e258daa**.
- **Mouse:** body clicks, gutter triangle, View menu ▸ Toggle Fold. Keyboard: Ctrl+P, Ctrl+Alt+[ / ],
  Up/Down/Shift+Down, Ctrl+F, Ctrl+Home/End/Shift+Home in the find bar, Ctrl+Shift+S + Ctrl+End.
- **Tests:** compile 290 / 2; unit 784/784; contrib folding 15/15, display-move + folding 20/20,
  reducer 19/19; spex 161-164 + 160 159 35 + 153 154 144 green (ordered runs). No full run (due 86).
- **New B-193** (S3, contrib side_nav, open): the tree rename box ignores Shift/Ctrl on Home/End/←/→
  (replayed by mouse: right-click ▸ Rename). It is SideNav's own editor, not a TextField.
- **Lesson:** `:ctrl in mods` is not a legal guard (non-literal list): the contrib build broke
  until it became `mods in [[:ctrl], [:ctrl, :shift], [:shift, :ctrl]]` (`qa compile` exit 1).

## Shift 20261017-073501
- **kind: qa** · STATE next-up 1: the scheduled FULL spex run (shift 86; TextField fixes B-185,
  B-188..B-192 since run 83), with code reading on the next items while it held :78.
- **Full run:** (`qa/.runtime/spex-20261017-073530.log`, seed 525278): **305/311 passed, 1 skipped, 6
  failing, 2130.5 s**. NEW: 11 (B-198: Verify vs the sync poll; ready patch), 24 performance budget
  (avg render 18.3 ms > 16.7; 6.4/6.8 in runs 80/83; driver fps 55 vs 147; no new primitives since
  run 83 → probably load; rerun alone). Known: 27 sideways (B-187), 60 demo, 82 (Esc timing), 89 sc.2.
- **New B-198** (S4, spex honesty, ready patch): spex 11's Verify scenario races the 500 ms sync
  poll (its "changed on disk; unsaved edits preserved" replaced Verify's "modified on disk"). Patch
  waits for the app's notice before Verify. Not applied.
- **B-193 DRAFTED** (not applied, not compiled, nothing run): contrib `side_nav.ex` (one clause:
  key + Ctrl → motion; Shift → `rename_select_to/2`, else `rename_move/2`) + `reducer.ex` (motions,
  TextField's space word rule, anchor dropped when it lands on the caret: Backspace would otherwise
  resurrect it), 9 unit tests, spex 165 (by mouse, asserts on disk). Every draft this shift
  (B-193, B-198, B-199) parses (`Code.string_to_quoted!`), is formatter-clean and `patch --dry-run`s.
- **Filed by code read (replay pending):** B-194 (S3, held keys don't repeat in the rename box),
  B-195 (S4, Ctrl+Backspace/Delete = one char there), B-196 (S3, ↑/↓/PgUp/PgDn move the tree's
  selection under the open box; PgDn can scroll it off screen), B-197 (S3, a click in the box does
  not move the caret: B-119's never-filed lead).
- **New B-199** (S2, core, code read from INVENTORY §4 + C-03's unresolved "undo back to clean and save"
  lead): edit, outside write (`!`), Ctrl+Z to clean → the buffer never reloads (the entry's disk
  state is already the new one, so every poll is a no-op) and Ctrl+S writes the stale text over the
  outside edit. Fix + unit test + spex-29 scenario DRAFTED (`qa/patches/B-199-*`), replay pending.
- **Code read, nothing filed:** folds follow a line-count edit through one window (folds inside it
  open, none misplace); C-05's rename-vs-poll race confirmed in code (the `:deleted` mark sticks),
  fix lead in CHARTERS, still unreplayed. Rename box has no scissor / horizontal scroll: NOT-yet.
- **Mouse / keyboard:** neither: no hands-on testing (the full run held :78).
- **Tests:** no code changed in either worktree; compile/unit not re-run. No checkpoint (nothing to snapshot).

## Shift 20261017-081501
- **kind: qa** · STATE next-up 1–4: apply shift 86's drafts after replaying each, then the rename-box bugs.
- **B-199** (S2, core) REPRODUCED (keyboard) then FIXED from the draft: `settled_disk/2` in
  `external_file_sync.ex` forgets the marked disk state on a `:modified` ref's dirty → clean transition.
  Spex 29 new scenario RED → green; unit test break-tested 8/9 → 9/9. Replay by MOUSE (tree open, Edit ▸ Undo):
  "Reloaded notes.txt from disk", Ctrl+S keeps "OUTSIDE". Checkpoint quillex `6632535`.
- **B-193** (S3) FIXED from the drafts (compiled first time): spex 165 RED (`Qfirst.txt`) → green, 9 unit
  tests; replay by MOUSE (right-click ▸ Rename) incl. a committed rename on disk. `e10a08e` + contrib `85bcec2`.
- **B-198** (S4, spex) FIXED: patch + the same wait in the DELETED scenario (it raced the poll too, red
  once this shift). Spex 11 alone ×5 green. `892ceb4`.
- **B-194** (S3) REPRODUCED (`empty_di`) + FIXED: rename box editing keys take `key_state` 2. Spex 166
  RED (`abcdefgh.tt`) → green. `cb93d94` + contrib `99a76fe`.
- **B-196** (S3) REPRODUCED by mouse (PgDn scrolled the box away; Enter renamed the unseen `code/`) + FIXED:
  the box swallows ↑/↓/PgUp/PgDn. Spex 167 RED → green. `903eeda` + contrib `0edb7a6`.
- **New B-200** (S3, contrib) found reading B-196's neighbours: the tree's own held arrows moved once.
  FIXED (`action in [1, 2]` on 8 nav clauses), spex 168 RED (f01 opened) → green. `9443287` + contrib `99cb1a9`.
- **B-195** (S4) FIXED: `rename_delete_word/2` (B-193's word targets) + Ctrl branch on Backspace/Delete;
  2 unit tests; spex 169 RED (`lpha beta gamma.txz.md`) → green; replay by mouse. `cbb8e2d` + contrib `cef6944`.
- **Spex 24** alone ×2: 19.0 ms (red) then 7.2 ms (green), same code, host load 7: load-sensitive, not a regression.
- **Spex 33** red in an ordered 165→150→33 run only: 150's "Renamed to xname.txt" status still up at 33's
  `refute root_state().status_message` (~:376). Green alone. Order flake (unfiled spex-honesty lead).
- **Mouse / keyboard:** mouse for tree open (View menu), Rename (right-click), file open (tree double-click),
  Undo (Edit menu); keyboard for the key bugs themselves.
- **Tests:** `qa compile` 0 (290 / 2); `qa test` 796/796; contrib side_nav_keyboard_focus 6/6; spex 29, 11 (×5),
  150, 165, 166, 167, 168, 169 green; 33 green alone. Checkpoints: one per fix (above) + a closing docs one.

## Shift 20261017-084501
- **kind: qa** · STATE next-up 1–2: B-197 (rename box click), then the spex 33 order flake; C-05's long-name NOT-yet.
- **B-197** (S3, contrib) REPRODUCED by MOUSE (right-click ▸ Rename, click at x 48 + q → `notes.txtq`) + FIXED:
  B-119's swallowing clause now maps x → nearest grapheme (`Renderizer.rename_index_at/3`, tree h-scroll
  included) and places the caret / Shift+click selects (`{:at, i}` motion through `rename_move` /
  `rename_select_to`). Spex 170 RED (`first.txtQ`) → green. Replay: mid-name click (`noteZs.txt`), Shift+click
  (crop shows the highlight), a sideways-scrolled tree (`trailingQ_whitespace.txt`), precomposed (`ünïcXödé dir`)
  and combining (`café`+X) names. `7e9c7f5` + contrib `13a6040`.
  Follow-up: spex 33's B-119 scenario expected `click-in.txtq` (caret never moved): now accepts one `q`
  anywhere. `caba19d`.
- **New B-201** (S4, spex) FIXED: spex 33's status scenario refuted a status left by an earlier rename spex
  ("Renamed to Q", red in a random 165-170+33 run); it now waits ≤ 10 s for it to clear. 170 → 33 ordered 2/2. `07ae4a8`.
- **New B-202** (S3, contrib) found on C-05's long-name lead + FIXED: the rename box never scrolled a long name,
  so the caret and typed text ran off the pane unseen. Name/selection/caret now in a group scissored to the box,
  shifted by a stateless `rename_scroll`; the click map adds the same shift. Spex 171 RED (`Q at 14 of 66`) →
  green. `db99e70` + contrib `8fd9e17`.
- B-098 note: tree label / rename box draw a combining accent over the next cell (no new bug).
- **New B-203** (S4, open): rename box double-click (`noQtes.txt`) and drag (`Wnotes.txt`) select nothing.
- **Mouse / keyboard:** all gestures this shift by MOUSE (View menu, right-click ▸ Rename, clicks, Shift+click,
  sideways wheel); keyboard for typing, Home/End, Esc.
- **Tests:** `qa compile` 0 (290 / 2); `qa test` 796/796; spex 165, 166, 167, 169, 170, 171, 33 together 7/7. Checkpoints: one per fix (above) + closing docs `bdfe587`.

## Shift 20261017-090501
- **kind: qa** · STATE next-up 1: C-07 folds NOT-yet (Replace All in a fold, Fold All then typing, PageDown
  across folds, Shift+Down over a fold). Fixture files `nest.ex` / `bignest.ex` / `wrap100.txt` written by hand
  under /tmp/quillex_qa/files (`qa reset` deletes them: re-create with the python in B-204/B-205).
- Checked OK: find-bar Replace All into a fold (fold opens, one Ctrl+Z); fold level 3 with the caret in a body;
  level 1 + typing; project Replace All into an open folded buffer (buffer dirty, disk untouched, fold kept).
- **New B-204** (S3, contrib+quillex, OPEN): PgUp/PgDn move `compute_page_size` SOURCE lines from the root
  scene: half a page with folds (1 → 49), PgUp from the end lands in a hidden body and opens it (→ 275);
  under word wrap PgDn skips ~4 screens (1 → 49, view at L036). Draft spex 172 in `qa/patches/` RED on both
  (first draft passed the fold case vacuously: 48-line page = 6 × 8-line blocks; now 9-line blocks). Not fixed:
  root intercepts the keys, TextField owns the display; risk list in the entry (B-055/056/059/176/184).
- **New B-205** (S3, contrib) FIXED: Shift+Down from a folded header lit only `end`; typing deleted 6 lines.
  Renderer now lights the "… N lines" row when the selection runs past the header. 2 contrib unit tests (first
  RED). No spex: highlights are visible to a spex only via the graph (forbidden) or pixels (no helper). `4a6e3f6`.
- **Mouse / keyboard:** MOUSE for View ▸ Set Fold Level (1/2/3), View ▸ Word Wrap, caret clicks, the project
  pane's fields / Replace All / confirm; keyboard for Ctrl+P, Ctrl+Alt+[ / ], PgUp/PgDn, Shift+Down, Ctrl+H.
- **Tests:** `qa compile` 0 (290 / 2); `qa test` 796/796; contrib folding 17/17; spex 35/162/163/30 9/9.
  Checkpoints: contrib `4a6e3f6` (B-205) + closing docs quillex `5082dbe`.

## Shift 20261017-092501
- **kind: qa** · STATE next-up 1: the scheduled FULL spex run (shift 90), with code reading while it held :78.
- **Full run:** (`qa/.runtime/spex-20261017-092531.log`, seed 229628, started 09:25:31): **311/319 passed, 1 skipped, 8 failing, 2198.0 s** (finished 10:02); 8th = ProjectCounterSkipsFilenameRows (new-looking: rerun alone). Failing: known 27 sideways
  (B-187), 41 "Skipped…" (flaky); new-looking 57 (pane build for 1231 results 61.12 ms > 33 ms budget; load avg ~5,
  no search-pane code changed since run 86: host load, as spex 24) and 58 (no assertion: one logged error "Scene
  exited or crashed before it was done initializing … ScenicWidgets.TextField, reason :shutdown": a pane
  re-creation race; rerun alone next shift). Late reds before 10:02: 60, 82, 89: all known flaky.
- **B-204 fix DRAFTED** (not applied, not compiled, nothing run): `qa/patches/B-204-contrib.diff` (TextField takes
  PgUp/PgDn beside Up/Down: `vertical_buffer_action(±page_rows)`, plain case `{:move_cursor|:select_text, dir, n}`,
  display case `display_step_target/3` clamps a page and steps a summary row in the travel direction; 5 unit
  tests) + `qa/patches/B-204-quillex.diff` (root drops its page clauses, `compute_page_size`, `@line_height`).
  B-055 (click focuses the field), B-059 (ordered cast path), spex 17/95 (no page size) checked in code.
- **New B-206** (S2, quillex, core search; code read, replay pending): project Replace on a CLOSED CRLF file
  splits on `\n` only, so each line keeps its `\r`: `.*` / `\s+$` replacements strip it (file saved mixed / LF),
  `$` never matches a CRLF line. Patch (`TextFile.split/join` in both replace paths + the Elixir backend),
  2 unit tests and spex 173 (by mouse) DRAFTED in `qa/patches/`. Every disk write site checked: saves are fine
  (`TextFile.join`, `File.write` writes through a symlink to its target, as Sublime does).
- **Also (code read):** B-203's fix lead refined to exact clauses (scene assigns, no struct change); C-13 NOT-yet
  gains a lone `\r` mid-line lead; T10's [T2-S5] (B-024) and [T2-S4] (B-025/027/035) confirmed covered; B-085/B-089 cover §4's relative-symlink suspicion.
- **Docs:** INVENTORY's "Ctrl+Home/End in one-line fields unchecked" was stale (B-192 fixed it). STATE notes moved here
  to keep it under 80 lines:
  - `qa click X Y left shift` = Shift+click (the button word is required before a modifier). `qa scroll -40 0 X Y`
    over the tree scrolls it sideways (~23 px).
  - Held drags: `qa eval 'QaDriver.raw({:cursor_button, {:btn_left, 1, [], {x, y}}}); …; Process.sleep(1500); QaDriver.raw(…0…)'` (`qa drag` releases at once). Chrome zoom keys: `qa key ctrl+=` / `ctrl+-` / `ctrl+0` (not `ctrl+equal`); a zoom step renders ~0.5 s late: sleep before a shot.
  - Timed key races: `qa eval 'QaDriver.key("ctrl+s"); Process.sleep(30); QaDriver.type("k")'` (one node
    call; separate `qa` calls are ~300 ms apart). - Hostile fixes: unit tests + `qa hostile` replay. Search results survive `qa reset`. Pane by mouse: ▸ (17,94) first, then query (192,94), replace (155,129), All (337,129), confirm (941,672).
- **Mouse / keyboard:** neither: no hands-on testing (the full run held :78).
- **Tests:** no code changed in either worktree (drafts only): compile/unit not re-run. Checkpoint: docs + drafts only (quillex 19baaab).

## Shift 20261017-100501
- **kind: qa** · STATE next-up 1 + 2: B-206 then B-204 (both drafted by shift 092501), each replayed and checkpointed alone.
- **B-206 FIXED** (S2, quillex, project replace on CRLF): replayed by MOUSE first (Edit ▸ Replace in Project,
  Regex toggle, fields, Replace All, confirm): `windows line t.*` → `X` wrote `X$` over two CRLF lines (file
  mixed); `line one$` "no matches". Spex 173 RED (`"DONE\nkeep me\r\nDONE\n"`), patch applied as drafted, green.
  Unit break-test (`patch -R` lib hunks): 42/44, restored 44/44. Replay: `X^M$` ×2, `line one$` → crlf.txt:1.
  Checkpoint quillex `94a4c92`.
- **B-204 FIXED** (S3, contrib+quillex, PgUp/PgDn with folds/wrap): drafts applied as they were (spex 172 red at
  shift 090501). Contrib break-test: 6/11 (all 5 new red), restored 11/11. Replay: folds set by MOUSE (View ▸ Set
  Fold Level ▸ 2), PgDn 1→97, Ctrl+End PgUp →226 →130 (drawn `def` lines, no fold opened); word wrap toggled by
  MOUSE, PgDn 1→13. Checkpoint quillex `8224cd3` + contrib `37fc40d`. Full spex now due shift 92.
- **Also:** mixed_endings.txt project Replace by mouse: normalised to LF, as accepted (Q answered 2026-10-15).
  Reopening the project pane selects the old query (typing replaces it): OK. Spex 94 red ALONE: its search walks
  qa/.runtime (1,032 logs, 230 MB, 1,027 contain the query; nested qa/.gitignore not honoured, B-012) → **Q-055**.
  Seen, unfiled (S4): after a page the view's top row can be half clipped.
- **Pass 2, keyboard only (C-04):** Ctrl+Shift+H → replacement focused (B-011, by design), Tab between fields OK,
  Enter in the replacement opens the prompt, Esc cancels (disk untouched). New **B-207** (S4, contrib): Ctrl+Alt+Enter
  (the find bar's Replace All, Q-010) does nothing in the pane.
- **Mouse / keyboard:** project pane wholly by mouse (both B-206 replays + mixed file); fold level + word wrap by
  mouse; page keys, Ctrl+End by keyboard.
- **Tests:** compile 290/2; `qa test` 797/798 (known-flaky external_file_sync "clean active buffer reloads", 9/9
  alone) then 798/798 after B-204; contrib display-move 11/11. Spex: 173+128+41+58 9/10 (41 "Skipped…" known
  flake; red alone once more on a missed confirm click, then 7/7 alone); 172+17+95+47+22+167+162 18/18;
  57 green alone; 94 red (Q-055).
- **Checkpoints:** quillex `94a4c92` (B-206), quillex `8224cd3` + contrib `37fc40d` (B-204), then closing docs
  (B-207 filed, Q-055, charters, STATE) as the shift's last checkpoint.

## Shift 20261017-102501
- **kind: qa** · STATE next-up 1 (the full spex run due after B-204's TextField change) + code reading while it
  held :78 (STATE next-up 2: B-203, B-207). No app driven, no code applied: every change is a draft in `qa/patches/`.
- **Full spex run 92:** FINISHED 11:02: **317/322 passed, 1 skipped, 5 failing, 2217.4 s** (log `qa/.runtime/spex-20261017-102533.log`): known 27 (B-187), 60_demo (flaky), ProjectCounterSkipsFilenameRows (also run 90); NEW-looking SaveAsReplacePromptSpex + ModalBackdropShieldsTabsSpex: rerun each ALONE first thing next shift
- **B-207 DRAFTED** (S4, contrib SearchPane): one `route_input/3` clause, Ctrl+Alt+Enter (main/keypad) while
  `focused and replace_open?` → the button's `{:search_pane, :replace_all, replace}` (the host still asks). Spex
  174 draft (replacement field → prompt → confirm → disk; query field → prompt → Esc → untouched).
- **B-203 DRAFTED** (S4, contrib SideNav rename box): `Reducer.rename_select_word/2` + press clause (Shift / double
  within 400 ms on the same index / else capture the pointer) + drag and release clauses on a `rename_drag`
  assign; 5 unit tests (quillex `test/side_nav/rename_editing_test.exs`); spex 175 draft. Correction to the entry's
  lead: the double-click word is TextField's `\w` run (`notes` in `notes.txt`), not B-193's space rule.
- **B-187 lead + draft** (S4, spex): opening the project pane widens the sidebar to ≥ 360 and nothing resets it, so
  every project-search spex leaves 27's rows fitting: `AppReset.reset_display!` → `set_file_nav_width(250)`.
- **Lead (CHARTERS C-10):** while the tree rename box is open every app chord is dead (SideNav captures `:key`;
  Scenic captures are exclusive, `view_port.ex:2041`). Replay, then a question.
- **Mouse / keyboard:** none driven this shift (the run held the display).
- **Tests:** none run besides the full suite; the drafts are dry-run clean (`patch --dry-run`).
- **Checkpoints:** docs only (BUGS, CHARTERS, STATE, LOG, qa/patches): quillex `6c89efd` (port 9977 still held by the full run's own instance at `qa down`: left alone).

## Shift 20261017-110501
- **kind: qa** · STATE next-up 1–3 (the three drafts from 102501) + the C-10 rename-box chord lead.
- **Reruns alone:** 82 SaveAsReplacePrompt 1/1, 89 ModalBackdropShieldsTabs 1/1 → run 92's reds were flakes.
- **B-207 FIXED** (S4, contrib SearchPane): spex 174 RED ("did not open the prompt") → draft applied → green;
  41 + 173 8/8; hand replay by keyboard (prompt "Replace 1 occurrence…", Esc, `crlf.txt` untouched).
- **B-203 FIXED** (S4, contrib SideNav rename box): spex 175 RED (`Qone.txt`) → drafts applied → scenario 2 still red:
  the draft's `:cursor_pos` clause matched `rename_drag: nil` = `renaming_id: nil`, so ANY pointer move after a
  rename crashed SideNav (`KeyError key nil`, `renderizer.ex:586`; the tree then ignored right-clicks). Guarded
  with `when not is_nil(item_id)` (the patch file in qa/patches lacks it). 175 + 170 green; replay by MOUSE
  (dclick → Q.txt, pointer moves, drag → W), no errors.
- **B-187 FIXED** (S4, spex honesty): `--seed 0 --trace 41 27` RED → `AppReset.reset_display!` sets nav width 250
  → same order 10/10; 31 + 27 green. Left: 27's sideways vacuity guard (black-box; entry has the lead).
- **New: B-208** (S4, triage, contrib) + **Q-056**: Ctrl+S/P/W/N/Tab/Shift+F all dead while the tree rename box is
  open (replayed on :78; nothing lost); recommendation: a chord cancels the rename then acts, Ctrl+W stays dead.
- **New + FIXED: B-209** (S1, quillex): app chords act UNDER the Save As modal; Ctrl+N there made Save write the
  NEW empty buffer (0 bytes) and left the dirty one unsaved. `save_buffer_as/2` saved `active_buf`; now a root-state
  `save_as_buf` set when the picker opens (2 files). Spex 176 RED → green; Save As area (82, 100, 90, 73, 16, 69, 09)
  green except 74 → **B-210** (S4, spex order 90→74, pre-existing: 74 types into whatever buffer `reset!` keeps).
  Also seen under the Save As modal: Ctrl+W closes a tab behind it, Ctrl+P stacks the finder on top (in B-209's entry).
- **Mouse / keyboard:** B-203 replay and tree/context menu by mouse; B-207, B-208, B-209 by keyboard.
- **Tests:** compile 290/2 throughout; `qa test` 798/798 then 803/803 (+5 B-203 unit). Spex: 82, 89, 174, 41+173,
  175+170, 41→27 (ordered), 31+27, 176: all green after the fixes; Save As batch 28/29 (74 = B-210).
- **Checkpoints:** quillex `390a0ae` + contrib `a2aef1c` (B-207); quillex `091d705` + contrib `55fc450` (B-203);
  quillex `af9538f` (B-187); quillex `b3953e8` (B-209); then the closing docs checkpoint (B-208, B-210, Q-056, charters,
  STATE, LOG).

## Shift 20261017-113501
- **kind: qa** · STATE next-up 0 (B-210) then 1 (C-10/C-12 Save As + Go to Line NOT-yets).
- **B-210 FIXED** (S4, spex honesty): 74's `given_` presses Ctrl+N and waits for an untitled empty buffer;
  `--seed 0 --trace 90 74` 2/2 green (order confirmed in the log), 74 alone 1/1.
- **Go to Line** under a reload from disk (keyboard): box survives, Enter clamps; hint stays "1 to 340" for 6
  lines → **B-212** (S4, open, lead in the entry). Its chords are all swallowed (Q-056's question; not filed).
- **New + FIXED: B-211** (S2): Save As up, Ctrl+W on its dirty buffer stacks "Unsaved Changes" on the dialog;
  Cancel (clicked) refocused the DOCUMENT under the modal: the typed name went into the buffer, Enter to both.
  `keyboard_after_prompt/1` (prompt hides with the picker open → keep the editor blurred/gated, refocus the
  name box). Spex 177 RED → green.
- **New + FIXED: B-213** (S3): Discard (clicked) on that prompt left the picker up for the CLOSED buffer; its Save
  failed "unknown POSIX error: not_found". `close_save_as_for/2` in the close cast and FIRST in the discard handler
  (after the prompt, the B-211 refocus went to the dying picker and the next key was lost). Spex 177 sc.2 RED →
  red (lost key) → green.
- **Checked ok by hand:** the prompt's Save under Save As on an untitled buffer; Ctrl+Q under Save As (dead).
  A `qa type` right after `qa reset` can be wiped by the reset (false alarm; STATE note).
- **Mouse / keyboard:** prompt buttons (Cancel, Discard, Save) by MOUSE; everything else keyboard.
- **Tests:** compile 290/2; `qa test` 803/803 (×2). Spex: 90→74 2/2, 74 1/1, 177 red→green ×2, Save As area
  24/24 (16, 100, 176, 177, 69_tab_context_menu, 73, 74, 82, 90) then 21/21 (16, 100, 176, 177, 69_tcm, 82).
- **Checkpoints:** quillex `34ea0f1` (B-210); `d0004ef` (B-211); `84eae37` (B-213); then the closing docs checkpoint.

## Shift 20261017-115501
- **kind: qa** · STATE next-up 1 (Save As NOT-yets: Ctrl+P stacked on Save As; Ctrl+W on a CLEAN buffer under it).
- **Ctrl+W on a clean file buffer under Save As:** ok (buffer and picker close via B-213's path; keys live after).
- **New + FIXED: B-214** (S2): Ctrl+P over Save As stacks the finder on the dialog; closing it (Esc, or Enter on a
  result, which opens the file BEHIND the modal) refocused the DOCUMENT: the typed name went into the buffer, and a
  Save click then clicked through to the document (caret jump). `hide_file_finder/1` now ends with
  `keyboard_after_prompt/1` (B-211's helper). 1 file. Spex 178 RED → green. First repro also blamed Go to Line:
  wrong (Ctrl+G opens nothing under Save As; my Esc cancelled Save As itself); corrected in the entry, edit reverted.
- **Q-057** filed: should app chords (Ctrl+N/O/P/W) act under Save As at all? Recommend (b): dead, like the Open
  picker (it captures the keyboard). Ctrl+O stacks an Open picker whose Esc cancels both (consistent, not filed).
- **B-212** looked at: the root has no clean "active buffer content changed" signal (radix_buffers only carries
  dirty/rename edges; the reload's status message is the only event): left open, needs a design pick.
- **Mouse:** File ▸ Save As by menu; click / double-click / drag-select in the name box; Save button; double-click
  into `dir with spaces` and Save (written right). Save As list: click a file only highlights, double-click opens
  (= Q-017, open). Keyboard: Ctrl+P/G/O/N/W under Save As.
- **Tests:** compile 290/2; `qa test` 803/803. Spex 178 red → green; 178 + 177 + 69: 4/4; with 43, 112, 152, 148,
  144 (before the Go-to-Line scenario was dropped): 8/9, the one red that scenario's own wrong premise.
- **Checkpoints:** quillex `5dc0b24` (B-214); then the closing docs checkpoint.

## Shift 20261017-121501
- **kind: qa** · STATE next-up 1: the scheduled FULL spex run (shift 96), with code reading while it held :78
  (next-up 2: B-212). No app driven; no code left changed in either worktree: every change is a draft in `qa/patches/`.
- **Full spex run 96:** log `qa/.runtime/spex-20261017-121529.log` (started 12:15:29). still running at 12:49 (shift end; totals for the next shift to read). Reds so far: 41 "Skipped…" + 60_demo (known
  flaky), 64 "the last directory in the project can be reached" (NEW-looking: rerun alone).
- **B-212 DRAFTED** (S4, quillex): the root follows the PaneStore source (`:radix_pane_main`) ONLY while Go to Line
  is open (subscribe in `show_goto_line/1`, unsubscribe in `hide_goto_line/1`, a `:data` clause that redraws the box
  via `update_goto_line/2` when open and ignores a late snapshot when closed). `qa/patches/B-212-goto-line-follows-reload.diff`
  + spex 179 draft `qa/patches/B-212-spex-179.DRAFT.exs` (2 scenarios, black-box). Written in the tree first, then
  moved out by targeted edits (the run shared `_build`, so nothing could be compiled); both dry-run clean.
- **Q-057 ready patch** (option (b), Save As modal for app chords): `qa/patches/Q-057-save-as-modal.DRAFT.diff`, one
  `route_input` clause, `mods not in [[], [:shift]]` on normalized mods. More pairs found by code read (added to Q-057):
  Ctrl+Shift+S under Save As stacks a 2nd picker; Ctrl+Shift+F/H open the project pane behind it; B-213's
  Ctrl+W → Save on an untitled buffer stacks a 2nd picker too and Enter likely double-saves → spurious "Replace it?".
  Dead leads checked: Ctrl+D/Home/End + fold chords are gated (`dispatch_to_active_buffer/2`, B-056); ConfirmDialog
  captures the keyboard (`confirm_dialog.ex:214`), so prompts are safe.
- **LEAD (CHARTERS C-10, the "Save As with a pane open" NOT-yet):** `show_file_picker_save/2` blurs only the document and
  never sets `keyboard_owner`; SideNav / SearchBar keep their key requests and act while focused, and the root's
  `:side_pane` clause runs Ctrl+S/F/H/G against the document. Replay = STATE next-up 1.
  2nd lead (same entry): re-renders focus the pane / find bar from `keyboard_owner` (renderizer :1513 / :523), and
  Save As leaves it `:buffer`, so a zoom chord or resize under Save As may give the document the keyboard.
  3rd: after a Save As write the doc is focused by a bare `put_child(:focus)` (tree stays focused). Fix for all three
  DRAFTED: `qa/patches/C-10-save-as-takes-the-keyboard.DRAFT.diff` (dry-run clean, not compiled).
- **B-187 leftover DRAFTED:** `qa/patches/B-187-spex-27-vacuity-guard.DRAFT.diff` (27's sideways `given_` asserts the
  x scrollbar track exists: Widgex draws it only while a row is wider than the pane).
- **Mouse / keyboard:** neither: no hands-on testing (the full run held :78).
- **Tests:** none besides the full suite (no code applied).
- **Checkpoints:** quillex `ce7ad3d` (docs + drafts), then the closing docs checkpoint.
- **Moved from STATE (still true):**
  - Folds by mouse: View (1947,17) ▸ Set Fold Level box (1915,359) ▸ level 1/2/3 at y 385/415/443 (x 1890), then Esc.
    `qa reset` DELETES hand-made files in /tmp/quillex_qa/files. Page-key spex: block length must not divide the page (48).
  - Folds: the "… N lines" summary is its OWN display row (`Renderer.fold_placeholder_row?/2`). ViewStore setters
    are CASTS: `qa eval` reads right after a set see the old value (sleep 300 ms).
  - Spex drags: `Probes.mouse_down/send_mouse_move/mouse_up`; prime with a click on ANOTHER line ≥700 ms before (111).
  - Paint order: `ScriptInspector.extract_rendered_text_in_paint_order/0` (125). `AppReset.reset!` may leave buffer 1 DIRTY. Rendered TEXT drops a line's leading indent: use `ScriptInspector.extract_rendered_text_with_positions/0`.

## 20261017-125501
kind: qa
- **Charter:** C-10 × C-11 × C-12, the "Save As with a pane holding the keyboard" LEAD (shift 121501's code read), then
  the drafted B-212. Spex 64 rerun alone first (run 96's only new-looking red): GREEN (1/1), so order/flake.
- **Found + fixed B-215** (S2, quillex `qlx_root_scene.ex`): tree row clicked BY MOUSE (View ▸ File Navigator), Ctrl+Shift+S:
  Down moved the TREE's focus ring behind the modal, Ctrl+S stacked a 2nd Save As (2 `:file_picker` in the graph), one
  Enter wrote `./untitled` and the dialog underneath asked "untitled already exists. Replace it?"; afterwards tree AND
  document both held the keyboard. Fix = last shift's draft unchanged (owner `:file_picker`, blur tree + find bar on
  open, `grant_keyboard(:buffer)` after a write). Spex 180 (2 scenarios): sc.2 red before the fix (Left collapsed the
  tree's dir behind the dialog), sc.1 red with only the owner line taken out. Its first sc.1 (Ctrl+S, Esc) was vacuous:
  Esc closes both stacked pickers. With 73, 74, 82, 90, 100, 121, 176, 177, 178, 88, 09: 17/17. Checkpoint quillex 025a075.
- After the fix, by hand: find bar focused + Save As → letters go to the name box only; Ctrl+= under Save As → zoom
  behind, keys still in the name box.
- **Fixed B-212** (S4) from the draft: spex 179 red first ("1 to 40" for a 5-line doc), green; + 43, 29, 84: 7/7; hand
  replay "1 to 340" → "1 to 6" on reload. Checkpoint quillex 4ea71ba.
- **Mouse:** tree opened and rows clicked by mouse; menus by mouse. Keys for the rest.
- **Tests:** `qa test` 803/803; compile 290/2 (= baseline). Spex 180, 179 new.
- **B-187 leftover done:** the spex-27 vacuity guard applied (draft's `assert pat = expr, msg` lost its message → `match?`),
  proved with AppReset's width reset taken out (`--seed 0 --trace 41 27`: the guard's message), restored → green. 41's
  preview-tab scenario red once in that pair, 7/7 alone (WATCH). Checkpoint quillex 2c0713f.
- Applied drafts (now history, leave the files): `qa/patches/C-10-save-as-takes-the-keyboard.DRAFT.diff`,
  `B-212-goto-line-follows-reload.diff`, `B-212-spex-179.DRAFT.exs`, `B-187-spex-27-vacuity-guard.DRAFT.diff`.
- **Checkpoints:** quillex 025a075 (B-215), 4ea71ba (B-212), 2c0713f (B-187), then the closing docs checkpoint.
- Last check: project pane focused + Save As by keys (`ab`, Down, Enter) → saved, query kept, no result opened: ok.

## 20261017-131501
kind: qa
- **Charter:** C-01 pass 2 (unsaved changes, every close route), MOUSE-first; then the C-10 leftover "Esc on Save As
  opened from the find bar" (STATE next-up 1).
- **By mouse:** tab × (only tab; inactive), prompt Save / Discard / Cancel buttons, Save As picker Cancel, tab right-click
  ▸ Close All Tabs, File ▸ New / Open / Save As, Open-picker double-clicks (incl. at x 1400 on a row), File icon under
  the prompt. Keys: typing, Ctrl+W, Ctrl+O/P/F, Ctrl+Shift+S, Esc.
- **Checked ok:** Discard on the only dirty tab; prompt Save → picker Cancel keeps the buffer dirty + open; Close All
  over 3 dirty tabs, picker Cancel mid-batch stops it (all kept); dirty file's folder deleted → Save fails with "no
  such file or directory", tab + edits kept; a long name's tab, CJK name (boxes = Q-051) Discard leaves disk as was.
- **Found + fixed:** **B-216** (S3, quillex root `search_close` ignored under Save As; spex 181 red → green; 860076b).
  **B-217** (S4, contrib ConfirmDialog cuts an over-long word; spex 182 red → green; quillex 1e96c8d + contrib 02c7e5e).
  **B-218** (S4, contrib FilePicker band = list width; spex 183 red → green; quillex 3e17b48 + contrib f3cb870).
- **Filed open:** **B-219** (S4: menubar icon tooltips draw over the close prompt's scrim; hover only).
- **Questions:** Q-058 (tab cap 200 px hides the dirty `*` on names ≥ ~17 chars), Q-059 (keyboard after Esc on Save As
  opened from the find bar: document today, Sublime returns it).
- **Tests:** `qa test` 803/803 (×3); compile 290/2; spex 181+180+178+144 4/4, 182+16+100 15/15, 183+101+122 3/3;
  contrib confirm_dialog_test 9/10 (the old source-path test). No full run (due shift 100).
- **Checkpoints:** quillex 860076b (B-216), 1e96c8d + contrib 02c7e5e (B-217), 3e17b48 + contrib f3cb870 (B-218),
  then the closing docs checkpoint quillex 66a82db.

## 20261017-133501
kind: qa
- **Charter:** B-219 (STATE next-up 1), then C-02 pass 2 MOUSE-first (batch / Delete / Replace All prompts), then a
  C-12 pass-2 lead (twins: one file name in two folders).
- **By mouse:** tab right-click ▸ Close Other Tabs / Close All Tabs, every batch-prompt button, Edit ▸ Replace in
  Project + its fields + All, View ▸ File Navigator, tree chevrons, row clicks / double-clicks / right-click ▸
  Delete…, pointer rests on icons and tab ×. Keys: Space / Enter / Esc on four dialogs, Ctrl+W, Ctrl+P, arrows.
- **Found + fixed:** **B-219** (S4 → hover AND tab × leaked: contrib IconMenu + TabBar gate requested `:cursor_pos`
  on the hit context = their own background; spex 184 red → green; quillex 836f9b0 + contrib 8244efc).
  **B-220** (S3, contrib SideNav drew its focus ring while the document held the keyboard; spex 185, written after
  the fix, red with the old line restored; quillex e2ba240 + contrib f44552a).
- **Checked ok:** batch prompt per file (Save writes + closes, Discard closes, Cancel stops, no click-through);
  Space dead on close / batch / Delete / Replace All prompts; Enter = Save on close, Cancel on the other three.
- **Questions:** **Q-060** (no keyboard route to Discard / Delete / Replace All / batch Save: Tab + arrows in
  ConfirmDialog, GTK-style), **Q-061** (two `same_name.txt` tabs and prompts are indistinguishable).
- **Tests:** compile 290/2 (×3); unit 803/803 (×2); spex 184 alone 1/1, 39+46+38+34+16 18/18, 185+138+147+180 5/5;
  contrib side_nav_state 9/9. No full run (due shift 100 = next).
- **Checkpoints:** quillex 836f9b0 + contrib 8244efc (B-219), quillex e2ba240 + contrib f44552a (B-220), then the
  closing docs checkpoint.

## 20261017-135501
kind: qa
- **Charter:** STATE next-up 1, the scheduled FULL spex run 100 (started 13:55:27, log
  `qa/.runtime/spex-20261017-135527.log`), with code reading while it held :78 (next-up 2: the C-12 leads).
- **Mouse / keyboard:** neither: no hands-on testing (the run held :78). No code left changed in either worktree:
  every change is a draft in `qa/patches/` (dry-run clean, not compiled: the run shares `_build`).
- **C-12 leads:** END-truncated tab names → Q-058 addendum (19 characters fit a tab; `quarterly_report_v1.txt` /
  `_v2.txt` both draw `quarterly_report...`; option (e) middle ellipsis). Go to Line key repeat → **B-221** (S4).
- **Key-repeat sweep** of every keyboard owner (repeat = `key_state` 2, which GLFW sends for a held key):
  **B-222** (S3, contrib FilePicker: held Up / Down in the Open picker move one row), **B-223** (S4, contrib
  SearchBar + TextField: held F3 / Shift+F3 / Shift+Enter move one match; held Enter walks on), **B-224** (S3,
  contrib TextField + quillex root: held Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z / Ctrl+V / Ctrl+D act once). Fine:
  SideNav, IconMenu, SearchPane, the Ctrl+P finder, all movement / Tab / Backspace / Delete keys; ConfirmDialog
  press-only on purpose (a held Enter must not answer a prompt).
- **Drafts:** `qa/patches/B-221-*` (diff + spex 186), `B-222-*` (contrib diff + unit test + spex 187), `B-223-*`
  (contrib diff + spex 188), `B-224-*` (contrib + quillex diffs + spex 189). STATE next-up 2 has the apply order.
- **C-09 pass 2 (code):** folds follow undo via `Folding.shift_after_edit/3` (B-179); nothing found.
- **Full run 100:** still running at 14:25 (shift end; totals at the end of its log, for the next shift). Reds by
  14:25: **184** (NEW: B-219's spex, last step "the tooltip did not come back after the prompt"; likely the root's
  async `:clear_hover` relay racing the move back under load, see B-219's entry; draft
  `qa/patches/spex-184-settle-after-leaving-bar.DRAFT.diff`), 41 "Skipped…", 60_demo, 82 SaveAsReplace (known; 14:32).
- **Tests:** none besides the full suite (no code applied).
- **Checkpoints:** quillex ed9a2d7 (docs + drafts), then the closing docs checkpoint. `qa down` NOT run if the suite
  is still going (it stops Xvfb under the run); the next shift's `qa up` is idempotent.
- **Run 100 FINISHED 14:33:** **328/334 passed, 1 skipped, 6 failing, 2281.5 s**: 184 (new) + run 96's five (41
  "Skipped…", 60_demo, 82, 89, ProjectCounterSkips). Full-spex-due: after B-222..224 (TextField) are applied.

## Shift 20261017-143501
- kind: qa
- **Charter / work:** STATE next-up 1-3: run 100's new red 184; the four key-repeat drafts (B-221..224); then C-09 /
  C-06 pass 2 MOUSE-first.
- **184:** green ALONE 3/3 → load race; settle draft applied (100 → 500 ms). Checkpoint quillex 0393453.
- **Fixed (spex first, each RED for the right reason, then green; one checkpoint each):**
  **B-224** (S3: held Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z / Ctrl+V / Ctrl+D act once) spex 189 + 85, 107, 30 → quillex
  81438f4, contrib e1a1c89. **B-222** (S3: Open picker held Up / Down) contrib unit 1/3 → 3/3, spex 187 + 101, 120,
  183 → quillex ad29627, contrib d40b2a3. **B-223** (S4: held F3 / Shift+F3 / Shift+Enter) spex 188, plus a 2nd
  scenario for the DOCUMENT route (break-tested: old TextField F3 clauses → RED), + 75, 132 → quillex 855729f,
  contrib a632bf4. **B-221** (S4: Go to Line held keys) spex 186 + 43, 148, 179 → quillex 67053e2. Each replayed
  by hand on :78 with `QaDriver.raw` holds.
- **Mouse / keyboard:** by MOUSE: View menu → tree, tree rows (open, folder expand), tree context menu ▸ Delete + its
  prompt button, gutter fold click, Edit ▸ Paste / Undo / Redo, tab ×, close-prompt Save, find-bar query field,
  document clicks. Keyboard: key-repeat replays, Ctrl+F / Ctrl+G / Ctrl+O, typing.
- **C-09 pass 2 (mouse):** paste above a fold → undo → redo: fold follows, ok. Tree-delete of the dirty open file →
  undo to clean → tab × still prompts ("deleted on disk"), Save restores the original bytes: ok.
- **C-06 pass 2 (mouse):** a click INTO the find bar's query field also moves the document caret (→ B-136 "Also",
  Q-040 addendum: Esc + typing lands on the row under the field). Tree click-then-type races: ok.
- **Found:** **B-225** (S4, open: a menubar tooltip lit before a keyboard-opened modal stays lit under it; render-hook
  fix tried and REVERTED, modals are added imperatively; spex 190 drafted). **Q-062** (F3 after closing the find
  bar does nothing: the close clears the query; Sublime keeps it). Q-058 addendum replayed (crop
  `qa/.runtime/scratch/q058-tabs.png`).
- **Tests:** unit 803/803 (after each fix); contrib file_picker_key_repeat 3/3; compile 290 / 2 every time.
  Targeted spex all green (listed above). No full run (due next shift).
- **Checkpoints:** 0393453, 81438f4+e1a1c89, ad29627+d40b2a3, 855729f+a632bf4, 67053e2, closing docs 61747d5 + B-225 site map (see refs/qa/latest).

## Shift 20261017-145501
kind: qa
- **Charter:** STATE next-up 1, the scheduled FULL spex run 101 (started 14:55:28, log
  `qa/.runtime/spex-20261017-145528.log`; due after B-222..B-224's TextField / picker fixes), with drafting and
  code reading while it held :78 (next-up 2: B-225; then pass-2 code reads on the core).
- **Mouse / keyboard:** neither: no hands-on testing (the run held :78). No code changed in either worktree: the
  fix is a draft in `qa/patches/` (dry-run clean, not compiled: the run shares `_build`).
- **B-225 (S4) DRAFTED:** `qa/patches/B-225-modal-clears-menubar-hover.diff`: helper `clear_menubar_hover/1`
  (`put_child(:icon_menu, :clear_hover)`) called from all 12 backdrop-modal show sites, including the quit prompt
  the site map had missed. Spex draft 190 gained a Ctrl+G (Go to Line, `capture_input`) scenario. Apply order in
  STATE next-up 2 (spex red FIRST, then the diff).
- **Code reads (pass 2, core):** C-08: no `:key_insert` anywhere, Shift+Delete = forward Delete → **Q-063**
  (Shift+Insert / Ctrl+Insert / Shift+Delete, as Sublime's Linux keymap). C-11: the editor scrollbar's hit test
  covers only the THUMB, so a TRACK click is a text click → LEAD written into C-11 (not reproduced, so not filed;
  spex DRAFT `qa/patches/C-11-lead-scrollbar-track-spex-191.DRAFT.exs`, 191 reserved).
  C-11 LEAD 2 ([T6-S6]): a click inside an open dropdown runs `grant_keyboard(:buffer)`, which drops the dropdown's
  click gate while a View-menu toggle keeps the menu open → the 2nd toggle click may move the caret.
  C-03: an open file turned binary / mode 000 on disk gets only the transient status, no `!` / conflict mark → LEAD.
  Checked and fine: project Replace All writes in place (mode kept), checks staleness per match, CRLF round trip;
  the excludes seed writes only to the config dir; [T1-S7] (a click in the focused find query re-runs the search)
  is moot in today's code (a click emits only `focus_taken` → `grant_keyboard`). B-073 / B-082 cover [T7-S3] /
  [T3-S6] (INVENTORY tags just not cross-referenced).
- **Tests:** none besides the full suite (no code applied).
- **Full run 101:** at 15:27 (shift end) 292 passed, 0 failures, still running: totals at the end of its log, for
  the next shift. `qa down` NOT run (it would stop Xvfb under the run); the next `qa up` is idempotent.
- **Checkpoints:** quillex 183616a, dd44b06, ef6e5fa (docs + drafts), then the closing docs checkpoint (refs/qa/latest).
- **Run 101 FINISHED 15:34:** **335/338 passed, 1 skipped, 3 failing, 2313.6 s**: 60_demo, 82 SaveAsReplace,
  ProjectCounterSkips (all in run 100's baseline); 41 "Skipped…", 89 and 184 green; new 186-189 green.

## Shift 20261017-153501
kind: qa
- **Charter:** STATE next-up 2: apply B-225 from its drafts; then its "tree-row sibling" by hand (C-05 pass 2,
  MOUSE: pointer hover), which became B-226.
- **Mouse / keyboard:** View menu ▸ File Navigator by mouse; tree hover / leave by pointer moves; Ctrl+O / Ctrl+G
  by keyboard over a lit hover.
- **Run 101** (previous shift's full run) recorded under STATE Baselines: 335/338, 3 known failing.
- **B-225 (S4) FIXED:** drafted diff applied clean; spex 190 RED first (scenario 1), scenario 2 (Ctrl+G) proven
  by a break-test (its call removed, red, restored). Checkpoint quillex 2b08701.
- **B-226 (S4) found + FIXED:** a tree row's hover band stayed lit after the pointer left the tree for the
  document, and under a keyboard-opened modal. Traced with `:erlang.trace` in `qa eval`: the root NEVER receives a
  requested `cursor_pos` over a child (scenic fork `prep_gxy_input` → `scene_tx("_main_")` = not found → dropped),
  so `maybe_clear_file_nav_hover/2` is dead; SideNav gets `{:cursor_leave, _}` with `{:row_click, id}` and had no
  clause. Fix: contrib SideNav clears the hover on leaving the hovered row (4e8f8dc + quillex spex 192 + helper
  `ScriptInspector.extract_text_backdrops/0`, f526d63); leftover (pointer resting, Ctrl+O): B-225's helper renamed
  `clear_hover_under_modal/1` and clears `:file_nav` too (dbb12fd). Both RED first for the right reason.
- **B-220 follow-up:** its fix had left 2 contrib unit tests red (ring tests never set `focused: true`):
  test-only fix, contrib 7b170d2 (+ docs 1ad2bf3). Contrib suite 164/171 = the 7 old reds.
- **Tests:** compile 290/2 throughout; unit 803/803; spex 190 + 184 + 89 + 16 + 43 (17/17), 192 + 10 + 185 + 138
  (8/8), 192 + 190 (2/2), 184 + 89 + 16 + 43 + 10 (20/20). Hand replays on :78 for B-225 and B-226 (crops in
  `qa/.runtime/scratch/b225-fix-*`, `b226-*`, `b226b-*`).
- **Also:** Q-063 replayed (reproduces in the document and the find bar; recorded); C-11 LEAD 2 (2nd View-menu toggle
  click) NOT reproduced by mouse.
- **Checkpoints:** quillex 2b08701 (B-225), f526d63 + contrib 4e8f8dc (B-226), contrib 7b170d2 + quillex 1ad2bf3
  (B-220 follow-up), quillex dbb12fd (B-226 leftover), then the closing docs checkpoint (refs/qa/latest).

## Shift 20261017-155501
kind: qa
- **Charter:** STATE next-up 1: replay the LEADs at the end of C-11 (scrollbar TRACK click; LEAD 2's slider half)
  and C-03 (an open file that turns binary / mode 000 / a directory on disk).
- **Mouse / keyboard:** scrollbar track clicks + press-drags, tab ×, the prompt's Save, the View menu's Text Size
  slider (drags + track click) all BY MOUSE; files opened by Ctrl+P, edits by keyboard; disk changes from my shell.
- **B-227 (S3) found + FIXED (contrib):** a click on the editor's scrollbar track (off the thumb) was a text click
  (caret 1:1 → 36:134, view unmoved; a press-drag selected text). New `State.scrollbar_track_hit_test/2`; both
  press clauses page one viewport towards the click (`page_towards/3`). Spex 191 (3 scenarios) RED first; contrib
  unit tests (3, break-tested). Page vs jump, auto-repeat → **Q-064**. Checkpoint quillex e493424 + contrib 41611ed.
- **B-228 (S1) found + FIXED:** a clean buffer whose file was replaced by a DIRECTORY closed by tab × with no prompt
  (the only copy lost): `disk_state/1` mapped only `:enoent` to missing; `:eisdir` now too. Unit test RED first.
  Checkpoint quillex 2d90a1a.
- **B-229 (S3) found + FIXED:** an open file turned binary / mode 000 got only an 8 s status, no `!`; Ctrl+S then
  overwrote the other program's bytes unseen. `reconcile/2`'s error clause now marks `:modified` (status kept).
  Unit test RED first. Checkpoint quillex fa270e4.
- **B-230 (S1) found + FIXED:** B-228's sibling: the open file's FOLDER replaced by a plain file (`:enotdir`) →
  closed by tab × with no prompt; now counts as deleted. Unit test RED first. Checkpoint quillex 0aa67c8.
- **Not reproduced:** C-11 LEAD 2 slider half (3 drags + a track click with the View menu held open: caret 1:1).
- **Tests:** compile 290/2 throughout; unit 803 → 804 → 805 → 806/806; contrib `text_field_reducer_test.exs` 22/22; spex
  22 + 191 + 119 + 104 + 111 = 7/7 (an earlier batch had 191 sc.3's SETUP red: Ctrl+Home read after 300 ms; the
  setup now polls 2 s). Hand replays on :78 (shots `20261017-160226-b227-fixed-v`, `…160228-b227-fixed-h`,
  `…160527-b228-fixed-prompt`; crop `qa/.runtime/scratch/b229-fixed-top.png`).
- **Checkpoints:** e493424 + contrib 41611ed (B-227), 2d90a1a (B-228), fa270e4 (B-229), 0aa67c8 (B-230), then the closing docs one.

## Shift 20261017-161501
kind: qa
- **Charter:** STATE next-up 1 (the root scene's requested `cursor_pos` is dropped over children: check every root
  consumer by mouse), then next-up 2 (C-03 symlink target → dir; Save over a `!`) and C-14 pass 2 by mouse.
- **Mouse / keyboard:** pill hover/drag, menubar hover, overlay outside-clicks (tab menu, Go to Line, finder), tree
  right-click menus, Delete prompts, link clicks and a drag onto a link all BY MOUSE; finder / Ctrl+S / Down / Enter by keys.
- **B-231 (S4) found + FIXED:** the sidebar's resize pill stayed lit (`handle_hover_bg`) once the pointer left it for the
  document or the tree, even across `qa reset`: the root clears it only on its own `cursor_pos`, which Scenic drops
  over a child. Root now handles the pill's synthetic `{:cursor_leave, _}`. Spex 193 (2 scenarios, RED first) + helper
  `ScriptInspector.extract_rrect_fills/1`. Checkpoint quillex 52f716b.
- **Checked, no bug:** menubar hover clears on every route (IconMenu's own leave); tab menu / Go to Line / finder close
  on an outside click in the document or tree and consume it; root has no scroll consumer.
- **C-03:** a symlink's target replaced by a dir → `ext=:deleted`, Save "illegal operation on a directory" (B-228 holds).
  Q-031 re-confirmed (Ctrl+S over a dirty `!` drops the other edit silently) → **B-232** (S4, open: the "unsaved edits
  preserved" status outlives the save).
- **C-14 pass 2 (mouse):** Delete on file / dir / root links removes only the link (target open: untouched); dangling,
  loop, FIFO clicks say why → **B-233** (S4, open: a mode-000 folder looks empty, a click is silent). A missed menu click
  exposed **B-234** (S3, FIXED contrib: Down / Enter under the tree's right-click menu opened a file behind it, menu
  stayed up; any non-Esc key is now swallowed while the menu is up; spex 194 RED first + `RealKeys.right_click/2`;
  driving the menu by keys → **Q-065**). Checkpoint quillex 531471e + contrib 06f48b7. Drag `nested/` onto
  `links/nested_link` → nothing moved, but **B-235** (S4, FIXED: raw `{:move_failed, …, :einval}` status → "nested cannot be
  moved into itself"; spex 195 RED first + `RealKeys.drag/5`; checkpoint quillex 697df17).
- **Tests:** compile 290/2; unit 806/806 (×2); contrib side_nav tests 15/15; spex 193 + 31 + 192 = 3/3, 194 + 33 + 192 =
  3/3, 195 + 33 = 2/2. Hand replays on :78 (pixels via new `qa/.runtime/tools/px.py`; shots `20261017-1620*-b231-*`, `…162941-b234-fixed-menu`).
- **Checkpoints:** 52f716b (B-231), 531471e + contrib 06f48b7 (B-234), 697df17 (B-235), then the closing docs one.

## Shift 20261017-164501
kind: qa
- **Charter:** STATE next-up 1, the scheduled FULL spex run 102 (started 16:45:25, log
  `qa/.runtime/spex-20261017-164525.log`; due after B-227's TextField and B-234's SideNav fixes), with code reading and
  drafting while it held :78 (next-up 2: C-14's "file replaced by a FIFO while open"; next-up 3: B-233).
- **Mouse / keyboard:** neither: no hands-on testing (the run held :78). No code changed in either worktree.
- **LEAD (likely S1, B-236 reserved, NOT reproduced):** the WRITE side of B-105 is unguarded. Every save
  (`Quillex.Buffer.save` / `save_as`, called from the root scene) is a bare `File.write`: Save As onto `a_fifo` (the
  picker asks "a_fifo already exists. Replace it?", `File.exists?`) or Ctrl+S after a FIFO took an open file's path
  should wait for a reader forever, holding the root scene and the node's file server. Save As onto `/dev/null` should
  "succeed" (clean tab, bytes gone). Draft fix + 2 unit tests: `qa/patches/B-236-save-onto-fifo.DRAFT.diff`
  (`TextFile.write/2` refuses `:device` / `:other` targets; `save_failed/1` says "not a regular file"). Same class,
  exotic, not drafted: `search/project.ex:353` and `search/ignore_file.ex:58` bare `File.read`. Spex draft
  `qa/patches/B-236-spex-197.DRAFT.exs` (boundary-clean: `Quillex.Buffer`, `Query.text_visible?`, RealKeys).
- **B-233 (S4) DRAFTED:** root-side, quillex only: `{:sidebar, :expand, path}` (row, chevron, drag auto-expand) and
  Enter's `navigate` on a dir run `File.ls` and say "Cannot open <name>: permission denied". Patch
  `qa/patches/B-233-unreadable-folder-says-why.DRAFT.diff`, spex draft `qa/patches/B-233-spex-196.DRAFT.exs`.
- **Code reads, no bug:** C-09's "undo across a tab switch mid-burst" is moot: there are no bursts, every keystroke is
  its own step (Q-012). No-op edits keep a file clean (`unless_unchanged`, B-067; empty paste B-071; Shift+Tab with no
  indent); CRLF pastes split on `\r\n`; caseless search is `"iu"`; the search backend reads regular files only;
  ExternalFileSync's delete-then-recreate, ending flips and error-then-readable transitions look right. Peripheral
  LEAD written into C-18: Save Settings as Default `{:ok, path} =` on an unwritable config dir (root crash?).
- **Moved out of STATE:** B-213 note: Ctrl+W → Save under Save As (untitled) stacks a 2nd picker; moot if Q-057 (b).
- **Tests:** none besides the full suite (no code applied; drafts only, not compiled: the run shares `_build`). Both
  draft diffs `patch --dry-run -p1` clean against the tree (apply one at a time: each fix its own checkpoint).
- **Full run 102:** started 16:45:25; at 17:18, 299 done with 1 F (the 43rd; name only at the end of the log). Still running at
  shift end. FINISHED 17:24: 340/344, 1 skipped, 4 failing (3 baseline + NEW ModalBackdropShieldsTabs), 2346.0 s.
- **Checkpoints:** quillex e1a514e (docs + drafts: BUGS, CHARTERS, STATE, LOG, qa/patches), then the closing docs one.

## Shift 20261017-173501
kind: qa
- **Charter:** STATE next-up 1 to 3: spex 89 (run 102's new red), the B-236 lead (C-14, save onto a FIFO), B-233.
- **Spex 89 alone:** 1/1 green (14.6 s): run 102's red is the known order flake, not a loop regression.
- **B-236 (S1) REPRODUCED + FIXED:** Save As onto `a_fifo` (keyboard to the prompt, MOUSE Replace) hung the root scene
  in a `file_server_2` call stuck in `file_io_server:do_start`; a typed key was lost; draining the FIFO from the shell
  left the tab CLEAN, bound to the FIFO, text on no disk. Applied the 164501 draft (`TextFile.write/2` refuses
  FIFO/socket/device; FileAPI + Quillex.Buffer saves use it; `save_failed/1` words via `describe_error/1`). Spex 197
  (draft + fix: its release helper took `File.cwd!()` AFTER the hang, which waits on the same file server, so the
  first RED run wedged 3 min until I drained `/proc/<pid>/cwd/b236_a_fifo`; now the path is taken in given_). RED
  "said nothing within 5 s", GREEN after; unit break-test 8/9 → 9/9. Replays: Save As onto a_fifo, Ctrl+S on notes.txt
  swapped for a FIFO (keys land, dirty, watcher status), Save As onto `/dev/null` by MOUSE: all refused in words.
- **B-233 (S4) FIXED:** applied the 164501 draft as is. Spex 196 RED → GREEN. Replay by MOUSE (empty_dir silent,
  unreadable_dir says "permission denied") and KEYBOARD (Enter on the ringed row: same; buffer untouched).
- **Mouse / keyboard:** mouse = Save As Replace clicks, Open picker double-click, disk-root button + `dev` dclick, tree
  row clicks; keyboard = Ctrl+Shift+S, Ctrl+S, typing, tree Enter. Own slip: the Open picker has no filter box (typed
  letters did nothing, Enter opened `code/`): not a bug.
- **C-03 pass 2 by MOUSE (no bug):** Save As picker: dclick `code`, Up, Home (`/tmp/quillex_qa/home`), Project root,
  dclick `many`, wheel-scroll the list, type `wheel` (replaces the selected name), Save button → `many/wheel` 9 bytes
  `nav probe`, tab clean.
- **Tests:** compile 290/2 (twice); unit 808/808 (+2); spex 197 + 74 + 82 green, 196 + 195 green.
- **Checkpoints:** quillex ff8ee48 (B-236), quillex bc1f8e7 (B-233), then the closing docs one. Contrib unchanged (06f48b7).


## Shift 20261017-175501
kind: qa
- **Charter:** STATE next-up 1: C-12 (tabs) pass 2, MOUSE-only (tree double-clicks, tab clicks, ×, tab menu, wheel,
  drag), mostly at 900×600. Keys only to dirty a buffer.
- **Checked ok by mouse:** × on a clean tab whose file was deleted → prompt, Save writes it back, tree re-shows it; × on
  the LAST tab with its file deleted → prompt, Discard → fresh untitled; tab menu Close Other Tabs with a dirty tab →
  per-file prompt (Cancel default), Save writes `dirtyfile 14` + closes; "to the Right" disabled on the last tab; 14
  tabs, wheel scroll on the bar; drag-reorder.
- **B-237 (S3) FOUND + FIXED:** the tree's accent bar stayed on the previously active file after a tab click or a tree
  open (band moved, bar did not). SideNav `update_render/3` restyled on an `active_id` change; the bar is drawn by the
  full render only. Contrib renderizer: rebuild on `active_id` change. Spex 198 (red, green, break-test red, restored).
- **B-238 (S3) FOUND + FIXED:** closing a background tab with the bar scrolled to the start threw the bar to the active
  tab at the end. TabBar `set_tabs` now scrolls to the selection only when it changed. Spex 199 (red x 55 → −774, green).
- **Q-066:** dragging a background tab reorders but does not activate it (Sublime/VS Code/Chrome activate on press).
  (b) a tab dragged past the bar's edge drops in the last visible slot (no auto-scroll). Ctrl+W on the active tab with
  the bar scrolled away: the new active tab scrolls into view (ok after B-238).
- **Not a bug:** text_size 33 mid-shift came from my own "dismiss" click on the View menu's slider at 900 wide.
- **Tests:** compile 290/2; unit 808/808; contrib side_nav 15/15, tab_bar_overflow 5/5; spex 10+138+185+192+196+198
  10/10; 34+52_tabs+113+69_tab_context+199 9/9.
- **Checkpoints:** quillex b291662 + contrib 2699481 (B-237); quillex 5aeb4ee + contrib 7b9e464 (B-238); closing docs one.

## Shift 20261017-181501
kind: qa
- **Charter:** STATE next-up 1: C-03 (save / Save As / reload) pass 2, MOUSE-only: File menu Open / Save / Save As /
  Verify File / Reload from Disk, picker rows by double-click + wheel, Save / Cancel / Replace buttons, Edit ▸ Undo.
  Keys only to type text (and Ctrl+N once).
- **Checked ok by mouse:** round trips byte-exact for trailing_whitespace.txt (edit + Save), unicode.txt (Z after the
  emoji line), crlf.txt (Save As `crlf_copy` keeps CRLF); readonly.txt Save → "Save failed: permission denied", stays
  dirty, Save As `ro_copy` writes the new file; outside edit on a dirty buffer → Verify says modified → Reload →
  Edit ▸ Undo restores the edits → Save writes them; deleted on disk → Verify / Reload say so, Save recreates it;
  `links/notes_link.txt` opens as notes.txt and saves through the link; Save As onto a dangling link creates its target
  (noted, not filed); File ▸ Save on untitled opens Save As; Replace? Cancel → picker keeps the typed name.
- **B-239 (S4) FOUND + FIXED:** Save As onto a file open in another tab asked "Replace it?" then failed either way. New
  `Quillex.Buffer.open_elsewhere?/2` (save_as uses it too); the root skips the prompt. Spex 200 (red "Replace? up: true"
  with the hunk undone, green with it). Also covers a symlink to the open file (hand-checked).
- **B-240 (S4) FOUND + FIXED:** Save As onto `.` / a folder name / a FIFO asked "Replace it? … overwrites the file". The
  prompt now needs `File.regular?/1`. Spex 201 (red before, green after); spex 197 (FIFO) asserted the old prompt: step
  updated to Enter-only + refute the prompt.
- **B-241 (S4, open) + Q-068:** an empty name or one with `/` = Save does nothing, says nothing (contrib
  `valid_filename?`); GTK takes `sub/name`. **Q-067:** Verify / Reload on untitled say "Buffer has no associated file
  path". **B-232** second repro: after Save recreates a deleted file, the orange "deleted from disk" status stays.
- **Tests:** compile 290/2; unit 808/808 (×2); spex 200 + 82 2/2; 201 + 200 + 82 3/3; 197 1/1.
- **Checkpoints:** quillex 8375836 (B-239), quillex c7420bf (B-240), then the closing docs one. Contrib unchanged (7b9e464).

## Shift 20261017-183501
kind: qa
- **Charter:** STATE next-up 1, the scheduled FULL spex run 103 (started 18:35:32, log
  `qa/.runtime/spex-20261017-183532.log`; due after the 175501 contrib SideNav/TabBar fixes and B-239/B-240's root
  changes), with code reading and drafting while it held :78 (next-up 2's C-14 leftover reads, next-up 3's B-232).
- **Mouse / keyboard:** neither: no hands-on testing (the run held :78). No code applied in either worktree.
- **B-232 DRAFTED (both halves, without deciding Q-031):** a status can name the buffer it is about
  (`ViewStore.show_status/3`, `clear_status_about/1`; `status_about: {status_ref, uuid}`, unpublished, so a newer status
  makes the old pair stale). Tagged: ExternalFileSync's warnings and the root's Verify / Reload warnings. Cleared after
  every successful save (`do_save`, both close-prompt Saves, `save_buffer_as`) and when the watcher clears a conflict.
  `qa/patches/B-232-save-clears-its-stale-status.DRAFT.diff` (3 files) + spex draft `qa/patches/B-232-spex-202.DRAFT.exs`
  (Ctrl+S on a deleted file; File ▸ Verify then File ▸ Save by mouse; warning gone within 1.5 s).
- **B-242 (S3) FILED + DRAFTED, NOT reproduced:** project Replace All reads/writes result files with bare
  `File.read`/`File.write`: a result file swapped for a FIFO since the search would hang it (B-105/B-236 class); one
  re-encoded as Latin-1 is spliced anyway (checked with a pure-Elixir snippet: `String.slice` still matches on the
  invalid bytes, so today's code writes `FOX caf\xE9\r\nmore\r\n`). `IgnoreFile.read_lines/1` would wait on a `.gitignore`
  FIFO. Draft `qa/patches/B-242-replace-all-refuses-fifo-and-non-utf8.DRAFT.diff` (4 files, 3 unit tests).
- **B-243 (S3) FILED + DRAFTED, NOT reproduced on :78:** C-05's latent lead: a tree rename caught half done by the 500 ms
  poll leaves the buffer `:deleted` for good (the repointed entry is seeded as settled). Draft
  `qa/patches/B-243-rename-race-leaves-deleted-mark.DRAFT.diff` (2 files: `first_disk/1` seeds `:unknown` for a buffer
  arriving marked deleted; a unit test replays rename → poll → repoint → poll).
- **By code, no bug:** Save keeps a file's mode (`TextFile.write/2` = `File.write/2`, truncate in place, no temp+rename).
  NavigatorOps rename/move repointing: a buffer opened through a symlinked DIRECTORY is not repointed when the real
  folder is renamed (its path dangles, the watcher says deleted, the text is kept): exotic, not filed.
- **Tests:** none besides the full suite (drafts not compiled: the run shares `_build`); both drafts `patch --dry-run
  -p1` clean against the tree (apply one at a time: each fix its own checkpoint).
- **Full run 103:** started 18:35:32; still running at 19:07 (shift end) with 3 reds so far: **201** (NEW, loop-made:
  order leak from spex 200, its target buffer still active; STATE next-up 1), 23 ClickCursor "Clicking past the text"
  (MatchError; rerun alone), 41 "Skipped matches…" (known flaky). FINISHED 19:15: **343/350, 1 skipped, 7 failing,
  2373.4 s** = run 102's 4 (60_demo, 82, ProjectCounterSkips, 89) + 201, 23, 41. `qa down` after it finished.
- **Moved out of STATE:** spex 94 is RED alone too (shift 91): its search walks qa/.runtime's logs (Q-055). Spex
  list 176..189 (B-209..B-224) and the run-100 baseline line are in this log's earlier entries.
- **Checkpoints:** quillex a933e66 (docs + drafts), then the closing docs one. Contrib unchanged (7b9e464).

## Shift 20261017-192501
kind: qa
- **Charter / work:** priority 1 (the spex 201 red from run 103), then the three drafts from shift 183501 (B-242, B-243,
  B-232), then C-03 pass 2 by MOUSE (B-244 found + fixed; mode, symlink save checked).
- **Spex 201 leak FIXED (loop-made red):** `AppReset.reset!` keeps the first buffer and empties it but keeps its PATH; after
  200 that buffer is 200's saved target, so 201 typed into it and its `path == nil` failed. 201's GIVEN now Ctrl+N's its
  own untitled buffer. `qa spex --seed 0 --trace 200 201` 2/2 (run 103 had it red in the same order). Checkpoint 9039090.
- **Spex 23 ClickCursor:** green alone (2/2): order-dependent in full runs, listed as flaky.
- **B-242 (S3) FIXED:** draft applied; 3 unit tests RED (`:stuck`, `:stuck`, `files: 1`) → GREEN; :78 MOUSE replay (Edit ▸
  Replace in Project, a result file swapped for a FIFO): "Replaced 1 match in 1 file; couldn't write b242_a.txt (not a
  regular file)", no hang. Checkpoint 3d3a14a.
- **B-243 (S3) FIXED:** draft applied; unit test RED (`:deleted`) → GREEN 13/13 ×3; :78 MOUSE rename of an open file by
  right-click ▸ Rename repoints cleanly (the race itself only in the unit test). Checkpoint fb3e672.
- **B-232 (S4) FIXED (status half; the overwrite stays Q-031):** draft + spex 202; 202 RED before → 202 + 11 + 29 + 71
  12/12 after; :78 MOUSE: File ▸ Verify then File ▸ Save clears "File has been deleted from disk", file back byte-exact;
  keyboard: Ctrl+S clears "changed on disk; unsaved edits preserved". Checkpoint 9134777.
- **B-244 (S4) FOUND + FIXED:** Save As onto a folder's name (by MOUSE) said "Save failed: illegal operation on a directory";
  `TextFile.describe_error(:eisdir)` → "that is a folder, not a file". Spex 201 asserts it (RED → GREEN, 200 + 201 2/2);
  B-153's unit assertion of the old words updated. Checkpoint 124afc2.
- **By MOUSE, no bug:** File ▸ Save keeps `code/script.sh` 755; `qa hostile`'s `links/notes_link.txt` opens as
  `notes.txt` (link resolved), Save writes the target and the link stays a link; the tree's real `notes.txt` reuses the tab.
- **C-04 debounce lead CLOSED (MOUSE + one `qa eval` for the race):** regex on, `zebracorn(` + the pane's ⇥ inside the
  150 ms debounce → nothing replaced, no MatchError (`do_replace` uses `raw_search` now); control ⇥ replaces.
  VALID variant (`zebracor[nx]` → 4 Backspaces + ⇥ in one eval): the click is dropped (file unchanged, no status), the
  pane then shows the new query's rows. Safe; a 150 ms type-then-click is not a human gesture: not filed.
- **Tests:** compile 290/2; unit 812/812 (+4); spex 200, 201, 202, 11, 29, 71, 23 green. No full run (next due 114).
- **Checkpoints:** quillex 9039090 (spex 201), 3d3a14a (B-242), fb3e672 (B-243), 9134777 (B-232), 124afc2 (B-244), then the
  closing docs one. Contrib unchanged (7b9e464).

## Shift 20261017-194501
kind: qa
- **Charter:** C-04 project search and replace, pass 2: UNICODE + SCALE (Edit ▸ Replace in Project, query / replace
  fields, Aa toggle, Replace All + confirm, a row's hover Replace all by MOUSE; the in-buffer find bar by keys).
- **B-245 (S2) FOUND, blocked Q-069 (patch ready):** half a grapheme is a match. Find-bar Replace All of `zebrae` in
  decomposed `zebraé` deleted U+0301 (`"ZEBRA tail"`); a lone U+0301 query replaces the SPACE after it; `qq👍` drops the
  skin tone. Project pane: refused, but with a false "changed on disk since the search". Draft keeps grapheme-aligned
  matches only: unit tests RED 2/42 → GREEN 241/241 with it, then reverted (`patch -R`); `qa/patches/B-245-…DRAFT.diff`.
- **B-246 (S3) FOUND, Q-070:** files over 4 MB never searched, even open in a tab: "no matches".
- **B-247 (S2) FOUND, Q-070:** 5,000-match cap reads "1 of 5000"; Replace All wrote 5,000 of 50,000 and said "Replaced
  5000 matches"; the same file open + dirty is uncapped (45,000 replaced).
- **B-248 (S4) FOUND + FIXED:** per-match `Enum.at` in the backend + dirty-buffer overlay: 3,480 → 238 ms (50k lines).
  Unit test RED 2,639 ms → GREEN. Checkpoint a1bb914.
- **B-249 (S4) FOUND + FIXED:** `found_at?/4` per-match `Enum.at` before each splice: Replace All 5.2 → 1.0 s. Unit test
  RED 2,010 ms → GREEN. Checkpoint d22b8f2.
- **By MOUSE, no bug:** CJK / emoji / tab / accented result rows highlight in place (rows end short for the hover
  Replace / Skip buttons); replacement `Ünï☕名` written byte-exact; caseless `üNÏ☕` finds 5, Aa on finds 0; a result
  under `ünïcödé dir/名前.txt` opens by click and its row Replace edits the open tab only (disk kept, status says so).
- **Tests:** compile 290/2; unit 814/814 (+2); spex 173, 174, 87 green. No full run (next due 114).
- **Checkpoints:** quillex a1bb914 (B-248), d22b8f2 (B-249), then the closing docs one. Contrib unchanged (7b9e464).

## Shift 20261017-200501
kind: qa
- **Charter:** pass 2 by MOUSE, core leftovers: C-05 "hover band after a drag-and-drop ends outside the tree", C-12
  "tree scrollbar + resize handle overlap at 900×600", then C-05's "other hover consumers" (tab bar).
- **Drag out of the tree (MOUSE, `qa drag` + raw press/move/release over `search/` then out):** nothing moved on disk,
  drop band and drag state cleared, no errors. `hovered_id` stays on the dragged row until the next move: hidden by its
  selection band, not filed. Tree Down/Enter afterwards: ring moves, Enter opens the ringed row, selection stays (Q-043).
- **B-250 (S3) FOUND + FIXED:** the ↔ pill's invisible 32×52 hit rect lay over the tree's scrollbar column: with the tree
  wheeled down, a drag on the visible thumb resized the sidebar (250 → 236) and did not scroll; track clicks in that band
  did nothing. Hit rect now 28 tall (the bubble's dragged size), root's geometric test ±14. Spex 203 written first: RED
  ("document left edge 250 → 212"), GREEN after. Hand replay at 900×600: thumb drag scrolls 1723 → 758, width kept; the
  pill still resizes; the project search pane's thumb also fine.
- **B-251 (S4) FOUND + FIXED:** a tab's hover band stayed lit under a keyboard-opened modal (Ctrl+O): TabBar's
  catch-all `handle_put/2` swallowed any `:clear_hover`, and the root never sent one. New TabBar clause + root put in
  `clear_hover_under_modal/1`. Spex 204 RED ("untitled tab stayed lit … {60,60,60} vs {45,45,45}") → GREEN. Leaving
  the tab for the document already cleared it (ok).
- **Tests:** compile 290/2; unit 814/814; contrib tab_bar_overflow 5/5; spex 203, 204, 193, 127, 192, 190, 31, 199, 38,
  16 green. No full run (next due 114).
- **Checkpoints:** quillex 0c78549 (B-250); quillex bba4db8 + contrib 07e5a64 (B-251); then the closing docs one.

## Shift 20261017-202501
kind: qa
- **Charter / work:** STATE's scheduled FULL spex run 104 (due shift 114; started 20:25:35, log
  `qa/.runtime/spex-20261017-202534.log`), with code reading and drafting while it held :78 (STATE next-up 1, the resize
  pill under a keyboard modal; next-up 3, ExternalFileSync × tree ops; next-up 2's half-grapheme match).
- **Mouse / keyboard:** neither: no hands-on testing (the run held :78 the whole shift). No code applied in either worktree.
- **B-252 (S4) FILED + DRAFTED, NOT reproduced:** the ↔ pill keeps its hover colours under a keyboard-opened modal with the
  pointer resting on it. `clear_hover_under_modal/1` cannot reach it (a ROOT primitive coloured from
  `file_nav_resize_hovered`), and while a modal is up the renderizer never touches the pill group (B-127's z-order rule),
  so resetting the flag would not redraw it either. Draft recolours it idle in place (`Graph.modify`, z-order untouched);
  the state keeps the hover, so Esc relights it under a resting pointer. `qa/patches/B-252-…DRAFT.diff` + spex draft 205.
- **B-253 (S2) FILED + DRAFTED, NOT reproduced:** a clean buffer marked deleted ("buffer preserved", `unsaved?` true, close
  and quit ask) is reloaded over by ANY different file arriving at its path (a tree rename onto the name, a Save As,
  another program), and `{:reload_from_disk, _}` wipes undo: the only copy is gone. Draft: such a buffer is rebased with
  the existing `{:mark_clean, disk_lines}` (so it is dirty against the new file) and marked `:modified`. 2 unit tests +
  spex draft 206 (Ctrl+N, Save As onto the deleted name). Related Q-028 (undoable external reloads).
- **Half-grapheme matches (next-up 2) were already B-245 / Q-069:** re-derived by code before checking BUGS (wasted ~5
  min); added the ZWJ-family case to B-245 (query `👨` → `X` deletes the woman and the girl; `👧` → `X` deletes the space).
- **By code, no bug:** two buffers sharing one path after Save As onto an open file (the other reloads, as in Sublime;
  Q-031 covers the overwrite); `NavigatorOps` descendant test on `notes` vs `notes.txt` (correct).
- **Spex honesty sweep 196..204 (read only):** no module behind the curtain in any; each then_ asserts the gesture's own
  effect (199's × click is confirmed closed before the bar check; 203/204 were shown red by the shift that wrote them).
- **Moved out of STATE:** `qa bigfile 50000` (2.98 MB) is under project search's 4 MB cap, `qa bigfile 100000` (5.98 MB)
  is skipped (B-246); store status `Quillex.RadixCache.ProjectSearchStore.get_state().status` = `{:done, matches, files,
  ms}` times a search. Opening a symlinked file resolves it: the buffer is the TARGET's path/name (one tab for both).
  At 900 wide the View menu (848,18) ▸ File Navigator (654,53); a "dismiss" click at (600,400) lands on the menu's
  text-size slider (text_size 33): close the menu by clicking its icon again.
- **Spex 204 RED in full run 104 (loop-made, last shift's B-251 spex):** order leak. The reset-kept first buffer was spex
  200's `save_as_open_elsewhere_target.txt`; its name is cut short on the tab, so `band/1` found nothing, and `nil` ≠ a
  colour satisfied setup's "lit" (vacuous) and failed the then_. Fix DRAFTED (`qa/patches/spex-204-order-leak.DRAFT.diff`:
  3 own Ctrl+N buffers, untitled only; lit/unlit need BOTH bands found), not applied: the run shared `_build` to the end.
- **Spex 27 "scrolls under the wheel" RED in run 104 (not in run 103's list):** setup expanded folders until the rows'
  span passed `ViewportResizer.viewport_size()`'s height, but the sidebar measured content 830 < viewport 1138: the
  helper's viewport height was smaller than the real one (an earlier spex's resize left behind? none of 196..204 uses
  ViewportResizer). Not investigated (no :78): run 27 alone first.
- **Full run 104 reds (live, in order):** 204 (loop-made order leak, fix drafted), 27 "scrolls under the wheel" (new to
  the list, see above), 41 "Skipped…" (known flaky), 58 (known: a logged TextField-init :shutdown error), 60_demo + 82 Esc + 89 + ProjectCounterSkips (all known).
- **Tests:** none besides the full suite (drafts parse- and format-checked with stdlib only, `patch --dry-run -p1` clean).
- **Checkpoints:** quillex d49276e (docs + drafts only: BUGS, CHARTERS, STATE, LOG, qa/patches). Contrib unchanged (07e5a64).
- **Also moved out of STATE:** `--seed N` does not replay spex 25 (it reads `SPEX_SEED`). Full run 104 was ~86 % done at 20:58
  (shift end): its final `Result:` line is for the next shift to copy in.
- **Full run 104 FINISHED 21:05:26:** **345/353, 1 skipped, 8 failing, 2390.7 s** (the 8: 204, 27, 41 "Skipped…", 58, 60_demo,
  82, 89, ProjectCounterSkips). New vs run 103: 204 (loop-made, drafted) and 27; 201 and 23 green this time.

## Shift 20261017-211501
kind: qa
- **Charter / bugs:** STATE next-up 0..2: the loop-made spex 204 red, then the two by-code drafts from 202501 (B-253,
  B-252), reproduced on :78 before fixing. Mouse: tree open (View menu), tree row click, right-click ▸ Delete / Rename,
  Delete confirm, Save As Save, tab click, pointer rest on the resize pill. Keyboard: Ctrl+N, Ctrl+Shift+S, Ctrl+A in
  the name/rename boxes, Ctrl+Z, Ctrl+O, Esc, Ctrl+S.
- **Spex 204 (loop-made red, full run 104) FIXED:** draft applied (3 own Ctrl+N untitled buffers; lit/unlit need BOTH
  bands found). `--seed 0 --trace 200 204` (the exact leak order: 200 leaves `save_as_open_elsewhere_target.txt` as the
  kept first buffer) 2/2, 204 alone 1/1. Checkpoint quillex 27028b6.
- **B-253 reproduced → S1, FIXED (spex 206):** Save As onto the deleted file's name is REFUSED ("that file is open in
  another tab"), so the draft spex's route was impossible; another program writing the path reproduced it (18 lines →
  `someone else`, clean, Ctrl+Z empty). Unit tests RED first (`["someone else's file"]`), draft fix applied (one `cond`
  clause in `external_file_sync.ex`), spex 206 rewritten to the outside-write route + a real Ctrl+Z step; break-test
  red → restored green. Tree-rename-onto route checked after the fix by mouse: kept, `! notes.txt *`. Checkpoint b69ce53.
- **B-252 reproduced, FIXED (spex 205):** ring (25,32,44) under the Open picker = lit ×0.35. Spex 205 RED; the drafted
  renderizer-only fix did NOT turn it green (modals are pushed by the root scene directly). Real fix:
  `clear_hover_under_modal/1` returns the scene, drops `file_nav_resize_hovered`, recolours the pill idle via
  `Renderizer.idle_file_nav_resize_handle/2` (now a `@doc false def`); 12 callers rebind. Spex 205's Esc step now
  needs a pointer move to relight (as B-251's tab). Checkpoint b215be3.
- **Spex 27 "scrolls under the wheel"** (new red in run 104): 3/3 alone → order-flaky list.
- **Noted, not changed:** Ctrl+S on a rebased `:modified` buffer writes over the newcomer with no prompt (as every
  `:modified` buffer today; Q-028 territory). Trap re-hit: the View menu stays open after File Navigator and eats Ctrl+O.
- **Tests:** compile 290/2; unit 816/816 (+2); spex 204 ×2, 206 + 29 + 84 (6/6), 205, 193 + 203 + 204 (3/3), 127 + 101
  (2/2), 27 (3/3), all green.
- **C-04 RTL NOT-yet (short, no bug):** Hebrew query → 1 of 1, row click by mouse puts the caret at the match start ({6, 11}),
  as for `naïve`; glyphs are tofu (B-001). A `qa buf … | head` epipe trace is the pipe, not the app.
- **Checkpoints:** quillex 27028b6 (spex 204), b69ce53 (B-253), b215be3 (B-252), + end-of-shift docs (757c720, final below). Contrib unchanged (07e5a64).

## Shift 20261017-213501
- **kind:** qa
- **Charter / bugs:** STATE next-up 1, C-04/C-10 unicode + scale NOT-yets: `long_line.txt`'s 3000-char match row by
  mouse, an Arabic query. Mouse: Edit menu ▸ Find in Project, query field click, result row clicks. Keyboard: typing,
  Ctrl+A in the query, Ctrl+F / Enter in the document.
- **B-254 found + FIXED (S3, contrib):** a search jump far along a long line (project result click, or find bar Enter)
  put the caret right ({2, 2981}) but scrolled sideways only to the caret, 10 px from the right edge: only the `w` of
  `word0299` on screen (under the find bar's end, with the bar up). `reveal_cursor_centered/1` centred vertically only;
  new `reveal_columns_centered/1` centres sideways when the caret or its current match is outside the visible columns,
  clamped to the line's own end. Spex 207 (real Ctrl+F/type/Enter; match span via `{:search_match, 0}`) red without
  ("match drawn at x 1990..2105, window is 2000 wide") → green; contrib unit test red → green. Replayed by mouse: whole
  match on screen, the line's end at the right.
- **Arabic query (no bug):** `بالعالم` → "1 of 2", logical-order highlight, row click → caret {2, 11}; tofu (B-001).
  The pane keeps the keyboard after a result click (preview design, spex 41): a typed `X` went to the query.
- **Lost time:** an until-loop on `pgrep -f 'qa/bin/qa spex'` matched itself (10 min); noted in STATE.
- **Tests:** compile 290/2; unit 816/816; contrib text_field cursor_on_screen + reducer + wrapping 28/28 (+1 new);
  spex 207 + 52 + 51 + 41 10/10.
- **Spex honesty sweep (read only, leftover time):** 196 (exact message after a real click; the empty folder refuted),
  197 (real keys; status, dirty, unbound, next key lands), 199 (`first_x` non-nil by setup, so a bar jump fails it): honest.
- **Checkpoints:** quillex 9c50c36 + contrib dcf50ec (B-254), + end-of-shift docs bb43e4b, final below.

## Shift 20261017-220501
- **kind:** qa
- **Charter / bugs:** STATE next-up 1 (spex honesty sweep), then C-13 pass-2 NOT-yets (lone CR, wrap double space,
  Ctrl+arrows between emoji, tab width ≠ 4), then B-254's leftover. Mouse: word wrap + Tab Stops slider via the View
  menu, clicks inside tabs and on wrapped rows, clicks past a row's end, a click on a CR-drawn row. Keyboard: the rest.
- **Spex honesty sweep DONE:** 198, 200, 201, 202, 203 each have a recorded red; 204's shift-115 edit only made
  `unlit?` stricter (nil → false), the red path unchanged: all honest.
- **B-255 found (S2, blocked Q-071, contrib + quillex):** `\r` is measured as one column but drawn as a line break:
  `one\rtwo three` overprints the next line; a CR-only file (`alpha\rbeta\rgamma\r`) shows 3 rows under 1 line number
  and a click on `gamma` typed into `alpha` (`alpXha…`). Q-071 asks: CR-only as a third line ending (Sublime), and a
  one-column placeholder for a lone CR.
- **B-256 found (S4, open, contrib):** wrap breaking right before a double space swallows both; the caret between them
  draws at the next row's col 1 (source 134 and 135 both → display {2,1}): a dead Right press. Fix needs the caret x too.
- **B-257 FIXED (S4, contrib; B-254 leftover):** a search jump centred a long match's start, so its end ran past the
  edge (x 1024..2291 of 2000); now the whole match is centred. Contrib unit test + spex 207 sc.2, both shown red.
- **No bug:** emoji word moves (graphemes whole); tab width 5 (stops, nearer-edge clicks, wrapped row 2).
- **Tests:** compile 290/2; unit 816/816; contrib cursor_on_screen + reducer 25/25; spex 207 + 51 ×2 + 52 ×2 7/7.
- **Checkpoints:** quillex 27e7fe3 + contrib 5327bee (B-257), end-of-shift docs below.

## Shift 20261017-222501
- **kind:** qa
- **Charter / bugs:** STATE next-up 1 (scheduled FULL spex run 105, due after B-254 + B-257 touched TextField), with
  B-256 (S4, core, contrib) drafted by code reading while the run held :78 and `_build`. No mouse or keyboard work on
  :78 this shift (the run owned the app the whole time).
- **Full run 105:** started 22:25:23 (`qa/.runtime/spex-20261017-222523.log`). Reds seen live: spex 11 "Verify File
  when file has been modified on disk" (status still the sync poll's "…changed on disk; unsaved edits preserved"; the
  rendered text shows a dirty `untitled *` tab beside the file: order residue?). Not in run 104's list; B-198 (fixed)
  hardened that scenario once. Result: NOT FINISHED when the shift ended (22:58, log at 4245 lines). Reds by then: 11 Verify (NEW), 27 "scrolls
  under the wheel" (known order-flaky), 41 "Skipped matches make Replace All reviewable" (known). `qa down` SKIPPED:
  it stops the :78 Xvfb the run was still using (the app itself was already down, taken by the run). If the log just
  stops, the run died with the session.
- **B-256 DRAFTED (not applied, not compiled, nothing run):** `qa/patches/B-256-hanging-wrap-spaces.DRAFT.diff`
  (contrib `renderer.ex` + new `test/components/text_field_wrap_hanging_spaces_test.exs`, `patch -p1 --dry-run`
  clean). The map passes the previous row's start so a column among swallowed spaces hangs past that row's end; the
  caret (both paths) and the column guide pad past a row's text, clamped to the wrap width; the selection painter
  lights the hanging spaces. Code reading found a likelier face of the same bug: a space typed AT the wrap point is
  swallowed with no new row and the `[]` clause measured from the row's END, so the caret is predicted at col 2 of the
  row (not yet reproduced: next shift, before applying).
- **Leads (not filed):** `:char` wrap rows that start with spaces are treated as swallowed by the map and
  `segment_source_starts` (no `:char` in quillex `lib/`, so maybe unreachable). Spex 208 needs a drawn-caret oracle:
  the semantic `cursor_position` is the source cursor.
- **Moved out of STATE (still true):**
  - **Modals bypass the renderizer:** `show_file_picker/1` and the other 11 openers `add_to_graph` + `push_graph`
    directly, then call `clear_hover_under_modal/1` (now returns the SCENE: `new_scene = clear_hover_under_modal(…)`).
    A renderizer-only fix for "under a modal" state never runs on open (B-252's draft failed that way).
  - **Save As onto a path open in another tab is REFUSED** ("Save failed: that file is open in another tab"), even when
    that tab's file was deleted: plan by-code repros around it.
- **Full run 105 FINISHED 23:05:5x (after the shift's docs): 349/356, 1 skipped, 7 failing, 2404.3 s** = 11 Verify
  (NEW, only one), 27 wheel, 41 "Skipped…", 60_demo, 82, 89, ProjectCounterSkips (all known).
- **Tests:** none run by hand (full run in progress); no code changed in either worktree (drafts in qa/patches only).
- **Checkpoints:** end-of-shift docs below.

## Shift 20261017-231501
- **kind: qa.** Priority 1/2: run 105's one NEW red (spex 11 Verify), then STATE next-up 2 (B-256 draft). Then a
  pass-2 probe of word wrap at row breaks (C-13 NOT-yet), keyboard + MOUSE (clicks, double-clicks past a row's end).
- **B-258 (S4, spex honesty, FIXED):** spex 11 alone 6/6. Mechanism replayed BY HAND on :78 (app.js, dirty, python3
  truncate → notice; File ▸ Verify BY MOUSE → Verify's status; python3 write → the notice again over it): File.write!
  truncates first, so a 500 ms poll can see the empty file and announce twice. Spex now writes `<path>.outside` and
  renames it over; its setup wait names the file. 6/6 ×2. Checkpoint quillex d43d41e.
- **B-256 (raised S4 → S3, FIXED):** the predicted 2nd face reproduced first (132 a's + a space: caret drawn at row 1
  col 2, cursor `{1,134}`). Draft applied as written: contrib `renderer.ex` + 3 unit tests (all RED on the old code);
  spex 208 (row width found by real keystrokes; drawn caret via `SemanticProbe.dump(:cursor)`), RED on the old
  renderer (`patch -R`; caret at x 72.4 vs row end 1958.8), restored byte-identical. Replay: caret hangs at x 1970;
  Left steps 58(row 2)/1970/1958.8/1944.4; selection of the 2 spaces painted. Checkpoint quillex f56de7d + contrib a594c85.
- **Pass-2 probe (wrap, by keyboard + mouse):** End on a wrapped row goes to the source line's end → **Q-072**; a click
  on a hanging space, or Down then Up from one, lands one column short → **B-259** (S4, open, lead in the entry);
  Ctrl+Right/Left, clicks past a row's end, double-click on the hang: ok (double-click direction = Q-030/Q-054).
- **Tests:** compile 290/2 (exit 0); unit 816/816; contrib suite 172/179 (7 old); contrib TextField files 61/61;
  spex 11 6/6 ×3; spex 208 + 40 + 44 + 114 + 158: 8/8. No full run (next: run 106, STATE next-up 1).
- **B-259 (S4, FIXED same shift):** `Renderer.display_row_last_col/2` + its two callers (Up/Down clamp, click X);
  spex 208 sc.2 +2 steps (click on the hang; Down then Up), each RED alone on the old call sites. contrib 173/180,
  unit 816/816, compile 290/2, wrap spex 10/10, :78 replay ok.
- **Checkpoints:** quillex d43d41e (B-258); quillex f56de7d + contrib a594c85 (B-256); quillex 06d8a36 + contrib af5b7bd
  (B-259); end-of-shift docs below.

## Shift 20261017-234501
- **kind: qa.** STATE next-up 1: full run 106 (TextField changed twice, B-256 + B-259), started 23:45 in a background
  `qa spex` (log `qa/.runtime/spex-20261017-234517.log`). The run held :78 and `_build`, so the shift was code reading
  on next-up 2 (C-13 wrap leftovers). No mouse or keyboard driving (no app).
- **B-260 (S3, contrib, DRAFTED, not reproduced):** "search highlights in a hang": `render_search_matches/2` draws ONE
  rect per match, the whole match wide, from the match's start row: a match the wrap breaks runs past its first row's
  end and its next-row part is unlit. Draft `qa/patches/B-260-wrapped-search-match.DRAFT.diff` (per-row pieces like the
  selection painter, hang included; empty regex match keeps its sliver; first piece keeps `{:search_match, idx}`),
  unit test + spex 209 drafts beside it. `patch -p1 --dry-run` clean.
- **B-261 (S3, contrib, DRAFTED, not reproduced):** found reading the same painters: a band over a MID-LINE tab is
  measured with the slice's own tab stops (`string_width(slice)`), not the row's: Shift+Right over the tab in
  `tab<TAB>separated` predicted 4 columns wide. Draft `qa/patches/B-261-mid-line-tab-band-width.DRAFT.diff` (applies
  ON TOP of B-260) + unit test draft.
- Checked by reading: click / Shift+click / drag onto the hang all use `State.click_to_cursor/2` (B-259 covers them);
  End/Home under wrap is Q-072 already. **Q-073** filed for B-166 (narrow find bar: which controls give way). C-04
  lead noted: project-search result rows keep a mid-line raw tab while the highlight counts graphemes.
- **Run 106 (in progress at shift end):** first red = spex 181 (NEW; green in 104/105) → **B-262** (S3, filed by
  code read: the FilePicker's `:cancelled` and the SearchBar's `search_close` are two casts from two processes on one
  Esc; B-216's guard holds only when `search_close` lands first). Not replayed (the run held :78). 2nd red = spex 27
  "Overflowing directories reveal their scrollbars immediately" (tree did not overflow: 830 < 1138; 27's order class).
  3rd = spex 41 "dismiss one match, replace one file…" (replace row open before its step; 41 red in run 105 too).
- **Tests:** none by hand (full run held `_build`); no code changed in either worktree (drafts in qa/patches only).
- **Checkpoints:** end-of-shift docs only. At 00:16 run 106 had 308 passed / 3 red and was still going: `qa down` NOT
  run (it would stop the run's Xvfb); the next shift reads the summary.

## Shift 20261018-003501
- **kind: qa.** STATE next-up 1 + 2: read full run 106, fix its one NEW red (B-262), then the drafted B-260 / B-261.
- **Run 106 (finished 00:26):** 350/357, 1 skipped, 7 failing, 2444 s: 181 (NEW → B-262), 27, 41, 60_demo, 82, 89,
  94 = run 105's set minus 11 plus 181. Baselines updated.
- **B-262 (S3, FIXED):** reproduced by hand on :78, 2 of 20 rounds (Ctrl+F `lph`, Ctrl+Shift+S, Esc: bar gone). Fix
  with an existing message: contrib SearchBar leaves Esc alone while `{:set_overlay_open, true}` (B-123's flag); the
  root sets it when Save As opens and clears it where the Save As flow ends; `{:dropdown_closed}` keeps it set while
  the picker is up (File ▸ Save As). Spex 181 + scenario of 20 rounds (10 by Ctrl+Shift+S, 10 by the File menu BY
  MOUSE): RED "2 of 20 rounds: [:keyboard, :menu]" on the old code, GREEN after. Replay: keyboard 10/10, mouse 6/6,
  Esc after a real save and after "Replace?" (Esc back to picker; Replace writes notes.txt) closes the bar again.
- **B-260 (S3, FIXED):** reproduced exactly as drafted (Word Wrap toggled BY MOUSE; `bar` on row 2 unlit, row 1's band
  4 columns past the row end). Draft applied; contrib unit test + spex 209 both RED first, GREEN after.
- **B-263 (S3, open, new):** the Open picker ignores Home/End/PgUp/PgDn (`file_picker/reducer.ex:74`); its last row is
  half-clipped at 2000×1200. Found while trying to open unicode.txt for B-261, which therefore did not start.
- **Tests:** compile 290/2 (exit 0); unit 816/816 (one earlier run 815: the known-flaky external_file_sync, alone
  15/15); contrib 174/181 (7 old); spex 181 1/1, 52 + 124 + 82 + 89 4/4, 209 + 207 + 208 + 52 4/4.
- **Checkpoints:** quillex d8f53bc + contrib aaf6452 (B-262); quillex e0d2036 + contrib 3fc4905 (B-260); docs below.

## Shift 20261018-010501
- **kind: qa.** STATE next-up 1 (B-261, drafted), then what its repro uncovered.
- **B-261 (S3, FIXED):** reproduced by keyboard (Shift+Right over `tab<TAB>`'s tab: band over ` sep`, 4 columns for a
  1-column tab) AND by mouse (`qa drag 103 219 117 219 6`). Draft applied unchanged (contrib renderer
  `width_between/4`, both painters). Contrib unit test (3) RED (38.4 vs 9.6) then green; spex 210 (keyboard + drag
  scenarios, band edges vs the caret's drawn x) RED "3.0 tab widths over" then green. Replay: 1-column tab and
  `ed<TAB>v` (3-column tab) lit exactly.
- **B-263 (S3, FIXED):** Open picker Home/End/PgUp/PgDn (contrib file_picker state + reducer; held PgUp/PgDn repeat).
  Unit test 0/5 → 5/5; spex 211 break-tested (hunk removed: End+Enter opened f01.txt, not f40.txt). Replay by keys:
  End scrolls `unicode.txt` fully into view; Home + PgDn = last whole row; End + Enter opens it.
- **B-264 (S4, FIXED):** C-04 lead replayed: the highlight was aligned (lead did not hold), but each mid-line tab in a
  result row was drawn as a box. `excerpt/2` shows `\t` as one space (offsets unmoved). Unit test RED 17/18 → 18/18;
  spex 212 break-tested. Replay incl. the replace row opened BY MOUSE: `…ted values he…`.
- **B-265 (S3, FIXED, new):** found replaying B-264 by mouse: a click on the pane's ▸ re-selects the whole query the
  user had deselected (End); `qa type x` then leaves the query `x`. The toggle rebuilds the fields (`redraw/2`); the
  seed's select-all now applies on the pane's first build only (`seed_selected?`), and fields start with the caret
  at their text's end. Spex 213 break-tested; 137 + 136 green. Replay by mouse: `values`, End, ▸, `x` → `valuesx`.
- **Mouse this shift:** drag-select over a tab (B-261), ▸ toggle + replace field clicks in the project pane (B-264/265).
- **Tests:** compile 290/2 (exit 0); unit 817/817; contrib 182/189 (7 old); spex 210, 211, 212, 213 green; 207 + 209
  + 30 8/8; 101 green; 41 + 110 8/8; 137 + 136 green.
- **Checkpoints:** quillex 3c345eb + contrib 4055b71 (B-261); quillex aeac3ce + contrib 5348e1e (B-263); quillex
  ab33b9c (B-264); quillex b421176 + contrib ac4bc53 (B-265); end-of-shift docs below.

## Shift 20261018-013501
- **kind: qa.** STATE next-up 1: C-04 leftovers (Ctrl+Shift+H with the pane open; control characters in a result row).
- **B-266 (S3, FIXED, new):** Ctrl+Shift+F into the ALREADY-OPEN project pane (from the document, clicked by mouse, or
  from the replacement field) left the old query unselected: `values` + `k` → `valuesk`. Fresh open and the find bar's
  Ctrl+F both select. Cause: the pane's `{:set_query, q}` echo guard dropped the re-seed (seed = remembered = the pane's
  own query); the store→pane mirror it defended no longer exists. Guard removed (contrib `search_pane.ex`). Spex 214
  (2 scenarios) RED `qsf8329wqsf8329` → green. Spex 41 alone 7/7 with the fix AND with the guard back (its 2 reds in a
  41 + 174 + 212 run were order: baseline/WATCH scenarios).
- **B-267 (S4, FIXED, new):** with the replace row open a file header lost its count first (`ctrl_chars.txt  …`); a
  30-char name lost it with the row closed too. File rows carry `keep_tail:`; `clip/4` ellipsizes the name and keeps
  `  (N)`. Spex 215 RED (`b267_long_header…`) → green; its token is `System.os_time` (`unique_integer` repeated across
  VMs and matched an earlier spex LOG inside the project).
- **Not filed:** C0 controls (`\f \v \a \e \x7f`) draw as one-column boxes in rows AND the editor, aligned → Q-034
  addendum. Checked ok: Ctrl+Shift+H with the pane open (opens/keeps the replace row, caret kept); `long_line.txt`
  `word0244` row by MOUSE → {2, 2431}, view scrolled onto it. After that click the next key goes into the QUERY
  (deliberate, wipes the results) → **Q-074** (recommend: a row click focuses the file, ‹ › keep the pane).
- **Mouse this shift:** document click before Ctrl+Shift+F, pane × close, file-row collapse/expand, match-row opens,
  ▸ toggle (B-267 repro and replay).
- **Tests:** compile 290/2 (exit 0); unit 817/817; contrib search_pane tests 6/6; spex 214 + 213 + 136 + 137 4/4;
  41 alone 7/7 (×2); 215 + 214 + 63 + 64 green.
- **Checkpoints:** quillex fde8ff3 + contrib 95e8765 (B-266); quillex f163d0e + contrib 5581e30 (B-267); docs below.

## Shift 20261018-020501
- **kind: qa.** STATE next-up 1: full run 107 (TextField renderer B-260/B-261, picker B-263, search pane B-265..B-267
  since run 106), started 02:05 in a background `qa spex` (log `qa/.runtime/spex-20261018-020530.log`). The run held
  :78 and `_build`, so the shift was code reading on C-04's NOT-yets (scope/excludes settings; `\n` in a replacement;
  the Replace All prompt's wording). No mouse or keyboard driving (no app).
- **B-268 (S3, quillex, DRAFTED, not reproduced):** exclude-pattern expansion. `IgnoreFile.expand/1` strips a leading
  `/` "because Glob anchors any pattern with a separator", but a one-segment `build` then floats: a root `.gitignore`'s
  `/build` hides every `build` folder at any depth (rg, given the stripped `build`, floats too). In the excludes file
  `/build` compiles to `^/build$` and hides nothing. And the "contents" pattern `name/**` is ROOT-anchored, so an open
  tab inside an ignored NESTED folder (checked by its own path, `project.ex:114, 151`, `filename.ex:68`) is searched
  while its unopened neighbours are pruned. The unit test titled "a leading slash anchors to the root" asserts the
  floating pattern. Draft `qa/patches/B-268-exclude-pattern-anchoring.DRAFT.diff` (Glob: leading `/` = anchor; new
  `Glob.and_contents/1` shared by IgnoreFile and Excludes) + behavioural unit tests; dry-run clean.
- **B-269 (S3, quillex, DRAFTED):** `dirty_buffers_under/3` (fresh-search overlay AND live refresh) omits the
  `unignore_globs`: a dirty `!keep.log` is searched from disk. Draft `qa/patches/B-269-dirty-overlay-unignore.DRAFT.diff`
  + unit test (`Project.search` + `refresh_dirty` on a dirty buffer); dry-run clean.
- **B-270 (S3, quillex, DRAFTED):** the project Replace All prompt never names the query or the replacement; an empty
  replacement (deletes every match, no undo on disk) reads the same. Draft keeps the title (spex 174 matches it),
  rewrites the message; spex 216 draft `qa/patches/B-270-216_…_spex.exs.DRAFT` (not placed in test/spex during the run).
- **B-271 (S2, quillex, Q-075):** a file header's × is `toggle_scope/1` since b011b72 (the store's `dismiss_file/1` is
  unused); a scope change goes through `restart_search/2`, which clears every file's skip marks, so Replace All then
  writes matches the user skipped. Q-075 asks to confirm (recommend: keep the other files' marks).
- **Closed by reading:** a replacement template never yields a line break (`\n` = capture group n, `search.ex:257`).
  But a PASTED break in a one-line replacement field (B-072) lands inside one buffer line on Replace, and the pane's
  disk splice writes a bare LF into a CRLF file: note added to B-072 + Q-023 (maybe S1; replay next shift).
- **Run 107 (in progress at shift end):** by 02:15, 115 passed, 1 red: spex 11 "Verify File when file has been deleted
  from disk" (menu item absent in 1.5 s; red in run 105, green in 106: not NEW by the baseline rule, check alone).
- **Tests:** none by hand (the run held `_build`); no code changed in either worktree (drafts in qa/patches only).
- **Run 107 FINISHED 02:48 (after the deadline):** 358/364, 1 skipped, 6 failing, 2586 s: 11, 27 ("scrolls under the
  wheel"), 60_demo, 82, 89, 94. No NEW red (106's set minus 181 and 41, plus 11, which was red in 105). Baselines updated.
- **Checkpoints:** quillex 27f5ffb (docs), then a docs-only one with run 107's result. `qa down` after the run ended.

## Shift 20261018-025501
- **kind: qa.** STATE next-up 2 + 3: applied the three C-04 drafts (each reproduced on :78 first, tests RED on the old
  code first, one checkpoint each), then reproduced B-072's replacement note: S1, filed and fixed as B-272.
  MOUSE: Edit ▸ Find in Project / Replace in Project, query + replacement field clicks, result-row clicks (open a
  file), All, Replace / Cancel in the prompt. Keys: find bar (Ctrl+H, Tab, Ctrl+V, Ctrl+Alt+Enter), Ctrl+End/Up.
- **B-268 FIXED** (S3, quillex `8d02fb4`): faces 1 (`/build` in .gitignore hid `b268/src/build/deep.txt`: "no matches")
  and 2 (`/build` in the excludes file hid nothing: `1 of 2`) reproduced; draft applied; 10 unit tests RED → green
  (+5 new); replay by mouse: faces 1-3 right (face 3: deep.txt opened by its row, `build/` → "no matches").
- **B-269 FIXED** (S3, quillex `624e581`): reproduced by mouse (dirty `keep.log` under `*.log`/`!keep.log`: 2 matches in
  the buffer, pane `1 of 1`); unit test RED → green; replay → `1 of 2` live, the deleted line's row goes.
- **B-270 FIXED** (S3, quillex `6a35d15`): reproduced by mouse (empty replacement, generic prompt); spex 216 placed from
  the draft, RED on the old message → green; 174 + 173 green; prompt checked at 900×600 with a 55-char replacement
  (cut with `…`, wraps inside the dialog).
- **B-272 FOUND + FIXED** (S1, quillex `492c2b8`): pasted `a⏎b` replacement → find-bar Replace All left `"one a\nb two"`
  as ONE line (rows overprinted, Up/typing in the wrong place); the pane wrote `a$ b^M$` into crlf.txt. Fix in
  `Search.splice_lines/2` (normalise + split touched lines), independent of Q-023. +2 unit tests (RED first), spex 217
  (CRLF file, keys, disk bytes; break-test RED), 86 + 173 green.
- **Tests:** unit 825/825 (817 + 5 B-268 + 1 B-269 + 2 B-272); compile 290/2; spex 58 ×2, 216, 174, 173, 217, 86 green.
- **Spex 11 alone ×3** (STATE next-up 1): 6/6 green each time: its full-run reds are order/timing, not a regression.
- **B-272, second path** (found replaying C-04's NOT-yet by hand): one Replace (Enter) had its own `replace_at/5`; now
  through `splice_lines/2` + `position_after/3`; unit +1, spex 217 sc.2 (break-test RED). Unit 826/826; 217 + 86 green.
- **Checkpoints:** quillex 8d02fb4 (B-268), 624e581 (B-269), 6a35d15 (B-270), 492c2b8 + 0e92fa6 (B-272), then docs.

## Shift 20261018-032501
kind: qa
- **Charter:** C-04 NOT-yets (STATE next-up 2): the pane's settings BY MOUSE (Edit ▸ Find in Project, ⚙, every row,
  "list"/"tree", Edit the exclude list…, document clicks), the excludes file edited, a dir-only rule vs a file.
- **B-273 FOUND + FIXED** (S3, quillex `2ad9e9e`): ⚙ ▸ Edit the exclude list… opened the list but the keys went into
  the project query. Root handler now `grant_keyboard(:buffer)`. Spex 218 RED first → green.
- **B-274 FOUND** (S4): the dropdown stayed open after a document click. First fix (close on `:blur`) turned spex 64
  RED: a click on the panel's OVERHANG also reached the document → **B-275 FOUND + FIXED** (S3, quillex `44b4acc` +
  contrib `3144820`): "list" / an option's label over the editor moved the caret and the next key typed into a hidden
  line. The pane reports its panel rect (`{:search_pane, :settings_rect, …}`), the root gates `:buffer_pane`. Spex 219
  (break-test RED "caret {1, 1} → {10, 6}"). Then **B-274 FIXED** (quillex `cf2bea4` + contrib `ea7dd24`, spex 220,
  RED before): blur closes the settings. Spex 218/219 made order-proof (the ⚙ toggles).
- **B-276 FOUND** (S3, open): `zzbuild/` in the excludes file hides a FILE `zzbuild` (gitignore: dirs only).
- **B-277 FOUND + FIXED** (S1, quillex `0534efa`): the list `chmod 0`, ⚙ ▸ Edit → RootScene MatchError crash; now a
  status ("Failed to open …: eacces"). Spex 221 (break-test RED: root restarted, no status).
- **Tests:** unit 826/826; compile 290/2; spex 41 (7/7), 63, 64, 68, 218, 219, 220, 221 green (64+68+218+219+220 together).
- **Checkpoints:** quillex 2ad9e9e (B-273), 44b4acc + contrib 3144820 (B-275), cf2bea4 + contrib ea7dd24 (B-274),
  0534efa (B-277), then docs. Next full spex run: shift 128 (this shift touched the SearchPane, not TextField/store/keymap).

## Shift 20261018-035501
kind: qa
- **Charter / bugs:** B-276 (STATE next-up 1), then C-04's NOT-yet "scope tree tick BY MOUSE over the editor".
  By MOUSE: ⚙, Choose search scope, row ticks at x 450 (over the editor), the query by double-click, the pane's ×.
  Keys: the query, Ctrl+Shift+F, Ctrl+P.
- **B-276 FIXED** (S3, quillex `013cf96`): `build/` (exclude list or `.gitignore`) hid a FILE `build`. New
  `Glob.directory_only/1` (contents pattern only); `Excludes`/`IgnoreFile` use it for a trailing `/`;
  `Backend.excluded?/5` tries `relative <> "/"` + `File.dir?` only after the plain match fails (the walk still prunes).
  Unit +3 (2 RED first), two old asserts inverted on purpose; spex 222 (break-test RED "no matches"). By hand: exclude
  list → 1 of 1 (the file), `.gitignore` → 1 of 1, no rule → 1 of 2; Ctrl+P lists the file.
- **Scope tick by mouse over the editor:** ok (untick → no matches, "(1 off)", caret unmoved, next key into the query).
- **B-278 FOUND + FIXED** (S3, quillex `88c9134`): the scope tree never followed the disk (a new file searched but no
  row; a deleted one kept its row; a pane reopen kept the old tree). NavigatorTreeSync now polls while the project
  pane is shown; the root's `file_nav_revision` branch rebuilds the pane model with no previous. Spex 223 (break-test
  RED "no scope row for the new file").
- **Tests:** unit 829/829; compile 290/2; spex 222, 58, 221 (3/3), then 223 + 222 + 10 + 58 (7/7).
- **Unicode/spaces by mouse:** unticking `ünïcödé dir` and `dir with spaces` narrows `path` 3 → 2 → 1: ok.
- **Checkpoints:** quillex 013cf96 (B-276), 88c9134 (B-278), then docs. Next full spex run: shift 128 (as scheduled).

## Shift 20261018-041501
- **kind: qa.** STATE next-up 1: the scheduled full run 108 (every 4 shifts; last 107 at shift 124), started 04:15 in a
  background `qa spex` (log `qa/.runtime/spex-20261018-041515.log`). It held :78 and `_build`, so the shift was CODE
  READING on Pass 2 spex honesty. No mouse or keyboard driving (no app). INBOX: nothing new; no new ANSWERs.
- **Spex honesty (d), raw `screen_bounds` (25 files): DONE.** Rule: entries a contrib widget registers BY HAND are window
  coordinates (IconMenu, TabBar, SearchPane, SideNav `chevron_`/`item_text_`); entries Scenic compiles from a
  component's graph are local (SideNav `row_`, picker, scrollbars, TextField); root-graph ids are window. All judged
  in CHARTERS Pass 2. Only spex 27 is wrong:
- **B-279 (S4, open, draft):** spex 27's `expand_until_overflowing/1` clicks `(18, local row top + 13)` as window
  coordinates, ~62 px (2–3 rows) above the directory it measured, and stops on a span that counts collapsed folders'
  stale ids. That explains run 107's red (`:198`, content 830 < viewport 1138 right after the loop said "overflowing").
  Draft `qa/patches/B-279-spex27-row-tops.DRAFT.diff` (window tops via `screen_centre/1`; span over DRAWN rows only).
- **Spex honesty (e), vacuous steps (python scan of every `then_`/`and_`):** **B-280** (S4, draft
  `qa/patches/B-280-spex11-menu-closed-asserted.DRAFT.diff`: 11 "the menu is closed" was a bare `:ok`), **B-281** (S4,
  blocked **Q-076**: 09's Save As Down/Up steps assert nothing, and in save mode the highlight feeds nothing; Q-076
  asks what Up/Down should do, recommending the keyboard twin of Q-017's click), **B-282** (S4: 06 find-bar Backspace,
  55 wrapped scrolling; need the app for an oracle).
- **Spex honesty (f), always-true asserts:** ALL of spex 55 (`assert true` ×2 + the empty step) widened into B-282;
  **B-283** (S4: 02 "Delete key removes character at cursor" asserts `is_binary(rendered)`; "Right arrow…" asserts an
  `X` anywhere, which the Left-arrow scenario's `Hello WoXrld` may already supply). 08/11/14/20 checked: fine.
  **B-284** (S4): 06's "Search is case-sensitive" asserts `text_visible?("1")` (always drawn) while the find bar is
  case-INSENSITIVE by default (`1/3`): it passes claiming the opposite; its counts accept `"/3" or "3"`. Sweep (g),
  refuted literals vs lib: clean.
  **B-285** (S4): 04_tab_handling's two Tab scenarios assert only that `Test`/`X`/`A`/`B` are drawn somewhere.
  **B-286** (S4): 05's undo checks are substrings: `Sta`/`Y`/`rt` apart (`StartY` passes); `Hell` after one undo of
  `Hello` (a no-op undo passes); `H` + refute `Hell` after three (`He` passes).
  **B-287** (S4): 06's two "the search bar should be closed" checks pass with the bar still open (letter in its query).
  **B-288** (S4): 08's final cursor check is inside `if cursor_pos do` (nil → nothing checked).
  Sweep (h) (1-3 char `text_visible?`, ~30): the 13 strongest judged (B-283, B-285..B-288); 11 left, listed in CHARTERS.
- **Closed by reading:** spex 60_demo's double-click red (`{1,5}..{1,1}`) is Q-054's end-first range, already asked.
  B-039 (twins move) already fixed. The tree's open state is not persisted (product choice, not asked).
- **Tests:** none by hand (the run held `_build`); no code changed in either worktree (drafts in qa/patches only).
- **Checkpoints:** quillex 2ec0c83, then 3442cb9 (docs + drafts; contrib none). `qa down` after run 108 ended (05:00).
- **Run 108 (live, by 04:38):** one red so far, 27 "scrolls under the wheel", `:198` 830 < 1138, identical to run 107:
  baseline (not new), and B-279's predicted failure. Then 41 "Skipped matches make Replace All reviewable" (`:629`,
  "the six matches outside beta.txt should go in one step"): flaky-listed, but B-278 (pane follows the disk) landed
  since run 107 and this scenario rewrites files: run 41 alone ×3 next shift.
- **Run 108 FINISHED 04:59 (after the deadline):** 366/372, 1 skipped, 6 failing, 2643 s: 27, 41 "Skipped…", 60_demo, 82
  ("Esc did not return to the picker"), 89 ("the backdrop click should cancel the picker"), 94 ("counter should start
  at 1, got nil"). Run 107 had 11 instead of 41 (41 red in 106 too, flaky-listed): no NEW red. Baselines updated.
- **STATE spex index moved here (shift 20261018-041501, to keep STATE under 80 lines):**
  Spex: next free 224. Raw `screen_bounds`: contrib widgets that self-register (IconMenu, TabBar, SearchPane,
  SideNav chevron_/item_text_) are WINDOW coords; Scenic-compiled component ids (SideNav `row_`, picker, TextField) are LOCAL.
  Spex: next free 224 (cont.). 223 = B-278 (⚙ + scope by id, a `0b278…` file under `File.cwd!()` → row by `Query.text_visible?`). 222 = B-276 (rule APPENDED to the spex's exclude list after a first search seeds it; FILE row shown, folder row not). 221 = B-277 (query typed so the list is SEEDED in the spex's own XDG config, `chmod 0`, status `eacces`). 220 = B-274 (⚙, click (1000,900) → settings gone; ⚙ ▸ item → gone). 219 = B-275 (14 rows, ⚙, `search_pane_view_list` by id, caret + lines unchanged, view back to tree). 218 = B-273 (⚙ ▸ item clicked, `zqx` by RealKeys into the list). 217 = B-272 (CRLF file, Ctrl+H, Tab, Ctrl+V `a⏎b` via `/tmp/quillex_test_clipboard`, Ctrl+Alt+Enter, Ctrl+S, disk bytes). 216 = B-270 (prompt text via `Query.text_visible?`). 215 = B-267 (`(2)` kept on a 30-char-name header, ▸ by id). 214 = B-266 (Ctrl+Shift+F into
  the open pane from the document / replacement; `w<token>` shown, `<token>w<token>` not). 213 = B-265 (▸ by id `search_pane_replace_caret`, query via `Query.text_visible?`). 212 = B-264 (project row text via `Query.text_visible?`, run-time token). 211 = B-263 (Open
  picker into a 40-file `000_a263_dir`, End/Home/PgDn by RealKeys). 210 = B-261 (band edges vs caret drawn x). 209 = B-260 (wrapped match: band per row). 181 + sc.2 = B-262 (20 rounds, keys + File menu). 208 = B-256 (drawn caret: `SemanticProbe.dump(:cursor).entry.screen_bounds` {left, top}; finds the
  row width by typing `a` until the caret drops a row). 207 = B-254 + B-257 sc.2 (`match_span(i)`: `{:search_match, i}` is match i, not the current; match span via `SemanticProbe.screen_centre({:search_match, 0})` + `dump(..).entry.screen_bounds.width`), 206 = B-253 (outside write onto a deleted open file), 205 = B-252 (pill fill `extract_rrect_fills({24, 24, 12})` under Ctrl+O). 204 = B-251 (tab via `Quillex.Buffer.list/0` + `SemanticProbe.screen_centre("tab_bar_<uuid>")`; label band via `extract_text_backdrops/0`), 203 = B-250 (thumb by id `{:scrollbar_y_thumb, :default}` + wheel until it passes the pill), 202 = B-232, 201 = B-240 (+ B-244 wording), 200 = B-239, 199 = B-238, 198 = B-237, 197 = B-236, 196 = B-233, 195 = B-235, 194 = B-234, 193 = B-231, 191 = B-227, 192 = B-226, 190 = B-225, 176..189 = B-209..B-224 (LOG). Tree ring in a spex: `ScriptInspector.extract_focus_ringed_texts/0` (138, 185); a row's band colour: `extract_text_backdrops/0` (192); a pill's fill: `extract_rrect_fills({w,h,r})` (193); right-click: `RealKeys.right_click/2` (194); drag: `RealKeys.drag/5` (195; a press on a DIR row expands it, so rows below shift mid-drag). PURPLE bg after `qa reset`: `qa fresh`
  before colour checks. Project search's toggles + last query SURVIVE `qa reset`.

## Shift 20261018-050501
- **kind: qa**. Charter: Pass 2 spex honesty, applying shift 041501's code-read findings (baton item 2), then baton
  item 1 (spex 41 alone). All by the spex' own drivers; no hand-driving of the app beyond B-279's :78 confirmation
  (keyboard: none; mouse: View ▸ File Navigator by `qa click`, rows located by `qa clickables`).
- **Fixed (test only, one checkpoint each, each break-tested by a targeted edit and restored the same way):**
  B-279 spex 27 setup clicks the rows it measured (window tops via `screen_centre/1`, drawn rows only): confirmed on :78
  (`code` raw top 0, projected 62, drawn 62..89); instrumented once, every clicked dir opened; 27 green ×2 → 60ac428.
  B-280 spex 11 "menu is closed" asserted: green 6/6, break (no Escape) RED → 5092af0.
  B-283 spex 02 typing/Right/Delete: own text + exact lines: green ×3, breaks RED `XLine1_modified`, `Line1_modified` → 31733c7.
  B-285 spex 04_tab_handling `Test\tX`, `A\tXB`, `StartEnd`: green ×3, 3 breaks RED → efc574b.
  B-286 spex 05 exact undo/redo lines: green ×3; breaks RED at the NEW asserts after the old substring ones passed → 59deade.
  B-288 spex 08 + 04_view_settings crash on a nil cursor (rescue→nil wrapper gone): green, break RED MatchError → fab62ee.
  B-287 spex 06 "closed" = `Aa` gone + the letter in the buffer: green 11/11 ×2, break RED "still drawn" → 3b10e6c.
- **Found:** **B-289** (S3?, triage): spex 41 "Skipped matches make Replace All reviewable" red ALONE 1 of 4 runs
  (`spex-20261018-052106.log:4007`, same `:629` message as run 108). Its message now prints the status + every file
  (`replace_all_diagnosis/1`, d837637). Hypothesis: B-278's disk-watch refresh racing Replace All. No app bug found
  by the strengthened asserts (undo per char + caret restore, Tab, Delete, Esc/× close all behave).
- **Tests:** `qa compile` 290/2 after each; `qa test` 829/829; spex 27 ×2, 11 ×3, 02 ×3, 04_tab_handling ×3, 05 ×3,
  08 + 04_view_settings, 08, 06 ×2, 41 ×5 (4 green, 1 red). No full run (next: shift 132).
- **Checkpoints:** 60ac428, 5092af0, 31733c7, efc574b, 59deade, fab62ee, 3b10e6c, d837637, then the end-of-shift docs.
- **After the docs:** 41 alone ×5 more: 1 red (`spex-20261018-052718.log`), a NEW face of B-289: confirm button
  `project_replace_prompt_btn_discard` "not found" right after the prompt state went true → likely the spex clicking
  before the prompt's button is live (entry updated). 2/10 red alone today.
  Then the wait for the button's id before the click (test only): 41 alone 5/5 green, compile 290/2 → 0c48566 (B-289 `fixing`).

## 20261018-053501 (shift 130)
kind: qa
- Charter: Pass 2 spex honesty (baton items 1–2): B-289, B-284, B-282; found B-290 on the way.
- B-289 (41 Replace All flaky): 41 alone ×10 → 10/10 green (`spex-20261018-053534` … `-053922`); 15/15 since the
  wait 0c48566. Stays `fixing` until full run 132.
- B-284 FIXED (1ae7d38): :78 oracle `Hello hello HELLO` + Ctrl+F + `hello` = 1/3 (seed replaced). 06 reads the count as
  one drawn `n/m` text; Enter ×2 / Shift+Enter assert the exact index; case spex retitled to the real default.
  Break-test: 4 wrong expectations → 4 red. 06 11/11.
- B-282 FIXED: a4b015c (06 Backspace: query `te` + 1/2; break: one Backspace → red "tes"); 56fa94d (55: :78 oracle
  Down ×30 = offset 0, ×60 = 311 px, so sc.1's 30 presses never scrolled; now ×80 + offset > 0 + caret drawn in view;
  sc.2 caret drawn in view; break: ×30 + inverted check → 0/2).
- B-290 NEW + FIXED (2b5ff85, S4, test helper): sc.3's new caret assert went red ({2, 250}); reproduced on :78 with
  `trigger_action` ×3 via `qa eval`; the View menu stays open after the Word Wrap tick, so the next call's View click
  closed it and the item click landed in the document. Helper now presses Esc; sc.3 asserts and turns wrap off again.
  Break: Esc removed → red {2, 250}.
- Mouse: View ▸ Word Wrap by menu clicks on :78 (and at 1000/1300 wide); the rest keyboard.
- Tests: `qa compile` exit 0, boundary 289 (main 290) / other 2; unit 829/829; spex 06 11/11, 55 2/2 ×2, 41 ×10.
- Checkpoints: 1ae7d38 (B-284), a4b015c (B-282 pt 1), 56fa94d (B-282 pt 2), 2b5ff85 (B-290). Test files only.
- Slip: a bare `qa format` reformatted contrib `search_bar/renderer.ex` (in checkpoint 853c202); undone by targeted
  edits (identical to ea7dd24 again), re-checkpointed. STATE now says: always pass files.

## 20261018-060501 (shift 131)
kind: qa
- Charter: Pass 2 spex honesty (baton item 2: the other `trigger_action/1` clauses, code read: clean, sweep DONE),
  then C-05 pass 2, SCALE angle, by MOUSE (View ▸ File Navigator, row clicks, scrollbar thumb drags, wheel).
- Made `huge/` (3,000 files) and a 40-deep `deep/` chain in the fixture. Expanding 3,000 rows: ~0.2 s, fine. Wheel
  reaches the last row. A thumb drag was drawn seconds after the hand stopped (shot `…060621-huge_bottom.png`).
- **B-291 FOUND + FIXED** (S3, contrib): each scroll step re-registered every row via `Item.find_by_id/2`, a whole-tree
  walk: O(rows²), ~210 ms a step at 3,000 rows (lookups 130 ms). Now one `Map.new(Item.flatten(tree))` per step.
  :78: ten notches 2,269 → ~890 ms. Spex 224 (6,000 files, fastest of 3 bursts < 7 s): break-test [11740, 11998,
  16181] ms red; fixed [4113, 7682, 4020] green. At 3,000 files the spex margin was too thin (1.9 vs 3.0 s).
- **B-292** filed then NOT reproduced (wontfix): a drag from the thumb's real centre drains 10 moves in 903 ms, as the
  wheel; the 5.5 s reading had a second 3,000-file folder in the tree right after a restart. Leads in B-291: whole-tree render + registration per step (virtualise), `FileTree.signature/1` walking
  the whole root every 500 ms (100 ms a poll on a 6,000-file root), refresh storm on creating files under an open tree.
- Seen: after `qa restart` the tree comes back closed: by design (`settings_file.ex:28-32`, no session restore in 1.0).
- Tests: `qa compile` exit 0, 289 (main 290) / other 2; unit 829/829; contrib side_nav 15/15; spex 224 green (after
  red break-test), 27 + 138 + 155 6/6. No full run (due shift 132).
- Checkpoints: quillex dd15d4b + contrib d64b808 (B-291 alone), then the end-of-shift docs.
- **B-293 FOUND (S1, open), 06:24:** a 40-deep chain opened by mouse crashed the tree at level 26 (`SystemLimitError`:
  `String.to_atom("item_bg_" <> path)`, atoms max 255 chars); a 234-char file name at the root crash-looped the tree
  257 times on open and the window vanished (BEAM up, driver gone). 7 atom-from-path sites. Not fixed: no time left;
  STATE item 0 for the next shift.

## 20261018-063501 (shift 132)
kind: qa
- Charter: baton item 0, S1 **B-293** (C-05 pass 2 scale lead), then its sibling in the project pane (**B-294**). By
  MOUSE: View ▸ File Navigator, row clicks, the pane's ⚙ and scope rows (Ctrl+Shift+F to open the pane).
- **B-293 FIXED** (S1, contrib): contrib `Renderizer.element_id/2`: `prefix <> path` as an atom up to 255 codepoints
  (every existing id unchanged), a STRING past that (graph ids + semantic index take any term; probes resolve strings).
  7 sites in `side_nav/renderizer.ex` + `side_nav.ex`. Spex 225 (233-char root name + a folder of 234-char names; drawn,
  opens by click, folder expands): RED first (SystemLimitError at renderizer.ex:352, window gone), GREEN after. :78
  replay: drawn clipped, opens, no errors. Per-path atom LEAK left as a C-05 NOT-yet (tuples would change spex 27/33).
- **B-294 FOUND + FIXED** (S1, contrib): ⚙ ▸ Choose search scope with a >255-char path crashed the pane
  (`:"search_pane_scope_<path>"` raw at search_pane.ex:952/958; B-100's `path_atom/1` was not used there); it came back
  stuck on "Searching…" with a black strip. Both ids now via `path_atom/1`. Spex 226 red → green; untick by mouse ok.
- Code read for other atom-from-path sites: quillex lib clean (uuids/indices only); file picker ids are by index (bounded).
- Tests: `qa compile` exit 0, 289 (main 290) / 2; unit 829/829; contrib side_nav 15/15, search_pane_semantic_id 4/4;
  spex 225, 226 green; 27 + 33 4/4; 223 + 220 + 226 (`--seed 0`) 3/3.
- Checkpoints: B-293 quillex 432c756 + contrib 92f0b04; B-294 quillex fc03f08 + contrib f57347a; then the docs.
- **Full run 132 STARTED 06:43** in the background (`qa/.runtime/full-run-132.out`, spex log
  `qa/.runtime/spex-20261018-064324.log`); it outlasts the shift: the next shift reads the result.
- Follow-up drafted (not applied: run 132 holds `_build`): `qa/patches/B-293-element-id-fast-path.diff` (byte_size
  before the codepoint count in the per-row, per-scroll-step `element_id/2`). B-291 lead 1 code-read: a wheel step =
  transform + whole-graph push + every row re-registered.
- `qa down` NOT run at the end: full run 132 owns the app (STATE: never `qa down` while it runs).
- Code read (C-05/C-04 long-path leads): **B-295** filed (S4, draft, by code): tree rename/delete errors from the OS
  (`{:rename_failed, …}`, `{:delete_failed, …}`) and B-008's `:invalid_name` reach `inspect/1` in the status bar; ready
  patch `qa/patches/B-295-tree-op-error-wording.diff`. **Q-077** asked: stop minting atoms per tree path (~22 files).

## 20261018-075501 (shift 133)
kind: qa
- Charter: priority 1, spex 226 RED in full run 132 (killed at 07:25 when shift 063501 timed out with the run in the
  background: ~95 % done, 3 red: 226, 41 "Skipped…" = B-289, 60_demo flaky). Then baton items 1-2 (B-293 fast path, B-295).
- **226 red = two things.** (1) Spex honesty: 223 and 226 clicked the scope header BLIND; it TOGGLES and its open state
  outlives the pane, so 223 → 226 and 226 → 223 each closed the tree the other left open. Both now click on the DRAWN
  state (`mix.exs` row) and leave the tree closed (41:761, 58:490, 64:495 assume closed). (2) **B-296 FOUND + FIXED**
  (S3, quillex): a file made while the pane was closed never reached the scope tree (`NavigatorTreeSync` took a new
  baseline when shown; the root reused its cached pane model). Fix: keep the signature while hidden and inspect on show;
  drop the cached model on a revision while the pane is closed. Spex 223 extended (Esc ×2 closes settings then pane,
  write, reopen, row drawn): break-test RED → GREEN. :78 by MOUSE (⚙, Choose search scope) both routes ok.
- **B-293 follow-up applied** (contrib `element_id/2` byte_size fast path): side_nav 15/15, spex 224 + 225 green.
- **B-295 FIXED** (S4, quillex): reproduced by MOUSE (right-click ▸ Rename, 260 × n, Enter → raw `{:rename_failed, …}`);
  ready patch applied; spex 227 RED (raw tuple) → GREEN; :78 "could not rename notes.txt: file name too long".
- Seen: the tree rename box opens with NO selection, so a typed name is appended ("notes.txtnnn…") = Q-029, open.
- **Q-078** asked: the full run (44 min) no longer fits a 40-min shift; plan: halves on shifts 134 + 135.
- Tests: `qa compile` exit 0, 289 (main 290) / 2; unit 829/829 (×2); contrib side_nav 15/15; spex `--seed 0 --trace`
  223 → 226 and 226 → 223 2/2 each; 33 + 64 + 223 + 226 4/4; 224 + 225 2/2; 33 + 227 2/2. No full run.
- Checkpoints: B-296 quillex c78a539; B-293 follow-up contrib caf8379 (+ quillex 70e5713 docs); B-295 quillex f09a879;
  then the end-of-shift docs.
- Moved out of STATE (still true):
- **Background `qa spex`** (~43 min, outlasts a shift): start it at once; never `pgrep` it in an until-loop (matches ITSELF); never `qa down` while it runs.
- Scenic drops the root's REQUESTED cursor_pos/button/scroll over any child (B-226, upstream; consumers checked
  161501). For a hover on a ROOT primitive, handle Scenic's synthetic `{:cursor_leave, _}` with its id (B-226, B-231).
- B-167 parked (`qa/patches/B-167-…diff`). Waiting: Q-077 (new, B-293 atom leak), Q-076 (B-281: Save As Up/Down), Q-075 (B-271), Q-074 (C-04 focus), Q-073 (B-166), Q-071 (B-255), Q-070, Q-069, Q-068, Q-067, Q-066, Q-065, Q-064, Q-031 (re-confirmed 161501; B-232's status half fixed 192501), Q-063, Q-062, Q-061, Q-060, Q-059, Q-058, Q-057, Q-056, Q-054, Q-052/53, Q-051, Q-049/50, Q-047/48, Q-043..46, Q-020.
- Find a component's pid: `for p <- Process.list(), {:dictionary, d} = Process.info(p, :dictionary), d[:"$initial_call"] == {Scenic.Scene, :init, 1}, s = :sys.get_state(p, 500), match?(%{module: ScenicWidgets.SideNav}, s), do: p`;
  what it receives: `:erlang.trace(p, true, [:receive, {:tracer, t}])` + `QaDriver.move/2` in ONE `qa eval` (LOG 153501).
- Find bar: `qa view`'s show_search_bar LAGS (it says false with the bar up); Ctrl+F seeds the query with the word at the caret; `qa clickables` lists none of its fields. Query
  field's left = `search_bar` origin + `search_bar_query_field` offset (139). `rendered_text_contains?` filters the bar: `x in extract_rendered_text()`.

## Shift 20261018-082501
kind: qa
- **Charter:** STATE Next 1 (full run, FIRST HALF per Q-078) + Next 2 (spex honesty, code read during the run).
- **Full run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -117)`: 01..19_*, 100..199): **205/205
  green, 1114 s** (08:25-08:44), in the background with a 29-min timeout, waited on by an until-loop: fits a shift.
- **B-297 FIXED** (S4, spex honesty, test only): spex 04's tab-stop, aligned-columns, consecutive-tab, start-of-line and
  re-render scenarios asserted letters drawn anywhere; Tab Stops never set to the 4 they count in. Now `tab_stops_4!/0`
  (slider), exact buffer lines, drawn line text for mid-line tabs (`"A   B"` …), drawn caret where the tab leads the
  line; the re-render scenario really moves the slider (4 → 2). Break-test (contrib `state.ex:821` even-column bug):
  RED in 3 blocks; restored; green 6/6 ×2. FOUND on the way: the drawn `:cursor` entry lags a spex-speed Tab + letter
  (cell 1/2 instead of 5 for `A\tB`, 2 runs); right by hand on :78 (keys, after Ctrl+A, after the slider BY MOUSE):
  a LEAD, not filed.
- **B-298 FIXED** (S4, spex honesty): spex 02 "line number 2" = `text_visible?("2")`, satisfied by `Line2`; now the
  gutter's own `"2"` text + exact lines, from an emptied buffer. Break-test (no Enter): RED `["Line1Line2"]`.
- Checked, no change: spex 58/64 leave the scope tree open but on their own temp root (reset on exit → fresh model).
- Tests: `qa compile` exit 0, 289 (main 290) / 2; unit 829/829; spex 02 + 04 9/9; half 1 205/205.
- Checkpoints: B-297 quillex cda1b2f; B-298 quillex dc048ba (contrib unchanged, caf8379); then the end-of-shift docs.
- Mouse this shift: the View menu and its Tab Stops slider on :78 (B-297 replay). Keyboard: A, Tab, B.
- Moved out of STATE (still true):
- Tree context menu: Rename = right-click point + (30, 15) (spex 227; `Probes.click/2`).
- Long paths: SideNav ids past 255 codepoints are STRINGS (`Renderizer.element_id/2`; probes resolve them, `:"item_text_…"` `shown?` checks do NOT).
- Tree timing in a SPEX is ~2× :78 (root = whole worktree): size bounds from a spex run; load spikes → assert the fastest of 3.

## Shift 20261018-085501
kind: qa
- **Charter:** STATE Next 1 (full run, SECOND HALF per Q-078) + Next 2 (spex honesty: order-satisfiable asserts, code
  read during the run).
- **Full run half 2** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | tail -117)`: 200..227, 20..99): **167/171,
  1 skipped, 4 red, 1577 s** (08:55-09:21): 60_demo (double-click word), 82 (picker back), 89 (picker gone / File
  menu), 94 (first match 1 of N): ALL in the baseline; 27 and 41 "Skipped…" GREEN. No NEW red. With half 1: 372/376.
  Half 2 runs ~26 min: start it within 2 minutes of the shift start.
- **B-299 FIXED** (S4, spex honesty): spex 12's Replace All asserted `bird` drawn (the replace field draws it; a
  try/rescue fell back to Enter ×3), Esc asserted a drawn `Z`, undo accepted the original. Now exact buffer lines, the
  bar's "Aa" drawn/gone, `Z` counted in the buffer. Break-test RED ×3. Compile gate caught 2 new `Integration` uses:
  replaced by Esc + a click.
- **B-300 FIXED** (S4, spex honesty): spex 14's Ctrl+D scenarios (undo passed with Ctrl+D a no-op): exact lines, each
  given_ checks its typing. Break-test (no Ctrl+D) RED.
- Read, leads only: 16 Save-from-dialog `contains "edited"`; 13:179 `R` drawn; 14 Ctrl+H accepts the find bar; 01 "1".
  10, 18, 21 fine.
- Tests: `qa compile` exit 0, 289 (main 290) / 2; spex 12 + 14 8/8 (12 3/3 after the gate fix); `qa test` not run
  (only spex files changed). Checkpoints: B-299 quillex 7769b60; B-300 quillex 7cb2398 (contrib unchanged, caf8379).
- Mouse this shift: none by hand (:78 held by the run); the spex click All and the editor.

## Shift 20261018-093501
kind: qa
- **Charter:** STATE Next 1 (spex honesty leads 16 + 13) + Next 2 (C-05 NOT-yet: tree delete refused by the OS).
- **B-301 FIXED** (S4, spex honesty): spex 16 Save-from-the-prompt asserted the disk CONTAINS `edited` and fell back
  `get_tab_count() || 1/0`. Oracle by hand on :78 (tree by mouse, prompt's Save CLICKED): disk exactly `original
  content — edited`, no newline added. Now exact disk, the typed edit checked, path gone from `Quillex.Buffer.list()`.
  Break-test (End removed): RED.
- **B-302 FIXED** (S4, spex honesty): spex 13 Esc-closes-bar typed `R` and asserted it drawn. Now its own buffer, "Aa"
  drawn then gone, buffer exactly `Rescape test`. Break-test (Esc removed): RED.
- **B-303 FIXED** (S2, NEW): deleting a folder inside a read-only folder EMPTIED it (rm_rf), then said "Delete
  failed: … permission denied". `NavigatorOps.perform_deletes/1` now pre-flights (parent writable, every non-empty
  folder inside read+write) and refuses before removing anything; empty 555/000 folders still go. Unit +2, spex 228
  (mouse), break-test RED; by hand: refused + kept, normal folder delete fine.
- **B-304 FIXED** (S4, NEW): a non-empty mode-000 folder's delete said "file already exists" (`:eexist` =
  ENOTEMPTY); now "permission denied". Unit +1, by hand with `qa hostile`.
- Keyboard: Delete/Tab/Enter on a focused tree row do nothing (= Q-043). Multi-selection (open notes.txt + Ctrl+clicked sub) refused by mouse: both kept, buffer un-flagged.
- Tests: `qa compile` exit 0, 289 (main 290) / 2; unit 832/832; spex 13 + 16 17/17, 228 + 227 2/2, 33 + 138 3/3.
- Checkpoints: B-301 quillex d3f0244; B-302 485c1fc; B-303 9eeea0c; B-304 bc8a17d (contrib unchanged, caf8379);
  then the end-of-shift docs.
- Mouse this shift: View ▸ File Navigator, tree row clicks (open file, expand folder), right-click ▸ Delete, the
  Delete prompt's button, the unsaved prompt's Save button. Keyboard: End, typing, Ctrl+W, tree Down/Delete/Tab/Enter.

## Shift 20261018-100501
- kind: qa
- Charter: STATE next 1, C-05 NOT-yet (a refused delete of a folder CONTAINING the open file, clean then dirty), then
  C-04 NOT-yet (search + Replace All over a >255-char path; rename to a >255-byte name).
- C-05, ALL BY MOUSE: `box/` (open `open.txt` + non-empty 555 `ro/`) and `locked/sub` (parent 555, open `deep.txt`),
  each clean then dirty → refused, nothing removed, buffers kept as they were (dirty text intact), Ctrl+S after wrote
  right. No errors. **B-305 FIXED** (S4, NEW): the refusal named the blocker bare ("could not delete ro", never
  selected). The root's delete handler now names it from the selected folder down (`box/ro`, `deepbox/a/b/ro`); the
  dead `format_nav_error` delete clause removed. Spex 228 sc.2 (mouse) RED first ("could not delete ro"), then green.
- C-04, BY MOUSE: a 434-char path in the results (dir row, file row, two matches, "1 of 3"); a match row click opened
  it at the match; Replace All (confirm "3 occurrences across 2 files") wrote the short file, changed the open one in
  its tab only (status says so), Ctrl+S wrote it. **B-306 FIXED** (S4, NEW, contrib): the tab read
  `longfile_fffffff...`; `TabBar.Renderer.truncate_label/3` now cuts with one `…` like the tree / results / menus.
  Spex 229 (mouse: tree row, View menu closes the tree) RED first (`"0b306…_n..."`), then green. Rename to a
  300-char name: "Rename failed: could not rename notes.txt: file name too long", kept (ok).
- Then C-04 (MOUSE): `long_line.txt`'s deep match row → caret {2, 2861} exact, view scrolled to it; Arabic query →
  {6, 26} = match start. The key after a row click goes to the QUERY (= Q-074, unanswered). No new bugs.
- After B-305 (MOUSE + raw Ctrl+click): open `notes.txt` + `deepbox` (deep 555 blocker) ▸ Delete → "could not delete
  deepbox/a/b/ro", both kept, buffer un-flagged.
- Tests: `qa compile` exit 0, 289 (main 290) / 2; unit 832/832; contrib `tab_bar_overflow_test.exs` 5/5; spex 228 +
  227 2/2, 229 + 204 2/2. No full run (due shift 139).
- Checkpoints: B-305 quillex 3e17f09; B-306 quillex ea7d353 + contrib 3883c98; then the end-of-shift docs.
- Mouse this shift: View ▸ File Navigator, tree row clicks, right-click ▸ Delete / Rename, the Delete prompt's button,
  Edit ▸ Replace in Project, the pane's query / replace fields, a match row, All, the confirm button. Keyboard:
  typing, Ctrl+S, Ctrl+Shift+F, Ctrl+A + Enter in the rename box.

## Shift 20261018-102501
- kind: qa
- Charter: C-07 pass 2, the folds NOT-yets (Replace All inside a fold, Fold All then typing), then "PgDn with the
  mouse-made selection".
- Folds, all OK (keyboard + MOUSE): Replace All (Ctrl+Alt+Enter) over a folded `def` wrote both matches and kept the
  fold; Ctrl+Z / Ctrl+Y kept it; Find Next onto a hidden match opens the fold; View ▸ Set Fold Level ▸ 1 (dropdown by
  mouse), Down over the fold → {9, 4}, typing, Up (goal column reset by typing: right); Backspace at the start of the
  row after a fold joins into the hidden line and opens it; Shift+Down selects the fold whole, Ctrl+C copies the hidden
  lines exactly (`qa clip-get` adds its own trailing newline), type-over + Ctrl+Z (fold not restored: fine). Click on
  the "… N lines" row → header end; double-click → `do` reversed (= Q-030/Q-054); triple-click → header line + unfold.
- Found: **B-307** (S4, FIXED contrib a028023 + quillex 1faad8f): PgDn / Down / Ctrl+End left the caret row's foot
  under the horizontal scrollbar; `ensure_cursor_visible` + `update_scroll_content_size` now clear it.
  **B-309** (S3, FIXED contrib bdb328d + quillex ada20e1): End on a long line put the caret wholly under the vertical
  scrollbar (invisible); the right-edge margin now clears it. **B-308** (S3, open → **Q-079**): PgDn from the top moves
  the caret a page but the view ~1.5 rows (PgUp mirror).
- Tests: contrib unit tests (+2, `text_field_reducer_test.exs` 24/24), each break-tested (B-307 red first for the WRONG
  reason: the fixture wraps by default, fixed with `wrap_mode: :none`). Spex 230 draft deleted: it passed with the fix
  broken because the editor's `:cursor` semantic entry stayed at row 1 in the spex run (STATE Next 2).
  `qa compile` 0, 289 (main 290) / 2; `qa test` 832/832; spex 55 + 172 + 208 5/5. No full run (due shift 139).
- Checkpoints: B-307 quillex 1faad8f + contrib a028023; B-309 quillex ada20e1 + contrib bdb328d; then the docs.
- Mouse this shift: View ▸ File Navigator, tree row clicks, View ▸ Set Fold Level dropdown, drag-select, clicks /
  double / triple on the fold summary row. Keyboard: Ctrl+Alt+[, Ctrl+H/F, Ctrl+Alt+Enter, Ctrl+Z/Y, PgDn/PgUp,
  Ctrl+Home/End, Down ×53, Backspace, Shift+Down, Ctrl+C.
- Spex-helper notes moved out of STATE: spex 12 `wait_for_lines/2`, `wait_for_buffer_letter/2`, `wait_for_bar(drawn?)`
  ("Aa" = the bar's Match Case; the project pane also draws one, closed by `reset_layout!`; `Integration.*` calls COUNT
  at the compile gate); spex 04 `tab_stops_4!/0`, `assert_drawn_line/1`, `assert_caret_at_cell/1` (`on_exit` puts Tab
  Stops back to 4); spex 229: the tab label is the ONE drawn text with the name once the tree is closed.

## Shift 20261018-104501
kind: qa
- **Charter:** STATE Next 1 (full run, HALF 1 per Q-078) + Next 2 (spex honesty lead: the drawn `:cursor` lags), by
  code reading during the run.
- **Full run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -117)`: 01..19_*, 100..199):
  **205/205 green, 1128 s** (10:45-11:04), with B-307/B-309's TextField changes in. Half 2 (`tail -n +118`, now 119
  files with 230) is due next shift.
- **B-310 FIXED** (S4, contrib, spex honesty): the 500 ms blink (`:timer.send_interval`) toggled `cursor_visible` and
  no caret move reset it: a move in the off half left the caret hidden at its new place for up to 0.5 s, and since
  Scenic's SSM compiler SKIPS hidden primitives and `store_semantic_entries` only inserts, `dump(:cursor)` kept the
  OLD place: the lead from B-297 / B-307 / B-309 ("the `:cursor` entry is stale in spex"). Fix: `restart_blink_on_move/2`
  in TextField `update_scene/3`. Spex 230 RED before (End presses drawn at Home's x), green after with 208. Replayed
  on :78 by one `qa eval` (wait for the off phase, press, read). Checkpoints: contrib db02912, quillex e42e978.
- Found, upstream, NOT applied: Scenic never deletes a scene's `{name, id}` semantic rows (hidden, removed, or the
  scene dead): ghost entries. Draft `qa/patches/B-310-upstream-semantic-ghost-entries.DRAFT.diff` (untested; expect
  spex leaning on ghosts to go red).
- Tests: `qa compile` exit 0, 289 (main 290) / 2; unit 832/832; spex 230 + 208 2/2; half 1 205/205.
- Mouse this shift: none (the app was held by the run for 19 min; the repro and replay are keyboard by nature).
- Slip: the run's stdout went to `/tmp/quillex_qa_half1_104501.log` (outside `/tmp/quillex_qa`); removed after the run.
  `qa spex` already logs to `qa/.runtime/spex-*.log`: redirect a background run's stdout there or to /dev/null.
- Editor TextField pid on :78: `[p] = for p <- Process.list(), {:dictionary, d} = Process.info(p, :dictionary),
  d[:"$initial_call"] == {Scenic.Scene, :init, 1}, s = :sys.get_state(p, 500), match?(%{module:
  ScenicWidgets.TextField}, s), do: p` (only one TextField with no bar or pane open); blink phase =
  `:sys.get_state(p).assigns.state.cursor_visible`. `pid(0,1969,0)` does not compile in `qa eval`: `:erlang.list_to_pid/1`.
- Moved out of STATE (still true):
  - Spex helpers: 12 `wait_for_lines/2`/`wait_for_bar`, 04 `tab_stops_4!/0`/`assert_drawn_line/1` (detail: LOG 102501).
  - TextField unit tests for scroll: `State.new(%{wrap_mode: :none, …})` (default wrap is :word: no sideways scroll).

## Shift 20261018-111501
kind: qa
- **Charter:** STATE Next 1 (full run HALF 2 per Q-078) + Next 2 (spex for B-307 / B-309, C-07 NOT-yet).
- **Full run half 2** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | tail -n +118)`, 120 files: 200..230,
  20..99): **170/174, 1 skipped, 1605 s** (11:15-11:42). Red: 60_demo, 82, 89, 94 = the shift-135 baseline, nothing
  new (first half 2 with B-307/B-309/B-310's TextField changes). Combined with half 1 (shift 139): 375/379.
- **Spex 231** (B-307: Down ×70 and Ctrl+End on Spinoza, drawn caret foot ≤ `:scrollbar_x_track` top) and **spex 232**
  (B-309: End on line 6 and Ctrl+End, drawn caret right ≤ `:scrollbar_y_track` left). Green 2/2 (10.8 s); break-test
  (contrib `state.ex` both clearances `0 * (…)`): both RED for the right reason (foot 1157 vs bar top 1153; caret to
  1992 vs bar 1988); restored cmp-identical to `/tmp/quillex_qa/state_ex_140_backup.ex`; green 2/2 again. The old
  B-307 draft passed broken because of B-310's stale `:cursor`; with B-310 in, the drawn caret is current.
- Code read: C-07's "can the bar reach a caret scrolled 22 px past the line?" = yes (content = widest + 40, follow =
  W + 32 − vw: 8 px spare). Not a bug.
- Tests: `qa compile` exit 0, 289 (main 290) / 2; no lib code changed this shift (contrib restored), so `qa test`
  not re-run (832/832 at shift 139). Checkpoints: quillex 6085311 (spex 231 alone), 1be4847 (spex 232 alone).
- Mouse this shift: none (the run held the app 27 min; both spex are keyboard routes by nature).

## Shift 20261018-114501
kind: qa
- **Charter:** STATE Next 3 (C-07 NOT-yet: B-307/B-309 at 150 % chrome zoom), then pass-2 NOT-yets of C-09 and C-10
  in CHARTERS order (C-08 had none left but answers), then STATE lead "spex 14 Ctrl+H".
- **C-07 (MOUSE: View ▸ Zoom + to 150 %, View ▸ File Navigator, tree row, drag; keys PgDn / Ctrl+End):** B-307/B-309
  hold at 150 % (editor scrollbars are a fixed 10 px). Found **B-311** (S3, peripheral, open): the Zoom + moves under
  the pointer as the menu zooms; a 2nd click on the same spot sets Tab Stops to 12.
- **C-09 (MOUSE: tab clicks, Edit ▸ Undo/Redo ×5):** undo/redo stay per tab across tab switches; back to empty = clean.
- **C-10 (keyboard; prompt Discard by MOUSE):** Ctrl+W on a dirty buffer under Save As → **B-312** (S2): the close
  prompt's Save added a 2nd `:file_picker` on top; the typed name was ignored and `untitled` written (3/3 with
  `shift141_w.txt`; `zz` once won the race). FIXED: `show_file_picker_save/3` deletes the old picker first (1 file).
  Spex **233** RED before ("Save wrote the buffer as `untitled`"), green after; 100, 176, 16, 233: 16/16; :78 replay
  clean. Also checked, fine: Discard / Esc on the stacked prompt; Ctrl+W on a clean buffer under Save As; Ctrl+P
  and Ctrl+O over Save As; every app chord inert in Go to Line; no 2nd close prompt via tab × / Ctrl+W / menu.
- **B-313** (S4, spex honesty): spex 14's Ctrl+H check accepted any drawn "Find"/"Replace" substring. Now `"Aa"` and
  `"Replace"` as whole drawn items. Break-test (step key → Ctrl+F): RED "without its replace row" (a first draft
  asserting `"Find"` was wrong: the query opens prefilled from the word at the caret); restored: 5/5.
- **Tests:** `qa compile` exit 0, 289 (main 290) / 2; `qa test` 832/832; spex 233, 100, 176, 16 (16/16), 14 (5/5).
- **Checkpoints:** quillex 3ce733f (B-312 + spex 233), 2b20b52 (B-313, spex 14 only), d4102f2 (end of shift: qa docs).
- **C-11 NOT-yet (MOUSE):** caret-by-click in the pane query (mid-text, past the end, double-click) and the tree
  rename box (right-click ▸ Rename, click mid-name): all fine.
- Mouse this shift: zoom stepper, View menu items, tree row, drag-select, tab clicks, Edit ▸ Undo/Redo, the close
  prompt's Discard, Open picker row + Open., pane query + rename box clicks.
- Moved out of STATE (still true):
  - Timing spex vs the blink: 16 presses at spex speed fit in ONE blink cycle (spex 230 v1 was green on the bug):
    space presses (170 ms) and keep the budget well under 500 ms. TextField pid on :78: LOG 104501.
  - Read-only tree dirs: python3 `os.chmod(d, 0o555)` (`qa reset` cleans up); rm_rf removes EMPTY 555/000 folders.

## Shift 20261018-120501
- **kind: qa** · **Charter:** STATE Next 2: C-11 pass 2 (mouse in the editor) NOT-yets, in CHARTERS order.
- **By MOUSE (most of the shift):** Open picker by double-click; horizontal scrollbar thumb drag then a text click on
  `long_line.txt` → `{2, 1441}` (ok); middle-click ignored (ok); drag inside a selection = a new drag-select (no
  drag-and-drop: missing feature, not filed); gutter click beside blank line 3 of `hello.ex` → **B-314** (S3);
  folded block: click on the "… N lines" row, Shift+click across it + Ctrl+C (hidden line copied), drag-select over
  it + type + Ctrl+Z (all ok); a held drag at the window's last row (no autoscroll: the pointer is inside the frame)
  and the wheel during a held drag → **B-315** (S3).
- **B-314** (S3, contrib): `Folding.foldable?/2` called a blank line before an indented block foldable; the stored
  fold drew nothing but `fold_placeholder_row?` made Up/Down skip the line (gutter click AND Ctrl+Alt+[). FIXED: a
  blank line is never foldable (as `foldable_lines/1`). Contrib unit test + spex **234** (2 spex, mouse + keyboard):
  RED `{4, 7}` / `{4, 1}`, green after. Checkpoints quillex c7cd22f, contrib 786a30d.
- **B-315** (S3, contrib): the wheel during a drag-select scrolled the view only; a release in place left the
  selection 15 lines short. FIXED: `:cursor_scroll` replays its pointer position as a `:cursor_pos` while
  `text_drag` (`drag_follows_scroll/2`). Spex **235** first passed on the bug: `Probes.mouse_up/2` sends a move
  before the release. New `RealKeys.release/2` (button up alone): RED "selection ends on line 20", green after.
  Checkpoints quillex 196f399, contrib 8164c0c.
- **Tests:** `qa compile` exit 0, 289 (main 290) / 2; `qa test` 832/832; contrib folding + reducer 42/42; spex 234,
  235, 35, 77, 109, 111, 119, 159-163, 191, 19, 22, 56: all green (26 tests in 4 runs).
- Two TextField fixes this shift: the next full run (due shift 144 anyway) covers them. End-of-shift checkpoint: quillex a38186d (qa docs).

## Shift 20261018-122501
kind: qa
- **Charter:** C-12 (tabs) pass 2: unicode, hostile, scale and rapid-input angles. MOUSE: View ▸ File Navigator,
  tree double-clicks to open 11 odd-named tabs + 15 `many/` tabs, tab clicks, tab ×, prompt Save/Discard/Cancel, wheel
  on the bar at 900×600. Keys: Ctrl+W (tapped, burst), Ctrl+N, Ctrl+S.
- **Checked ok:** tabs for `☕ coffee`, CJK, Hebrew, NFD `résumé café déjà` (fits: combining marks draw zero-width),
  `tab⇥name` (prompt draws the tab as a space; Save wrote `zzcontent…`), leading/trailing-space and 62-char names;
  dirty tab whose folder was renamed away → "Save failed: no such file or directory", dirty kept; folder chmod 000 →
  "Save failed: permission denied", and the close prompt's Save then keeps the tab open and dirty; 26 tabs at
  900×600: wheel to the start, click the first, Ctrl+W activates the right neighbour; double-click on a clean ×: 1 closes.
- **B-316 (S4, open, contrib):** a ZWJ / skin-tone / flag emoji name is measured in graphemes but drawn one tofu cell per
  codepoint: `family.tx×`. Fix waits on Q-051 (emoji font changes the measure).
- **B-317 (S1) FOUND + FIXED:** five Ctrl+W back to back → root scene MatchError in `refresh_buf_ref/1` (the scene's
  active buffer lags the store; the 2nd tap named the closed buffer), the scene restarted (tree collapsed, layout reset),
  1 tab of 5 closed. `try_close_buffer/2` now treats a gone buffer as already closed. Spex 236 (+ `RealKeys.taps/3`) RED
  first, GREEN after.
- **B-318 (S4) FOUND + FIXED:** two quick Ctrl+W on a dirty tab stacked two Unsaved Changes dialogs (scrim near-black).
  Guard clause: no close while the prompt is up. Spex 237 RED (clause disabled by targeted edit), GREEN restored.
- **Tests:** `qa compile` 0, 289 (main 290) / 2 (both fixes); `qa test` 832/832 (×2); spex 236 RED → 236+113+199 3/3,
  16+100+52+69 20/20; 237 RED → 237+236+16+233+100 17/17. :78 replays clean for both.
- **Checkpoints:** quillex 26498f7 (B-317), 2292524 (B-318); docs acd351a.

## Shift 20261018-125501
kind: qa
- **Charter:** STATE Next 1 (full run HALF 1, due shift 144) + C-12 pass 2 "the tab menu under a burst" (B-317's leads),
  by code reading during the run, repro after. MOUSE: right-click on a tab (raw burst and plain `qa click … right`).
- **Full run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -117)`: 01..19_*, 100..199):
  **205/205 green, 1130 s** (12:55-13:14), with B-314/B-315 (TextField) and B-317/B-318 (root close path) in. Half 2 next.
- **B-317's leads read, safe:** the batch's `refresh_buf_ref/1` at :2732 / :3517: the open tab menu swallows keys,
  B-318's guard also covers the batch prompt (it sets `show_unsaved_prompt`), closing the batch's Save As picker clears
  the queue (B-213).
- **B-319 (S1) FOUND + FIXED:** Ctrl+W then a right-click on the same tab in one burst: the TabBar hit-tests on its own
  (not yet redrawn) tab list, the root builds the menu's rows for a tab not in `state.buffers` → `nil + 1` in
  `tab_context_targets/3`, root scene restarts. Fix: no menu for a closed tab; a snapshot that drops the menu's tab hides
  the menu. Spex 238 (2 scenarios) RED first (ArithmeticError logged), GREEN after.
- **Q-080 filed:** held Ctrl+W closes one tab (Sublime: one per repeat). Recommend keeping it.
- **B-320 (S4, open):** Ctrl+W + Ctrl+S in one burst → "Save failed: unknown POSIX error: not_found" (the save names the
  closed buffer). Found in the last minutes; one-clause fix direction in the entry.
- **Tests:** `qa compile` 0, 289 (main 290) / 2; `qa test` 832/832; spex 238 + 69 + 236 6/6; :78 replay clean.
- **Checkpoints:** quillex fd242ba (B-319); end-of-shift docs below.

## Shift 20261018-132501
kind: qa
- **Charter:** STATE Next 1 (full run HALF 2, due shift 145), code reading during the run (B-317 family: every root
  path that acts on the lagging `state.active_buf`). No MOUSE work: the run held the app until 13:53.
- **Full run half 2** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | tail -n +118)`: 200..238, 20..99):
  **177/183, 1 skipped, 1634 s** (13:25-13:53). Red: 60_demo, 82, 89, 94 (= baseline) + 41 "Skipped matches…" (B-289
  flake) + 58 (a logged TextField-init `:shutdown`, its known flake). No new failure.
- **Code read:** `do_dispatch_to_active_buffer/2` (:997) strict-matches `call_buffer/2`, reached by Ctrl+D, Ctrl+Home/End,
  Ctrl+Shift+Home/End, Esc, and the find bar's undo/redo. Replayed on :78 as a raw burst (Ctrl+W then Ctrl+D, then
  Ctrl+End), 3 tries: NO error, no restart. Not filed; spex parked as `qa/patches/LEAD-ctrl-w-then-ctrl-d-spex.DRAFT.exs`.
  Same burst with Ctrl+S still gives B-320's "Save failed … not_found". Safe by reading: tab click (`tab_selected` looks the
  uuid up in `state.buffers`), Go to Line / find prefill (`with` chains), typing (PaneStore casts to a dead via: dropped).
  Lead filed in STATE: Ctrl+W + Ctrl+Shift+S burst → Save As bound to the closed buffer → existing name + Enter →
  `save_as_buffer_path/1` :4934 MatchError?
- **B-320:** fix + spex drafted in qa/patches (not applied, not run: no compile during the full run).
- **Tests:** none (no code changed). **Checkpoints:** docs only, quillex 5022a63.

## Shift 20261018-140501
kind: qa
- **Charter:** STATE Next 1 + 2 (B-320's drafts; the Ctrl+W + Ctrl+Shift+S lead), C-12 pass 2 rapid-input family.
  Keys as raw bursts; MOUSE: File ▸ Save As + Cancel, the prompt's Cancel, the View ▸ File Navigator toggle.
- **B-320 (S4) FIXED:** draft applied as written (one `{:error, :not_found}` clause in `do_save/1`). Spex 239 RED first
  ("a save failure was shown"), GREEN after; 236 + 238 green; :78 replay clean. Checkpoint quillex 9688c0f.
- **B-321 (S1) FOUND + FIXED:** the lead reproduced: the burst opens Save As bound to the closed tab (name box
  `untitled.txt`, the fetch-failed fallback), and `notes`⏎ (an existing file) → MatchError in `save_as_buffer_path/1`, the
  root scene restarts (no data lost). `show_file_picker_save/1` now fetches the active buffer first; gone → no dialog.
  Spex 240 RED first, GREEN; + 100, 176, 177, 180 5/5. By hand: no dialog, typing reaches the remaining tab; Ctrl+Shift+S
  and File ▸ Save As BY MOUSE still open it. Checkpoint quillex aa01360.
- **B-322 (S1) FOUND + FIXED:** spex 236 went red in the B-321 run with a `:noproc` exit in `try_close_buffer/2` ←
  `fetch_buf` ← `call_buffer/2`: the Registry still lists a pid that `terminate_child` has just killed (Elixir 1.20's
  `Registry.lookup/2` does no alive check). `call_buffer/2` now catches only `:exit, {:noproc, _}` → `{:error, :not_found}`.
  Unit test `test/buffers/call_buffer_gone_test.exs` (suspends the Registry partitions) RED first with the same exit,
  GREEN after. Spex 236 + 237 + 239 + 240 4/4, 236 + 238 2/2; :78 tree open, 3 raw 5-tap bursts, no errors (0 in 6 by
  hand: narrow window). Checkpoint quillex 01acb00.
- **B-323 (S3) FILED, open:** Ctrl+W on a DIRTY tab + Ctrl+F in one burst: the find bar opens above the Unsaved prompt's
  scrim and takes the keyboard (`b` → its query). Ctrl+A/Z/V in the same burst act on the document behind the prompt
  (type-ahead; not filed). Code pointer + fix direction in the entry; STATE Next 1.
- **Learned:** `qa view`'s `show_file_picker` is always `false`, even with Save As open (STATE note).
- **Tests:** `qa compile` 0, 289 (main 290) / 2; `qa test` 833/833 (+1); spex 239, 240 new (next free 241).
- **Checkpoints:** quillex 9688c0f (B-320), aa01360 (B-321), 01acb00 (B-322); docs 40a2309.

## Shift 20261018-142501
kind: qa
- **Charter:** STATE Next 1 (B-323), then C-12's last NOT-yet (30+ tabs by keyboard). Keys as raw bursts + `qa key`;
  MOUSE: hover + click on the last tab's × (and on the `›`), the prompt's Esc.
- **B-323 (S3) FIXED:** reproduced on :78 (find bar over the scrim, `b` in its query). The same burst with Ctrl+G (Go to
  Line over the prompt), Ctrl+P (finder over it), Ctrl+H (replace bar), Ctrl+O (Open picker) and Ctrl+Shift+F (project
  pane; the prompt VANISHED while still `show_unsaved_prompt: true`, so Esc answered an invisible prompt). One
  `defguardp is_confirm_dialog_up/1` + a no-op first clause on `show_search_bar`, `show_goto_line`, `show_file_finder`,
  `show_file_picker`, `show_file_picker_save/1`, `open_project_search` (the prompts' Save → Save As uses the /2).
  Spex 241 RED first (find bar "1/1"), scenario 2 break-tested (project-search guard out → red), GREEN; 237, 100, 181,
  184, 239, 240, 241, 14 → 12/12. Hand replay of all six bursts clean. Clean-tab bursts = type-ahead (not a bug).
  Checkpoint quillex 57de94a.
- **B-324 (S4) FOUND + FIXED:** 33 tabs by Ctrl+N, type into the last: its `*` widens it, the kept offset clipped its ×
  in half (reads `›`), and a 2e-13 float in `tab_visible?` left the active tab with no clickable ids. Contrib TabBar:
  keep an in-view selection in view on set_tabs; half-pixel slack in `tab_visible?`. Spex 242 RED first, RED again with
  only the slack, GREEN with both; tab spex 13/13; contrib tab_bar_overflow 5/5. A first attempt (offset only) stayed red;
  a TabBar state probe found the float. Checkpoint quillex 52369c0 + contrib 81cc0d4.
- **Tests:** `qa compile` 0, 289 (main 290) / 2; `qa test` 833/833 (one earlier run 832: external_file_sync :75 status
  race, 15/15 alone ×3); spex 241, 242 new (next free 243).
- **Checkpoints:** quillex 57de94a (B-323), 52369c0 + contrib 81cc0d4 (B-324).

## Shift 20261018-145501
- **kind: qa**
- **Charter:** C-12 pass 2's last NOT-yets (STATE Next 2), then C-13 pass 2 (unicode / tabs + wrap). Keys as raw bursts +
  `qa key`; MOUSE: tab ×, prompt Save / Discard, Save As name box + Save at 900×600, the Tab Stops slider, View ▸ Word
  Wrap, clicks into tabs and wrapped rows.
- **C-12, no bugs:** Ctrl+W (dirty) + Ctrl+Shift+S burst: the prompt alone. Ctrl+W (dirty) + Ctrl+N: a tab opens behind
  the prompt; Save / Discard act on the right buffer and keys then reach the new tab. A letter in the same burst lands
  in the tab being closed (race, type-ahead); a settled prompt swallows letters and Ctrl+A/V/Z. 15 tabs at 900×600 with
  a dirty last tab: whole; × → prompt → Save As → written. C-12 pass 2 has no NOT-yets left.
- **C-13:** Ctrl+arrows / Ctrl+Backspace / Ctrl+Delete / undo over joined emoji: whole clusters only. Tab width 8 on
  `tabs.txt`: drawn and clicked right.
- **B-325 (S3) FOUND + FIXED:** word wrap split words at spaces only; `word5⇥` ×20 (default stops) broke as `word` | `5`.
  Contrib `Wrapping.words/1` splits after tab runs with `{joiner, word}` pairs (rows stay contiguous, so no map
  changed), trailing tabs hang (not measured); `width_before_display_col/3` clamps a caret after a hanging tab (was
  x 2016 in a 2000-px window at Tab Stops 8). Unit +3 RED first; spex 243 written after, break-tested RED (caret at
  1915 on row 1), restored, green.
- **Tests:** `qa compile` 0, 289 (main 290) / 2; `qa test` 833/833; contrib text-field tests 19/19; spex 40, 44, 114,
  158, 209, 243, 04_tab_handling 15/15; 243 + 208 2/2; 55, 115, 207 4/4.
- **Checkpoints:** quillex 2771160 + contrib af2e694 (B-325).

## Shift 20261018-151501
- **kind: qa**
- **Charter:** STATE Next 1 (full run HALF 1, due shift 149) + C-13 pass-2 NOT-yets by code reading during the run,
  then repro by keyboard; MOUSE: View ▸ Word Wrap, clicks on the wrapped rows.
- **Full run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -117)`: 01..19_*, 100..199):
  **205/205 green, 1136 s** (15:15-15:34), with B-322 (root `call_buffer`), B-324 (TabBar), B-325 (Wrapping) in.
- **B-326 (S4) FOUND + FIXED:** a word wider than the row followed by a tab (264 `a`s ⇥ `b`, wrap on): the tab started
  row 3 and drew `b` a tab stop in (caret x 130 vs 72.4). Contrib `Wrapping.place_word/4` now cuts only the word's body
  and keeps its trailing tabs on the last piece. Unit +1 RED first; spex 244 written with the fix, break-tested RED
  (old hunk back by targeted edit), restored byte-identical.
- **B-327 (S4, open) FOUND:** a selection over a wrapped row's trailing tab is painted to the window edge (x 1998) past
  the caret's clamp (~1970): `width_between/4` is unclamped. Fix direction in the entry (STATE Next 2).
- **Tests:** `qa compile` 0, 289 (main 290) / 2; `qa test` 833/833; contrib wrapping 9/9; spex 244 + 243 2/2; :78 replay
  clean.
- **Checkpoints:** quillex 1a43b3e + contrib d6c6a24 (B-326); end-of-shift docs below.



## Shift 20261018-154501
- **kind:** qa
- **Charter / work:** STATE Next 2: B-327 (C-13 pass 2, wrap + tabs); then the pass-2 PERSISTENCE angle on the core
  (settings.json, `search_excludes`, Save Settings as Default) with hostile input, and a sibling sweep for strict
  `{:ok, _} =` matches on boundary results. Half 2 of the full run deferred to shift 151 so it covers the fixes.
- **Fixed:** B-327 (S4, contrib renderer: a band over a wrapped row's trailing tab stops at the wrap width; spex 245,
  keyboard Ctrl+A + MOUSE drag; a regex match `a\t` checked by hand). **B-328** (S1, found + fixed: wrong-typed
  settings.json values loaded unchecked → ViewStore crash on a Word Wrap toggle, View menu crash on open; unit tests).
  **B-329** (S1, found + fixed: Save Settings as Default into an unwritable config dir crashed the root scene; spex 246,
  MOUSE). **B-330** (S1, found + fixed: `qlx <binary file>` raised in the supervised CLI start_link → no boot; unit test,
  replayed by simulation only).
- **Checked ok:** `"tab_width": 0` (pre-fix) drew sanely; malformed `search_excludes` patterns compile and match without
  a crash; Ctrl+F from a selection holding a tab seeds the query with it (1/1, the space twin unmatched).
- **By mouse:** View ▸ Word Wrap, View ▸ Save Settings as Default ▸ Save as Default, the band drag (spex 245), the
  find bar's regex toggle and query box.
- **Tests:** `qa compile` 0, 289 (main 290) / 2; `qa test` 836/836; contrib wrapping 9/9; spex 245 + 210 + 243 + 244 4/4;
  246 + 49 2/2; every fix shown RED first; :78 replays clean.
- **Checkpoints:** B-327 quillex 6ab99a2 + contrib 23c2b03; B-328 quillex 62edac6; B-329 quillex efbefa1; B-330 quillex
  7a52cd2; end-of-shift docs quillex 5b3b787.
- **Moved from STATE (still true):**
  - Root/TabBar state probe: `r = :sys.get_state(Process.whereis(Quillex.RootScene)); {:ok, [t|_]} = Scenic.Scene.child(r, :tab_bar)`.
  - View menu at a zoom ≠ 100 %: re-read `qa clickables` after EVERY zoom click (B-311: the + moves; a stale click
    hits Tab Stops). `qa fresh` after (Tab Stops / zoom persist).

## Shift 20261018-160501
- **kind:** qa
- **Charter / work:** STATE Next 1: full-run HALF 2 (spex 118..end, 136 files). During it, STATE lead 2 (strict
  boundary matches) by code reading → **B-331** (S1, C-14 hostile filesystem × file tree / Ctrl+P / project search).
- **Code-read ok:** `project_search_store.ex:401` (matched after `match?`, task is `async_nolink` + `:DOWN`: fine);
  `external_file_sync.ex:157` (`{:ok, _} = Buffer.dispatch` on a buffer closed between fetch and dispatch: a
  microsecond race, the sync restarts: S4, not filed); `cli.ex` FIFO / `/dev/zero` target: `FileAPI.open` →
  `TextFile.read`'s `readable_kind/1` refuses `:device`/`:other` (B-105), so NOT a hang (B-330's note and
  INVENTORY:88 were wrong; not driven). `Project.replace_all/4` is called only by unit tests and still uses
  `File.read!`/`File.write!` (dead in the app; cleanup candidate, not a bug).
- **Full run HALF 2** (16:05-16:34, 1716 s): 186/191, 1 skipped, 5 red = baseline 60_demo, 82, 89, 94 + **206** (NEW:
  "setup: the deletion was never noticed"; GREEN alone 1/1 → full-run flake, added to STATE's flaky list).
  Half 1 (shift 149) 205/205 → the full suite is at baseline.
- **Found:** B-331 (triage, NOT reproduced: tree open by MOUSE + 6 s folder churn on :78 clean; 3 unit churn tests GREEN
  on the old code, so moved to `qa/patches/B-331-churn-tests.DRAFT.exs`; fix drafted `qa/patches/B-331-stat-not-stat-bang.DRAFT.py`).
- **By mouse:** View ▸ File Navigator.
- **Tests:** no code changed (test files restored byte-for-byte to refs/qa/latest). Spex 206 alone 1/1.
- **Note:** the run's stdout went to `/tmp/quillex_qa_half2_151.log` (outside /tmp/quillex_qa, a slip); moved into
  `qa/.runtime/half2-151.log` after. Redirect background runs into qa/.runtime from the start.
- **Checkpoints:** end-of-shift docs quillex 4b3be48 (no code).
- **Moved from STATE (still true):**
  - Settings probes: the sandbox config is `/tmp/quillex_qa/config/quillex/` (only `search_excludes` unless saved); a
    hand-made `settings.json` there is read at `qa restart` (remove it after: python3 `os.remove`). Save Settings as
    Default = View ▸ (1770,696), prompt Save (942,703) / Cancel (1082,703). Status bar is at the BOTTOM (y ~1188).
  - Tab Stops slider by mouse: View ▸ track y 478, x 1588..1950 for 2..12 (4 = 1660, 8 = 1805); `qa restart` resets it to 4.

## Shift 20261018-164501
- **kind:** qa
- **Charter / work:** STATE Next 2: B-331 one more try → REPRODUCED and FIXED; then pass 2 hostile filesystem × the
  core (open-file churn, project folder deleted) → B-332, B-333 (fixed).
- **B-331** (S1, FIXED, quillex 7a3678e): the old churn (mkdir+rmdir one folder at a time) left each folder alive for
  microseconds; `qa/.runtime/scratch/churn2.py` (make ALL 40, then remove ALL) with the tree open killed the app in
  60 s (8 root-scene + 9 NavigatorTreeSync `File.Error`s, window gone). The shift-151 draft applied unchanged
  (`File.stat` + a gone branch, 3 lib files); the draft unit tests rewritten with the stronger churn (3 churners × 20
  folders, 2 s): RED on the old code ×3, green after. Replay: 90 s churn + Ctrl+P ×3 + project search: clean.
- **B-332** (S3, blocked Q-081): a CLEAN open file deleted and recreated (a regenerated file) → the buffer turns
  dirty with the OLD text, status "unsaved edits preserved"; the close prompt's default Save would write it back.
  Comes from B-253's rule; Q-081 recommends reloading as one undoable step when the buffer had no edits.
  Seen first with `churn_file.py` (20 s delete+rewrite of two open files; the dirty one kept its edit: ok).
- **B-333** (S1, FIXED, quillex 6f11af3): project folder (the app's cwd) deleted → Ctrl+Shift+S crashed at
  `File.cwd!()` (`qlx_root_scene.ex:4513`), every restart crashed in `State.new/1` → window gone with the unsaved work.
  `picker_root/1`: the cwd, else the nearest existing ancestor of `file_nav_path`. Spex 247 (red first, green after).
- **Not a bug:** `Project.replace_all/4` (`File.read!`/`write!`) is unreachable from the UI (pane uses `replace_matches`).
- **Checked ok (after B-333):** folder gone → Ctrl+S / Ctrl+W+Enter say "Save failed", the tab and text stay;
  folder back → `!` cleared. Rename under folder churn (MOUSE: right-click ▸ Rename): every key kept. Root replaced by
  a FILE: Save As opens at `/tmp/quillex_qa` and saves. Trap: after View ▸ File Navigator the menu HOLDS the keys:
  click the document before typing (cost one probe).
- **By mouse:** View ▸ File Navigator, tree rows (open files), tab click (switch), project pane × (close), Save As's
  Save button. Keys: Ctrl+P, Ctrl+Shift+F, Ctrl+Shift+S, Ctrl+O, Esc.
- **Tests:** unit 839/839 (+3 B-331); compile boundary 289 / other 2 (baseline); spex 247 1/1, 180 1/1.
- **Hostile-fs recipe (no `rm -rf`):** delete the cwd by moving every entry of `/tmp/quillex_qa/files` into a new
  `files_aside` (python3 `os.rename`), `os.rmdir` the empty folder; restore by the reverse (then `qa reset`).
- **Checkpoints:** quillex 7a3678e (B-331), 6f11af3 (B-333), docs c7ed91c + fb673b9 (no code).

## Shift 20261018-170501
- **kind:** qa
- **Charter / work:** STATE Next 2: hostile fs × core leftover (a file churned while project Replace All writes it);
  then C-04's NOT-yet "`\n` in a replacement"; then C-06 pass 2 "§T1's real keys into every field" → B-334, B-335.
- **Churn × Replace All (MOUSE: Edit ▸ Replace in Project, fields, All + confirm):** `churn_match.py` (new, in
  `qa/.runtime/scratch/`: delete + rewrite with the token in place) on one of 3 result files → "Replaced 4 matches in
  2 files; couldn't write c1.txt (no such file or directory)", others on disk right, no errors. Read-only result:
  rows kept ("1 of 2"). The post-churn "no matches" = the pane's disk-snapshot design. No bug. Hostile × core DONE.
- **Q-082** (new): with Regex on, `\n` / `\t` in a replacement are written literally (find bar `a,b,c` → `a\nb\nc`;
  project pane by MOUSE on a CRLF file → `A\nBzq2^M$`). Sublime inserts a line break / tab. Ready 3-line patch
  `qa/patches/Q-082-regex-replacement-escapes.DRAFT.diff` (untested).
- **B-334** (S3, FIXED 81f556a, spex 248): Ctrl+P finder and Go to Line: Ctrl+A did nothing (the next key APPENDED:
  `zzzzmix.exs`, `924`), Ctrl+Backspace took one character. Now a drawn selection band, typing/paste replaces,
  Backspace clears, Ctrl+Backspace takes a word (TextField's rule). Red first (finder half), Go to Line half
  break-tested in two runs.
- **B-335** (S4, FIXED 56860a5, spex 249): a long query in those boxes was drawn whole, past the popup over the
  editor; now its tail is drawn (`field_tail/2`). Break-tested. A first try shadowed the finder's `shown` (results)
  and crashed `file_finder_rows`: the spex caught it at once.
- **By mouse:** project pane (menu, fields, All, confirm, `.*` toggle), find-bar `.*` toggle. Keys: Ctrl+P, Ctrl+G,
  Ctrl+A, Ctrl+Backspace, Ctrl+V, Ctrl+H, Ctrl+Alt+Enter.
- **Tests:** compile boundary 289 / other 2 (baseline); unit 839/839; spex 248 1/1, 249 1/1, 148 1/1.
- **Checkpoints:** quillex 81f556a (B-334), 56860a5 (B-335), docs 77116a2 (no code).

## Shift 20261018-172501
- **kind:** qa
- **Charter / work:** pass 2, unicode × hostile NAMES over the core (C-05 tree first, then save / Ctrl+P / project
  Replace All): an `odd/` folder of names holding `\n`, `\t`, NFD and NFC `café`, a ZWJ emoji, Hebrew, `\`, a leading
  space, a leading dash.
- **By MOUSE:** View ▸ File Navigator, folder + file rows, tabs, right-click ▸ Rename (×8), Edit ▸ Replace in Project,
  its fields, All + confirm, File ▸ New. Keys: Ctrl+S, Ctrl+P, Ctrl+Shift+F, Ctrl+F, Ctrl+N, Ctrl+O, Ctrl+Shift+S, End.
- **Data paths all right:** each file opened, edited, saved to its own path (NFD ≠ NFC kept), rename onto the NFC twin
  refused, `.`/`..` refused, a dirty buffer follows its rename and saves there, Ctrl+P opens the newline file, project
  Replace All wrote all 8 (the open one changed in its tab, saved right). No `qa errors` all shift.
- **B-336** (S3, FIXED, contrib 9935ef3, spex 250): Rename box opened on ` lead space.txt` (or `trail.txt `), Enter with
  no edit → renamed to `lead space.txt` on disk: SideNav compared the TRIMMED text with the untrimmed name. Red first.
- **B-339** (S3, FIXED, quillex 86f86da, spex 251): Ctrl+N (and File ▸ New) from the find bar or the project pane opened
  the tab but left the keys in the field (`notesabc`; a Save As right after wrote an EMPTY file, which is how it was
  found). Now `grant_keyboard(:buffer)`. Red first. Ctrl+O / Ctrl+P from a field were already fine.
- **B-337** (S4, FIXED, quillex 0ac2c42 + contrib 62f6314, spex 252): a leading space was not drawn in the tree row or the
  rename box (Scenic draws leading spaces zero-width; SideNav lacked TextField's workaround). Red first.
- **Filed:** B-338 (S4: a newline in a name is drawn as a line break in tree, tab, Ctrl+P row and
  pane header), Q-083 (rename trims names, Save As keeps spaces).
- **Own mistake, no harm:** a python one-liner `open(p,'w').write(open(p).read()…)` truncated the fixture files (the
  "no matches" it caused was mine); re-seeded. Noted in STATE.
- **Moved from STATE:** `qa view`'s `show_file_picker` stays `false` while Save As IS open: probe with `qa text | grep
  'File name'` or a shot.
- **Tests:** compile boundary 289 / other 2 (baseline); unit 839/839 (×2); contrib side_nav tests 15/15; spex 250, 227,
  165, 170, 171, 150, 251, 136, 76, 95, 252 all green.
- **Checkpoints:** quillex cbb88d1 + contrib 9935ef3 (B-336), quillex 86f86da (B-339), quillex 0ac2c42 + contrib 62f6314 (B-337).

## Shift 20261018-175501
- **kind:** qa
- **Charter / work:** STATE Next 1 (full run HALF 1, due shift 155) + B-338 (S4, Next 2) coded during the run.
- **Full run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -117)`: 01..19_*, 100..199):
  **204/205, 1134 s** (17:55-18:15). The one red, **176** "Save As saves the buffer it was opened for", was a LOOP
  REGRESSION from B-339 (red alone too) → **B-340** (S1, FIXED, quillex 70a0649).
- **B-338** (S4, FIXED, quillex 5a42b2b + contrib 7cb666e): a `\n` / `\t` in a file name → contrib `ScenicWidgets.DisplayText.visible/1` draws
  each C0 control character / DEL as its Control Picture (`␊`, `␉`, `␡`), checked present in IBM Plex Mono regular +
  italic (U+2400..2421; Roboto has none: `qa/.runtime/tools/cmap.py`). Used in SideNav row + rename box (offsets measured
  as drawn), TabBar label, Ctrl+P row, pane file header / filename rows / scope tree. Unit
  `../scenic-widget-contrib/test/display_text_test.exs`, spex 253 (mouse: View menu, row click → tab).
  Break-tested RED (identity helper), restored. Replay by keys: Ctrl+P row on one line, but `␊` is a box there (the
  popup draws in Roboto): NOT-yet with the Ctrl+O picker.
- **B-340** (S1, FIXED): B-339's unconditional `grant_keyboard(:buffer)` on Ctrl+N stole the Save As box's keys; now
  only when no keyboard overlay but the find bar is open. Spex 176 red ×2 → green; 251 + 253 green.
- **By MOUSE:** spex 253 (View ▸ File Navigator, row click). Little hands-on driving: the shift was the full run.
- **Tests:** compile boundary 289 / other 2; unit 839/839 (×2); contrib display_text_test 3/3; spex 253, 176, 251 green.
- **Checkpoints:** quillex 5a42b2b + contrib 7cb666e (B-338), quillex 70a0649 (B-340).

## Shift 20261018-182501
- **kind:** qa
- **Charter / work:** STATE Next 1 (full run HALF 2, due shift 156) + STATE Next 2 (B-338 leftovers) by code reading
  during the run.
- **Full run half 2** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | tail -n +118)`: 200..253, 20..99):
  **194/198, 1 skipped, 1767 s** (18:25-18:55). 4 red = BASELINE: 60_demo, 82, 89, 94. 206 green this time. With half
  1 (shift 155, B-340 fixed after) the suite is at baseline with B-336..B-340 in.
- **Found:** **B-341** (S4, contrib, open): the Ctrl+O picker draws `entry.name` and the path line raw, so a `\n` in a
  name breaks the row (code reading: `file_picker/renderer.ex` ~:148, ~:259). Fix (DisplayText.visible, 3 hunks) and
  spex 254 drafted; NOT compiled, run or reproduced (the port was the run's until 18:55), so both moved to
  `qa/patches/B-341-*` and the contrib file put back by targeted edit. **Q-084**: picker + Ctrl+P popup + status bar
  draw in Roboto, which has no Control Pictures (`␊` is a box): recommend Plex Mono for the name texts.
  Leads in CHARTERS ~:1557: status bar text and ConfirmDialog title draw a name raw.
- **By mouse:** nothing (no hands-on driving: the shift was the full run).
- **Tests:** no code left changed. Full run above.
- **Slip:** the draft diff was made via a temp file `/tmp/quillex_qa_b341_old.ex` (OUTSIDE /tmp/quillex_qa, rule 2);
  removed at once. Use `qa/.runtime/scratch/` next time.
- **Checkpoints:** end-of-shift docs only.


## Shift 20261018-190501
- **kind:** qa
- **Charter / work:** STATE Next 1 (B-341) + Next 2 (B-338 leftovers: status bar, dialogs, Save As name box), C-05
  pass 2 odd names (open/save/tabs × a newline in a file name).
- **B-341** (S4, FIXED): reproduced by keyboard (Ctrl+O, Enter); draft spex 254 RED for the right reason; its two
  `refute … "\n"` were vacuous (Scenic draws a `\n` text as one text per line) and were dropped; draft diff applied as
  is → GREEN. Picker area 101/120/121/122/183/187/211/254: 8/8.
- **B-342** (S4, FIXED): the status strip showed "Reloaded zq" for `zq⏎b.txt` (the rest under the strip, off the
  window); renderizer draws `DisplayText.visible(msg)`. Spex 255 (external rewrite of the open file) red → green;
  29/202/253/255: 7/7.
- **B-343** (S4, FIXED): close prompt, quit list, delete prompt, Save As replace prompt broke such a name over two
  lines; `qlx_root_scene.ex` builds the names visible. Spex 256 (type, Ctrl+W) written after the fix, break-test red
  → restored → green; 256/16/182/82/228: 17/17.
- **Found B-344** (S3, contrib, open): Save As on such a buffer: the one-line name box holds TWO lines drawn on top of
  each other, typing over the stem saved `K⏎b.txt` (meant `K.txt`). Cause + fix direction in the entry.
- **By MOUSE:** tree via View ▸ File Navigator, right-click → Delete → prompt + Delete button (B-343 replay); Save As
  list click (a FILE click only highlights it, Q-017: Save wrote `untitled`, removed after). Rest keyboard.
- **Tests:** compile boundary 289 / other 2 (×4); unit 839/839 (×3); spex 254, 255, 256 + area runs above all green.
- **Slip:** a stray `qa checkpoint "x"` while looking up an id: no changes since the last one, so it made nothing
  (refs/qa/latest checked in both repos).
- **Checkpoints:** quillex 7f6e03a + contrib 80c11b9 (B-341), quillex 8520281 (B-342), quillex 7d11365 (B-343).


## Shift 20261018-192501
- **kind:** qa
- **Charter / work:** STATE Next 1 (B-344) + Next 2 leads (a PASTED newline in one-line fields; NFC query vs NFD name
  in Ctrl+P), C-05 pass 2 odd names × open/save/find.
- **B-344** (S3, contrib, FIXED): spex 257 RED first (`["…a", "…a␊b.txt", …]`: the box drew `…a` alone); contrib
  `State.text_lines/2` (`:single_line` keeps one line) in `parse_initial_text/1` + `handle_put/2`, and `expand_tabs`
  draws/measures `\n` as `␊`. Contrib unit `text_field_single_line_newline_test.exs` (break-test red → restored).
  By hand: box `zq␊b.txt`, stem selected, caret/Shift+Left exact over `␊`, `K` + Enter → `K.txt`.
- **B-345** (S3, contrib, FIXED): a paste of `pa⏎ste` into Save As / find bar / project query overprinted two lines
  (Save As then wrote `pa⏎ste`); `Reducer.insert_text_at_cursor/2` uses `text_lines/2`. Spex 258 (2 scenarios) after
  the fix, break-test RED `["s345", "zvX"]` → restored; spex 217 (replace field paste, B-272) still green.
  Ctrl+P keeps line 1, Go to Line refuses, rename makes a space → **Q-085** (one rule for a pasted newline?).
- **B-346** (S3, quillex, FIXED): Ctrl+P `zcafé` did not find a DECOMPOSED `zcafé_nfd.txt`; `Search.Filename.fold/1`
  composes (NFC) names and query. Unit test red → green; spex 259, break-test red → restored. Popup draws the NFD
  name `e▯` (Roboto) → noted on Q-084.
- **By MOUSE:** File ▸ Save As, wheel + click in the Save As list (= Q-017, highlight only), View ▸ File Navigator,
  right-click ▸ Rename (rename-box paste). Rest keyboard.
- **Tests:** compile boundary 289 / other 2 (×5); unit 839 → 840 (+1 B-346); contrib suite 196/203 (the 7 old; +4
  new tests); spex 257, 258, 259 + area runs (122 149 201 73 253 06 / 50 146 30 217 / 152 148 249 112) all green.
- **Not run:** the full suite: TextField changed (B-344/B-345) → half 1 is due at shift 160 anyway (batch).
- **Checkpoints:** quillex 37ab6a8 + contrib dc29f19 (B-344), quillex 9141398 + contrib 9396197 (B-345), quillex
  11a38d3 (B-346), + end-of-shift docs.

## Shift 20261018-195501
- **kind:** qa
- **Charter / work:** STATE Next 1 (full-run HALF 1, pulled forward from shift 160: TextField changed in shift 192501)
  + Next 2 (C-05 NOT-yets: NFC vs NFD in the Ctrl+O picker's filter and project search's FILE-NAME rows; the two
  root-drawn boxes' missing caret), by code reading during the run, then keyboard on :78.
- **Full run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -117)`: 01..19_*, 100..199):
  **205/205 green**, 1134 s (19:55-20:14). No regression from B-344/B-345.
- **Ctrl+O picker:** no type-to-filter at all (open mode drops codepoints, contrib `file_picker/reducer.ex:74-138`):
  nothing to compose. File CONTENTS stay uncomposed (Sublime / VS Code / ripgrep match bytes; Q-069): not filed.
- **B-347** (S3, quillex, FIXED): Ctrl+Shift+F `zcafé` listed only `zcafé_nfc.txt`, not the decomposed twin Ctrl+P finds
  since B-346. `Search.Filename.search_matches/4` composes the query, `filename_match/3` the basename. Unit test +1 and
  spex 260 both written first and seen RED for the right reason; drafted as `qa/patches/B-347-pane-filename-nfc.diff`
  during the run, applied after. By hand after: "Files matching by name (2)".
- **B-348** (S3, quillex, OPEN): Ctrl+P `abc` Left Left `X` Home `Y` Delete → `abcXY`; Go to Line `12` Left `3` → `123`;
  no caret drawn. Fix direction (`:direct` TextFields) in the entry: next shift's work.
- **By MOUSE:** nothing this shift (all keyboard; the run held the app for 19 min).
- **Tests:** compile boundary 289 / other 2; unit 840 → 841 (+1 B-347); spex 260 259 69 215: 5/5.
- **Slip:** while drafting the patch, wrote and then removed a scratch file at `/tmp/quillex_qa_b347_new.ex`, a sibling
  of `/tmp/quillex_qa` rather than inside it (rule 2). Nothing else outside the allowed paths.
- **Checkpoints:** quillex 43f654b (B-347), + end-of-shift docs.

## Shift 20261018-202501
- **kind:** qa
- **Charter / work:** STATE Next 1 (full-run HALF 2, Q-078) + code reading during it: B-348's fix (drafted as a ready
  diff) and the open routes' failure wording (C-14 NOT-yet), which gave B-349. No hands-on :78 work: the run held the app.
- **Full run half 2** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | tail -n +118)`: 200..260, 20..99, 150 files):
  **201/205, 1 skipped, 1804 s** (20:25-20:55). Red: 60_demo, 82, 89, 94 = the baseline. No new failure (B-344/345/346/347
  + spex 257-260 all green in it).
- **B-348** (S3, quillex, open → READY): design changed from "`:direct` TextFields" to a pure `Quillex.GUI.QueryEdit`
  (`{text, caret, all_selected}` → `{text, caret}`) + a `*_caret` field per box + a draw window that holds the caret
  (the state struct's own comment rules a full field out; no quillex overlay embeds a TextField). Ready diff
  `qa/patches/B-348-query-caret.DRAFT.diff` (module, unit test, root scene, state; dry-run clean), spex draft
  `qa/patches/B-348-spex-261.DRAFT.exs`. Folds in a neighbour: B-212's reload redraw cleared a Ctrl+A selection.
- **B-349 NEW** (S4, quillex, fix drafted): `FileAPI.open/1`'s catch-all said "Failed to open <full path>: eacces"
  (`eloop`, …), seen in two earlier replays and never filed; every other route words it "Cannot open x: permission
  denied". Diff `qa/patches/B-349-open-error-words.DRAFT.diff` (fold 3 clauses into describe_error; unit +2; spex
  221's atom assert → words).
- **By MOUSE:** nothing (no app time). **Tests:** no tree change this shift: compile/unit not re-run (baseline holds).
- **Checkpoints:** quillex fda127e (end-of-shift docs + drafts; the tree is unchanged), re-checkpointed after the
  STATE trim.

## Shift 20261018-210501
- **kind:** qa
- **Charter / work:** STATE Next 1 + 2: B-348 and B-349 (both drafted last shift), then B-350, found replaying B-349.
- **B-348** (S3, quillex, FIXED 4d26c3d): spex 261 in first, RED (Ctrl+P `mx.exs` Left ×5 `i` opened nothing). The
  draft diff applied clean (pure `Quillex.GUI.QueryEdit` + `*_caret` state + drawn caret). The hand replay caught a
  draft defect: with the caret left of the visible tail the field drew "the text from the caret on", so Home + `Q` in
  a long query hid the `Q`. `field_window/3` now goes tail → head → caret-centred. Spex 261 got a 3rd scenario for it
  (drawn text starts `qheadstart_`). Break-tests: Go to Line moves disabled → red (line 123); head branch back to the
  draft rule → red; both restored by targeted edits. By hand: `YXbc` with the caret between Y and X; Ctrl+G `13|2`.
- **B-349** (S4, quillex, FIXED 6bfb1ee): test hunks first, 2 unit tests RED (`…locked.txt: eacces`, `…loop_b:
  eloop`), then the lib hunk. Moved the new tests above the B-085 comment they had split from its test.
- **B-350 NEW** (S4, quillex, FIXED c3beaac): a symlink loop opened through File ▸ Open said "too many levels of
  symbolic links", the tree "its links go round in a loop". Added a `describe_error(:eloop)` clause; unit assert RED
  first. Left, not filed: the message names the link's target (`loop_b` for `loop_a`).
- **Q-086 NEW:** Ctrl+P / Go to Line: Shift+arrows select nothing, a click in the field does not move the caret (checked on :78); recommendation (b) Shift+arrows via a QueryEdit anchor.
- **By MOUSE:** B-349 replay (View ▸ File Navigator, click the mode-000 `notes.txt` row); B-350 replay (File ▸ Open,
  double-click `links/`, double-click `loop_a`); `links/` expanded from the tree. B-348 is keyboard by nature (no
  click-to-place-caret: by design → Q-086). Then a MOUSE pass on both boxes after B-348: Go to Line End of file / Go /
  First / ×, Ctrl+P result row and a backdrop click: all land, no click-through, keys reach the document. Clean.
- **Tests:** compile boundary 289 / other 2; unit 841 → 852 (+9 QueryEdit, +2 B-349; B-350 is an extra assert);
  spex 261 248 249 (3/3), neighbours 43 69 78 112 144 148 152 179 186 259 (16/16), 221 74 (2/2).
- **Moved from STATE:** One-line TextField: `State.text_lines(mode, text)` is THE splitter (init, put, paste); a `\n`
  inside a line is drawn and measured `␊` via `expand_tabs`. `calculate_content_width/4` still measures raw (scroll
  extent only).
- **Checkpoints:** quillex 4d26c3d (B-348), 6bfb1ee (B-349), c3beaac (B-350), + end-of-shift docs.

## Shift 20261018-212501
- **kind:** qa
- **Charter / work:** pass 2, SCALE angle over the core: C-15's NOT-yet list (bigfile by keys by hand, drag-select
  lag, the rest by mouse).
- **Clean (timed, `qa bigfile 100000`):** Ctrl+P open 0.46 s, Ctrl+End 0.49, find `dog 99` 1/1100 exact 0.52,
  Shift+Enter wrap 0.51, Ctrl+A 0.45, type-over 0.41, Ctrl+Z 0.51 (clean, selection back), `END` + Ctrl+S 0.76
  (disk = original + `END`, sha checked). Shift+click across the file 0.44, Ctrl+X 1.1 (clipboard exact, 5.98 MB),
  Ctrl+V 6 MB at the end 1.4 (drawn 1-3 s later), Ctrl+Z 0.54. Find-bar Replace All BUTTON over 100,000 matches + one
  Ctrl+Z: clean, disk untouched. 60 hover moves then a key: no backlog.
- **B-351 NEW + FIXED** (S3, contrib 3174ba9, quillex 3151395): a 1.3 s drag-select (60 moves) kept growing the
  selection for 5 s after the release; the TextField handled every queued move (~90 ms each). The text-drag clause
  now drains queued moves with B-120's `newest_drag_position/1`. Spex 22 scenario RED first (`{23,25}` at +1.5 s,
  `{41,35}` later), green after; by hand final at +0.75 s.
- **B-352 NEW** (S4, contrib, open): a held drag past the top autoscrolls 34 lines in 2 s in the 100k file, 63 in a
  2,000-line file. `display_to_source_cursor/2` measured on the live state = 3-6 ms, so the ~90 ms per tick is the
  store round trip / redraw (`Enum.zip_list` sampled): profile before drafting.
- **By MOUSE:** drag-select (B-351 repro + replay), Shift+click after a scrollbar-thumb drag to the end, Replace All
  button, tab click, held drag into the tab bar (raw events). Keys: everything timed above.
- **Tests:** spex 22 4/4 ×2 (random + `--seed 0`); one random run had B-120's thumb scenario red (load 4.5; WATCH);
  neighbours 111 119 235 56 122 20: 8/8; unit 852/852; contrib TextField tests 35/35; compile 289/2.
- **Harness notes:** `qa click X Y left shift` (the button comes BEFORE the mods; `qa click X Y shift` raises a
  KeyError). Only the ACTIVE tab has a TextField process: switch tabs before inspecting one. A `qa buffers` poll costs
  ~0.3 s; a `grep "sel={"` never matches (`sel=%{`): a 15 s "lag" this shift was the poll's own bug.
- **Checkpoints:** contrib 3174ba9 + quillex 3151395 (B-351), + end-of-shift docs.

## Shift 20261018-214501
- **kind:** qa
- **Charter / work:** STATE Next 1: full-run HALF 1 (TextField changed by B-351) + code reading during it (B-352's
  profile plan, B-350's leftover); then B-353's fix and B-352's timings on :78.
- **Full run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -117)`): **203/205**, 1134 s
  (21:45-22:04). Red: 12 "Escape Closes Replace Bar" (bar still drawn after Esc) and 136 setup ("no result counter":
  project search of `needle` still "searching…" over the worktree's own 373 MB `qa/.runtime`, B-012 + Q-087). Both
  GREEN alone right after (12: 3/3, 136: 1/1): flakes, filed as WATCH in STATE. No regression from B-351.
- **B-353** (S4, quillex, FIXED): File ▸ Open on `loop_a` said "Cannot open loop_b: …" (B-350's leftover):
  `FileAPI.open/1` named the `PathIdentity.canonical/1`-resolved path. Now names the path as given. Drafted as
  `qa/patches/B-353-open-error-names-the-link.DRAFT.diff` during the run; unit loop test tightened + a new
  link-to-unreadable test, both RED first for the right reason, green after. By MOUSE on :78 (File ▸ Open, double-clicks):
  "Cannot open loop_a: its links go round in a loop".
- **B-352** (open): measured on the live 100k TextField via `qa eval` (`qa/.runtime/scratch/b352_probe.exs`):
  `Enum.at` near line 99,950 = 823 µs; a line-list copy compare 1.4 ms (not the cost); `foldable_lines` 43 ms and
  the fold projection 47 ms only on a cache miss. The selection render's per-row `Enum.at` (:1019) ≈ 27 ms of the
  ~90 ms tick; the rest unaccounted. `:eprof` is not loadable in the sandboxed node (`:tools` absent).
- **Q-087** asked: `qa/.runtime` (373 MB, 4,325 files) is searched by every project-search spex; prune it, and/or
  answer Q-052 (nested .gitignore).
- **By MOUSE:** B-353's replay (File menu, picker double-clicks). The rest was the run and probes.
- **Moved from STATE:** Ctrl+P / Go to Line (B-348): `Quillex.GUI.QueryEdit` is the pure editor (`{text, caret,
  all_selected}`); root draws a caret rect (`:file_finder_caret` / `:goto_line_caret`) and `field_window/3` picks
  tail → head → caret-centred.
- **Tests:** compile boundary 289 / other 2; unit 852 → 853 (+1 B-353); `file_api_open_test.exs` 9/9; spex 12 3/3, 136 1/1.
- **Checkpoints:** quillex aaf1d61 (B-353), + end-of-shift docs.

## Shift 20261018-221501
- **kind:** qa
- **Charter / work:** STATE Next 1: full-run HALF 2 (scheduled; TextField changed by B-351) + B-352 by code reading
  while the run held the app (no `qa up` possible: the probes planned for this shift could not run).
- **Full run half 2** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | tail -n +118)`, 22:15-22:45): **201/207, 1 skipped, 1811 s**.
  Red: 246 "Save Settings as Default into an unwritable config folder" (NEW: no "permission denied" drawn within its
  2.5 s wait), 41 "Skipped matches…" (B-289 flake), 60_demo, 82, 89, 94 (= baseline). 246 GREEN alone right after (1/1, 2.7 s): a load flake,
  WATCH in STATE. No regression from B-351 / B-353.
- **B-352** (open, contrib): shift 214501 measured a line-list copy compare at 1.4 ms and called it "not the cost". It
  is, REPEATED: each `:buf_state_changes` stores the snapshot's fresh copy of the lines (`text_field.ex` :1237) while
  the display cache's key keeps the copy it was built from, so every `display_cache_valid?` (2 per `update_scene`, one
  per `projection/1` call: ~12 sites) and every old-vs-new `lines` check (:1291, :1553, :1676, :1735) walks 100k equal
  lines; a drag tick renders twice. Patch drafted (2 contrib files): keep the held copy when the text is equal; take the
  window's source texts in one walk (`run_source_texts/2`) for the selection / search / highlight passes.
  `qa/patches/B-352-keep-equal-lines-copy.diff` (dry-run clean), probe `qa/.runtime/scratch/b352_probe2.exs`, spex
  scenario `qa/.runtime/scratch/b352_spex_119_addition.exs` (2,000 vs 100,000 lines, ratio ≥ ¾). None applied or run.
- **By MOUSE:** nothing (no app this shift).
- **Tests:** no code changed; compile/unit not re-run (baseline 289/2, 853/853 from shift 214501).
- **Checkpoints:** end-of-shift docs only.

## Shift 20261018-225501
- **kind:** qa
- **Charter / work:** B-352 (S4, contrib; C-15 pass 2 scale): resumed the drafted fix (priority 2).
- **Done:** probe 2 confirmed the copy-compare cost (`update_render` 98 ms vs 42 ms same pointer; but `:sys.get_state`
  copies lose sharing, so eval-side compare timings are artefacts). Spex 119 block "A held drag scrolls as fast in a
  100,000-line file as in a short one" written first: RED 23 vs 79. Applied the drafted patch → 33; then found by
  stack sampling + code reading (a) the gutter computed every fold header of the document on each gutter rebuild
  (~43 ms) → only folded/hovered lines are asked now, (b) the hidden semantic text was a 6 MB join (~50 ms) on every
  content rebuild → memoised in a new State field `semantic_text` → 53 vs 79 (still red at ¾). A `first_display_row`
  fast path gave nothing: removed. `:erlang.trace` (`b352_trace.exs`) and probe 4: TextField ~73 % busy, ~77 ms/tick;
  a selection-only render is 25 ms (whole content-area rebuild). Details and next leads in B-352.
- **By MOUSE:** held drags (raw pointer press/move/hold/release) in 100k and 2k files; gutter hover on hello.ex line 4
  still draws the fold triangle.
- **Found / noticed (not filed, unverified):** with the Ctrl+P box showing "No files match", a second Ctrl+P kept the
  box and its text, so the next query APPENDED (`big_100big_100`); `qa view` said `show_file_picker: false` while
  "Search files by name" was drawn. Check against Sublime before filing.
- **Tests:** compile 289/2; contrib TextField tests 92/92; unit 853/853; spex 35 + 163 + 234 + 22: 8/8; spex 119 1/2
  (the new B-352 block RED by design, 53 vs 79).
- **Late:** probe 4 on 2k lines: selection-only render 2.9 ms vs 25 ms at 100k (so ~22 ms is size-dependent). An
  index path + no-tail-zip in `source_to_display_cursor` gave 51 (no gain): reverted by targeted edit (contrib back to
  e6384ae exactly, per `qa checkpoint`).
- **Checkpoints:** WIP (NOT a fix) quillex e9902b8 + contrib e6384ae; docs quillex 1a6ead2.

## Shift 20261018-232501
- **kind:** qa
- **Charter / work:** B-352 (S4, priority 2: in progress), then C-15 pass 2 typing × scale.
- **B-352:** probe 5 (`qa/.runtime/scratch/b352_probe5.exs`) on the live 100k state: selection-only render 23.8 ms,
  brace pass off makes no difference, `source_to_display_cursor` 4.75 ms, `Enum.at` 0.7-1.1 ms. No single pass is the
  cause: ~6 whole-document walks per render. A real fix needs an indexed (tuple) display cache: **Q-088**. Per the
  baton's rule (2nd fix shift, < ¾), spex 119's bar set to ≥ ½ (RED before the fix at 23 vs 79, GREEN after at 53 vs
  79) and the partial fix CHECKPOINTED: quillex 9b0c4d8 on top of WIP quillex e9902b8 + contrib e6384ae. By MOUSE, the
  repro's held drag: 46 lines (was 34; 2k file 63), selection drawn right.
- **Lead checked, not a bug:** Ctrl+P a second time while the box is open does nothing (text kept; typing appends);
  Esc then Ctrl+P starts empty. `qa view`'s `show_file_picker` is the Ctrl+O picker, not the Ctrl+P box.
- **B-354 (S2, NEW, FIXED):** with the caret beside a brace, every key re-tokenised the whole document in
  `MatchingBrace.find/2` (B-060's unfiled "Left:" line): 5 keys 7,090 ms at 100k lines, 354 ms at 10k. Now a lazy walk
  from the brace to its partner. Unit test red first (`FunctionClauseError` on a `:never_read` line past the partner).
  After: 1,155-1,647 ms, the same as with no brace near in that `.ex` file (1,166 ms). New lead: 5 keys at Home of line
  100000 ~1.2-1.5 s in `.ex` AND a `.txt` twin (not highlighting); 20 keys on the LAST line 635 ms. One probe run read
  30.9 s: an artefact (it waited for the line to END with "t", impossible mid-line; all keys had arrived, buffer right).
- **By MOUSE:** B-352's held drag (raw pointer press/move/hold/release). Keyboard: Ctrl+P checks, typing probes.
- **Tests:** compile 289/2; unit 853/853; contrib TextField tests 86/86 (+1 B-354); spex 35 + 163 + 234 + 22 + 119
  10/10; spex 37 5/5.
- **Checkpoints:** B-352 partial quillex 9b0c4d8; B-354 contrib 8575b68 + quillex 8a947b1 (notes); end-of-shift docs quillex d368e86.

## Shift 20261018-234501
- **kind:** qa
- **Charter / work:** STATE Next 1 = B-354's lead (C-15 pass 2, typing × scale), then C-15 NOT-yet (held arrows) and
  LEAD-ctrl-w-then-ctrl-d's Save As variant.
- **Lead, not reproduced as stated:** the per-key cost does NOT depend on the caret's line. 20 random letters (fresh
  token per run: `qa/.runtime/scratch/type_latency_tok.exs`) took 817-1,280 ms at Home of line 1, ~1,450 ms at Home of
  line 100000, 956-1,653 ms on the last line; 5 letters 644-1,595 ms. The old probe's 10 ms `fetch` polls copy the
  100k state, which loads the run. `type_trace.exs` (`:erlang.trace`, no polling): buffer process 46 ms for 5 keys,
  the TextField ~2 s. `tf_calltime.exs` (erts `call_time`; `:eprof` is absent in the sandbox) named the passes.
- **B-355 (S4, NEW, FIXED):** with nothing folded, `Folding.projection/2` still scanned all 100k lines for fold headers
  (`Folding.indent/1` → `String.to_charlist` per line) on every edit. Fast path for empty `folds`. Unit test red first
  (`FunctionClauseError` on a `:never_read` line). After: 20 keys 1,201-1,318 ms (was ~1,450), TextField ~1.6 s for 5
  keys (was ~2.0); `Folding.*` gone from the profile. Fold/unfold by MOUSE on `hello.ex` still right.
- **Checked, no bug:** held Down/Up (press + 60 repeats 33 ms apart) moves 61 lines in a 2k AND a 100k file (top and
  near the end), stops ≤ 135 ms after release, view follows. Ctrl+W + Ctrl+Shift+S burst: clean buffer → Save As
  binds to the NEW active buffer ("untitled"), existing name → Replace? → Cancel, file untouched; dirty buffer → the
  unsaved prompt swallows Ctrl+Shift+S, Cancel by mouse keeps it dirty. LEAD-ctrl-w closed. Mouse × fold: a click on
  "… 1 line" puts the caret at the header's end; Shift+click across a fold + Ctrl+C copies the hidden line (Sublime);
  typing over it then Ctrl+Z restores text + selection (the fold comes back open).
- **Q-089 (NEW):** the selected newline is not drawn (blank lines in a selection get a 1 px sliver; B-205's "ask first").
- **B-356 (S4, NEW, FIXED):** triple-clicking a folded line (header or its "… 1 line" row) selected `{4,1}..{5,1}`, the
  caret landed on the hidden line and the fold OPENED (Shift+Down keeps it shut, B-205). Now the line end skips the
  lines a fold hides (`next_drawn_line/2`, contrib reducer). Spex 262 RED first, GREEN after; Delete removes what is lit. Double-click direction / whitespace = Q-030/Q-054/Q-038 (not re-filed).
- **By MOUSE:** gutter fold triangle ×4, "… 1 line" row click, Shift+click selection, prompt Cancel, Replace? Cancel.
- **Tests:** compile 289/2; contrib folding 19/19 (+1 B-355); contrib components + text_field 159/160 (old
  ConfirmDialog); unit 852/853 (external_file_sync "never overwrites a dirty buffer": 15/15 alone ×3, flake); spex
  35 + 77 + 159 + 234 + 117 6/6.
- **Tests (B-356):** compile 289/2; unit 853/853; contrib 159/160 (old ConfirmDialog); spex 105 + 35 + 163 + 159 + 262 5/5.
- **Checkpoints:** B-355 contrib 1c524d2 + quillex 36ed43d (notes); B-356 contrib d235783 + quillex f47e412 (spex 262).

## Shift 20261019-000501
- **kind:** qa
- **Charter / work:** STATE Next 0 = full-run HALF 1 (due at 168); meanwhile code reading for Next 1 (MOUSE × folds,
  C-11 pass 2), then by hand: mouse × folds, then Next 2's "Ctrl+W from the find bar".
- **Full-run half 1** (`head -n 117`, 00:05-00:24): **206/206 green**, 1145 s (shift 163: 203/205). No new failures.
- **Mouse × folds (by MOUSE, hello.ex `def greet` folded by the gutter triangle):** a drag STARTING on "… 1 line" →
  `{4,42}..{9,3}` (anchor = header end), fold kept; Shift+click onto the summary row from line 1 → `{1,7}..{4,42}`; a drag
  from line 9 UP onto it → the hidden line included, summary row lit. Consistent with "the row = the header's end": no
  bug. A double-click on the row selects the header's last word `do` → **Q-090** (NEW: unfold on a click, as Sublime/VS Code?).
- **B-357 (S3, NEW, FIXED):** with the find bar open, Ctrl+W (keys) or a tab CLICK (mouse) left the old buffer's count
  (`1/3`, `3/3` over an empty untitled); typing more never changed it. Cause: the bar's `n/m` is only sent when a
  query is set AND the match count changes; a switched-to buffer has no query. Fix: root re-runs the bar's query on an
  active-buffer change (`:radix_buffers`); contrib sends `search_complete` on a buffer's FIRST query. A wider contrib
  condition (any query change) turned 06 "Navigate Matches - Enter" red: narrowed. Spex 263 red first, green after.
- **Rule-2 slip (reported):** the contrib edit was first applied to `…/flx/scenic-widget-contrib/lib/components/
  text_field/text_field.ex`: the USER's contrib checkout, not the loop's. Reverted within a minute by the exact inverse
  edit (00:29:44); `git status` there shows the file unmodified; only its mtime changed. Nothing compiled or ran there.
  STATE now warns about the path.
- **By MOUSE:** gutter fold, drags from/onto the summary row, Shift+click, double-click, tab clicks (B-357 repro + replay).
- **Tests:** compile 289/2; unit 853/853; spex `--seed 0` 263 + 06 12/12 (06 alone 10/11 with the wider condition).
- **Checkpoints:** B-357 quillex 90f5805 + contrib 2efc1f0. Notes (STATE/CHARTERS/LOG/Q-090): end-of-shift checkpoint.

## Shift 20261019-003501
- **kind:** qa
- **Charter / work:** STATE Next 0 = full-run HALF 2 (started 00:36 in the background); code reading for Next 1 (find
  bar × tabs NOT-yets) found that B-357's switch re-search goes through `Search.set/3`, which MOVES the caret. A loop
  regression outranks a scheduled half: the run was STOPPED at 00:38 (TaskStop; bwrap `--die-with-parent`, no orphans,
  app port free) and moved to shift 170.
- **B-358 (S3, NEW, FIXED):** with the find bar open, a tab CLICK (mouse) moved the arriving buffer's caret `{1,1}` →
  `{3,7}` onto the bar's next match (and in a long file, its view). Fix: `Search.mark/3` + reducer `{:mark_search, q,
  opts}` (matches + current index as `set/3`, caret untouched); the root's switch branch sends it. Spex 264 red first
  ("moved the caret to {3, 7}"), green after; unit +2 (`mark/3`).
- **B-359 (S3, NEW, FIXED):** bar `foo` in tab 1, tab 2 clicked, Esc there: tab 1 still drew both `foo`s and F3 jumped
  `{1,7}` → `{3,1}` along it. Fix: the switch branch also `:clear_search`es the buffer LEFT (`Quillex.Buffer.dispatch`;
  `{:error, :not_found}` = closed already, e.g. a project result's preview slot). Spex 265 red first, green after.
- **Checked ok:** F3/Enter after a switch; Replace / Replace All BY MOUSE after a switch; Ctrl+N with the bar open
  (`0/0`, then counts the new doc); three project-result clicks with the bar open (no error, carets on the results); after B-359's clear
  of a left buffer, Ctrl+Z / Ctrl+Shift+Z there still act on its typing (no history entry; per-char steps = Q-012).
- **By MOUSE:** tab clicks (both repros, replays), Replace and Replace All buttons, project result rows.
- **Tests:** compile 289/2; unit 855/855; spex `--seed 0` 264 + 263 2/2; 06 + 12 + 188 + 212 + 263 + 264 18/18;
  265 + 264 + 263 + 06 + 12 + 212 + 112 19/19.
- **Checkpoints:** B-358 quillex 16230c0; B-359 quillex f7d93e1; notes: end-of-shift checkpoint.
- **Moved from STATE (older notes):**
  - Perf: `:sys.get_state` copies lose sharing; closures in `qa eval` code are INTERPRETED (time only compiled calls);
    stack samplers read idle (use `b352_trace.exs`); `.ex` and `.txt` differ (syntax highlighting): compare like with like.
  - Pane settings: `qa click 310 137` = ⚙; rows `qa clickables` (`search_pane_view_list` (478,278) sits OVER the editor);
    scope tree = ⚙ then `qa click 362 305`, rows `search_pane_scope_<abs path>` centred x 362 (a click anywhere on a row ticks).
    The ⚙ TOGGLES: a spex opens it only if "Edit the exclude list…" is not drawn (218/219/220 do).

## Shift 20261019-005501
- **kind:** qa
- **Charter / work:** STATE Next 0 = full-run HALF 2 (overdue since shift 169), run in the background 00:55-01:26;
  code reading meanwhile on the find bar × tabs NOT-yets left by shift 20261019-003501. No hands-on (the run held the port).
- **Full run half 2:** 207/211 passed, 1 skipped, 1819 s; red = 60_demo, 82, 89, 94 (all baseline). 41 "Skipped…" and
  246 green this time. Log `qa/.runtime/spex-20261019-005521.log`.
- **Q-091 (NEW):** F3 from a caret the user put on a match's START skips that match (`Search.next/1` = first match strictly
  after the caret, since a visited match also has the caret on its start). Sublime/VS Code find it. Recommendation: tell
  the visited match apart by the stored index. Ready patch + unit test + spex 132 scenario + repro:
  `qa/patches/Q-091-f3-from-caret-on-match.DRAFT.diff` (NOT applied, NOT compiled, NOT replayed by hand).
- **Q-092 (NEW):** with the find bar open, a project-result click marks the pane's query, then the tab switch's
  `:mark_search` replaces it with the bar's: the clicked match is not highlighted. Recommendation: the bar takes the pane's query.
- **Bugs found / fixed:** none (both leads are product calls). **By MOUSE:** nothing (no hands-on).
- **Tests:** no code changed; compile/unit not re-run. **Checkpoints:** notes only (end-of-shift checkpoint).

## Shift 20261019-013501
- **kind:** qa
- **Charter / work:** STATE Next 1: Q-091 replayed by hand, then C-10 find bar × MOUSE-only (pass-2 angle): every bar
  control by click, the bar opened from the Edit menu by click.
- **Q-091:** reproduced, keyboard (click + Left, F3) and mouse (click before the match, F3; click, the bar's → button):
  all three skip the match at the caret. Recorded under Q-091; patch NOT applied (product call).
- **B-360 (S2, FIXED, quillex 607b59f, spex 266):** after Edit ▸ Find / Find & Replace by click, or any menu opened and
  closed over the open bar, the first click on Aa also clicked the document: caret jumped, document took the keyboard,
  `zq` typed into line 3 while the query drew focused. `{:dropdown_closed}` reset the pane overlay to false, wiping the
  bar's rect; now restores it via `pane_overlay/1` (shared with B-275's settings handler). Spex 266 red → green, plus a
  break-test red.
- **B-361 (S4, FIXED, quillex b839dee, unit +1):** undoing Replace All made the FIRST match current (`1/5`, caret on the
  4th); `Search.resync/2` now finds the current match from the cursor when there were none before.
- **By MOUSE:** Edit menu (Find, Find & Replace, Find Next, Undo), Aa, ▸, query/replace field clicks, double-click and
  drag-select in the query, →, ←, Replace, All, ×, counter, View menu. Keys only for typing text, Esc, Ctrl+Z.
- **Tests:** `qa compile` 289/2; unit 856/856; spex 266, 125, 80, 139, 13, 12, 219, 86, 132 all green.
- **Checkpoints:** quillex 607b59f (B-360), b839dee (B-361), f5261b9 (end-of-shift notes).

## Shift 20261019-015501
- **kind:** qa
- **Charter / work:** STATE Next 1: C-12 tabs × KEYBOARD-only (pass 2), then C-10's two NOT-yets (MOUSE), then hostile
  timing on the close prompt (disk changes under it; a mouse drag held through Ctrl+W).
- **C-12 keyboard-only: clean.** Ctrl+W on clean/dirty untitled (Enter → Save As → name by keys → written + closed; Esc in
  that Save As leaves no pending close), dirty read-only (save fails, tab kept, file untouched), Ctrl+P preview, dirty
  `unicode.txt` (bytes exact), a unicode Save As name (exact). Ctrl+W/N/O from the tree, the find bar, the project pane:
  one keyboard owner every time. Prompt by keys = Enter/Esc only (Q-060). **Q-093 (NEW):** Open picker has no type-ahead
  (letters dropped, contrib `file_picker/reducer.ex:74-120`); Ctrl+Shift+T reopens nothing. Recommendation: type-ahead now.
- **C-10 NOT-yets:** `.*` right after a menu (ok, keys stay in the query), right-click in the query (nothing, as in the doc).
- **Disk under the close prompt:** rewritten → Save overwrites; deleted → Save writes back; replaced by a dir → "Save failed:
  that is a folder, not a file", tab kept dirty. All ok.
- **B-362 (S4, FIXED, contrib 28b8fe1 + quillex fbd0b34, spex 267):** mouse down in a tab, Ctrl+W, move: the next tab got a
  selection anchored at the closed tab's line/col. The stable buffer-pane TextField kept `text_drag*`/`scrollbar_drag*`
  across its buffer-switch branch; now cleared there. Spex 267 red ("selected {1,18}..{2,15}") → green; held through Ctrl+P replayed after: ok.
- **By MOUSE:** View ▸ File Navigator, tree row/dir clicks (focus), Edit menu + `.*` toggle, right-clicks (query, doc),
  press/drag/release (raw, B-362). Keys for everything else (keyboard-only charter).
- **Tests:** `qa compile` 0, 289/2; unit 856/856; spex 267 + 236 + 113 3/3, 111 + 119 + 104 4/4.
- **Checkpoints:** quillex fbd0b34 + contrib 28b8fe1 (B-362); quillex 10cf0a9 (end-of-shift notes).

## Shift 20261019-021501
- **kind:** qa
- **Charter / work:** STATE Next 1: B-362's NOT-yet (a SCROLLBAR drag held through Ctrl+W between two long tabs), then
  held drags × edits that shorten the text under the drag (C-12 pass 2, hostile timing).
- **Scrollbar drag through Ctrl+W:** clean (two 400-line files opened by tree double-click; the next tab stays at line 1;
  control: a plain thumb drag scrolls to line 139).
- **B-363 (S4, FIXED, quillex ad95e4a, spex 268 + unit +2):** press on a pasted line, Ctrl+Z (undo the paste), drag on: the
  6-line buffer held `sel={10,10}..{2,5}` and kept that anchor through Shift+arrows. `Reducer.process(_, {:select_range, …})`
  now clamps both ends (`Position.clamp/2`). Spex 268 red first, green after. First write-up said Ctrl+C copied a phantom
  line break: wrong, `qa clip-get` appends its own newline (corrected in the entry; STATE env note). Pre-fix impact checked by
  putting the old code back by a targeted edit: Tab, Shift+Down + Ctrl+X, typing all act on the clamped range, so S4.
- **After the fix, ok:** the clean file shortened ON DISK mid-drag (auto-reload), Ctrl+A + Delete, Ctrl+X mid-drag. Fold
  (Ctrl+Alt+[) under a drag anchored in the block: summary row lit (B-205's rule), not filed. A selected line break draws
  nothing (Shift+Right at a line end; `ab⏎⏎` looks like `ab`): already **Q-089**, sighting added there.
- **By MOUSE:** View ▸ File Navigator, tree row double-clicks, scrollbar thumb drags, raw press/move/release drags in the
  text. Keys for typing, chords under held buttons (Ctrl+W, Ctrl+Z, Ctrl+X, Ctrl+A, Ctrl+Alt+[), Ctrl+P.
- **Tests:** `qa compile` 0, 289/2; unit 858/858; spex 268 + 267 2/2, 111 + 119 + 104 + 20 6/6.
- **Checkpoints:** quillex ad95e4a (B-363); 18ec5e5 (end-of-shift notes).

## Shift 20261019-023501
- **kind:** qa
- **Charter / work:** STATE Next 0: full-run HALF 1 (scheduled shift 174), with code reading during it: CHARTERS pass-2
  spex honesty (i), "asserts a PREVIOUS test or an earlier scenario can satisfy", over 01 04_tab_handling 06 10 12 13 14 16
  18 20 21 (two read-only agents, key claims re-read by hand); then STATE lead "a held drag through a wrap toggle".
- **Full-run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -n 117)`, 02:35-02:55): **206/206 green**, 1143 s.
- **Found (all S4, test only):** **B-365** spex 06 (Ctrl+F-opens / Esc-closes pass on another test's bar; "apple" and
  "Original text" are buffer text), **B-366** spex 10 (`file_nav_visible?` = "mix.exs" substring; spex 19 leaves a mix.exs
  tab), **B-367** spex 14 (Ctrl+N "untitled" from the base tab; Ctrl+W-last `count == 1`), **B-368** spex 16, **B-369**
  spex 20 drag-cut (`rendered != ""`) + 21 reshape (no `wait_for_size`), **B-370** 04 tab-width change never confirmed.
  Clean: 12, 13, 18.
- **B-368 FIXED** (quillex ee32eff): spex 16 asserts the prompt's quoted name, "Unsaved Changes" after Ctrl+W and "Save failed:
  permission denied". Break-test (× click and Ctrl+W commented out by targeted edits): 11/13, red on exactly the two new
  asserts; restored 13/13 ×2.
- **Wrap toggle under a held drag:** unreachable (Word Wrap has no key; the menu needs the held button); the anchor is a source
  `{line, col}` anyway. Noted in C-12.
- **By MOUSE:** nothing by hand this shift (the run held :78); spex 16's fixed scenarios click the tab × and the prompt's Save.
- **Tests:** `qa compile` 0, 289/2; spex half 1 206/206; spex 16 13/13. (No lib change, so no `qa test`.)
- **Checkpoints:** quillex ee32eff (B-368); de9bd1b (end-of-shift notes).

## Shift 20261019-030501
- **kind:** qa
- **Charter / work:** STATE Next 0: full-run HALF 2 (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | tail -n +118)`, in the
  background from 03:05), with spex-file-only work during it: STATE Next 1, the B-365..B-370 spex-honesty drafts.
- **Full-run half 2:** **211/214 +1 skipped**, 1843 s (03:05-03:36); red = 60_demo, 89, 94, all baseline (82 green this time): no new failure
- **B-365 written for spex 06, UNVERIFIED** (no time to run it after the full run: 06 put back to the checkpointed version,
  the fix kept in scratch): close-first given for
  "Ctrl+F opens" and "Can type search query" (Ctrl+F then Esc: Esc in the DOCUMENT never closes the bar, root scene
  `route_input` :608 only clears the selection), `wait_for_bar_drawn/1` after the Esc scenario's Ctrl+F, the query as one
  whole drawn text + the bar's `n/3` count, exact `["Original text"]`. Fixed + broken (4 × `# BREAKn`) copies in
  `qa/.runtime/scratch/06_find_spex.B-365.{fixed,broken}.exs` for a one-run break-test.
- **Drafted, not applied:** B-367 (spex 14 whole file in scratch: the Ctrl+W-last scenario's title was stale, B-091 swaps
  in a fresh `untitled`), B-369 (spex 20 drag-cut in scratch: frame-relative drag, selection checked, exact cut). B-366:
  oracle note (drawn caret x; a whole-text "mix.exs" does not separate tree from tab).
- **New lead (code read, not reproduced):** UTF-8 BOM files never tried; Home / Ctrl+Home / a fresh open put the caret at
  column 1, BEFORE the U+FEFF, so typing there writes ahead of the BOM (CHARTERS C-13 LEAD, STATE Next 2).
- **By MOUSE:** nothing by hand (the run held :78).
- **Tests:** no lib change; no `qa compile`/`test` (the run shared `_build`). Spex: half 2 above.
- **Checkpoints:** none for a fix (no fix landed); one end-of-shift notes checkpoint "20261019-030501: …" (refs/qa/latest).

## Shift 20261019-034501
- **kind:** qa
- **Charter / work:** STATE Next 0-2: finish last shift's spex-honesty drafts (B-365, B-367, B-369), then the C-13 BOM lead.
- **B-365 FIXED** (quillex 3d83307): spex 06's scratch fix applied unchanged; 11/11; the 4-gesture broken copy red on exactly
  those 4 blocks (one showed `["Original textsearch"]`, the leak the old refute missed); restored, 11/11.
- **B-367 FIXED** (quillex a282c1b): the draft went red on itself: Ctrl+W on a CLEAN UNTITLED last buffer is a deliberate
  no-op (root scene `closing_last_buffer?/2`), so the given now opens a clean file (`FileOpener`) and closes the rest. 5/5;
  break (Ctrl+N swapped for opening a named file; last Ctrl+W dropped) red on both new asserts; restored, 5/5.
- **B-369 spex 20 half FIXED** (quillex 854ad05): column maths checked by hand first (`qa drag 600 51 150 51` → {1,11}→{1,7},
  Ctrl+X → `abcdef`); stale best-effort comment/title dropped; `assert pat = expr, msg` → `assert match?(…)` (the 2-arity
  form is a plain match: message never shown). 2/2; two break runs red with their own messages; restored, 2/2. Spex 21 open.
- **NEW B-371** (S2, blocked on **Q-094**): a UTF-8 BOM file opens with the caret before U+FEFF; typing at once (or after
  Ctrl+Home) saves `X` + `EF BB BF` + `hello` (BOM lost, stray U+FEFF mid-line); Ctrl+Shift+Right + Ctrl+C copies the BOM.
  Q-094 recommends Q-004's shape (strip on load, write back on save).
- **NEW B-372** (S3, contrib, open): project pane match band slides one cell right per zero-width char before the match
  (U+FEFF and U+200B); root cause `search_pane/renderizer.ex:1161` (grapheme offset × fixed 0.6·font_size cell); draft in BUGS.
  Project Replace All on the BOM file kept the BOM bytes: correct.
  Ready diff (not applied) `qa/.runtime/scratch/B-372_renderizer.diff` + a spex oracle plan in the entry.
- **By MOUSE:** opened bom.txt by double-clicking the picker row; drag-select for B-369's maths; Replace in Project entirely
  by mouse (Edit menu, query box, replace box, All, confirm). Keyboard: Ctrl+Home/Right/Ctrl+Shift+Right/Ctrl+C/Ctrl+F.
- **Tests:** `qa compile` 0, 289/2; `qa test` 858/858; spex 06 11/11, 14 5/5, 20 2/2 (+ break runs). No lib change.
- **Checkpoints:** quillex 3d83307 (B-365), a282c1b (B-367), 854ad05 (B-369 spex 20); end-of-shift notes checkpoint.

## Shift 20261019-040501
- **kind:** qa
- **Charter / work:** STATE Next 0-1: B-372 (C-13 unicode lead, contrib), then the last three spex-honesty (i) items B-369 (21),
  B-366, B-370.
- **B-372 FIXED** (contrib 4b8b60d, quillex 2c108b9): the ready diff applied unchanged (band x/width in CELLS: graphemes minus
  U+200B/200C/200D/2060/FEFF-only ones). Test first: contrib `search_pane_match_band_test.exs` (renders the pane, reads the
  band rect + row text x off the graph) RED 2/3 (one cell late per zero-width char), green after. Spex 269 (BOM + 2×U+200B
  file, Ctrl+Shift+F; new `ScriptInspector.extract_text_rects/0`) break-tested: old lines → red "starts at 64.8, but the token
  is drawn at 54.6". Replayed by MOUSE (Edit ▸ Replace in Project, query box): `zqxtok` + `…dth​spaces` bands exact.
- **B-369 FIXED** (21 half, quillex 070eed1), **B-366 FIXED** (588f024), **B-370 FIXED** (ad93cb5, scenarios 1 + 3; 2 + 4 noted
  as undistinguishable by a drawn line). Oracle: `SemanticHelpers.get_buffer_frame/0` (x moves with sidebars, frame fits the
  viewport after a reshape). Each break-tested by commenting out the gesture: red with its own message, restored, green.
- **By MOUSE:** B-372 repro and replay (menu, query box); View menu by click for the Tab Stops inspection. Keyboard: typing.
- **Probe (C-13 NOT-yet, keyboard):** Ctrl+F on a U+200B/BOM file: the in-document bands are exact and the match carets land
  on the right grapheme columns ({1,12}, {2,8}); no bug. (The picker remembers its last directory, `code/`: `qa type` of a
  name there + Enter opens nothing, as expected: Backspace goes up.)
- **Tests:** `qa compile` 0, 289/2 (no new boundary use); `qa test` 858/858; contrib band test 3/3 (+ semantic_id 4/4);
  spex 269 + 215 + 110 3/3, 21 + 20 4/4, 10 4/4, 19 + 10 9/9, 04 6/6 (all `qa spex`, break runs on top).
- **Checkpoints:** contrib 4b8b60d + quillex 2c108b9 (B-372), quillex 070eed1 (B-369), 588f024 (B-366), ad93cb5 (B-370).

## Shift 20261019-042501
- **kind:** qa
- **Charter / work:** STATE Next 0 (full spex HALF 1, due) with code reading meanwhile, then the C-13 lead "Ctrl+F after
  Ctrl+Shift+Right left caret {1,2} with sel {1,1}..{1,7}".
- **Full-run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -n 117)`, 04:25-04:44): **206/206 green**, 1143 s.
- **NEW B-373** (S2, quillex) **FIXED**: not unicode. Every find jump (`Search.move_to/2`: typing in the bar, Enter/F3,
  Shift+F3, Replace, a project-pane result) moved the caret and kept the old selection, so after Esc the next key replaced
  text on another line, out of view. Fix: drop the selection unless it spans exactly the match (the seeded Ctrl+F case).
  Unit tests (2, break-tested 47/48 → 48/48) + spex 270 (keyboard + MOUSE scenarios), red first on the old code.
- **By MOUSE:** spex 270 scenario 2 and the replay: double-click a word, Edit ▸ Find by click, type, Esc, type.
  Keyboard: Ctrl+Home, Ctrl+Shift+Right, Ctrl+F, typing, Esc.
- **Tests:** `qa compile` 0, 289/2; `qa test` 860/860; spex 270 + 66 + 06 13/13 (after); 270 red twice before (1st = my setup
  expected {1,6}; Ctrl+Shift+Right selects `hello ` to {1,7}).
- **Checkpoints:** quillex 0da6fe5 (B-373); end-of-shift notes checkpoint.

## Shift 20261019-045501
- **kind:** qa
- **Charter / work:** STATE Next 2 (full spex HALF 2, due ~shift 179) with code reading meanwhile: Next 1 (B-373's
  neighbours) and Next 0 (C-13 BOM Save As, B-372's S4 clip lead). No app all shift: the run held it.
- **Full-run half 2** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | tail -n +118)`, 04:55-05:27): **212/216 +1 skipped**, 1885 s; red = baseline 60_demo, 89, 94 + 82 (on the
  known-flaky list, Esc timing; not rerun alone: no time). No new failure.
- **NEW B-374** (S3, quillex, **triage**: code read, NOT reproduced): Replace of the last match, Replace All with none
  left, and the project pane's replace into an open buffer (`replace_matches/4` → `resync/2`) keep the selection they
  rewrote (`foo` selected, → `x`: `x b` selected, the next key deletes ` b`) and an unclamped caret. Ready patch
  `qa/patches/B-374_search_replace_drops_selection.diff` (search.ex `drop_rewritten_selection/1` + 3 unit tests,
  `patch --dry-run` clean) and spex draft `qa/patches/271_replace_drops_a_rewritten_selection_spex.exs.DRAFT` (keyboard
  Replace on a ONE-`foo` buffer: with a second `foo` B-373 already drops it; MOUSE double-click + All click).
- **Code read, no bug:** File ▸ Reload from Disk's `revert_to_disk` does not clamp the caret, but both callers send
  `{:set_cursor, {1,1}}` after it. Read-only gate's `mutating_action?/1` misses `{:replace, _}`/`{:replace_all, _}`
  (2-tuples in the 3-tuple clause): unreachable, nothing sets `read_only?: true` (noted in B-374). BOM Save As: no BOM
  code in lib/ → folds into Q-094. Seeded-selection caret at the START (Shift+Right collapses it): S4, noted in C-10.
- **By MOUSE:** nothing (no app). **Tests:** no lib/test change; compile/test not run (shared `_build` during the run).
- **Checkpoints:** quillex 85bbbe7 (notes, qa/ only; contrib unchanged at 4b8b60d).

## Shift 20261019-053501
- **kind:** qa
- **Charter / work:** STATE Next 0 (B-374: reproduce, apply the ready patch + spex draft, red first), then B-373's
  leftovers (project-pane routes by hand), which turned up B-375.
- **B-374** (S3, quillex) **REPRODUCED + FIXED**: keyboard (Shift+Right ×3, Ctrl+H, Tab, x, Enter on a ONE-`foo`
  buffer: `x b` stayed selected, highlight drawn; Esc, Q → `Qar`), MOUSE (dclick, Ctrl+H, click All → `Qar`), and the
  project pane by MOUSE (Edit ▸ Replace in Project, All, confirm). The patch applied unchanged; unit 3 + spex 271 red
  first (spex sc.1; sc.2's red by the hand mouse repro), green after. NB the entry's 2-`foo` repro did not show it.
- **NEW B-375** (S3, quillex) **FIXED**: Ctrl+F / Edit ▸ Find over a left-to-right selection moved its caret to the
  start (Esc, Shift+Right → `f`), and on `foo bar foo` skipped the selected word for the next one. `set/3` + `previous/1`
  now search from the selection's start, `next/1` from its end, a kept selection keeps its caret, Replace leaves the
  caret after its text. Unit 4 + spex 272 (keyboard + MOUSE Edit ▸ Find) red on the old logic (targeted edit; the
  mouse scenario via a temp copy, deleted), green after. Spex 271's asserts loosened to "nothing deleted".
- **Checked ok:** undo/redo across a Replace (selection back / gone); a project-pane result click into a buffer with a
  selection elsewhere (B-373, by MOUSE); dclick + Edit ▸ Find unchanged (Q-054 caret at start). Open picker: no
  type-to-filter (not a bug; `show_file_picker` doesn't track it).
- **By MOUSE:** dclick word selection, Replace All button, Edit ▸ Find, Edit ▸ Replace in Project + All + confirm,
  picker double-click, project result row click. Keyboard: the rest.
- **Tests:** compile 0, 289/2; unit 867/867 (+7); spex 271/272/270/06/87/86/130 green; 12 "Escape Closes Replace Bar"
  red once in a batch (known WATCH flake), 3/3 alone.
- **Checkpoints:** quillex 239c121 (B-374), 4aa2506 (B-375); notes 35338c6. Contrib unchanged (4b8b60d).

## Shift 20261019-060501
- **kind:** qa
- **Charter / work:** pass 2 on C-10, a regression sweep of the caret rules B-373/374/375 changed (keyboard + MOUSE);
  then C-13's B-372 S4 clip lead, which became B-376.
- **Caret rules:** ok by keys: a backward (Shift+Left) selection, Ctrl+F, Esc, Shift+Left extends; Ctrl+H on a selected
  word, Tab, Enter replaces it and moves to the next match; a double-clicked word + Ctrl+F + Shift+Enter / Enter step
  from the selection's edges. By MOUSE: the bar's → / ← after a document click still click the document under them
  (caret to line 2's end, ← sticks on one match, Enter then types a newline into the document) = **B-136** (blocked
  Q-040; re-sighting + the stale "unused by any host" note added to its entry). Nothing new filed there.
- **NEW B-376** (S4, contrib+quillex) **FIXED**: a project-pane row with zero-width characters was clipped early
  (`1  … zqclip tail wor…` against `2  ab zqclip tail words to fill…` for the same visible text). Two causes: contrib's
  `clip/3,4`, `clip_left/3`, `fit_match/3` and Quillex's `excerpt/2` all measured in graphemes. Both now count cells.
  Contrib unit + quillex unit red first, then green; spex 269 sc.2 (new) red with either half missing (each break-tested), green with both.
  Wide CJK in a pane row: one cell per box, band aligned: fine.
- **By MOUSE:** double-click word selection; the find bar's → / ← buttons; the project pane by keys (Ctrl+Shift+F).
- **Tests:** compile 0, 289/2; unit 868/868 (+1); contrib search_pane tests 8/8 (+1); spex 269, 215, 93 green.
- **Checkpoints:** quillex 4f8a4cc + contrib 19c1e7d (B-376).

## Shift 20261019-062501
- **kind:** qa
- **Charter / work:** STATE Next 1: **full-run half 1** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | head -n 117)`,
  06:25-06:45): **206/206 green**, 1147 s, no new failures. Code read while it ran (C-08 clipboard paths: clean; C-05 tree
  × scale): the tree's rows are pane-wide from the content's left edge → lead reproduced after the run.
- **NEW B-377** (S2, contrib) **FIXED**: wheel the tree sideways (a long name) and no row takes a click; past a pane
  width none at all. Band + click rect now span `max(frame.w, content_width)`. Spex 273 red first (right reason), green.
- **By MOUSE:** View ▸ File Navigator, sideways wheel, row clicks (repro + replay). Keyboard: Esc only.
- **Tests:** compile 0, 289/2; unit 868/868; spex 27 + 170 + 224 + 273 6/6 green.
- **NEW B-378** (S3, contrib, open): right-click ▸ Rename on the tree scrolled sideways draws the box off-screen (typed
  blind; Esc cancels, nothing renamed). By MOUSE. Cause + fix idea in the entry; STATE item 0.
- **Checkpoints:** quillex c929bc5 + contrib ccad5cd (B-377); notes cb9f38e + the final one.

## Shift 20261019-065501
- **kind:** qa
- **Charter / work:** STATE Next 1: **full-run half 2** (`qa spex $(ls test/spex/quillex/*_spex.exs | sort | tail -n +118)`,
  06:55-07:28): **213/219 +1 skipped**, 1900 s; red = 246 (WATCH, 2nd half-2 sighting: re-run alone next), 41 "Skipped…"
  (B-289), baseline 60_demo, 82, 89, 94: no new failure. Code read while it ran (no compile/test: shared `_build`).
- **B-378** (S3, contrib, open): fix DRAFTED, not applied: `qa/patches/B-378-rename-box-in-view.DRAFT.diff` (new pure
  `Reducer.show_rename_label/2` piped after `start_rename` in the Rename handler: brings the label in to where a
  top-level name sits when it is off the pane or past half of it; semantic rows re-registered when the scroll moved;
  `rename_box_width/2` measured to the SHOWN right edge). Unit draft `B-378-unit-test.DRAFT.exs` (3), spex draft
  `274_tree_rename_box_after_sideways_scroll_spex.DRAFT.exs` (MOUSE: View ▸ File Navigator, wheel, right-click ▸ Rename).
- **Code read, nothing new:** C-08 × unicode paste paths (multi-line paste splits CRLF/LF as load does; a lone CR stays,
  as on load); Edit ▸ Paste into a focused field = B-157 (Q-047); tab labels are mono (B-316 covers emoji).
- **By MOUSE:** nothing driven (the run held the app).
- **Tests:** no lib change; no compile/test. Checkpoints: notes only (final one).

## Shift 20261019-073501
- **kind:** qa
- **Charter / work:** STATE Next 0: **B-378** (S3, contrib) FIXED from shift 065501's draft: unit (3) + spex 274 written
  first and RED on the old code (`show_rename_label/2` undefined; "the rename box starts at x -1290.0"), patch applied
  as is, green. Then **C-08 pass 2 × unicode by MOUSE** (Edit menu Paste/Copy/Cut/Undo, drag-select, find bar + Replace
  All button, tree right-click ▸ Rename + Ctrl+V, File ▸ Save As + Save button, Edit ▸ Find in Project): all exact by
  grapheme on buffer AND disk; spex 246 re-run alone 1/1 (STATE ask).
- **NEW B-379** (S4, contrib) FIXED, then found to DUPLICATE open **B-316** (now fixed by it): tabs sized + cut by
  graphemes, the driver draws a box per codepoint with width → label into the ×. New `ScenicWidgets.DisplayText.cells/1`
  (measured: family 3 boxes, 👍🏽/flag 2, U+FE0F 1, ZWJ + U+0301 0). Spex 275 (first draft VACUOUS: both tabs hit the
  200 px cap; fixed with shorter names, then red with the old line put back) + contrib unit test.
- **NEW B-380** (S3, contrib) FIXED: project pane band 2 cells short over `👨‍👩‍👧 tail` (pane `cells/1` = graphemes);
  now `DisplayText.cells/1`. Spex 269 sc.3 (red with the old `cells/1` put back) + 2 contrib unit tests.
- **Lesson:** grep the BUGS index for the AREA ("tab", "emoji") before filing: B-379 cost an index check, not a fix.
- **By MOUSE:** everything above except Ctrl+V / Ctrl+A in fields, Left/Shift+Left in the rename box, Esc, Enter.
- **Tests:** compile 0, 289/2; unit 871/871 (then 870/871: WATCH external_file_sync ":75", 15/15 alone); contrib
  tab_bar + band + display_text 15/15; spex 274 + 170 + 171 + 273 + 27 7/7, 275 + 229, 269 (3 sc.), 246: green.
- **Checkpoints:** B-378 quillex 9740bd4 + contrib 3636150; B-379 quillex 3991ef5 + contrib 7c99134; B-380 quillex
  8654183 + contrib 722bc55; notes: the final one.
