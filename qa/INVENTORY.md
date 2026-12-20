# Quillex exploratory-QA inventory

Two parts, built 2026-10-15 by reading the code (nothing was run):

- **§1–§11, the app:** shell and layout, the whole keymap, the menubar, buffers
  and tabs, the file tree, search, clipboard, settings, the data-loss surface,
  the spex coverage map, and §11's ranked suspicions.
- **§T1–§T10, text editing:** every text field, keystroke routing, caret and
  selection, editing, undo, mouse, clipboard in fields, the text model,
  rendering, and §T10's ranked suspicions. Suspicions there carry ids like
  `[T4-S1]` (section, severity).

Every suspicion is UNVERIFIED until reproduced with `qa`. Grep for the area
you are chartering; don't read this whole. Update it when the code turns out
to differ.

<!-- Built 2026-10-15 by reading the code (nothing was run). file:line references are
     against the qa/loop worktree at origin/main 4231a48 (quillex-qa/quillex) and will drift.
     `contrib/...` paths are the sibling checkout quillex-qa/scenic-widget-contrib at bc4dc33,
     the revision mix.exs pins. Every "suspicion" is UNVERIFIED: reproduce it with qa/bin/qa
     before filing it in BUGS.md.
     Scope: the APP layer. Text editing inside contrib's TextField and lib/buffers/ is
     inventoried separately; it appears here only where an app-level control depends on it.
     Shifts: grep this file for the area you are chartering; don't read it whole. -->

# Quillex 1.0.0 — app-layer QA inventory

Severity tags used in suspicions: **S1** data loss / silent corruption, **S2** crash, hang,
wrong-target action, or a lie about what happened, **S3** broken feature / misleading UI,
**S4** cosmetic.

QA-environment facts that change behaviour (from `qa/bin/qa`, `qa/lib/qa_driver.exs`):
the QA app runs with `MIX_ENV=test` (window forced to 2000×1200, title "Quillex (test)"),
`XDG_CONFIG_HOME=/tmp/quillex_qa/config`, cwd = the fixture tree `/tmp/quillex_qa/files`,
and `qa up` switches the clipboard from the test file to real `xclip` on the QA display
(`qa/lib/qa_driver.exs:342-345`). `rg` is not installed on this host, so project search runs
the **Elixir** backend unless the sandbox PATH adds ripgrep.

---

## 1. App shell, launch and layout

### Boot

| Step | Where | What it does |
|---|---|---|
| Mode | `lib/app.ex:43-48` | `:runtime_mode` `:standalone` (default) or `:headless`; anything else raises. |
| cwd adoption | `lib/app.ex:36`, `lib/utils/cli.ex:41-53` | Standalone only: `File.cd!` to `QLX_TARGET` if it is a dir, else `QLX_CWD`. Neither set (iex/mix/QA) → no-op. |
| Children | `lib/app.ex:51-62` | PerfMonitor, RadixCache.Supervisor (ViewStore, PaneStore, search TaskSupervisor, ProjectSearchStore, HighlightStore — `lib/gui/radix_cache/supervisor.ex:31-41`, one_for_one), Buffers.TopSupervisor, ExternalFileSync, NavigatorTreeSync, Lifecycle.Coordinator, Quillex.CLI, Scenic. |
| ViewStore init | `lib/gui/radix_cache/view_store.ex:222-244` | Seeds `file_nav_path: File.cwd!()`, platform primary modifier, then merges `settings.json` (§8) and pushes the modifier to contrib. |
| CLI target | `lib/utils/cli.ex:63-79` | Dir → `ViewStore.open_file_nav()`. File → `{:ok, _} = FileAPI.open(path)` (hard match — see suspicion). Runs before Scenic, so the buffer exists when RootScene inits. |
| RootScene init | `lib/gui/scenes/root/qlx_root_scene.ex:54-119` | If no buffers, creates one (`default_buffer_mode` read at :62 but ignored — §2). Renders, registers as `Quillex.RootScene`, subscribes to `:radix_buffers`, `:radix_view`, `:radix_project_search`, requests `[:viewport, :cursor_pos, :cursor_scroll, :cursor_button, :key]`. |
| Window | `lib/app.ex:73-117` | Title "Quillex (test)" under test else "Quillex"; size `{2000,1200}` under test, else `:test_window_size` config or `{1680,1005}`; resizeable; native close → `Coordinator.request_close` (`lib/app.ex:97,105-108`). |
| `bin/qlx` | `bin/qlx` | Absolutises the path arg (dir must exist), exports `QLX_CWD`/`QLX_TARGET`; default runs the prod release detached, log rewritten each launch at `${XDG_STATE_HOME:-~/.local/state}/quillex/qlx.log`; `MIX_ENV=dev` runs from source and refuses if port 9997 is taken; `--rebuild` = `mix deps.get` + `mix release --overwrite`. |

### Layout regions (top to bottom, all chrome sizes are `× chrome_zoom/100`)

| Region | Where | Notes |
|---|---|---|
| Top bar 35px | `lib/gui/scenes/root/qlx_root_scene_renderizer.ex:52-53, 782-818` | TabBar (width = window − 140z − 170z, `:791`), CursorPosLabel "Ln, Col" 170z (click → Go to Line, `qlx_root_scene.ex:1806`), IconMenu 140z (File/Edit/View/Help). Invisible root-owned `:tab_strip_hit` rect over the tabs for right-click (`renderizer.ex:820-837`). |
| Side pane slot | `renderizer.ex:78-86, 480-537, 631-654` | Either the project-search pane (wins while open) or the file navigator; both use `file_nav_width` (160..800, default 250; search pane widens to ≥360, `view_store.ex:346-351`). Nav has a 27z project-path header (`renderizer.ex:539-541`). |
| Divider bubble | `renderizer.ex:691-731`; drag `qlx_root_scene.ex:560-596, 619-657, 692-712` | Hit area 32×52 at 90% of content height. Drag below x=110 hides the nav ("File navigator hidden"); width committed to ViewStore on release. |
| Editor pane | `renderizer.ex:1377-1455` | The single store-backed TextField (`:buffer_pane`), a view over PaneStore; never recreated on buffer switch. |
| Find bar | `renderizer.ex:58-74, 411-454` | Floats top-right, 480z wide, one or two rows; does not move the pane. |
| Status strip 24z | `renderizer.ex:88-101, 739-776` | Carved from the bottom of the content area while `status_message != nil`. |
| Overlays | `qlx_root_scene.ex` | ConfirmDialog/PopupModal/FilePicker components; scene-drawn Go to Line (:1843), Search Filename (:2160), tab context menu (:2381). |

Full z-order rebuild (deletes/recreates status strip, resize handle, **search bar**, cursor label, icon menu) happens when `needs_buffer_pane_recreation?` is true: side pane opens/closes, status strip appears/disappears, chrome zoom changes (`renderizer.ex:1345-1374`, branch at `:106-168`). The pane itself is recreated only on side-pane open/close (`:150-157`). Tab bar and side nav are updated in place.

### Resize, zoom, text size, themes

- Reshape bursts coalesced to one render per 16ms (`lib/gui/resize_scheduler.ex`, `qlx_root_scene.ex:510-556`). `qa resize W H` uses `test/support/test_helpers/viewport_resizer.ex`, which reshapes the viewport, not the OS window.
- Chrome zoom 50..400 (`view_store.ex:197-201`): Ctrl+=/Ctrl+-/Ctrl+0 (`qlx_root_scene.ex:371-388`, ±10, clamped), View → Zoom stepper (typed numbers accepted). Scales chrome only.
- Text size 12..72 (`view_store.ex:179-184`): View → Text Size slider only, no shortcut.
- Themes (`lib/gui/palette.ex:37-44`): Alchemical Wedding Dark (default)/Light, Solarized Dark/Light, High Contrast, Typewriter. One palette drives editor + chrome; applied in place (`renderizer.ex:296-324`).

### Status messages

`ViewStore.show_status(msg, :info|:warning|:error)` and `show_action_feedback(msg)` (suppressed when View → Action Feedback is off) — `view_store.ex:203-212, 396-424`. One message at a time, replaced by the next, cleared after 8s by a ref-stamped timer. Raisers: ExternalFileSync (`lib/utils/external_file_sync.ex:150,164,171,184`), clipboard failures and copy/cut/paste/undo/redo feedback (`lib/buffers/buf_proc/buffer_process.ex:146,155,172,201-202,218`), project replace (`project_search_store.ex:555`), Verify/Reload (`qlx_root_scene.ex:1090-1173`), Go to Line "Line N" (:1991, :2002), open failures (:2148, :3596, :4190), nav move/rename/delete (:2777-2801, :3026-3032), save failure (:3311), Save Settings (:2957), nav collapse (:635). **Successful Save and Save As raise nothing.**

### Quit

Native close → `Coordinator.request_close` (`lib/utils/coordinator.ex:29-41`): no unsaved buffers → `System.stop(0)`; otherwise RootScene shows "Unsaved Changes" listing dirty and deleted-on-disk buffers with [Quit Without Saving] [Cancel] (`qlx_root_scene.ex:1387-1412`). There is no Save option, no Quit menu item and no quit shortcut.

### Suspicions — §1

- **S2** Negative frame sizes crash RootScene. `Widgex` splits never clamp (`contrib/lib/widgex/utils/frame_utils.ex:22-42, 78-89`; `contrib/lib/widgex/structs/dimensions.ex:14` requires w,h ≥ 0). Inputs: window narrower than (140+170)×zoom (`renderizer.ex:791`) — e.g. Ctrl+= ×30 to 400% on a window under ~1240px, or `qa resize 300 800` at 100%; window narrower than the open side pane (`renderizer.ex:82`, search pane ≥360px); content shorter than the 24z status strip while a toast shows (`:93-96`). Expect FunctionClauseError in RootScene; watch whether it recovers or crash-loops (a settings.json with `"chrome_zoom": 400` makes it boot-time).
- **S2 → B-330 FIXED (shift 20261018-154501: status message, boot goes on; FIFO hang NOT fixed)** `qlx <file>` where the file is binary/invalid UTF-8/unreadable: `{:ok, _info} = FileAPI.open(path)` (`lib/utils/cli.ex:76`) raises inside a supervised `start_link`, so the application fails to boot and only `qlx.log` says why. `qlx /dev/zero` or a FIFO hangs boot (`lib/utils/text_file.ex:12-16` reads the whole file). **Code read shift 20261018-160501: NOT a hang** — `FileAPI.open` → `TextFile.read` refuses `:device`/`:other` via `readable_kind/1` (B-105) before reading; not driven.
- **S3** Page Up/Down page size uses a fixed 24px line and the unscaled 35px top bar (`qlx_root_scene.ex:14, 839-844`): at text size 72 a page jump is ~3 screens; at 12 it is half a screen.
- **S3** Root hit-tests use unscaled constants (`qlx_root_scene.ex:7, 18-19` used at :724, :737, :798, :821): at chrome zoom ≠100 the divider bubble, icon-menu hover relay and "below the top bar" checks are offset from what is drawn.
- **S4** The outside-click logic in `handle_regular_left_press` (`qlx_root_scene.ex:714-757`) probably never runs for ordinary clicks: per the comments at `qlx_root_scene.ex:2347-2349` and `renderizer.ex:820-827`, requested `:cursor_button` never reaches the root scene, only clicks on root-owned hit rects (tab strip, divider bubble). Verify before relying on it.
- **S3** Quit prompt with many unsaved buffers: the message lists every name (`qlx_root_scene.ex:1388`); a long list may push the buttons off-window (keyboard d/Esc still work, §2).

---

## 2. The whole keymap

Every keystroke goes to: RootScene (requested `:key`, normalised by `Quillex.Shortcuts.normalize`, `qlx_root_scene.ex:126-129`), the editor TextField (requested `:key`, captures `:codepoint` while focused), SearchBar and SearchPane (request `:key` **globally, regardless of focus**), SideNav (requests `:key`, gated on its focus flag except while renaming), IconMenu (requests `:key`, captures `[:key,:codepoint]` while a dropdown is open). A capture (Go to Line, Search Filename, tab context menu, ConfirmDialog, PopupModal, open-mode FilePicker, SideNav rename, open IconMenu dropdown) takes keys away from everyone else.

Primary modifier: `:ctrl` everywhere, `:meta` (⌘) by default on macOS (`lib/utils/shortcuts.ex:75-80`); View → Command Key changes it, saved by Save Settings. With `:meta`, a real Ctrl press is stripped (`contrib/lib/utils/primary_modifier.ex:57-64`). Menus print `Mod` as Ctrl or Cmd (`shortcuts.ex:130-152`).

Buffer modes: none. `default_buffer_mode` (`config/test.exs:15`) is read at `qlx_root_scene.ex:62` and passed as `%{mode: mode}`, but `BufState` has no mode field; Ctrl+N (`qlx_root_scene_reducer.ex:8`) does not pass it at all. Quillex is modeless (notepad-style).

### Global (RootScene), fire whatever pane has focus unless captured

| Key | Where | Action | Gate |
|---|---|---|---|
| Ctrl+N | `qlx_root_scene.ex:331-333` | New buffer | exact mods `[:ctrl]` |
| Ctrl+O | `:337-339` | File picker (open mode) | exact `[:ctrl]` |
| Ctrl+P | `:343-345` | Search Filename popup | exact `[:ctrl]` |
| Ctrl+W | `:350-352` | Close active buffer (prompts if unsaved) | exact `[:ctrl]` |
| Ctrl+Shift+F / Ctrl+Shift+H | `:362-369` | Open project-search pane, focus query / replacement | shift + ctrl/meta/super |
| Ctrl+= / Ctrl+keypad+ / Ctrl+- / Ctrl+0 | `:371-388` | Chrome zoom ±10 / reset | any of ctrl/meta/super |
| Ctrl+D | `:395-397` → `:846-865` | Delete line (sync call) | blocked by overlays only, **not by keyboard owner** |
| Ctrl+Alt+[ / Ctrl+Alt+] | `:402-420` | Toggle fold at cursor / unfold all | `keyboard_overlay_open?` |
| Ctrl+Home / Ctrl+End | `:425-434` | Doc start/end (also hits TextField Home/End, see conflicts) | overlays only |
| Ctrl+Shift+Home / Ctrl+Shift+End | `:439-455` | Select to doc start/end | overlays only |
| PageUp / PageDown (any mods) | `:461-471` | Move cursor ± page (fixed 24px lines) | overlays only |
| Escape | `:487-493`, predicate `:893-897` | Clear selection, only if keyboard owner is the buffer, no project pane, no overlay | |
| Right-click on a tab | `:308-327` | Tab context menu | not while an overlay is open |

### Editor TextField (only while the editor pane is focused and no overlay flag is set; `contrib/lib/components/text_field/text_field.ex:390-401`)

`contrib/lib/components/text_field/reducer.ex`: printable codepoints except command-modified (`:721-728`, AltGr = ctrl+alt is swallowed, known gap `:716-720`); Enter newline with any mods (`:731-744`, auto-indent toggle); Tab inserts `\t` (`:756-759`); Shift+Tab unindent (`:747-753`); Backspace / Ctrl+Backspace (`:762-765`); Delete / Ctrl+Delete (`:768-771`); arrows ± Shift/Ctrl (`:774-812`); Home/End ± Shift (`:825-841`, any other mods too); Ctrl+A (`:844`); Ctrl+C/X/V (`:853-866`); Ctrl+Z (`:869`); Ctrl+Shift+Z (`:873-876`); Ctrl+S → `:save_requested` (`:879`, root `qlx_root_scene.ex:1788-1791`); Ctrl+F (`:884`, root :1794); Ctrl+H (`:889`, root :1799); Ctrl+G (`:899`, root :1804); F3 with **no** mods (`:904`). Mouse: gutter left-click toggles a fold, gutter right-click opens the fold-level menu (`text_field.ex:302-382`).

### Find bar (SearchBar; hears every key whether or not it is focused — `contrib/lib/components/search_bar/search_bar.ex:110, 196-269`)

Esc → close (`:206`); Shift+Enter → previous match (`:213`); Ctrl+H → replace row + focus it (`:222`); Ctrl+Z / Ctrl+Shift+Z / Ctrl+Y → document undo/redo via root (`:232-251` → `qlx_root_scene.ex:1265-1269`); Ctrl+F → refocus query field (`:254`). Field events: Enter in query = next match, Enter in replacement = **replace one** (`:290-300`); Tab swaps fields in replace mode (`:307-315`).

### Project-search pane (SearchPane; hears every key — `contrib/lib/components/search_pane/search_pane.ex:95, 190-322`)

Esc → close the settings panel if open, else close the pane (`:290-299`); Enter in the replacement field → **Replace All** dialog (`:335-343`); Enter in the query → nothing; Tab cycles fields when the replacement row is open (`:355-366`). Fields are direct-mode TextFields (selection, clipboard).

### File navigator (SideNav, only when focused — `contrib/lib/components/side_nav/side_nav.ex:897-980`)

Up/Down/Left/Right/Home/End navigate/expand; Enter opens a file (`:917-943`); Esc cancels a drag or clears (`:953-980`). No Delete, F2, or new-file keys: rename/delete are right-click only (§5). While renaming: Enter commit, Esc cancel, Backspace/Delete/←/→/Home/End/typing edit the name (`:806-895`).

### Modal prompts

| Prompt | Keys | Where |
|---|---|---|
| Go to Line (captures key/codepoint/click) | digits (row + keypad), Backspace, Enter/KP-Enter, Esc; clicks First / End of file / Go / × / outside | `qlx_root_scene.ex:139-198, 1817-2006` |
| Search Filename (captures) | codepoints append, Backspace, Up/Down, Enter/KP-Enter, Esc; click row / × / outside | `:204-263, 2023-2286` |
| Tab context menu (captures) | Esc closes, every other key swallowed; left-click item/outside; right-click moves | `:276-327, 2295-2558` |
| ConfirmDialog (captures key+codepoint) | **`s` = :save if present, `d` = :discard, Esc = cancel; any modifiers; Enter does nothing** | `contrib/lib/components/confirm_dialog/confirm_dialog.ex:195-228` |
| PopupModal (About, Keyboard Shortcuts) | Enter/Esc dismiss | `contrib/lib/components/popup_modal/popup_modal.ex:79-80` |
| FilePicker open mode (captures) | Up/Down, Enter (enter dir / open file), Backspace (parent), Esc | `contrib/lib/components/file_picker/reducer.ex:74-98` |
| FilePicker save mode (**does not capture**) | keys go to the filename TextField: Enter = Save, Esc = cancel; arrows do not move the list | `contrib/lib/components/file_picker/file_picker.ex:81-95, 173-189` |
| IconMenu dropdown open (captures) | Esc closes; typing into the Zoom box; no arrow-key navigation, no Alt accelerators | `contrib/lib/components/icon_menu/icon_menu.ex:283-289`, `contrib/lib/components/icon_menu/reducer.ex:65-98` |

### Escape precedence (from `qlx_root_scene.ex:867-897`)

open dropdown / captured dialogs → Go to Line → find bar → project pane → side-pane focus → document selection. The find bar and the project pane both act on Escape independently.

### Not bound at all

Ctrl+Shift+S (Save As, though the menu prints it — §3), Shift+F3, Ctrl+Y in the document, Ctrl+Tab / Ctrl+PageUp tab switching (Ctrl+PageUp is just PageUp), Shift+PageUp/Down selection, Ctrl+Q, text-size keys, key-repeat for root keys (Ctrl+D, PageDown act on press only, action 1).

### Suspicions — §2

- **S2** With the find bar open and the document re-focused by a click, Ctrl+Z undoes **two** steps and Ctrl+Shift+Z redoes two: the TextField dispatches `:undo` (`reducer.ex:869`) and SearchBar, which ignores focus, also casts `undo_requested` (`search_bar.ex:232-246` → `qlx_root_scene.ex:1265-1266`). Same root: Shift+Enter in the document inserts a newline (`reducer.ex:731-735`) and jumps to the previous match (`search_bar.ex:213`). Spex 52 only undoes with the bar focused.
- **S2** Ctrl+D deletes a line of the active document while the file navigator or the project-search query field holds the keyboard: `dispatch_to_active_buffer` checks overlays, not `keyboard_owner` (`qlx_root_scene.ex:846-865`). Same for PageUp/Down and Ctrl+(Shift+)Home/End. The change happens out of sight.
- **S1/S2** ConfirmDialog maps a bare `d` (any modifiers, `confirm_dialog.ex:220-228`) to whichever button is wired `:discard`: "Replace All" (`qlx_root_scene.ex:2888`), "Delete" (:2824), "Quit Without Saving" (:1404), "Close Without Saving" (:2506), "Save as Default" (:2934). Input: in the project pane type a replacement, press Enter (opens Replace All, `search_pane.ex:335-343` — the find bar's Enter-in-replacement means replace ONE), then type a word containing `d` → project-wide replace commits.
- **S3** Ctrl+S, Ctrl+F, Ctrl+G, Ctrl+H and Ctrl+Z only work while the editor pane is focused (all TextField-only). From the navigator, the find bar or the project pane, Ctrl+S does nothing — the direct-mode fields emit `save_requested` (`contrib/lib/components/text_field/reducer.ex:318-320`) to SearchBar/SearchPane, which drop it (`search_bar.ex:328`, `search_pane.ex:376`).
- **S3** F3 does nothing while the find bar has focus, the moment you would press it: F3 requires the editor focused and `mods == []` (`reducer.ex:904`); SearchBar has no F3 clause.
- **S3** Find bar open → click the document → Ctrl+F: `do_show_search_bar` blurs the editor and re-seeds the bar but never refocuses it (`qlx_root_scene.ex:3715-3772`); SearchBar's own Ctrl+F `focus_field` is a no-op while `focused` is false (`search_bar.ex:254-256, 342-354`). Expect typed characters to go nowhere.
- **S3** One Escape closes both the find bar and the project pane when both are open (`search_bar.ex:206`, `search_pane.ex:290-299`, neither checks focus).
- **S4** In Search Filename, Ctrl+letter is likely appended to the query: the codepoint clause ignores mods (`qlx_root_scene.ex:243-250`) and the driver synthesises codepoints for command chords (comment `reducer.ex:706-707`).
- **S3** Root shortcuts match exact `[:ctrl]` (`qlx_root_scene.ex:331, 337, 343, 350, 395, 425, 432`): any extra modifier the driver adds (Caps Lock on the GDK keymap path, sibling checkout `quillex-qa/scenic_driver_local/lib/from_port.ex:515-525`) silently disables them. GLFW does not report lock mods by default, so this only matters off the GLFW target.
- **S2** AltGr characters (`@ { [ ] \ |` on many European layouts) cannot be typed (`reducer.ex:716-720`, documented gap).

---

## 3. Menubar

Menus are built in `renderizer.ex:1072-1320`; clicks arrive at `qlx_root_scene.ex:1569-1740` (`menu_item_clicked`) or `:1487-1567` (`menu_value_changed`). Shortcut labels come from `lib/utils/commands.ex` rendered through `Quillex.Shortcuts.render`.

| Menu | Item (label shown) | Handler | Calls | Label vs real binding |
|---|---|---|---|---|
| File | New Buffer (Ctrl+N) | :1579 | `:new_buffer` → `BufferManager.new_buffer()` | matches `:331` |
| File | Open File… (Ctrl+O) | :1583 | FilePicker open mode, start = `File.cwd!()` (`:3822`) | matches `:337` |
| File | Save (Ctrl+S) | :1587 | `do_save` (`:3301`) | matches only when the editor is focused |
| File | Save As… (Ctrl+Shift+S) | :1590 | FilePicker save mode (`:3853`) | **no binding exists** (§3 suspicion) |
| File | Verify File | :1594 | `:run_verification` (`:1056-1120`) status only | no shortcut |
| File | Reload from Disk | :1598 | `:reload_from_disk` (`:1122-1183`) | no shortcut; tooltip says it discards |
| File | Close Buffer (Ctrl+W) | :1602 | `try_close_active_buffer` | matches |
| Edit | Undo (Ctrl+Z) / Redo (Ctrl+Shift+Z) | :1606-1614 | `put_child(:buffer_pane, {:action, :undo/:redo})` | keys editor-focused only (+ find bar) |
| Edit | Cut / Copy / Paste (Ctrl+X/C/V) | :1616-1626 | pane actions → buffer process clipboard | keys editor-focused only |
| Edit | Select All (Ctrl+A) | :1628 | pane `:select_all` | |
| Edit | Delete Line (Ctrl+D) | :1632 | pane `:delete_line` (menu path is NOT overlay-gated) | key is root-level |
| Edit | Find (Ctrl+F) / Find & Replace (Ctrl+H) | :1636-1642 | `show_search_bar` | keys editor-focused only |
| Edit | Find Next (F3) | :1644 | pane `:find_next` | key editor-focused, no mods |
| Edit | Find in Project (Ctrl+Shift+F) / Replace in Project (Ctrl+Shift+H) | :1655-1659 | `open_project_search` | matches |
| Edit | Search Filename… (Ctrl+P) | :1652 | `show_file_finder` | matches |
| Edit | Go to Line… (Ctrl+G) | :1649 | `show_goto_line` | key editor-focused only |
| View | File Navigator (toggle) | `menu_value_changed "file_nav"` :1524 | `ViewStore.toggle_file_nav` | |
| View | Line Numbers, Word Wrap, Auto Indent, Show Matching Brace, Highlight Current Line, Highlight Current Column, Syntax Highlighting (toggles) | :1529-1567 (+ :1665-1696 item variants) | ViewStore toggles | |
| View | Toggle Fold (Ctrl+Alt+[) / Unfold All (Ctrl+Alt+]) | :1698-1705 | pane fold actions | matches `:402-420` |
| View | Set Fold Level (select 1-5) | :1492-1497 | ViewStore + pane `{:fold_to_level, n}` | |
| View | Text Size (slider 12-72), Tab Stops (slider 2-12), Zoom (stepper 50-400, typeable) | :1487, :1514, :1549 | ViewStore setters | Zoom tooltip names Ctrl+=/-/0 |
| View | Theme (select, 6 swatches) | :1504 | `ViewStore.set_theme` | |
| View | Action Feedback, Keyboard Shortcuts in Menus (toggles) | :1559, :1519 | ViewStore | |
| View | Command Key (select Ctrl/Cmd) | :1509 | `ViewStore.set_primary_modifier` (re-letters every menu) | |
| View | Save Settings as Default | :1716 | ConfirmDialog (`:2918-2948`) → `SettingsFile.save` (:2956) | |
| Help | About Quillex | :1730 | PopupModal (`:3165-3199`) | |
| Help | Keyboard Shortcuts | :1733 | PopupModal of `Commands.shortcut_lines/0` (`:3204-3229`) | |

Handled but not in any menu: `"edit_search_excludes"` (`qlx_root_scene.ex:1723-1728`; the pane's settings has the live entry, `:2663-2667`), `"theme_<id>"` and `"primary_modifier_<id>"` item ids (:1683-1692, use `String.to_existing_atom`).

### Suspicions — §3

- **S3** "Save As… (Ctrl+Shift+S)" advertises a shortcut nothing handles: the only `:key_s` clause anywhere is plain Ctrl+S (`contrib/lib/components/text_field/reducer.ex:879`), and RootScene has none. Spex 47's audit table claims "RootScene — save as" (`test/spex/quillex/47_discoverability_spex.exs:28`) but only checks the registry, not the binding.
- **S3** Menu Undo/Redo/Cut/Copy/Paste/Delete Line act on the document via `put_child` even while the find bar or a side pane has the keyboard (deliberate for undo, maybe surprising for Delete Line, which the key path gates).
- **S4** Docs drift: `lib/utils/settings_file.ex:14` says "File → Save Settings as Default"; it lives in View. `lib/utils/search/excludes.ex:16` says "View → Edit Search Excludes"; that row was removed (comment `renderizer.ex:1301-1302`).
- **S3** Outside-click guard sends `{:close_menu}` for clicks left of `width − 140 − 180` (`qlx_root_scene.ex:722-730`) but dropdowns can now be up to `window − 16` wide (`renderizer.ex:1338-1339`, Theme options are full width): if that code path runs (see §1), clicking the left part of a wide dropdown row can close the menu before the row fires.

---

## 4. Buffers and tabs

### Operations

| Operation | Route | Code | Guard / notes |
|---|---|---|---|
| New | Ctrl+N, File → New | `qlx_root_scene.ex:331, 1579` → `qlx_root_scene_reducer.ex:2-9` | Names "untitled", "untitled-2"… (`buffer_manager.ex:342-357`). |
| Open | Ctrl+O / File → Open → FilePicker → `{:file_picker,:file_selected,path}` (`:1198`) → `open_file` (`:4177-4193`) → `FileAPI.open` (`lib/api/file_api.ex:43-116`) | Canonical-path dedupe activates an existing buffer (`:44-63`); missing file → empty clean buffer bound to that path (`:90-108`); non-UTF-8/NUL → status "Cannot open X: file is not UTF-8 text" (`:110-111`, `lib/utils/text_file.ex:20-24`); other errors → status. |
| FilePicker modes | `contrib/lib/components/file_picker/` | Open: list of `File.ls` entries, hidden files off, Up / Project / Home / disk-root buttons, double-click or Enter opens (`file_picker.ex:119-157`, `reducer.ex:74-98`). Save: filename field pre-filled with the buffer basename (`qlx_root_scene.ex:3858-3879`), `valid_filename?` = non-blank, no `/` or `\` (`state.ex:273-277`), Save/Enter emits `:file_saved` (`reducer.ex:137-143`). Both start at `File.cwd!()`, not the navigator root. |
| Switch | Tab click → `{:tab_selected}` (`:1743-1756`) → `BufferManager.activate_buffer` (cast) | PaneStore re-targets dispatch (`lib/gui/radix_cache/pane_store.ex:72-104`). |
| Reorder | Tab drag → `{:tabs_reordered}` (`:1765-1768`) | |
| Preview tab | Project-search result / Search Filename open into one italic reusable slot (`:2139-2151, 3567-3619`); double-click tab or editing promotes (`:1761-1763, 3633-3654`) | Outgoing preview closed only if `Buffer.unsaved?` is false (`:3614-3619`). |
| Close | Ctrl+W, File → Close, tab × (`:1771-1785`) → `try_close_buffer` (`:3972-4002`) → `decide_close` (`:4016-4029`) | Prompt when dirty OR file deleted on disk (`lib/api/buffer_api.ex:95-97`); Save / Discard / Cancel (`:4035-4078`). `BufferManager.close_buffer` refuses only the LAST buffer (`buffer_manager.ex:250-273`) — it does not check dirty. |
| Prompt responses | `:3073-3089` | Save → `hide_unsaved_prompt`, `do_save(active buffer)`, then close `pending_close_buf_ref` unconditionally. Discard → close. Cancel → keep. |
| Tab context menu | Right-click tab → Close Other Tabs / Close Tabs to the Right / Close All Tabs (`:2295-2558`) | One prompt for the batch if any target is **dirty** (deleted-on-disk not counted, `:2549-2558`); Close All opens a fresh buffer first (`:2475-2486`). |
| Save | Ctrl+S, File → Save, prompt Save → `do_save` (`:3301-3314`) → `Buffer.save` (`lib/api/buffer_api.ex:122-134`) | No path → Save As picker; write error → status "Save failed: …"; success → silent. Writes even if clean; ignores `external_change`. |
| Save As | File → Save As → picker → `:file_saved` (`:1202`) → `save_buffer_as` (`:4115-4174`) → `Buffer.save_as` (`buffer_api.ex:137-152`) | Refuses a path open in another buffer (`:140-151`); overwrites existing files without asking (spex 09 asserts this); on any error only `Logger.warning` (`:4165-4171`). |
| Reload | File → Reload from Disk (`:1122-1183`) | `File.read` + `set_data` + `mark_clean`; no prompt; undo stack kept. Distinct from auto-reload below. |
| Verify | File → Verify File (`:1056-1120`) | Status unchanged / modified / deleted / no path. |
| External change | `lib/utils/external_file_sync.ex` polls every 500ms (`:23`), full read + `phash2` per open file | Clean + changed → reload, undo cleared (`buffer_reducer.ex:117-132`), status "Reloaded X"; dirty + changed → `external_change: :modified`, status "changed on disk; unsaved edits preserved"; vanished → `:deleted`; tab label gets a leading `! ` (`renderizer.ex:1037-1041`). |

### File kinds

| Case | Behaviour (from code) |
|---|---|
| Vanished on disk | Tab `! name`; close prompts "was deleted on disk… only remaining copy" (`qlx_root_scene.ex:4070-4074`); Save recreates the file. |
| Read-only (`readonly.txt`, 0444) | Opens editable (`read_only?` is never set from permissions); Ctrl+S → status "Save failed: :eacces". |
| Directory | FilePicker navigates into it; CLI opens the navigator; navigator click toggles expansion. |
| Binary / invalid UTF-8 (`binary.bin`, `invalid_utf8.txt`) | Rejected at open by `TextFile` everywhere except File → Reload (uses `File.read`). |
| FIFO, `/dev/*` | Not filtered by FilePicker (`state.ex:313-338`); navigator guards with `File.regular?` (`qlx_root_scene.ex:2758`); Ctrl+P lists regular files only. |
| Very large | Read whole into memory; ExternalFileSync re-reads it twice a second; Elixir search skips files > 4MB (`lib/utils/search/backend/elixir.ex:14`). |
| CRLF (`crlf.txt`, `mixed_endings.txt`) | Split on `\n` only (`file_api.ex:78`): every line keeps a trailing `\r`, round-trips on save. No `\r` handling anywhere in `lib/`. |
| No trailing newline (`no_newline.txt`) | Preserved (split/join on `\n`). A trailing newline shows as an empty last line. |
| Symlink | `PathIdentity.canonical` resolves one level (`lib/buffers/path_identity.ex:5-12`). |

### Suspicions — §4

- **S1** Closing a dirty tab that is NOT the active one (its ×) and choosing **Save** saves the ACTIVE buffer and closes the clicked one unsaved: `pending_close_buf_ref` is the target but `do_save` uses `state.active_buf` (`qlx_root_scene.ex:3073-3078, 3301-3314`); the × does not activate the tab (`contrib/lib/components/tab_bar/tab_bar.ex:140-146`). Same path for a deleted-on-disk inactive tab. Spex 16 only saves the active tab.
- **S1** The prompt's **Save** closes the buffer even when nothing was saved (`qlx_root_scene.ex:3076-3077` ignores the outcome): (a) untitled buffer → Save As picker opens, the buffer is closed underneath it, and the picker later saves whatever buffer is active then to the chosen name and re-points that buffer (`:4115-4143`); (b) write failure (`readonly.txt`, or a file whose directory was removed) → "Save failed" status, buffer closed anyway. Only the last remaining buffer survives (`buffer_manager.ex:255-256`).
- **S1** Tab context bulk close silently closes a clean buffer whose file was deleted on disk (the only copy): `tab_context_unsaved` checks `dirty?` only (`qlx_root_scene.ex:2557-2558`; the comment at :2549-2556 admits it). Ctrl+W on the same tab prompts.
- **S2** File → Reload from Disk discards unsaved edits with no prompt (`qlx_root_scene.ex:1122-1183`) and reads with `File.read`, not `TextFile.read` (`:1146`): a file overwritten with binary / invalid UTF-8 content is loaded into the buffer (expect a render crash or garbage). It also keeps the old undo stack while marking clean.
- **S2** A relative symlink is resolved against the VM's cwd, not the link's directory (`path_identity.ex:8-9`: `read_link_all` returns the raw target, then `Path.expand`). Open `sub/link.txt -> target.txt` from a different cwd: the buffer is bound to `<cwd>/target.txt` — empty if that does not exist, the wrong file if it does — and Save writes there.
- **S2** Save As failure is invisible: `{:error, reason}` (EISDIR from a filename equal to a directory or `.`/`..`, EACCES, `:path_already_open`) only logs (`qlx_root_scene.ex:4165-4171`); the picker is already gone.
- **S2** File → Open on a FIFO or `/dev/zero` (reachable via the picker's disk-root button) blocks RootScene in `File.read` (`text_file.ex:13`) — GUI hang or OOM.
- **S2** External edits lost silently on save: `Buffer.save` ignores `external_change` and writes even when clean (`buffer_api.ex:122-134`). Input: edit (dirty), change the file externally (marked `:modified`), undo back to clean, Ctrl+S → the stale text overwrites the external change; ExternalFileSync never reloads it because the disk did not change again (`external_file_sync.ex:110`).
- **S3** Double-clicking an existing file in the **Save As** picker opens that file instead of choosing it as the target (`contrib/lib/components/file_picker/file_picker.ex:145-151` → `reducer.ex:184-191` → `:file_selected` → `qlx_root_scene.ex:1198-1200`). Single click does not fill the filename either.
- **S3** Save-mode picker does not capture keys (`file_picker.ex:81-93`): Ctrl+N / Ctrl+W / Ctrl+O / Ctrl+P fire underneath it; Ctrl+O adds a second picker with the same `:file_picker` id; Ctrl+N changes the active buffer, so Save writes the new empty buffer to the chosen (possibly existing) path.
- **S3** Opening a search result or Search Filename row for a file already open as a normal tab turns that tab into the preview slot (`qlx_root_scene.ex:2145, 3593` set `preview_buf_uuid` unconditionally); the next result click closes it.
- **S3** Close on the only tab: Ctrl+W/× do nothing silently, and the prompt's Discard leaves it open and dirty (`buffer_manager.ex:164-165`, reply ignored at `qlx_root_scene.ex:1051-1054`).
- **S3** CRLF file: End/typing at end of line inserts after the `\r` (e.g. `crlf.txt` line 1 → `windows line one\rX`), producing mixed endings on save; `$` regex never matches before `\r`.
- **S3** PaneStore forwards actions to whichever buffer is active when the cast arrives (`pane_store.ex:57-63`): keystrokes typed while a file is opening or a tab switch is landing can go into the newly active buffer.
- **S4** Untitled buffer created for a missing CLI/FileAPI path is clean (`file_api.ex:93-99`), so typing nothing and closing never asks; fine, but `qlx newfile.txt` + Ctrl+W leaves no file (expected?).

---

## 5. File tree / navigator (SideNav)

| Control | Where | What it does / route |
|---|---|---|
| Show/hide | View → File Navigator, `qa`/CLI `qlx dir` (`lib/utils/cli.ex:72-74`) | `ViewStore.toggle_file_nav` / `open_file_nav`; hidden also by dragging the divider below x=110. |
| Root | `view_store.ex:231` (`File.cwd!()` at ViewStore init), `RootScene.State.new` (`qlx_root_scene_state.ex:151`) | `file_nav_path` never changes from the UI (only `ViewStore.set_file_nav_path`, used by `qa reset`). Ctrl+P and project search use it; FilePicker uses `File.cwd!()`. |
| Tree build | `lib/utils/file_tree.ex:19-25, 60-120` | Eager recursive walk of the whole root on create (`renderizer.ex:506-507`) and on every revision (`qlx_root_scene.ex:1347-1351`), in the RootScene process. Hides dotfiles except `.gitignore`/`.tool-versions`, and `.git _build deps node_modules .elixir_ls .lexical` dirs (`:11, 102-120`). Dirs first, case-insensitive sort. |
| Disk sync | `lib/utils/navigator_tree_sync.ex:50-80` | While visible, polls a structural signature of every visible path every 500ms; a change bumps `file_nav_revision` → full rebuild pushed as `{:update_tree}` (SideNav keeps expansion/selection, `contrib/lib/components/side_nav/api.ex:81-144`). |
| Expand / collapse | Row click on a dir or chevron (`side_nav.ex:477-516, 621-644`); Left/Right keys | Informational events only. |
| Open | Click a file row, or Enter (`side_nav.ex:391-396, 917-943`) → `{:sidebar,:navigate,path}` → `File.regular?` guard → `open_file` + keyboard to editor (`qlx_root_scene.ex:2756-2767`) | Opens as a normal tab (not preview). Binary → status, no buffer. |
| Active highlight | `{:set_active, path}` on every buffers snapshot (`qlx_root_scene.ex:1324-1326`) | Blue active row follows the active buffer; does not expand ancestors (not verified). |
| Multi-select | Ctrl+click toggles, Shift+click ranges over visible rows (`contrib/lib/components/side_nav/state.ex:474-499`) | Selection is independent of the active buffer. |
| Context menu | Right-click a row (`side_nav.ex:539-559`) | Two items: Rename, Delete. Right-click on an unselected row selects only it. |
| Rename (inline) | Rename → `capture_input([:key,:codepoint])`, box starts with the full name, caret at end (`side_nav.ex:561-581`, `contrib/lib/components/side_nav/reducer.ex:289-292`) → Enter (`side_nav.ex:806-820`) → `{:sidebar,:rename_requested}` → `NavigatorOps.rename` (`lib/utils/navigator_ops.ex:21-34`) | Name trimmed, must not be empty, `.`, `..`, or contain `/`, `\`, NUL (`:75-83`); destination must not exist (`:87-91`); open buffers re-pointed (`:160-185`). No confirm. Status "Renamed to X" / "Rename failed: …". Mouse (B-197/B-202, shift 20261017-084501): a click in the box places the caret, Shift+click selects (`Renderizer.rename_index_at/3`); a long name scrolls inside the box (`rename_scroll`). No drag-select / double-click yet. |
| Delete | Delete → `{:sidebar,:delete_requested, all selected}` (`side_nav.ex:583-593`) → ConfirmDialog "Delete N entries?" (`qlx_root_scene.ex:2812-2838`) → [Delete] or key `d` → `NavigatorOps.delete` (`navigator_ops.ex:53-61`) = `File.rm_rf` per path (`:151-158`) | Confirm shows only a count. Open buffers of deleted files are later flagged `:deleted` by ExternalFileSync. |
| Move (drag) | Press a row, drag ≥ threshold, drop on a directory row or empty space (= root) (`side_nav.ex:336-427, 992-1022`) → `{:sidebar,:move_requested, selected, target}` → `NavigatorOps.move` (`navigator_ops.ex:37-50`) | Rejects missing sources, non-dir target, self, into-descendant, existing destination, already-in-target (`:100-123`); renames sequentially, rolls back completed renames on the first failure (`:130-149`); re-points open buffers. Spring-loaded folders, edge auto-scroll. No confirm. |
| Create file/folder | — | Does not exist. |
| Scroll | Wheel inside the nav frame (`side_nav.ex:720-750`), scrollbar drag/page (`:284-334`) | |
| Resize | Divider bubble, §1 | Width 160..800 committed on release; collapse below x=110. |

### Suspicions — §5

- **S1** Moving two selected files with the same basename from different directories (e.g. Ctrl+click `search/alpha.txt` and a copy at `nested/alpha.txt`, drag onto `many/`): both map to `many/alpha.txt`; validation only checks destinations that exist BEFORE the batch (`navigator_ops.ex:110-116`), and the second `File.rename` silently overwrites the first on POSIX. `valid_drop?` has no collision check either (`side_nav.ex:1014-1022`).
- **S2** Rename keeps the keyboard after you click away: `:blur` only clears `focused` (`side_nav.ex:268-270`); the rename clauses match on `renaming_id` regardless of focus (`:806-895`) and the `[:key,:codepoint]` capture is released only by Enter/Esc (`:1203-1210`). Click into the document and type → the characters edit the hidden rename box; Enter renames the file.
- **S2** An unreadable directory (`chmod 000 sub`) under the root: `FileTree.build_tree` uses `File.ls!` (`file_tree.ex:63`) → File.Error in RootScene when the navigator opens or refreshes (`signature/1` tolerates it, `build/1` does not).
- **S2** A symlink to an ancestor (`ln -s .. loop`) inside the root: `File.dir?` follows links (`file_tree.ex:48, 79`), so build and the 500ms signature poll walk the parent tree repeatedly until ELOOP (~40 levels) — expect a hang/memory spike on opening the navigator and continuous CPU after. The Elixir search backend walks the same loop (`elixir.ex:73`) and can match — and replace — files outside the project (§6).
- **S3** Delete confirmation names only a count (`qlx_root_scene.ex:2822-2823`): Ctrl+click a file, collapse its folder, right-click another selected row → Delete includes the hidden file. `rm_rf` of a directory says "1 entry".
- **S3** Big roots stall the GUI: every tree revision rebuilds the entire tree synchronously in RootScene (`qlx_root_scene.ex:1349`), and NavigatorTreeSync walks everything twice a second (`navigator_tree_sync.ex:72-80`). Directories like `target/`, `vendor/`, `venv/` are not hidden.
- **S3** Case-only rename on a case-insensitive filesystem (`Foo.txt` → `foo.txt`) fails "already exists" (`navigator_ops.ex:87-91`). Linux QA host is case-sensitive, so not reproducible here.
- **S4** The QA `qa reset` re-roots with `set_file_nav_path`, but FilePicker still starts at the VM cwd (`qlx_root_scene.ex:3822, 3855`).

---

## 6. Search

### 6a. In-buffer find / replace bar (SearchBar)

| Control | Where | Route |
|---|---|---|
| Open | Ctrl+F / Ctrl+H (editor-focused), Edit → Find / Find & Replace | `show_search_bar` (`qlx_root_scene.ex:3404-3444`); seeded with the single-line selection, else the previous query if the bar is open, else the word under the cursor (`:3411-3421`). |
| Typing | `{:search_query_changed}` (`:1223-1238`) → pane `{:search, q, opts}` (`:3808-3813`) | Empty query clears highlights. |
| Match Case / Regex toggles | bar buttons → `{:search_options_changed}` (`:1242-1250`) | Re-runs; opts stored in root `search_opts`. |
| Next / Prev | Enter, ▼/▲ buttons, Shift+Enter, F3 (editor), Edit → Find Next | `:find_next` / `:find_prev` (`:1252-1260`); wraps (buffer layer). Count shown via `{:set_matches}` (`:2571-2602`). |
| Replace one | Enter in replacement field, Replace button | `{:replace, r}` (`:1291-1294`) |
| Replace all | Replace All button | `{:replace_all, r}` (`:1298-1301`); one undo step (spex 52). |
| Replace row | Ctrl+H grows it; caret toggles (`:1276-1289`, `:3386-3402`) | |
| Close | Esc (from anywhere), × button | `hide_search_bar` (`:3775-3805`) clears highlights, refocuses editor. Clicking the document keeps the bar. |

### 6b. Project-search pane (SearchPane + ProjectSearchStore)

| Control | Where | Route |
|---|---|---|
| Open | Ctrl+Shift+F (query), Ctrl+Shift+H (replacement), Edit menu | `open_project_search` (`qlx_root_scene.ex:3494-3561`): root = `file_nav_path || File.cwd!()`, seed = selection, else last query, else word under cursor; pane takes the keyboard. |
| Search | typing → `set_query` (`:2630-2633`) → store debounce 150ms (`project_search_store.ex:52, 455-459`) → task on `Quillex.Search.TaskSupervisor` (`:471-509`) | Status idle/debouncing/searching/done/error published; partial results stream (Elixir backend); cap 5,000 matches, 100 filename rows (`:57-60`). |
| Backend | `lib/utils/search/backend.ex:87-103` | `:auto` = ripgrep if `rg` on PATH, else Elixir walk. ripgrep: `--json --sort path`, `--fixed-strings` unless regex, case flags, default excludes + scope + glob excludes as `--glob !…` (`backend/ripgrep.ex:33-99`). Elixir: walks with `File.ls`, skips >4MB and NUL-sniffed files, non-UTF-8 skipped (`backend/elixir.ex:61-136`). |
| What is skipped | `project_search_store.ex:519-534` | Excludes file (§8) if "apply custom excludes" on; root `.gitignore`/`.ignore` (`lib/utils/search/ignore_file.ex:43-50`, only the ROOT's files, negations as a single override) unless "show ignored files"; scope-tree unticked paths; always `.git .hg .svn _build deps node_modules .elixir_ls .cache` (`backend.ex:81`). |
| Options | settings panel: Match Case, Regex, Show Ignored Files, Apply Custom Excludes, Open Buffers Only; Edit Excludes; scope tree | `{:search_pane,:toggle_option}` (`qlx_root_scene.ex:2692-2695`), `:toggle_scope` (`:2704-2707`), `:edit_excludes` (`:2663-2667`). Any change restarts the search and clears skips (`project_search_store.ex:432-444`). |
| Results | tree or list view (saved setting `search_results_view`), filename-match group first | `:set_results_view` (`qlx_root_scene.ex:2635-2652`). |
| Open a result | click row, ▲/▼ prev/next | `open_preview_at` (`:3567-3599`): FileAPI.open + `{:search_at, …}` lands on the match in the preview tab; keyboard stays in the pane. |
| Skip a match | per-row skip toggle (`:dismiss_match`) | `toggle_skip_match` (`:2730-2734`); skipped rows stay visible and are excluded from replaces. |
| Dismiss file | per-file × → actually `toggle_scope(path)` (`:2736-2739`) | Re-runs the search with that file out of scope. |
| Replace one match | row Replace / pane Replace button | `replace_match` (`:2741-2744`, `:2673-2690`) — **no confirm** |
| Replace in file | per-file Replace | `replace_file` (`:2746-2749`) — **no confirm** |
| Replace All | button or Enter in replacement field | ConfirmDialog "Replace N occurrences across M files?" (`:2858-2907`) → `ProjectSearchStore.replace_all` (`:2968-2989`). |
| Replace mechanics | `lib/utils/search/project.ex:256-300` | Open buffers: `{:replace_matches}` through the buffer (undoable, left unsaved). Not open: `File.read!` → splice by stored `{line, col, matched}` → `File.write!`, no undo. Store then re-runs the search (`project_search_store.ex:552-561`). |
| Live refresh | editing a dirty buffer re-searches open buffers 400ms later (`project_search_store.ex:330-344`) | Disk results stay as last searched. |
| Close | Esc (from anywhere; closes settings first), × | `{:search_pane,:close}` (`qlx_root_scene.ex:2624-2628`). |

### 6c. Search Filename (Ctrl+P)

`show_file_finder` (`qlx_root_scene.ex:2023-2057`) lists every regular file under the nav root ONCE, synchronously in RootScene (`Quillex.Search.Filename.list_files`, cap 50,000, `lib/utils/search/filename.ex:31-52`), honouring excludes + root ignore files. Case-insensitive substring over the relative path, basename hits first (`filename.ex:104-136`); shows 8 rows; Enter / click opens into the preview slot (`qlx_root_scene.ex:2122-2151`). The project pane's "Files matching by name" group uses the query's literal/regex/case semantics instead (`filename.ex:151-185`).

### Suspicions — §6

- **S1** Project replace splices stale positions without checking the text is still there (`project.ex:283-300`, buffer twin `lib/buffers/core/search.ex:195-205`). After a replace the store keeps publishing the OLD rows until the async re-search lands (`project_search_store.ex:471-509` keeps `files`). Input: `search/sub/gamma.txt` line 2 `needle.needle (dot)`, query `needle`, replacement `pin`, click Replace on the first match then immediately on the second → the second splice uses col 8 on `pin.needle` and cuts the wrong span. Any external edit between search and replace does the same. Files not open in a buffer have no undo.
- **S2** Replace on a result file that became read-only or was deleted: `File.read!`/`File.write!` raise inside `ProjectSearchStore.handle_cast` (`project.ex:284, 298`; `project_search_store.ex:553` also hard-matches `{:ok, …}`) → the store crashes and restarts empty; check whether RootScene's pane keeps receiving snapshots afterwards.
- **S2** Replace acts on whatever `files` holds, which during debounce/search is the PREVIOUS query's result set (`project_search_store.ex:34-40, 432-444`): type a new query and hit Replace All (dialog counts come from the stale set too, `qlx_root_scene.ex:2858-2875`) before results update → the old query's matches get the new replacement.
- **S2** Elixir backend follows symlinked directories (`elixir.ex:73` `File.dir?`) — a link to a directory outside the root (or a loop) puts outside files in the results and in Replace All. ripgrep does not follow links by default.
- **S2** Status-strip appearance/disappearance (any toast, or 8s after one) while the find bar is open rebuilds the bar (`renderizer.ex:142-166`, trigger `:1358`): the new bar is created with only `query`/`replace_mode` (`:440-446`), so the typed replacement and the Match Case/Regex toggles reset (root `search_opts` keeps the old values → bar shows off, search runs on), and the bar comes up `focused: true` (`contrib/lib/components/search_bar/state.ex:135`). If the document had the keyboard, expect characters going to the find field while Enter/Backspace/arrows also edit the document. Easy trigger: bar open, click document, Ctrl+C a selection ("Copied …" toast).
- **S3** With ripgrep, "Show Ignored Files" does nothing and dotfiles are never searched: no `--no-ignore`/`--hidden` is passed (`ripgrep.ex:33-36`), so rg applies `.gitignore`, global ignores and hidden-file skipping itself. The Elixir backend searches `.hidden.txt`; rg does not — results differ by backend. (No rg on this host; matters for users.)
- **S3** `.gitignore` files below the root are ignored (`ignore_file.ex:43-50` reads only `root/.gitignore` and `root/.ignore`); Elixir backend therefore searches what nested ignore files exclude, rg does not.
- **S3** Ctrl+P on a big root (e.g. nav root = home) blocks the GUI while it walks up to 50,000 files (`qlx_root_scene.ex:2027-2030`).
- **S3** Enter in the pane's replacement field = Replace ALL (`search_pane.ex:335-343`) while Enter in the find bar's replacement field = replace ONE (`search_bar.ex:290-300`). Combined with the ConfirmDialog `d` key (§2) this is a one-word path to a project-wide rewrite.
- **S3** Per-file "dismiss" is really an out-of-scope toggle that restarts the search and wipes every skip mark (`qlx_root_scene.ex:2736-2739` → `project_search_store.ex:248-262, 432-444`).
- **S4** Search excludes are re-read from disk on every search and every dirty refresh (`project_search_store.ex:528` → `excludes.ex:66-83`).

---

## 7. Clipboard

| Path | Where | Behaviour |
|---|---|---|
| Editor copy / cut / paste | Ctrl+C/X/V (TextField `reducer.ex:853-866`) or Edit menu (`qlx_root_scene.ex:1616-1626`) → buffer process effect boundary (`lib/buffers/buf_proc/buffer_process.ex:139-195`) | Copy/cut with no selection is a no-op; cut deletes only after the copy succeeded; feedback "Copied 'preview…'" etc. via action feedback; failures → status "Copy failed: …" (`:216-220`). Runs INSIDE the buffer GenServer. |
| Field clipboard | Direct-mode TextFields (find bar, project pane fields, Save As filename) → `ScenicWidgets.Clipboard.adapter` = `Quillex.Buffer.ContribClipboard` (`config/config.exs:8`, `lib/buffers/buf_proc/contrib_clipboard.ex`) | Same `ClipboardAdapter` underneath. |
| Tool selection | `lib/buffers/buf_proc/clipboard.ex:133-176` | `:quillex, :clipboard_commands` per platform, else legacy `:clipboard` config, else: Wayland (`WAYLAND_DISPLAY` set) wl-copy/wl-paste --no-newline → xclip → xsel; X11 xclip → xsel → wl-*. macOS pbcopy/pbpaste; Windows `clip` for copy, **no paste** (`:129-131`). None found → error "No system clipboard tool found; install wl-clipboard (Wayland) or xclip/xsel (X11)". |
| Copy mechanics | `clipboard.ex:202-227` | Port to the tool, write, close, wait ≤5s for `:closed`; exit status never checked. |
| Paste mechanics | `clipboard.ex:183-197` | `System.cmd(tool)`, non-zero exit → `{:error, stderr}`; no timeout. |
| Test config | `config/test.exs:5-9` | `tee /tmp/quillex_test_clipboard` / `cat /tmp/quillex_test_clipboard`. `qa up` overrides to xclip on the QA display (`qa/lib/qa_driver.exs:342-345`). |

### Suspicions — §7

- **S3** Copy reports success even if the tool failed (e.g. xclip with no DISPLAY): exit status ignored (`clipboard.ex:208-225`), so "Copied …" shows and the clipboard is unchanged.
- **S3** Paste has no timeout (`clipboard.ex:189`): a hung `xclip -o` blocks the buffer process; RootScene's synchronous buffer calls (Ctrl+D, Ctrl+Home, PageDown via `call_buffer`, `buffer_manager.ex:206-218`) then hit the 5s GenServer timeout and crash the scene.
- **S3** Pasted text is not validated or normalised: CRLF clipboard text leaves `\r` at line ends; a STRING (Latin-1) fallback from `xclip -o` can insert invalid UTF-8 (`buffer_process.ex:169-179`), bypassing the `TextFile` guard that file opens get.
- **S4** Test-config `tee` echoes stdin to stdout; any `{port, {:data, _}}` that arrives before the close would hit `Buffer.Process.handle_info`, which only matches `{_port, :closed}` (`buffer_process.ex:84-86`) → FunctionClauseError. Spex-only; the QA instance uses xclip.
- **S4** Windows paste is unsupported (`clipboard.ex:129-131`).

---

## 8. Settings and persistence

`Quillex.ConfigDir.path` (`lib/utils/config_dir.ex:19-43`): `$XDG_CONFIG_HOME/quillex` if set and non-empty (on every OS), else `~/.config/quillex`, macOS `~/Library/Application Support/Quillex`, Windows `%APPDATA%\Quillex`. Read at call time, never created until written.

### settings.json (`lib/utils/settings_file.ex`)

- Saved keys (`:39-57`): show_line_numbers, show_matching_brace, highlight_current_line, highlight_current_column, word_wrap, auto_indent, tab_width, text_size, fold_level, show_menu_shortcuts, show_action_feedback, syntax_highlighting, search_results_view, primary_modifier, theme, chrome_zoom, file_nav_width. Not saved: open files, nav visibility, nav root, project-search options, window size.
- Written ONLY by View → Save Settings as Default → ConfirmDialog → `SettingsFile.save(ViewStore.get_state())` (`qlx_root_scene.ex:2950-2966`, `settings_file.ex:95-108`): `mkdir_p` + `File.write` pretty JSON + newline, not atomic. Success → status "Saved these settings as default (path)".
- Read once at ViewStore init (`view_store.ex:228-234`): missing → defaults; unreadable / invalid JSON → `Logger.warning`, defaults (`settings_file.ex:75-87`); non-object JSON → defaults; unknown keys dropped; theme / search_results_view / primary_modifier accepted only from fixed lists (`:149-166`). **All other values are merged with no type or range check** (`:140`).

### Every other path the app reads or writes outside documents

| Path | R/W | When | Where |
|---|---|---|---|
| `<config>/quillex/search_excludes` | W (seed) + R | First call of `Excludes.patterns` when missing — any project search, Ctrl+P, opening the pane's excludes; re-read every search | `lib/utils/search/excludes.ex:55-112` |
| `<root>/.gitignore`, `<root>/.ignore` | R | Every project search / Ctrl+P | `lib/utils/search/ignore_file.ex:43-62` |
| `${XDG_STATE_HOME:-~/.local/state}/quillex/qlx.log` | W (truncate) | Every `qlx` launch | `bin/qlx` |
| `_build/prod/rel/quillex` | W | `qlx --rebuild` / first-run prompt | `bin/qlx` |
| `/tmp/quillex_test_clipboard` | W/R | Test env clipboard | `config/test.exs:5-9` |
| ripgrep / xclip / wl-copy / xsel / pbcopy processes | exec | search, clipboard | `ripgrep.ex:41`, `clipboard.ex:183-227` |
| In-memory only | — | per-buffer scroll/folds (`pane_store.ex:65-69`), undo (100 steps, `buf_state.ex`), preview slot, search state | — |

No autosave, swap/backup files, session restore or recent-files list.

### Suspicions — §8

- **S2** Type-wrong values in a valid settings.json reach the UI unchecked (`settings_file.ex:140`): `"text_size": "big"` or `0` → `Theme.editor_font` FunctionClauseError (`lib/gui/theme.ex:6`) at RootScene init (boot crash loop); `"show_line_numbers": "no"` → the first View toggle crashes ViewStore on `not "no"` (`view_store.ex:248-251`) and every restart reloads the same file; `"chrome_zoom": 400` + a narrow window → §1 negative-frame crash at boot; `"tab_width": 0`, `"fold_level": 9`, `"file_nav_width": 5000` bypass the setters' ranges (`view_store.ex:161, 173, 186`). The moduledoc promises a malformed file means "no saved settings" (`settings_file.ex:68-73`).
- **S2** Save Settings as Default with an unwritable config dir: `{:ok, path} = SettingsFile.save(...)` (`qlx_root_scene.ex:2956`) → MatchError in RootScene instead of an error toast.
- **S3** Opening the excludes file from the pane when it exists but is unreadable: `{:ok, _} = FileAPI.open(...)` (`qlx_root_scene.ex:2665`, also `:1727`) → MatchError in RootScene. If seeding fails silently (`excludes.ex:108-112`), the editor shows an empty new buffer for a path whose directory may not exist, and saving it fails.
- **S3** settings.json is written in place (`settings_file.ex:105`); a crash or full disk mid-write leaves invalid JSON, which then silently resets every setting at the next boot (only a log line).

---

## 9. The data-loss surface

Every code path that writes, renames or deletes on disk, plus every path that throws buffer content away. "Guard" is what stands between the gesture and the effect.

### Disk writes / renames / deletes

| # | Call | file:line | UI trigger | Guard |
|---|---|---|---|---|
| W1 | `File.write(path, content)` in `Buffer.save` | `lib/api/buffer_api.ex:126` | Ctrl+S (editor focused) → `qlx_root_scene.ex:1788`; File → Save `:1587`; unsaved-prompt Save `:3073-3078` | None: no dirty check, no external-change check, not atomic, no backup. Failure → status "Save failed". |
| W2 | `File.write(path, content)` in `Buffer.save_as` | `lib/api/buffer_api.ex:144` | File → Save As → picker Save/Enter → `:1202` → `:3939` → `:4115`; also Save on an untitled buffer | Refuses a path open in another buffer (`:140-151`); `valid_filename?` (`contrib/.../file_picker/state.ex:273-277`). **Overwrites existing files without asking** (asserted by spex 09 "Save As can overwrite an existing file"). Failure silent (§4). |
| W3 | `File.write!` in `splice_file` | `lib/utils/search/project.ex:298` (read `:284`) | Project pane: row Replace / Replace button (`qlx_root_scene.ex:2673, 2741`), per-file Replace (`:2746`), Replace All after its dialog (`:2968-2973`) | Only Replace All asks (ConfirmDialog; `d` key confirms). Skipped matches excluded. Files open in a buffer are edited in memory instead (undoable). No position verification, no undo on disk. |
| W4 | `File.write!` in `replace_on_disk` | `lib/utils/search/project.ex:349` (read `:330`) | Not wired to the UI (`Project.replace_all/4` has no caller in `lib/`); reachable via `qa eval` | — |
| W5 | `File.write` in `FileAPI.save` / `save_as` | `lib/api/file_api.ex:136, 172` | Not wired to the UI (IEx / `qa eval` only); `save_as` does NOT refuse paths open elsewhere | — |
| W6 | `File.rename(source, dest)` rename | `lib/utils/navigator_ops.ex:94` | Nav right-click Rename → Enter (`side_nav.ex:806-820` → `qlx_root_scene.ex:2792`) | Name validation, destination-exists check (`:75-91`). No confirm. Rename box can stay live after focus leaves (§5). |
| W7 | `File.rename` per moved path | `lib/utils/navigator_ops.ex:132` | Nav drag-drop (`side_nav.ex:382-386` → `qlx_root_scene.ex:2774`) | `validate_moves` (`:100-123`) — no intra-batch basename-collision check (§5). No confirm. |
| W8 | `File.rename(dest, source)` rollback | `lib/utils/navigator_ops.ex:148` | A move batch failing part-way | Errors ignored. |
| W9 | `File.rm_rf(path)` | `lib/utils/navigator_ops.ex:153` | Nav right-click Delete → dialog → [Delete] or `d` → `qlx_root_scene.ex:3021-3039` | ConfirmDialog with a count only; recursive; deletes every selected id, including rows hidden in collapsed folders. |
| W10 | `File.mkdir_p` + `File.write` settings.json | `lib/utils/settings_file.ex:104-105` | View → Save Settings as Default → dialog → `:2956` | ConfirmDialog (`d` confirms). Not atomic. |
| W11 | `File.mkdir_p` + `File.write` search_excludes seed | `lib/utils/search/excludes.ex:109-110` | First search / Ctrl+P / excludes open, only when the file is missing | Never overwrites an existing file. |
| W12 | `mkdir -p`, log truncate, release overwrite | `bin/qlx` | Launch / `--rebuild` | — |
| W13 | `tee /tmp/quillex_test_clipboard` | `config/test.exs:7` | Copy/cut under the test config | Spex only. |

### Buffer content thrown away (no disk write, but the only copy can go)

| # | Path | file:line | Guard |
|---|---|---|---|
| D1 | Close (Ctrl+W, ×, File → Close) | `qlx_root_scene.ex:3972-4029` | Prompt when dirty or deleted-on-disk. Save branch closes regardless of outcome and saves the wrong buffer for inactive tabs (§4). |
| D2 | Tab context bulk close | `qlx_root_scene.ex:2446-2486, 3062-3067` | One prompt if any target is dirty; deleted-on-disk not counted. |
| D3 | Preview slot replacement | `qlx_root_scene.ex:3610-3619` | Skipped when `Buffer.unsaved?`. |
| D4 | File → Reload from Disk | `qlx_root_scene.ex:1122-1183` | None. |
| D5 | ExternalFileSync auto-reload | `lib/utils/external_file_sync.ex:159-173`, `buffer_process.ex:36-45` | Only clean buffers, atomically checked; clears undo. |
| D6 | Quit Without Saving | `qlx_root_scene.ex:3045-3049`, `coordinator.ex:48-51` | Prompt (`d` confirms). |
| D7 | Unsaved-prompt Discard | `qlx_root_scene.ex:3080-3084` | The prompt itself (`d`). |
| D8 | Undo depth | `buf_state.ex` `undo_max_size: 100` | By design. |

### What the QA sandbox must contain to exercise this surface

Already seeded (`qa/lib/seed_fixture.sh`): `readonly.txt` (0444), `binary.bin`, `invalid_utf8.txt`, `crlf.txt`, `mixed_endings.txt`, `no_newline.txt`, `empty.txt`, `unicode.txt`, `long_line.txt`, `search/` (incl. `sub/gamma.txt` with two matches on one line), `notes.txt` (`fox fox fox`), `nested/a/b/c`, `dir with spaces`, `ünïcödé dir`, `empty_dir`, `.hidden.txt`, `many/` (60 files).

Missing and needed for the suspicions above: the same basename in two directories (e.g. `dupes/a/same.txt`, `dupes/b/same.txt`); a relative symlink in a subdirectory (`links/rel.txt -> ../notes.txt` and `links/sib.txt -> target.txt` beside `links/target.txt`); a symlink loop (`links/loop -> ..`) — seed it in a disposable sub-root, it may hang the navigator; an unreadable directory (`locked/`, mode 000) and an unreadable file (mode 000); a read-only directory containing a writable file (save-as / rename / move into it fails); a FIFO (`mkfifo pipe`); a file larger than 4MB (Elixir search skips it) and one large enough to stress the 500ms ExternalFileSync re-read (`qa bigfile`); a `.gitignore` at the root and one in a subdirectory; and a corrupt / type-wrong `settings.json` variant under `/tmp/quillex_qa/config/quillex/` (to be swapped in per shift, not left in place).

---

## 10. Spex coverage map

All under `test/spex/quillex/`; run with `scripts/run_spex_quiet.sh` (or `qa spex`). Many spex write temp files into the cwd and `/tmp` (09 writes `test_save_as.txt` / `existing_file.txt` relative to the cwd; 33, 16, 11, 29, 41, 58, 61 write fixtures).

| File | Drives |
|---|---|
| 01_app_launch | Boot shows the core components; window resize. |
| 02_basic_text_editing | Character input, newlines, line splitting. |
| 03_buffer_management | New / switch / close buffers through the tab bar. |
| 04_tab_handling | Tab characters, tab-stop rendering and width changes. |
| 04_view_settings | Line numbers and word wrap toggles, cursor preservation, wrap scroll. |
| 05_undo_redo | Ctrl+Z / Ctrl+Shift+Z, redo clearing, cursor restore, edge cases. |
| 06_find | Ctrl+F overlay, typing, Enter / Shift+Enter navigation, Escape. |
| 07_chrome_layout | Top bar tiles the window at any size; default zoom. |
| 08_property_tests | StreamData: cursor/selection bounds, edit integrity, undo/redo. |
| 09_file_operations | Save As dialog: open, cancel, success, overwrite existing, keyboard nav. |
| 10_file_navigator | Nav toggle, View menu toggle, pane layout, path header. |
| 11_run_verification | File → Verify File: no path, unchanged, deleted, modified; Ctrl+V,Ctrl+F stability. |
| 12_replace | Ctrl+H, Escape, replace undo. |
| 13_menu_close_outside_click | Dropdown closes on outside click; find bar survives a click; picker overlay click cancels. |
| 14_keyboard_shortcuts | Ctrl+N, Ctrl+O, Ctrl+W, Ctrl+D. |
| 15_word_navigation | Ctrl+Left / Ctrl+Right word jumps. |
| 16_unsaved_close_prompt | Ctrl+W prompt on dirty buffer; clean closes; Discard; Cancel; Save on the ACTIVE file-backed buffer. |
| 17_page_navigation | PageUp/PageDown move, clamp, clear selection. |
| 18_focus_indication | Focus border on startup, moves to the find bar, back on Escape. |
| 19_input_focus_routing | Keyboard exclusive between editor and nav; positional scroll; newly opened files scroll. |
| 20_mouse_cut | Bug 001: Ctrl+X after keyboard and mouse selection. |
| 21_viewport_resize | Reshape keeps state; burst resizes stay bounded. |
| 22_scrollbar_drag | Vertical thumb drag; Shift+wheel horizontal. |
| 23_click_cursor | Click positions the cursor, including past line end. |
| 24_performance_budget | Large-file editing within the PerfMonitor budget. |
| 25_model_conformance | GUI vs independent oracle; undo/redo laws on random sequences. |
| 26_about_dialog | Help → About opens, dismisses, returns focus. |
| 26_release_visuals | Screenshot evidence incl. a deferred dirty native close (`{:quit_requested}` sent directly). |
| 27_side_nav_scroll | Nav wheel scroll, nav text size, cursor label follows. |
| 28_character_input | Capitals, shifted symbols, plain chars; command chords never become text. |
| 29_external_file_sync | Clean file reloads on external change; deleted file flagged on its tab. |
| 30_clipboard | Copy/cut/paste by keyboard and Edit menu (file clipboard), feedback toggle, undo/redo feedback. |
| 31_file_nav_resize | Divider drag resizes and collapses, width remembered. |
| 32_icon_menu_hover | Toolbar hover clears on leave. |
| 33_file_nav_operations | Active vs selection, live disk refresh, status toast doesn't reset tree, binary rejected, drag-move (single dir), spring-open, drop to root, delete confirmed, inline rename (file and dir), edge auto-scroll. |
| 34_tab_bar_scroll_scope | Tab-bar wheel only under the pointer. |
| 35_folding | Folding responsive and visible. |
| 36_buffer_view_restore | Per-buffer viewport restored on switch. |
| 37_menu_slider | Matching-brace toggle in place, menu dividers, sliders, shortcut column toggle, text-size slider. |
| 38_tab_reorder | Drag-reorder tabs. |
| 39_menu_tooltip | Menu icon tooltips after hover. |
| 40_view_guides_zoom_unindent | Shift+Tab unindent, line/column guides, focus after toggles, zoom stepper/typing/shortcuts. |
| 40_word_wrap | Word-boundary wrap, oversized tokens, wrapped scroll flood vs buffer switch. |
| 41_project_search | Pane navigation, own fields, preview tab, skip + replace-file + replace-all, scope tree, tree/list, header options. |
| 42_syntax_highlighting | Elixir highlighted structurally, plain text not. |
| 43_goto_line | Ctrl+G prompt. |
| 44_wrapped_cursor | Down by visual row, goal column, click on wrapped rows. |
| 45_themes | Every theme reaches every surface; survives switch and resize. |
| 46_menu_layout | Menu grouping; dropdowns fit the window. |
| 47_discoverability | Binding table vs command registry and shortcuts window (registry only, not the bindings). |
| 48_keyboard_ownership | One pane owns the keyboard at a time. |
| 49_saved_settings | Settings saved only when asked (temp XDG dir); happy path only. |
| 50_boot_and_typing | Boot state; basic typing. |
| 50_search_field_behaviour | Pane fields are TextFields; clipboard reaches them. |
| 51_find_options | Match Case / Regex in the find bar. |
| 51_open_files | Open a large prose file and a code file. |
| 52_find_bar | Find bar end-to-end incl. replace and undo while the bar is focused. |
| 52_tabs | Tab navigation; many tabs. |
| 53_command_key | Command-key setting re-letters menus and moves shortcuts. |
| 53_find_integration | Find in Spinoza, bar focus, highlight accuracy. |
| 54_undo_and_save | Undo/redo; save and reopen. |
| 55_scrolling | Long document scrolling, wrap on/off. |
| 56_selection_and_mouse | Keyboard selection; mouse control. |
| 57_search_pane_virtualisation | 600 matches draw one screenful. |
| 58_global_search_journey | Full project-search journey: scope, case, regex, open-buffers-only, acting on results. |
| 59_search_loading_state | Pane shows debouncing / searching / done. |
| 60_demo | Narrated end-to-end demo of every 1.0 feature (8 acts). |
| 61_readme_gif | Records the README gif. |
| 61_search_streaming | Partial results while a slow search runs. |
| 62_search_pane_scrollbar | Pane scrollbar drag. |
| 63_search_results_tree | Results as list vs project tree. |
| 64_search_pane_chrome | Pane control glyphs and placement. |
| 65_chrome_zoom | Zoom scales chrome (fonts, controls, nav position). |
| 66_search_from_selection | Selection seeds Ctrl+F / Ctrl+Shift+F. |
| 67_menu_fits_any_window | Every menu row reachable at any window size (scrolling dropdowns). |
| 68_dropdown_manners | Dropdown behaviours (close, hover, keyboard ownership). |
| 69_escape_clears_selection | Escape clears selection only when nothing else claims it. |
| 69_search_filename | Ctrl+P quick-open; filename matches in the project pane. |
| 69_tab_context_menu | Right-click tab menu, keyboard ownership, bulk closes, one prompt for dirty batch. |
| 98_tab_visual_probe / 99_drag_visual_probe | Visual probes for tab drag and nav drag (screenshots). |

### Areas with NO spex coverage

Unsaved-prompt Save on an inactive tab, on an untitled buffer, or with a failing write; Save to read-only / vanished-directory paths; Save As failure feedback; Ctrl+Shift+S; File → Reload from Disk on a dirty buffer or a binary replacement; the native quit flow (prompt responses, Cancel then close again); tab-context bulk close over a deleted-on-disk buffer; CRLF / mixed line endings editing; symlinks (relative, loops); unreadable directories and files; FIFOs / device files in the picker; CLI launch (`qlx`, `QLX_CWD`/`QLX_TARGET`) — no spex sets them; corrupt or type-wrong settings.json, unwritable config dir; search_excludes editing and its effect; the ripgrep backend (no rg here); project replace races (repeat Replace, stale results, external edits) and replace on read-only/deleted files; multi-directory drag-move collisions; rename then click away; Ctrl+D / PageDown while a side pane holds the keyboard; find bar open + document focused + Ctrl+Z / Shift+Enter; status toast while the find bar has a replacement typed; very small windows and high zoom on small windows; clipboard tool missing/failing (spex use the file clipboard); Ctrl+P on a huge root; key repeat.

### Test helpers (`test/support/`)

| Helper | What it does / resets |
|---|---|
| `test_helpers/app_reset.ex` | `reset!` = `reset_layout!` (two Escapes, close nav, close project pane, zoom 100, text size 24, modifier Ctrl) + close every buffer but the first with `Buffer.close(_, :discard)` + select-all-delete the kept buffer. Does **not** reset theme, word wrap, line numbers, tab width, auto-indent, highlighting, fold level, nav width, results view, project-search query/options/scope/root, the kept buffer's file path/undo, nav root, status message, or the clipboard file; does not dismiss dialogs that ignore Escape. |
| `test_helpers/viewport_resizer.ex` | Sends `{:viewport, {:reshape, {w,h}}}` input; `viewport_size/0`. Does not resize the OS window. |
| `test_helpers/file_opener.ex` | `open_file/1` via `FileAPI.open`. |
| `test_helpers/integration.ex` | Shared vocabulary: fixture paths (`biblio/spinozas_ethics_p1.txt`, `lib/app.ex`, `/tmp/quillex_v1_test_save.txt`), `fresh_editor!`, trigger actions, focus helpers, buffer readers. |
| `test_helpers/semantic_helpers.ex`, `semantic_probe.ex`, `script_inspector.ex`, `text_assertions.ex`, `scene_helpers.ex` | Read rendered text, cursor, selection, scroll, tabs through Scenic's semantic layer / script table; debugging dumps. |
| `test_helpers/invariants.ex` | `assert_invariants!/0` cursor/selection-in-document checks. |
| `test_helpers/oracle.ex` | Independent document model for conformance spex. |
| `test_helpers/perf.ex` | PerfMonitor `stats/0`, `reset/0`. |
| `test_helpers/boundary.ex`, `spex_boundary.ex` | Boundary declarations restricting what spex may call. |
| `scrollable.ex` | Generic scroll helper module (support code). |

---

## 11. Ranked suspicions for the first QA sessions

1. **S1** Unsaved prompt → Save on a dirty tab closed by its × while another tab is active saves the active buffer and closes the clicked one unsaved. `qlx_root_scene.ex:3073-3078, 3301-3314`; `contrib/lib/components/tab_bar/tab_bar.ex:140-146`. §4
2. **S1** Unsaved prompt → Save closes the buffer even when no save happened (untitled → picker opens and the buffer vanishes, the picker then saves a different buffer; `readonly.txt` → "Save failed" then closed). `qlx_root_scene.ex:3076-3077, 3310-3311`; `buffer_manager.ex:158-170`. §4
3. **S1** Drag-moving two same-named files from different folders into one folder silently overwrites one. `navigator_ops.ex:43, 100-123, 132`; `side_nav.ex:1014-1022`. §5
4. **S1** Project replace with stale positions corrupts files on disk (repeat Replace on `search/sub/gamma.txt` line 2, or edit the file between search and replace); no undo for unopened files. `project.ex:283-300`; `project_search_store.ex:314-326, 471-509, 552-561`. §6
5. **S1/S2** ConfirmDialog takes bare `d` as "Replace All" / "Delete" / "Quit Without Saving" / "Close Without Saving"; Enter in the pane's replacement field opens Replace All. `confirm_dialog.ex:220-228`; `search_pane.ex:335-343`. §2, §6
6. **S1** Tab context "Close Other Tabs / to the Right / All" closes a clean deleted-on-disk buffer (the only copy) without asking. `qlx_root_scene.ex:2549-2558`. §4
7. **S2** Relative symlinks resolve against the cwd: wrong/empty buffer, Save writes a stray file. `path_identity.ex:8-9`. §4
8. **S2** Find bar open + document clicked: Ctrl+Z undoes twice, Ctrl+Shift+Z redoes twice, Shift+Enter inserts a newline and jumps. `search_bar.ex:213-246`; `qlx_root_scene.ex:1265-1269`. §2
9. **S2** A status toast appearing/clearing rebuilds the find bar: replacement text and option toggles reset, bar re-focuses itself and keystrokes can split between the bar and the document. `renderizer.ex:142-166, 440-446, 1358`; `contrib/lib/components/search_bar/state.ex:135`. §6
10. **S2** File → Reload from Disk discards unsaved edits without a prompt and loads binary/invalid UTF-8 content (`File.read`, not `TextFile.read`). `qlx_root_scene.ex:1122-1183`. §4
11. **S2** Ctrl+D (and PageUp/Down, Ctrl+Home/End) edit/move the hidden document while the file navigator or project-search field has the keyboard. `qlx_root_scene.ex:395-397, 846-865`. §2
12. **S2** Inline rename survives a click elsewhere: typing goes into the rename box, Enter renames the file. `side_nav.ex:268-270, 806-895, 1203-1210`. §5
13. **S2** Narrow window / high zoom → negative Frame size → RootScene crash (`qa resize 300 800`, or Ctrl+= to 400% with a <1240px window). `renderizer.ex:82, 93-96, 791`; `contrib/lib/widgex/utils/frame_utils.ex:22-42, 78-89`. §1
14. **S2** Type-wrong settings.json values crash boot or the first toggle; unwritable config dir crashes Save Settings. `settings_file.ex:140`; `view_store.ex:228-251`; `qlx_root_scene.ex:2956`. §8
15. **S2** Unreadable subdirectory crashes the navigator (`File.ls!`); a symlink loop hangs it and leaks the Elixir search (and Replace All) outside the project. `file_tree.ex:48, 63, 79`; `navigator_tree_sync.ex:72-80`; `backend/elixir.ex:73`. §5, §6

Next tier, worth a charter once these are done: Ctrl+Shift+S unbound though advertised (§3); Save As failures silent and double-click-to-open in the Save picker (§4); FIFO / `/dev/zero` via File → Open hangs the GUI (§4); `qlx` on a binary file fails boot (§1); external edits overwritten after undo-to-clean (§4); project-store crash on replacing a read-only/deleted result file (§6); Replace acting on the previous query's results during debounce (§6); one Escape closing both find bar and project pane (§2); F3 and Ctrl+S dead outside the editor (§2); preview slot hijacking an already-open tab (§4).


---

<!-- Built 2026-10-15 by reading the code (nothing was run). file:line references are
     against the qa/loop worktrees (quillex origin/main 4231a48, contrib bc4dc33) and will drift.
     Every "suspicion" is UNVERIFIED: reproduce it with qa/bin/qa before filing it in BUGS.md.
     Shifts: grep this file for the area you are chartering; don't read it whole. -->

# Quillex 1.0.0 — text-editing core QA inventory (part T)

Scope: typing, moving, selecting and editing text — the editor pane (contrib `TextField` in
`:store_backed` mode over Quillex's buffer process), the single-line fields that reuse
`TextField` in `:direct` mode, and every hand-rolled text box. Menus, keymap, file tree and
search panes are in `INVENTORY.part-app.md`; they appear here only where editing depends on them.

Path legend: bare paths are Quillex (repo root); `contrib:` = quillex-qa/scenic-widget-contrib
@ bc4dc33 (the pinned rev); `scenic:` = quillex-qa/scenic @ 7312934; `driver:` =
quillex-qa/scenic_driver_local @ 97d241c.

Severity tags (same scale as part-app): **S1** data loss / silent corruption, **S2** crash,
hang, lost input or input applied to the wrong target, **S3** broken feature / misleading UI,
**S4** cosmetic. Suspicion ids look like `[T4-S1]`; T10 points back to them.

QA-environment facts that matter here: the QA app is `MIX_ENV=test`, window 2000×1200
(`config/test.exs`), so PageUp/PageDown move `(1200-35) div 24 = 48` lines; `qa up` swaps the
test file clipboard for real `xclip` (`qa/lib/qa_driver.exs` `use_x_clipboard/0`); the
external-file poller runs every 500 ms (`lib/utils/external_file_sync.ex:23`). Defaults that
shape editing (`lib/gui/radix_cache/view_store.ex:36-79`): line numbers ON, matching brace ON,
word wrap OFF, auto-indent ON, tab width 4, text size 24, syntax highlighting ON, action
feedback toasts ON, font IBM Plex Mono (`lib/gui/theme.ex:6-9`).

**Why the existing spex are blind to a whole class of bugs:** they type with scenic_mcp
`send_text`, i.e. bare `{:codepoint, ...}` events. A real keyboard (and the QA driver) sends
key press → codepoint → key release, and every `:key` event is BROADCAST to every component
that requested `:key` (root scene, editor, find bar, project pane, file nav, icon menu, …),
while codepoints go only to the top `:codepoint` capturer. Bugs where two listeners both act
on one chord, or where a chord races typed text, only show up with real key events. T2 maps
this; most of T10 lives there.

---

## T1. Every text-entry field in Quillex

| Field (id) | Where created | Mode | Lines | Enter | Esc | Tab |
|---|---|---|---|---|---|---|
| Main editor `:buffer_pane` | `lib/gui/scenes/root/qlx_root_scene_renderizer.ex:1377-1455` (add_to_graph 1450) | store_backed (dispatch `PaneStore`, source `:radix_pane_main`) | multi | `{:newline, :at_cursor}` (auto-indent) or `{:newline, :no_indent}`; any modifiers, repeats (`contrib:lib/components/text_field/reducer.ex:731-744`) | editor itself: nothing. Root clears the selection if nothing else claims Esc (`lib/gui/scenes/root/qlx_root_scene.ex:487-493, 893-905`); find bar closes if open (`contrib:lib/components/search_bar/search_bar.ex:206`); project pane closes if open (`contrib:lib/components/search_pane/search_pane.ex:290-299`); gutter menu closes (`contrib:…/text_field.ex:354`) | inserts a literal `"\t"` for ANY mods except exactly `[:shift]` (`reducer.ex:756-759`); Shift+Tab = `{:unindent, tab_width}` (`reducer.ex:747-753`) |
| Find query `:search_bar_query_field` | `contrib:lib/components/search_bar/renderer.ex:131, 195-213` | direct | single | `{:enter_pressed}` → bar casts `{:search_next}` (`search_bar.ex:290-300`). Shift+Enter read by the bar as a key → `{:search_prev}` (`search_bar.ex:213`) | bar's own key clause → `{:search_close}` → `hide_search_bar` (`qlx_root_scene.ex:1271, 3775-3805`); field's `escape_pressed` ignored (`search_bar.ex:305`) | `{:tab_pressed}` → switches field only in replace mode (`search_bar.ex:307-317`) |
| Replace `:search_bar_replace_field` | same file, replace row only | direct | single | `{:replace_requested, text}` = replace current match (`search_bar.ex:290-300`, `qlx_root_scene.ex:1291-1294`) | closes bar | back to query |
| Project query `:search_pane_query_field` | `contrib:lib/components/search_pane/renderizer.ex:501, 553-570` | direct | single | nothing (search runs as typed) (`search_pane.ex:335-343`) | pane closes (or its settings panel) whether or not the pane has focus (`search_pane.ex:290-299`) | to replace field only if that row is open (`search_pane.ex:356-366`) |
| Project replace `:search_pane_replace_field` | same | direct | single | `{:search_pane, :replace_all, text}` → confirm dialog (`qlx_root_scene.ex:2751-2753`) | pane closes | to query |
| Save-As filename `:filename_input` | `contrib:lib/components/file_picker/renderer.ex:350-378` | direct | single | save (`contrib:lib/components/file_picker/file_picker.ex:178-181`) | cancel (`file_picker.ex:183-185`) — only while the field is focused; save mode does not request `:key` itself (`file_picker.ex:81-95`) | `tab_pressed` unhandled (catch-all `file_picker.ex:187`) → nothing |
| File-tree inline rename | `contrib:lib/components/side_nav/side_nav.ex:561-580` (start, captures `[:key, :codepoint]` at 573), keys 805-895, ops `contrib:…/side_nav/reducer.ex:289-346` | hand-rolled (not TextField) | single | commit if changed (`side_nav.ex:805-820`) | cancel (`side_nav.ex:821-829`) | not handled; falls to tree navigation |
| Go to Line prompt (Ctrl+G) | `qlx_root_scene.ex:1817-1841`, keys 139-198 | root-owned, digits from `:key` events (1971-1977) | single | commit (`:key_enter`; also `:key_kp_enter`, a spelling the driver never sends) | close | ignored |
| Search Filename (Ctrl+P) | `qlx_root_scene.ex:2023-2060`, keys 204-263 | root-owned, codepoints appended, Backspace only | single | open selected result | close | ignored |
| View ▸ Zoom stepper typed value | `contrib:lib/components/icon_menu/reducer.ex:57-95` | IconMenu, digits via codepoint, max 4 | single | commit (`[:key_enter, :key_kp_enter]` at 87) | abandon edit | n/a |
| File picker, OPEN mode | `file_picker.ex:93` captures `[:key, :codepoint]` | no text entry: codepoints swallowed, keys navigate the list | — | open | cancel | — |

Text size and tab width are sliders (no typing) — `qlx_root_scene_renderizer.ex:1220-1236`.

Single-line `:direct` TextField behaviour (all five fields above that are TextFields):
- Text arrives ONLY as codepoints; `:key` letters are ignored (`reducer.ex:43-94`). Codepoints
  with ctrl/meta/super are dropped, shift/alt/locks allowed (`reducer.ex:25-27, 78-85`).
- Codepoints within 50 ms of the field becoming focused by CREATION or CLICK are dropped
  (`reducer.ex:31, 52-66`; `focus_time` set at `contrib:…/text_field/state.ex:275-276` and
  `reducer.ex:504`). Focus via `handle_put(:focus)` does not set it (`state.ex:623-626`).
- Backspace/Delete (+repeat), Ctrl+Backspace/Ctrl+Delete (space-delimited words,
  `reducer.ex:1596-1653`), Left/Right/Shift+Left/Right (+repeat), Ctrl+A, Ctrl+C/X/V work.
- Home/End match EXACTLY `{:key_home, 1, []}` (`contrib:lib/utils/scenic_events_definitions.ex:318-319`,
  `reducer.ex:257-263`): Shift+Home/End and Ctrl+Home/End do nothing in a field.
  (Shift+Home/End FIXED, B-172, shift 20261017-040501; Ctrl+Home/End FIXED, B-192: `reducer.ex` clause
  "Ctrl+Home / Ctrl+End go to the start / end of the text", checked shift 20261017-092501.)
- Ctrl+Left/Right move ONE CHARACTER (Ctrl ignored, `reducer.ex:219-235`) — no word moves.
  (FIXED, B-173, shift 20261017-040501: word steps, Ctrl+Shift selects.)
- No undo key: Ctrl+Z is not bound in direct mode. In the find bar Ctrl+Z undoes the DOCUMENT
  (`search_bar.ex:232-246` → `qlx_root_scene.ex:1265-1269`), by design.
- A click inside an already-focused field emits `{:text_changed, …}` (`reducer.ex:515-520`).
- Clicking a field does NOT capture `:codepoint` in direct mode (only the store-backed path calls
  `announce_focus_taken`, `contrib:…/text_field.ex:526, 543, 783-788`); hosts re-focus it.
- Seeded text arrives selected (`initial_selection: :all`, find query and project query), so
  the first character typed replaces it (`contrib:…/search_bar/renderer.ex:204`,
  `contrib:…/search_pane/renderizer.ex:561`, `text_field.ex:742-752`).

Hand-rolled boxes: rename (any-mods codepoints inserted; Backspace/Delete/arrows/Home/End
key_state 1 only, so holding Backspace deletes one char; no clipboard, no selection), Go to Line
(digits only from `:key_N` atoms), file finder (no caret: append + Backspace), zoom stepper
(digits only).

Suspicions — T1
- **suspicion [T1-S1] S1/S2** Save As: clicking anywhere inside the dialog hands the keyboard
  to the EDITOR. `handle_regular_left_press` grants `:buffer` for every click below the top bar
  unless one of five dialog flags is set, and `show_file_picker` is not one of them
  (`qlx_root_scene.ex:736-747`; it also clears the pane's overlay gate at 729). `grant_keyboard(:buffer)`
  sends `:focus`, which pushes the editor onto the `:codepoint` capture stack ABOVE the filename
  field (`contrib:…/text_field.ex:790-795`). Input: Ctrl+S on a new buffer (or File ▸ Save As),
  click into the filename box, type `abc`, Backspace. Expect: `abc` inserted into the document,
  Backspace deleting in both the document and the filename, and a second click in the dialog
  moving the document caret (overlay gate now off). Same mechanism for the OPEN picker (letters
  typed after clicking a file land in the document).
- **suspicion [T1-S2] S2** View ▸ Zoom, "click the number to type one": the click is below the
  top bar, so the root grants the editor the keyboard (`qlx_root_scene.ex:736-747`) and the
  editor's codepoint capture lands on top of IconMenu's (`contrib:lib/components/icon_menu/icon_menu.ex:289`).
  Type `150` → expect the digits in the document, the stepper unchanged, Enter (captured `:key`,
  still IconMenu's) committing an empty edit = no-op (`icon_menu/reducer.ex:506-516`).
- **suspicion [T1-S3] S3** Multi-line clipboard pasted into any single-line field: direct-mode
  paste splits on `"\n"` and inserts real lines (`reducer.ex:544-551, 1777-1832`; `text_field.ex:616-627`).
  A one-line field then holds several lines, all drawn at the same y (`contrib:…/renderer.ex:715-719`,
  single-line range = all rows `state.ex:1070-1071`). Expect overlapping text; the find query
  contains `\n` so nothing matches; Save-As filename contains a newline.
- **suspicion [T1-S4] S3** Keypad: Go to Line and the file finder match `:key_kp_enter` and
  digits `"key_kp_" <> d` (`qlx_root_scene.ex:150, 216, 1974`), IconMenu matches
  `:key_kp_enter` (`icon_menu/reducer.ex:87`), but the driver emits `:key_kpenter` and `:key_kp1`
  (`driver:lib/from_port.ex:637-652`). Expect keypad Enter and keypad digits to do nothing in
  those boxes.
- **suspicion [T1-S5] S3** Single-line field gaps listed above (Shift+Home/End dead, Ctrl+arrows
  move one char, no undo). Expect QA to see them as "keys do nothing" in find/replace/project/Save-As.
- **suspicion [T1-S6] S2** First character typed within 50 ms of a field appearing is dropped
  (debounce above). With the QA driver: Ctrl+F (or Ctrl+Shift+F) then type at once → first
  char lost, and since the seeded query is selected, the second char replaces it. See [T2-S2].
- **suspicion [T1-S7] S3** Clicking inside the focused find query re-runs the search
  (`reducer.ex:515-520` → `search_bar.ex:274-286` → `qlx_root_scene.ex:1223-1238`), which can
  move the document cursor to "the first match ending after the cursor" (`lib/buffers/core/search.ex:13-22`).
  Same click in the project query re-runs the project search.
- **suspicion [T1-S8] S2** Save-As does not capture `:key` (`file_picker.ex:81-95`), so root
  chords still fire under it: Ctrl+W closes the active buffer, Ctrl+N/Ctrl+O/Ctrl+P open things
  (`qlx_root_scene.ex:331-352`, unguarded). (App-layer; flagged for part A.)

---

## T2. How a keystroke reaches the editor

### Who listens

| Process | Requests | Captures | Source |
|---|---|---|---|
| RootScene | `:viewport, :cursor_pos, :cursor_scroll, :cursor_button, :key` | `[:key, :codepoint, :cursor_button]` while Go to Line / file finder / tab menu is open | `qlx_root_scene.ex:116, 1839, 2055, 2361` |
| Editor TextField (store_backed, editable) | `:cursor_button, :cursor_pos, :key, :codepoint, :cursor_scroll` | `:codepoint` on init-if-focused, on every `handle_put(:focus)`, on click-focus; released (one entry) on `handle_put(:blur)` | `contrib:…/text_field.ex:257-265, 277, 783-802` |
| SearchBar | `:key, :codepoint, :cursor_button, :cursor_pos` (acts on keys whether or not focused) | — (its two TextFields capture) | `contrib:…/search_bar.ex:110, 196-269` |
| SearchPane | `:key, :codepoint, :cursor_scroll` | pointer only, for scrollbar drags | `contrib:…/search_pane.ex:95` |
| SideNav | `:key, :codepoint, :cursor_scroll` | `[:key, :codepoint]` during rename | `contrib:…/side_nav.ex:141, 573` |
| FilePicker | open: `:key, :cursor_scroll, :cursor_button` + capture `[:key, :codepoint]`; save: `:cursor_scroll, :cursor_button` only | | `contrib:…/file_picker.ex:81-95` |
| IconMenu | `:cursor_pos, :cursor_button, :key, :cursor_scroll` | `[:key, :codepoint]` while a dropdown is open | `contrib:…/icon_menu/icon_menu.ex:102, 283-289` |
| ConfirmDialog | `:key, :cursor_button` | `[:key, :codepoint]` | `contrib:lib/components/confirm_dialog/confirm_dialog.ex:195-196` |

Scenic routing (`scenic:lib/scenic/view_port.ex:2033-2060, 2109-2193`): a captured input type
goes ONLY to the head of that type's capture list; otherwise to every requester (positional
input projected into each requester's local space, `view_port.ex:2229-2250` — so the editor
receives clicks that land on the tab bar or status bar, with out-of-frame local coords).
`capture_input` pushes without de-duplication and `release_input` removes one occurrence
(`view_port.ex:1791-1826`).

Driver facts (`driver:lib/from_port.ex:205-254, 675-684`; `driver:c_src/device/nvg/glfw.c:105-108, 234`):
keys are `{:key, {atom, 0|1|2, mods}}` (2 = repeat); codepoints come from GLFW's
`charmods` callback with the same mods list; mods are built by prepending, so Ctrl+Shift is
`[:ctrl, :shift]`; GLFW strips caps/num-lock from mods unless lock-key-mods is enabled (it is
not). Control-character codepoints (<32) never arrive, so Ctrl+letter, Enter, Tab, Backspace have
no codepoint; Alt+letter DOES produce a codepoint on X11 via charmods.

### The editor path (store-backed)

```
GLFW → ViewPort ─┬─ :key (broadcast) ──► Root route_input ──(sync GenServer.call)──────────────┐
                 │                    ├► Editor TextField ─┐                                    │
                 │                    ├► SearchBar / SearchPane / SideNav / IconMenu …          │
                 └─ :codepoint (captured) ──► Editor TextField                                  │
Editor TextField: input_to_buffer_action/2 → GenServer.cast(PaneStore, {:action,[a]})           │
PaneStore: cast to active buffer's Buffer.Process (whichever is active WHEN it runs)            │
Buffer.Process: reduce (try/rescue per action) → Search.resync → publish :radix_buf_<uuid> ◄────┘
PaneStore: republish on :radix_pane_main (+ pane_view) → TextField, HighlightStore, ProjectSearchStore
TextField handle_info: replace mirror (lines/cursor/selection/search/folds) → re-render
```

- Translation: `contrib:…/text_field.ex:288-427` (gates), `493-583` (dispatch),
  `contrib:…/reducer.ex:721-1137` (`input_to_buffer_action/2`). Modifiers are normalised once
  (`text_field.ex:475-478` → `contrib:lib/utils/primary_modifier.ex:52-64`: with the Command
  setting a real Ctrl is DROPPED from the list). Codepoint mods are not normalised.
- Gates in order: gutter-menu/gutter clauses (BEFORE any gate, `text_field.ex:302-382`) →
  overlay gate drops ALL `:key`/`:codepoint` while `overlay_open` is truthy (`390-394`) → focus
  gate (`397-401`) → wheel bounds check (`407-420`).
- Store contract: the TextField owns nothing; `Buffer.Process` (`lib/buffers/buf_proc/buffer_process.ex`)
  owns text, cursor, selection, search and history. Edits round-trip: cast → PaneStore
  (`lib/gui/radix_cache/pane_store.ex:57-63`) → buffer cast (`buffer_process.ex:63-77`) →
  `apply_actions` (`89-131`) → publish → PaneStore republish (`pane_store.ex:107-132`, with
  per-uuid `pane_view` scroll/folds at 145-151) → `handle_info(:buf_state_changes)`
  (`text_field.ex:1002-1147`). The widget resolves Up/Down itself (absolute `{:set_cursor}` /
  `{:select_to}`) whenever wrap is on OR any fold exists (`reducer.ex:1139-1161, 1541-1544`).
- Root shortcuts bypass PaneStore: `dispatch_to_active_buffer` makes a SYNCHRONOUS
  `GenServer.call` straight to the buffer (`qlx_root_scene.ex:846-923`), guarded only by
  `show_goto_line / show_file_finder / show_search_bar / dialogs / show_file_picker` (854-859).
- Focus: the root records `keyboard_owner` and hands focus with `grant_keyboard/2`
  (`qlx_root_scene.ex:3668-3713`): `:buffer` → blur side pane + find bar, clear overlay gate,
  `:focus` editor; `:side_pane` → blur editor, focus pane; `:search_bar` → blur editor, set the
  bar's rect as overlay gate, focus bar. Called from every left press below the top bar
  (`714-757`), from `{:focus_taken, …}` events (2613-2622) and `{:search_bar_focus_taken}` (1219).
  Find bar open: blur + gate set BEFORE render (`3715-3772`); close: gate off + `:focus` (3775-3805)
  — but `keyboard_owner` is not reset there.

Where key vs codepoint are handled (editor): text = codepoints only (`reducer.ex:721-728`);
everything else = `:key` (Enter 731, Tab 747/756, Backspace 762, Delete 768, arrows 774-812,
Home/End 825-841, Ctrl+A/C/X/V/Z/S/F/H/G, F3 844-906, shift tracking for Shift+wheel
1118-1132). Repeat (`key_state 2`) is honoured for Enter, Tab, Backspace, Delete, arrows,
Home, End; NOT for any Ctrl chord or F3 (exact `1`), nor for the root's PgUp/PgDn/Ctrl+D/
Ctrl+Home/Ctrl+End (`qlx_root_scene.ex:395-471`). Ctrl chords match the exact list `[:ctrl]`
(Ctrl+Shift+A etc. do nothing); Backspace/Delete/arrows/Home/End use membership (`:ctrl in mods`,
`:shift in mods`), so extra modifiers are ignored there.

Keys BOTH the root and the editor act on: Ctrl+Home/Ctrl+End (root `:doc_start/:doc_end`,
editor `:line_start/:line_end` because its Home/End clauses ignore Ctrl), Ctrl+Shift+Home/End
(root `{:select_to, {1,1}|doc_end}`, editor `{:select_to, :line_start|:line_end}`). Keys the
find bar acts on even when it does NOT have focus: Esc, Shift+Enter, Ctrl+H, Ctrl+Z,
Ctrl+Shift+Z, Ctrl+Y, Ctrl+F (`search_bar.ex:206-256`).

Suspicions — T2
- **suspicion [T2-S1] S1/S2** Root shortcuts overtake typed text. Typed characters travel
  TextField → cast → PaneStore → cast → buffer; Ctrl+Home, Ctrl+End, Ctrl+Shift+Home/End,
  PageUp, PageDown, Ctrl+D and Esc(clear selection) are a direct `call` from the root
  (`qlx_root_scene.ex:395-493, 907-923`). Whenever the TextField is a few ms behind (it
  re-renders after every snapshot: highlight rebuild, whole-document scans — see [T9-S3]), the
  root's action reaches the buffer first. Input (real keys, no delay): type `xyz` then Ctrl+Home;
  `abc` Enter Ctrl+D; `foo` PageDown. Expect: trailing letters inserted at the new position
  (document start / a page down), Ctrl+D deleting the line BEFORE the Enter took effect. Most
  likely in a big highlighted file.
- **suspicion [T2-S2] S2** Opening an overlay from the editor races typed text. Ctrl+F
  (also Ctrl+G) is an event from the editor to the root; the root's `:blur` and overlay gate
  reach the editor only after the root has done up to two synchronous buffer reads
  (`qlx_root_scene.ex:3404-3486`). Codepoints already queued in the editor are typed into the
  DOCUMENT; ones that arrive before the query field exists go to the blurred editor (dropped);
  ones within 50 ms of the field's creation are debounced ([T1-S6]). Input: Ctrl+F then
  `hello` with no delay. Expect a stray char in the document and a truncated query.
- **suspicion [T2-S3] S2** Ctrl+F while the find bar is already open but the document has the
  keyboard (you clicked back into the text) focuses NOTHING. `do_show_search_bar` blurs the
  editor and sets the gate (`qlx_root_scene.ex:3729-3757`) but never sends `:focus` to the bar
  (only `grant_keyboard(:search_bar)` does, 3709); the bar's own Ctrl+F clause calls
  `focus_fields` with `focused: false` (`search_bar.ex:254-256, 342-356`). Input: Ctrl+F, type
  `foo`, click in the text, Ctrl+F, type `bar`. Expect `bar` to vanish (neither field nor
  document); a click on the field recovers.
- **suspicion [T2-S4] S1/S2** A status toast recreates the find bar. Every change between
  "no status" and "a status" (`status_message` in `@view_keys`, `qlx_root_scene.ex:1434-1457`)
  makes `needs_buffer_pane_recreation?` true (`qlx_root_scene_renderizer.ex:1345-1362`), which
  deletes and re-adds `:search_bar` (`renderizer.ex:142-148, 166`). The new bar starts
  `focused: true` on the QUERY field (`contrib:…/search_bar/state.ex:135, 143`), with the query
  selected, its own codepoint capture on top, empty replacement (`renderizer.ex:439-454` passes
  no `replace_query`, no case/regex flags), and toggles shown off while the root keeps
  `search_opts`. Triggers: any action-feedback toast (copy, cut, paste, undo, redo —
  `buffer_process.ex:146, 155, 172, 201-202`), "Line N", save messages, and each toast's
  8-second expiry (`view_store.ex:33, 410-421`). Input A: Ctrl+H, type a replacement, click
  Replace, Ctrl+Z → expect the replacement text gone and focus on the selected query. Input B:
  find bar open, click into the document, Ctrl+C on a selection, keep typing → expect letters
  going into the find query (re-searching, cursor jumping) while Backspace/Enter act on BOTH the
  document and the field; 8 s later the same again.
- **suspicion [T2-S5] S1** With the find bar visible and the document focused, Ctrl+Z undoes
  TWICE and Ctrl+Shift+Z redoes twice: the editor sends `:undo` (`reducer.ex:869-876`) and the
  unfocused bar casts `{:undo_requested}` (`search_bar.ex:232-246`) which the root dispatches
  unguarded (`qlx_root_scene.ex:1265-1269`). Input: Ctrl+F, click into the text (no Esc), type
  `a` `b` `c`, Ctrl+Z → expect only `a` left (two steps undone).
- **suspicion [T2-S6] S1** Side pane focused (project search or file nav) does not stop
  document shortcuts: the dispatch guard lacks `show_project_search` and `keyboard_owner`
  (`qlx_root_scene.ex:854-859`). Input: Ctrl+Shift+F, type a query, Ctrl+D / PageDown /
  Ctrl+End. Expect a document line deleted / the editor cursor moved while you were in the
  pane. (File-nav rename is safe: it captures `:key`.)
- **suspicion [T2-S7] S3** Once you have CLICKED into the find bar (that is what sets
  `keyboard_owner: :search_bar`, via `{:search_bar_focus_taken}` → `grant_keyboard`), it stays
  `:search_bar` after the bar is closed with Esc (`hide_search_bar` refocuses the editor but does
  not reset the owner, 3775-3805). Expect: Esc no
  longer clears a selection (`escape_clears_selection?` requires `:buffer`, 893-897) until you
  click the text; and if the side pane is toggled now, the recreated editor comes up UNFOCUSED
  (`renderizer.ex:1400`) so typing goes nowhere.
- **suspicion [T2-S8] S4** (REFUTED by code, shift 20261017-042501: `scenic/lib/scenic/view_port.ex:1773-1782` `handle_capture` skips a pid already capturing that input) The editor's `:codepoint` capture grows by one entry per click in
  the text (root `grant_keyboard(:buffer)` → `:focus` → `capture_input`, no dedupe) and each
  blur removes one. Harmless while every other text consumer captures on top; worth checking
  with `:_fetch_input_captures` if typed text ever goes "nowhere" after many clicks.
- **suspicion [T2-S9] S1** Typing then switching buffers fast (tab click, Ctrl+N, Ctrl+W):
  PaneStore forwards each queued action to whichever buffer is active when it runs
  (`pane_store.ex:57-63, 72-103`), so characters typed into A can land in B.
- **suspicion [T2-S10] S3** (real hardware only) Alt+letter types the letter: GLFW charmods
  delivers it with `[:alt]`, and `:alt` is deliberately not a command modifier
  (`reducer.ex:20-27, 706-728`). The QA driver sends no codepoint for Alt chords, so it cannot
  reproduce this.

---

## T3. Caret movement and selection (editor)

| Key | Editor sends | Buffer does | Notes |
|---|---|---|---|
| Left / Right | `{:move_cursor, :left/:right, 1}` (`reducer.ex:774-794`) | ±1 column, **never wraps across lines** (`lib/buffers/core/editing.ex:165-179`) | Left at col 1 and Right at EOL do nothing. With a selection: collapse to the matching edge AND move one more (`editing.ex:97-145`, tested as intended in `test/reducers/buffer_reducer_cursor_selection_test.exs:19-51`) |
| Up / Down | no wrap & no folds: `{:move_cursor, :up/:down, 1}`; else widget-resolved `{:set_cursor, pos}` (`reducer.ex:804-812, 1139-1161`) | keeps `desired_col` ghost column (`lib/buffers/buf_proc/cursor.ex:88-92`) | Up on line 1 / Down on the last line stay put (no jump to line start/end). With a selection: collapse to start (Up) / end (Down), then move |
| Home / End | `{:move_cursor, :line_start/:line_end}`; Shift → `{:select_to, :line_start/:line_end}` (`reducer.ex:825-841`) | col 1 / len+1, clears selection (`editing.ex:23-50`) | no smart Home (first non-blank); buffer resolves the line, not the mirror |
| Ctrl+Home / Ctrl+End | editor: line start/end (Ctrl ignored); root: `{:move_cursor, :doc_start/:doc_end}` (`qlx_root_scene.ex:425-434`) | doc start / end of last line | double-dispatch, see T2 |
| Ctrl+Shift+Home / End | editor `{:select_to, :line_*}`; root `{:select_to, {1,1}}` / `document_end` (`qlx_root_scene.ex:439-455, 833-837`) | | |
| PageUp / PageDown | root only, ANY mods, press only (`qlx_root_scene.ex:461-471`) | `{:page_up/down, n}`, clears selection (`editing.ex:87-93`) | `n = (frame_h - 35) div 24` fixed (`qlx_root_scene.ex:14, 839-844`) |
| Ctrl+Left / Right | `{:move_cursor, :prev_word/:next_word}` (`reducer.ex:774-794`) | `lib/buffers/buffer_utils.ex:2-50`, same line only | word = run of non-SPACE graphemes: tabs and punctuation are word characters; never crosses a line |
| Ctrl+Shift+Left / Right | `{:select_text, :prev_word/:next_word}` | `Selection.select_to` (`lib/buffers/buf_proc/buffer_reducer.ex:411-417`) | |
| Shift+arrows | `{:select_text, dir, 1}` (no wrap/folds) or `{:select_to, pos}` | `editing.ex:385-427` (contract/cancel/extend), `439-452` | Shift+Up on line 1 does not select to col 1 |
| Ctrl+A | `:select_all` exact `[:ctrl]`, press only (`reducer.ex:844`) | `editing.ex:476-491` | empty buffer `[""]` → no selection |
| Esc | root `:clear_selection` (conditions in T1) | | |
| Ctrl+Up/Down, Alt+arrows, Shift+PgUp/PgDn | treated as plain Up/Down / PgUp/PgDn | | no line moving, no selection by page |

- Sticky column: buffer side `Cursor.desired_col` (set by every absolute move,
  `cursor.ex:59-65`; kept by `move_vertical`; reset on undo by `settle`, 102). Widget side
  `goal_display_col` for wrap/fold moves (`reducer.ex:1476-1528`). A widget-resolved Up/Down sends
  `{:set_cursor}`, which resets the buffer's `desired_col` (`buffer_reducer.ex:135-140`), so the
  two ghost columns can disagree after toggling wrap.
- Positions are always clamped into the document by the buffer (`editing.ex:7-15`,
  `lib/buffers/core/position.ex:4-8`) except `{:select_range}` (mouse) and the `end` of
  `{:select_to}` (`buffer_reducer.ex:207-221`, `editing.ex:439-452`), which store raw coordinates.
- Empty buffer: data is `[""]`; every move is a no-op. Very long lines (wrap off): view follows
  horizontally via `ensure_cursor_visible` (`contrib:…/state.ex:1164-1244`).

Suspicions — T3
- **suspicion [T3-S1] S1** Ctrl+Backspace / Ctrl+Left / Ctrl+Shift+Left from END OF LINE skip a
  one-character last word. `find_prev_word_start` clamps the cursor to `max_col` (the last
  character) instead of `max_col+1` (`buffer_utils.ex:37`), so it starts one to the left.
  Input: line `if x {`, caret at end, Ctrl+Backspace. Expect `if ` (deleted `x {`) instead of
  `if x `. Also `a b` → whole line deleted. Untested: `test/reducers/buffer_reducer_cursor_selection_test.exs:185-232`
  only uses multi-letter last words.
- **suspicion [T3-S2] S3** While the find bar is visible (even after clicking back into the
  text) the root's guard blocks PageUp/PageDown, Ctrl+D, Ctrl+Home/End and Ctrl+Shift+Home/End
  (`qlx_root_scene.ex:854-859`), but the editor still sends its half: Ctrl+Home = Home,
  Ctrl+End = End, Ctrl+Shift+Home = Shift+Home. Expect PgDn dead and Ctrl+End stopping at the end
  of the current line.
- **suspicion [T3-S3] S3** Page size ignores the actual line height: fixed 24 px
  (`qlx_root_scene.ex:14, 839-844`) vs text size 12–72, and ignores status strip / word wrap.
  At text size 48 PageDown jumps two screens; at 12, half a screen.
- **suspicion [T3-S4] S3** (Filed B-184, shift 20261017-042501) Up/Down under word wrap or with any fold are computed from the
  widget's mirror (`reducer.ex:1139-1161`). When snapshots lag (fast typing), Enter then Down
  (or `abc` then Down) is resolved from the pre-edit cursor and sent as an absolute
  `{:set_cursor}` → caret lands one line/three columns short; next typing goes there.
- **suspicion [T3-S5] S3** Shift+PageUp/PageDown clear the selection instead of extending it,
  contradicting the "Shift+Move" help row (`lib/utils/commands.ex:249-258`). (Filed B-176, shift 20261017-042501.)
- **suspicion [T3-S6] S3** Two different word definitions: movement/deletion = non-space runs
  (`buffer_utils.ex`), double-click = `~r/[\w]/` WITHOUT the `u` flag (`contrib:…/state.ex:1045`),
  i.e. ASCII letters/digits/underscore only. Expect double-click on `café` to select `caf`, on
  `naïve` to select `na`; Ctrl+Right over `foo.bar(baz)` to jump the whole thing.

---

## T4. Editing

- **Insertion**: codepoint → `{:insert, char, :at_cursor}` → `buffer_reducer.ex:258-289`:
  `History.push`, delete selection if any, `Document.insert_multi_line_text`
  (`editing.ex:217-271`), cursor to `col + String.length(text)` (graphemes), clamped.
- **Backspace / Delete**: `{:delete, :before_cursor}` / `{:delete, :at_cursor}`
  (`buffer_reducer.ex:329-353`): selection first, else one grapheme; joins lines at col 1 / EOL
  (`editing.ex:303-376`). Repeat works.
- **Ctrl+Backspace / Ctrl+Delete**: `{:delete, :prev_word/:next_word}` → `delete_span`
  (`buffer_reducer.ex:436-456, 499-509`); same line only (no-op at col 1 / EOL); IGNORES and
  keeps any selection.
- **Enter**: `{:newline, :at_cursor}` (`buffer_reducer.ex:223-233`): split line, copy the
  CURRENT line's leading `[\t ]+` to the new line after stripping the moved text's own leading
  whitespace (`517-535`); `{:newline, :no_indent}` when auto-indent is off (236-243). Does NOT
  touch the selection. Any modifier = newline (Shift/Ctrl/Alt+Enter).
- **Tab / Shift+Tab**: Tab inserts one literal `"\t"` at the cursor (replaces a selection);
  no spaces option, no block indent. Shift+Tab removes one leading `\t` or up to `tab_width`
  leading spaces from the CURSOR line only (`buffer_reducer.ex:291-314`); selection untouched.
- **Typing over a selection**: insert/Backspace/Delete/paste/cut delete it first
  (`editing.ex:518-579`).
- **Line operations**: Ctrl+D = delete line (`buffer_reducer.ex:383-405`, root `qlx_root_scene.ex:395-397`,
  menu `1632-1634`). No duplicate/move line, no case change, no comment toggle, no
  overwrite/Insert mode (`key_insert` handled nowhere).
- Read-only buffers reject mutating actions (`buffer_process.ex:236-257`) but nothing in lib
  creates one.

Suspicions — T4
- **suspicion [T4-S1] S1** Stale selections. These actions leave `buf.selection` set, with
  coordinates that may no longer describe what is highlighted: Enter (`buffer_reducer.ex:223-243`),
  Ctrl+Backspace/Ctrl+Delete (436-456, 499-509), Shift+Tab (291-314), find typing / F3 / Enter
  in the find bar / `:search_at` (`lib/buffers/core/search.ex:13-32, 51-59, 220-230` move the
  cursor with `Navigation.move_cursor`, which keeps the selection), replace and replace-all
  (63-94). The next character typed then deletes the selection range and jumps the caret there
  (`buffer_reducer.ex:265-279`). Inputs: (a) double-click `bar` in `foo bar baz`, Enter, type
  `x` → expect `x` at the END of line 1, not on line 2; (b) select a word on line 5, Ctrl+F
  (seeds with it), Enter twice to reach a later match, Esc, type `x` → expect the line-5 word
  replaced, off-screen, caret jumping back; (c) select across lines, Ctrl+Backspace, type →
  expect the old multi-line range deleted. Esc does not clear it while the bar is still
  flagged open ([T2-S7], `qlx_root_scene.ex:893-905`).
- **suspicion [T4-S2] S3** Ctrl+Tab and Ctrl+Shift+Tab (tab-switching in most apps) insert a
  literal tab: the Tab clause matches any mods except exactly `[:shift]` (`reducer.ex:747-759`);
  nothing in the root binds Ctrl+Tab.
- **suspicion [T4-S3] S1** Tab with a multi-line selection replaces the whole selection with
  one `\t` (no block indent; undo recovers). Shift+Tab with a selection unindents only the
  caret line and leaves the selection's columns stale ([T4-S1]).
- **suspicion [T4-S4] S3** Keypad Enter does nothing in the editor and in single-line fields:
  only `:key_enter` is matched (`reducer.ex:114, 132, 731`); the driver sends `:key_kpenter`
  (`driver:lib/from_port.ex:652`). Keypad digits without NumLock do nothing (GLFW sends no char).
- **suspicion [T4-S5] S3** Auto-indent adds whitespace. Enter at col 3 of `    foo` gives
  `  ` / `    foo` (6 spaces of indent in total, trailing whitespace left on line 1); Enter
  before ` bar` in an indented line eats that space (`buffer_reducer.ex:223-233, 527-535`).
- **suspicion [T4-S6] S2** Shift+Enter in the document while the find bar is visible inserts a
  newline (editor, any-mods Enter) AND jumps to the previous match (unfocused bar,
  `search_bar.ex:213`).
- **suspicion [T4-S7] S4** Typing a combining mark (U+0301) or ZWJ mid-line moves the caret one
  grapheme too far: the cursor advances by `String.length(text)` of the inserted codepoint
  (`editing.ex:239-241`) while the line's grapheme count did not grow. Clamped only at EOL.
  (Filed B-177, shift 20261017-042501: skin tones / flags / ZWJ typed one codepoint at a time; contrib fields too.)

---

## T5. Undo and redo

- History lives in the buffer: `BufState.undo_stack/redo_stack` of `{data, cursor, selection}`
  snapshots, max `undo_max_size` = 100 (`lib/buffers/buf_proc/buf_state.ex:59, 108`;
  `lib/buffers/core/history.ex:7-48`). The editor's own stacks are unused in store-backed mode.
- Grouping: none. Every mutating action pushes one snapshot before it runs — each typed
  character, Backspace, Enter, Tab, paste, cut, Ctrl+Backspace, Ctrl+D, Shift+Tab, replace
  (one), replace-all (one for all, `search.ex:85-94`), project replace on an open buffer
  (`search.ex:110-119`). Any push clears redo.
- Undo/redo restore text, cursor (`Cursor.settle`) and the SELECTION; dirty is recomputed as
  `data != clean_data` (`history.ex:20-48`), so undo back to the saved text shows clean.
- Save sets `clean_data` (`buffer_reducer.ex:459-461`, `lib/api/buffer_api.ex:122-134`); history
  survives save. External reload (`{:reload_from_disk}`) clears both stacks (`buffer_reducer.ex:117-131`);
  File ▸ Reload uses `{:set_data}` + `{:set_cursor}` + `:mark_clean` (`qlx_root_scene.ex:1146-1160`),
  which is NOT undoable and does NOT clear the old stacks.
- Bindings: Ctrl+Z, Ctrl+Shift+Z (editor, press only); Ctrl+Y only via the find bar; Edit menu
  (`qlx_root_scene.ex:1606-1614`). Action-feedback toasts "Applied undo/redo" (`buffer_process.ex:200-204`).
- Single-line fields have no reachable undo (see T1).

Suspicions — T5
- **suspicion [T5-S1] S1** Double undo/redo with the find bar visible — see [T2-S5].
- **suspicion [T5-S2] S1** A regex find with a capture group can crash the buffer process and
  silently discard every edit. `matches_in_line` pattern-matches each scan result as a
  ONE-element list `[{byte_start, byte_len}]` (`search.ex:242`); a group makes it two elements →
  `FunctionClauseError`. Inside `Search.set` that is rescued (`buffer_process.ex:92-104`), but
  `Search.resync` runs OUTSIDE the try after every text change (`buffer_process.ex:112`). The
  DynamicSupervisor restarts the process with the BufState it was started with
  (`lib/buffers/exec/buffer_supervisor.ex:51-56`): file-at-open content, `dirty?: false`, empty
  history. Input: in a file with no digits, Ctrl+F, toggle Regex, query `(\d+)` (0 matches, so
  it is stored), click into the text, type `7`. Expect the buffer to revert to its opened
  content (and possibly a frozen pane / root crash on the next sync call); check logs for
  `FunctionClauseError` in `Quillex.Buffer.Core.Search`.
- **suspicion [T5-S3] S3** (REFUTED by code, shift 20261017-042501: `unless_unchanged/2`; B-067) No-op edits mark a clean buffer dirty and add an empty undo step:
  `History.push` (which sets `dirty?: true`) runs before the no-op check for Backspace at {1,1}
  and Delete at the very end (`buffer_reducer.ex:329-353`, `history.ex:7-16`). Expect the tab's
  modified marker after Backspace in a freshly opened file; Ctrl+Z clears it.
- **suspicion [T5-S4] S3** Only the last 100 keystrokes are undoable (no coalescing). Type 150
  characters, hold Ctrl+Z (repeat is ignored — press it 150 times) → the first 50 remain.
- **suspicion [T5-S5] S1** Save race 1: `Buffer.save` = fetch → `File.write` → `:mark_clean`
  (`buffer_api.ex:122-134`), and `:mark_clean` takes `clean_data = buf.data` at that moment
  (`buffer_reducer.ex:459-461`). A keystroke applied between the fetch and `:mark_clean` is
  marked clean without being on disk; the next 500 ms poll sees disk ≠ buffer with the buffer
  clean and RELOADS from disk (`external_file_sync.ex:112-133, 159-171`), deleting it. Input:
  type continuously while pressing Ctrl+S (large file widens the window). Expect a
  "Reloaded … from disk" toast and a missing character.
- **suspicion [T5-S6] S3** Save race 2 (likely): Ctrl+S then keep typing within ~0–500 ms. The
  poller's baseline is still the pre-save disk digest, the buffer is dirty again, so it flags
  `external_change: :modified` and toasts "changed on disk; unsaved edits preserved"
  (`external_file_sync.ex:112-133`) about Quillex's own save.
- **suspicion [T5-S7] S1** File ▸ Reload with unsaved edits discards them with no prompt, is
  not undoable as one step, and reads with `File.read` — no UTF-8/NUL check, unlike open
  (`qlx_root_scene.ex:1146`, vs `lib/utils/text_file.ex:20-24`).

---

## T6. Mouse in the editor

- Click → `State.click_to_cursor` (`contrib:…/state.ex:886-918`): subtract gutter + 10 px pad,
  add scroll, `-4` px row fudge (901), display row → `display_to_source_cursor`
  (`contrib:…/renderer.ex:2042-2063`), X walked grapheme by grapheme (`state.ex:922-944`, nearest
  edge). Past line end → EOL; below the last line → last row at that X; sent as
  `{:set_cursor, pos}` (clears selection) plus local focus + codepoint capture
  (`reducer.ex:967-1071`, `text_field.ex:520-527`). Root also grants the keyboard (T2).
- Overlay gate for clicks: `overlay_open` true / rect drops clicks inside it
  (`reducer.ex:1186-1208`); the find bar sets its rect (`qlx_root_scene_renderizer.ex:411-435`),
  IconMenu dropdowns `true` or a converted rect (`qlx_root_scene.ex:3103-3146`).
- Double-click: same `{line, col}` within 400 ms (`reducer.ex:34, 1007-1014`) → word via
  `word_boundaries_at` → `{:select_range, {l, end}, {l, start}}` (END first, so the caret sits
  at the word start and the anchor is the word END). On whitespace → treated as a single click.
- Triple-click: not implemented. Shift+click: modifiers ignored → plain click. Middle/right click
  in the text: nothing (right click in the gutter opens the fold menu).
- Drag: after a press, every `:cursor_pos` sends `{:select_range, start, pos}`
  (`reducer.ex:1082-1098`); release clears `text_drag` (1074-1079). Pointer motion is requested
  globally, so dragging outside the pane keeps extending. No timer auto-scroll.
- Gutter: left click on a foldable line toggles its fold, elsewhere does nothing (no caret
  move) (`text_field.ex:360-382`); right click opens the gutter menu (302-313, 679-717).
- Wheel: only inside the frame and outside the overlay rect; bursts of up to 128 events are
  coalesced (`text_field.ex:407-473`); Shift+wheel scrolls horizontally using a remembered
  Shift (`reducer.ex:1118-1132`, reset on focus/blur `state.ex:659-663`). Wheel never moves the
  caret; the next edit scrolls back to it.
- Scrollbars: thumb drag only (`state.ex:1327-1411`, `reducer.ex:911-990`); view offsets are
  persisted per buffer through `{:view_state}` (`text_field.ex:1149-1165`, `pane_store.ex:65-69`).
- Click-focus timing windows: store-backed editor none; direct fields 50 ms after click-focus
  ([T1-S6]); Save-As field focused 30 ms after the picker opens (`file_picker.ex:95, 191-200`).

Suspicions — T6
- **suspicion [T6-S1] S2** Gutter clauses have no Y bound and run before every gate
  (`text_field.ex:302-313, 360-382`). Because requested clicks arrive projected into the pane's
  space, a left click on the LEFTMOST ~50 px of the tab bar (above the gutter; file nav closed)
  toggles the fold of the line at `(click_y - 35 + scroll_y) div line_height + 1` — line 1 when
  the view is unscrolled, the row just above the view otherwise (clamped to row 1, gutter maths
  has no -4 fudge); a right click there opens an invisible gutter menu
  whose open state then swallows the next left click in the text (`text_field.ex:351-352,
  697-699`). Input: open an `.ex` file whose line 1 is `defmodule … do`, click the first tab at
  its left edge → expect the whole module folded.
- **suspicion [T6-S2] S3** Triple-click collapses the double-click word selection to a caret:
  the double-click resets `last_click_time` (`reducer.ex:1020-1027`), so click 3 is a plain
  click → `{:set_cursor}`.
- **suspicion [T6-S3] S3** Clicking after a mid-line tab lands columns off: `find_column`
  measures each grapheme alone, and a lone `"\t"` expands to a full `tab_width`
  (`state.ex:933-944` → `780-804`) while the renderer expands to the next tab stop. Input: line
  `ab\tcdef`, tab width 4, click between `e` and `f` → expect the caret two columns left.
- **suspicion [T6-S4] S3** Drag past the top/bottom edge does not scroll: the widget sets its
  mirror cursor to the drag point before the snapshot (`reducer.ex:1094`), so the snapshot's
  cursor equals the mirror's and `ensure_cursor_visible` is skipped (`text_field.ex:1057,
  1136-1141`). The selection grows off-screen; any visible scrolling comes from late
  snapshots and jumps.
- **suspicion [T6-S5] S3** Double-click needs the identical column; a 1–2 px wobble across a
  glyph's midpoint changes `col` and silently becomes two single clicks. Non-ASCII words break
  ([T3-S6]).
- **suspicion [T6-S6] S2** Clicks inside an open View/File dropdown below the top bar grant the
  editor the keyboard and clear its click gate (`qlx_root_scene.ex:729, 736-747`, 3690); the next
  click on a menu that stays open (toggles, sliders, stepper) also moves the document caret
  underneath. Related: [T1-S2].
- **suspicion [T6-S7] S4** A click on a scrollbar TRACK (not thumb) is a text click: the caret
  goes under the scrollbar; there is no page-by-track.

---

## T7. Clipboard in the editor

- Editor (store-backed, focused, press only, exact `[:ctrl]`): Ctrl+C → `{:copy, :selection}`,
  Ctrl+X → `{:cut, :selection}`, Ctrl+V → `{:clipboard_paste}` → `{:paste, :at_cursor}`
  (`reducer.ex:853-866`, `text_field.ex:511-513`; the copy/cut branches at 503-509 are dead). Effects run IN the buffer process
  (`buffer_process.ex:139-179`) via `Quillex.Buffer.ClipboardAdapter`
  (`lib/buffers/buf_proc/clipboard.ex`): copy pipes to `wl-copy`/`xclip`/`xsel` through a port
  and waits up to 5 s for close (202-227; exit status ignored); paste runs `System.cmd` with NO
  timeout (189). Menu Cut/Copy/Paste go through the same actions (`qlx_root_scene.ex:1616-1626`).
- No selection: copy and cut do nothing (`buffer_process.ex:139-140`); there is no
  copy-current-line. `{:yank, :line, :under_cursor}` and `{:paste, :line, :at_cursor}` exist but
  nothing in the editor sends them.
- Paste: the text is inserted verbatim as one undo step, split on `"\n"` only
  (`editing.ex:217-271`); `"\r"` stays in the lines, tabs stay tabs; replaces a selection.
- Single-line direct fields: Ctrl+C/X/V through `ScenicWidgets.Clipboard`, pointed at the same
  adapter by `lib/buffers/buf_proc/contrib_clipboard.ex:21-26`; paste is multi-line ([T1-S3]).
- Who acts on Ctrl+V: only focused TextFields. The direct-mode Ctrl+C/X/V clauses carry no
  `focused: true` in the reducer (`reducer.ex:286-315`) but `handle_input` drops keys for
  unfocused fields (`text_field.ex:397-401`). So a double-paste needs two focused fields — which
  [T1-S1] and [T2-S4] produce.

Suspicions — T7
- **suspicion [T7-S1] S2** A clipboard tool that blocks (`xclip -o` waiting on an unresponsive
  selection owner) blocks the BUFFER process indefinitely (`clipboard.ex:189`); every root
  shortcut that `call`s the buffer then exits after 5 s and takes the root scene down
  (`qlx_root_scene.ex:916`).
- **suspicion [T7-S2] S3** Copy from a Windows/CRLF source then paste: every pasted line but the
  last ends in an invisible `"\r"` that is measured, navigable and saved (see [T8-S2]).
- **suspicion [T7-S3] S1** Clipboard bytes are not validated: NUL or invalid UTF-8 pasted into
  the document is saved, after which the file is refused on reopen as "not UTF-8 text"
  (`lib/utils/text_file.ex:20-24`, `lib/api/file_api.ex:110-111`).
- **suspicion [T7-S4] S2** Ctrl+V pastes twice when a field and the editor are both focused
  ([T1-S1], [T2-S4]).

---

## T8. Text model edge cases

- Columns are GRAPHEMES everywhere: buffer (`String.length/split_at/slice`, `editing.ex`),
  widget (`reducer.ex`, `renderer.ex`), find (byte→grapheme conversion `search.ex:236-247`;
  contrib's own `reducer.ex:1259-1293`), highlighting (`lib/utils/highlight.ex:92-101`), rename
  (`side_nav/reducer.ex:281-346`). X positions come from `FontMetrics.width` of the substring
  before the column (`state.ex:758-774`); a codepoint the font lacks is measured as `.notdef`
  (`deps/font_metrics/lib/font_metrics.ex:229-240`).
- Unicode: IBM Plex Mono has Latin/Greek/Cyrillic; CJK and emoji draw as tofu. A ZWJ emoji is
  one grapheme (one caret step, one Backspace) but several tofu boxes wide. No bidi: RTL text
  renders in logical order.
- Tabs: stored as `"\t"`, displayed expanded to stops of `tab_width` (default 4, slider 2–12)
  (`state.ex:780-817`); caret columns count a tab as 1; folding counts a tab as 4 regardless of
  the setting (`contrib:lib/components/text_field/folding.ex:141-149`); word wrap breaks on spaces
  only (`contrib:lib/components/text_field/wrapping.ex:13-27`).
- Line endings: load = `String.split(content, "\n")` (`lib/api/file_api.ex:78`), save =
  `Enum.join(lines, "\n")` (134-136). CRLF round-trips byte-exactly because each line keeps its
  `"\r"`; a trailing newline shows as an empty last line and round-trips.
- Binary/invalid UTF-8 refused at open (`text_file.ex:20-24`); not at Reload or paste.
- No size limits anywhere; see T9 for per-keystroke whole-document work.

Suspicions — T8
- **suspicion [T8-S1] S1/S3** Word wrap ON drops the leading spaces of every space-indented line
  that is long enough to wrap: `String.split(line, " ")` yields leading `""` words and
  `place_word` folds them into an empty `current` (`wrapping.ex:22-24, 38-43`). The row is drawn
  unindented, and the source↔display maps assume the first segment starts at source column 0
  (`renderer.ex:2141-2208, 2089-2098`), so caret, clicks, selection and search highlights on
  that line are off by the indent width. Input: View ▸ Word Wrap, paste
  `        ` + 300 chars of words, click on the 3rd word, type `X`. The caret is drawn where
  you clicked, but `X` is inserted at that column of the SOURCE line, i.e. inside the 8-space
  indent; after the re-wrap it shows at the start of the row. (No test covers indentation:
  `contrib:test/components/text_field_wrapping_test.exs`.)
- **suspicion [T8-S2] S1/S3** CRLF files: the `"\r"` is a real character at the end of each
  line. End puts the caret AFTER it; typing there writes `text\r…` mid-line; Enter creates LF-only
  lines; Ctrl+Right treats `\r` as part of the last word. Expect saved files with stray CRs and
  mixed endings, and the caret drawn one cell right of the visible text end.
- **suspicion [T8-S3] S4** Highlight spans are computed per token with `String.length`
  (`highlight.ex:92-101`); if Makeup splits a grapheme cluster across tokens (a combining mark
  lexed as an `:error` token, `highlight.ex:82-89`), every span after it on that line is shifted
  one column.
- **suspicion [T8-S4] S2** A single very long line (minified JSON, 1 MB) is one text primitive
  (`renderer.ex:698-748`; render windowing is by rows only) and is fully re-measured on every
  edit and caret move (`reducer.ex:1870-1916`, `state.ex:1188-1192`). Expect seconds per
  keystroke.

---

## T9. Rendering and scrolling

- Layout: gutter (line numbers, fold triangles) + content area, each scissored
  (`renderer.ex:278-454`). Row n: text baseline at `n*lh`, caret/selection top at
  `(n-1)*lh + 4` (`renderer.ex:42-46, 903-961`), `lh = font size` (`state.ex:829-833`). Leading
  spaces are drawn by offset because Scenic draws them zero-width (`state.ex:811-824`).
- Virtualised: only rows in a render window are primitives; Quillex passes
  `viewport_buffer_lines: 5` (`qlx_root_scene_renderizer.ex:1441`); the window advances on
  scroll (`state.ex:1101-1115`). Same-length edits modify visible text primitives; line-count
  changes, selection changes, search changes and ANY edit with highlighting active rebuild the
  content group (`renderer.ex:1465-1497, 1628-1649`).
- Caret follows: in store-backed mode only from snapshots, when cursor or text changed and it is
  not a buffer switch (`text_field.ex:1131-1141`); search jumps are centred
  (`state.ex:1253-1277`). Wheel scroll never moves the caret. Buffer switch restores that
  buffer's scroll/folds, or centres the caret for a never-viewed buffer (1073-1103).
- Word wrap: `:none` (default) or `:word`; projection memoised per line text
  (`renderer.ex:1955-1988`); single-line fields never wrap (`state.ex:228-232`).
- Gutter width tracks digit count; when it changes the whole content area is rebuilt
  (`renderer.ex:111-136`, `state.ex:716-740`).
- Current-line / current-column highlight off by default (`renderer.ex:473-501`); matching brace
  on by default (`renderer.ex:503-526, 1651-1669`).
- Syntax highlighting: HighlightStore follows the pane, re-hashes the whole document per
  snapshot, lexes off-process 120 ms after the last change, caches per buffer by hash
  (`lib/gui/radix_cache/highlight_store.ex:18, 54-93`); spans apply only to rows whose text still
  equals the lexed text, so the row being edited goes plain until the relex
  (`renderer.ex:762-795`). Styles are weight/italic/underline only (`lib/gui/theme.ex:17-27`).
- Settings change in place via `{:update_settings, …}` (full graph rebuild, scroll kept in
  PIXELS) (`text_field.ex:831-885`, `qlx_root_scene_renderizer.ex:189-277`); the pane is
  RECREATED when the side pane opens/closes (`qlx_root_scene_renderizer.ex:150-157, 1366-1374`).

Suspicions — T9
- **suspicion [T9-S1] S1** Caret inside a folded region. A hidden line has no display row, so
  `source_to_display_cursor` returns `{1, col}` (`renderer.ex:2001-2006`): the caret is drawn on
  row 1 and the next edit scrolls the view to the top (`state.ex:1178-1179`); typing edits the
  hidden text; Down from there goes to row 2. Nothing expands a fold when the buffer moves the
  caret into it (store-backed find/goto do not; only contrib's direct-mode search does,
  `reducer.ex:619, 649`). Input: caret inside a function body, click the function header's fold
  triangle in the gutter (or View ▸ Set Fold Level with a level different from the current one —
  re-picking the current value may emit nothing), type `zzz`. Also: fold a block, then Ctrl+F a
  word inside it, or Go to Line into it.
- **suspicion [T9-S2] S3** (Filed B-179, shift 20261017-042501) Folds do not follow edits in store-backed mode. Fold headers are
  absolute line numbers stored per buffer in PaneStore (`pane_store.ex:65-69, 145-151`) and
  re-applied from every snapshot (`text_field.ex:1052-1054`); the direct-mode reconcile
  (`folding.ex:56-58`) never runs here. Input: fold the block at line 20, press Enter on line 3.
  Expect the fold to move to the block now at line 20 (or vanish if that line is not a header).
- **suspicion [T9-S3] S2** Per-keystroke whole-document work, all on the editor process unless
  noted: `update_scroll_content_size` measures every line (`reducer.ex:1870-1916`, called from
  `text_field.ex:1061-1066`); `MatchingBrace.find` builds a tuple per grapheme of the whole
  document on every caret move and edit (`contrib:lib/components/text_field/matching_brace.ex:8-29`,
  `renderer.ex:1651-1669`); folding projection + foldable scan (`folding.ex:34-48`); display-cache
  key compares the full line list (`renderer.ex:86-94`); the hidden semantic primitive holds
  `Enum.join(lines, "\n")` and is rewritten each edit (`renderer.ex:964-972, 1568-1586`);
  HighlightStore `phash2` of the document (`highlight_store.ex:58`). Expect typing latency to
  scale with file size; `PaneStore` logs `[pane-latency] … (stall)` above 100 ms
  (`pane_store.ex:116-129`) — a good probe.
- **suspicion [T9-S4] S2** Every snapshot carries the full `undo_stack` and `redo_stack`
  (up to 100 whole-document copies). `Scenic.PubSub.publish` sends it to the PubSub server, an
  ETS insert, and each subscriber (`scenic:lib/scenic/pubsub.ex:283-293, 433-436, 635-642`);
  PaneStore republishes it to three subscribers. Message passing and ETS do not preserve
  sharing, so each keystroke copies ~(1 + undo depth) × document size about six times. Input:
  open a 5–10k-line file, type 100+ characters, watch latency grow with the history depth.
- **suspicion [T9-S5] S2** Deleting a multi-line selection is quadratic in the document's line
  count: `delete_text_across_lines` appends with `acc ++ [line]` for every line outside the range
  (`editing.ex:566-576`). It is used by typing over, Backspace/Delete, cut and paste-over of any
  multi-line selection. Input: 50k-line file, select two lines near the top, press Delete.
  Expect a multi-second freeze of the buffer; a root shortcut pressed meanwhile (PgDn, Ctrl+D)
  hits the 5 s call timeout and crashes the root scene (`qlx_root_scene.ex:916`).
- **suspicion [T9-S6] S4** The 500 ms caret blink pushes the whole editor graph, including the
  full-document semantic text, through Scenic's graph and SSM compilers
  (`text_field.ex:949-964`, `scenic:lib/scenic/view_port.ex:563-568`). Expect idle CPU and blink
  jank on large files.
- **suspicion [T9-S7] S4** Changing text size keeps the pixel scroll offset, so the view lands
  on a different top line; resizing the window never re-follows the caret
  (`text_field.ex:831-885`).

---

## T10. Ranked suspicions for the first sessions

1. **[T4-S1] S1** Stale selection after Enter / Ctrl+Backspace / find-next / replace: the next
   typed character replaces text at the old range, possibly off-screen.
2. **[T5-S2] S1** Regex find with a capture group and zero matches, then an edit that creates a
   match: buffer process crashes and restarts with the opened-file content — all edits gone.
3. **[T1-S1] S1/S2** Save As: click into the filename box, type → letters go into the document;
   Backspace hits both.
4. **[T2-S4] S1/S2** Any status toast (copy/paste/undo feedback, its 8 s expiry) recreates the
   find bar focused on a selected query: replacement text lost, keystrokes split between the
   document and the query.
5. **[T2-S3] S2** Ctrl+F while the find bar is open but the text has focus: nothing gets focus;
   typing is lost.
6. **[T3-S1] S1** Ctrl+Backspace at end of `if x {` deletes `x {` (one-char last word skipped);
   Ctrl+Left/Ctrl+Shift+Left same.
7. **[T2-S5] S1** Find bar visible + document focused: Ctrl+Z undoes two steps,
   Ctrl+Shift+Z redoes two.
8. **[T9-S1] S1** Caret inside a fold: typing edits hidden text, caret drawn on line 1, view
   jumps to the top.
9. **[T2-S1] S1/S2** Root shortcuts (Ctrl+Home/End, PgUp/PgDn, Ctrl+D, Esc) overtake text
   typed just before them: characters land at the new position, the wrong line is deleted.
10. **[T2-S6] S1** With the project-search pane or file nav focused, Ctrl+D deletes a document
    line and PgUp/PgDn/Ctrl+Home/End move the hidden caret.
11. **[T1-S2] S2** Typing a value into View ▸ Zoom types the digits into the document.
12. **[T8-S1] S1/S3** Word wrap ON: indented long lines lose their indentation on screen and
    every caret/click/selection on them is off by the indent width.
13. **[T6-S1] S2** Clicking the left edge of the first tab folds the top line (whole module in
    an `.ex` file); right-click there leaves an invisible menu that eats the next click.
14. **[T9-S5] / [T9-S4] S2** Big files: multi-line delete is O(lines²) (freeze, then root crash
    on the next shortcut); every keystroke copies the undo history ~6×.
15. **[T5-S5] / [T5-S6] S1/S3** Save races: Ctrl+S then keep typing → false "changed on disk"
    conflict (likely); a keystroke between fetch and mark-clean is reloaded away (rare).

Next in line: [T2-S2] Ctrl+F-then-type race and [T1-S6] 50 ms debounce (QA-driver speed);
[T1-S3] multi-line paste into one-line fields; [T4-S2] Ctrl+Tab inserts a tab; [T4-S4]/[T1-S4]
keypad Enter dead; [T6-S3] clicks after a mid-line tab; [T8-S2] CRLF caret/typing after `\r`;
[T4-S6] Shift+Enter with the find bar open; [T5-S3] Backspace at start marks dirty; [T3-S2]
PgDn/Ctrl+End crippled while the find bar is visible; [T9-S2] folds don't follow edits;
[T6-S2] triple-click; [T7-S1] blocking clipboard paste.
