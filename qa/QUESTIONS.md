# Questions for the user

These are decisions the loop must not make alone: product behaviour, which
convention to follow when Sublime Text's isn't clearly right, file formats,
TextField's public contract, pinned repos, anything outward-facing. Each one
includes a recommendation, and a ready patch where possible.

**To answer:** add a line starting with `ANSWER:` under the question. The
next shift acts on it, then moves the question to *Resolved*.

## Open

### Q-001 — Should the batch prompts offer Save? (shift 20261015-013501)
The single-tab close prompt has Save / Discard / Cancel. The two batch
prompts (quitting with unsaved buffers, and the tab menu's Close Other Tabs /
to the Right / All) only offer **Close Without Saving** and **Cancel**.
Sublime asks per file with Save / Don't Save / Cancel. Also: after the close
prompt's Save on an *untitled* buffer, Save As now keeps the buffer open (it
used to vanish, B-002); Sublime closes it once saved.
**Recommendation:** add "Save All" to both batch prompts (save each target,
close only those whose save succeeded; untitled ones fall back to one Save As
at a time or stay open), and close an untitled buffer after a successful
Save As that began from the close prompt. Both change product behaviour, so
not done.

ANSWER (user, 2026-10-15): ask per file, as Sublime does: the batch prompts (quit, Close Others / to the Right / All) go through the dirty targets one at a time with Save / Don't Save / Cancel. Save on an untitled one opens Save As; a target closes only once its save worked; Cancel stops the whole batch and leaves the rest open. (Not answered separately, so follow Sublime here too: an untitled buffer saved from the close prompt's Save As then closes.) This is new UI and more than 6 files is fine; it is authorised.
→ in progress: slice 1 (untitled Save As then closes) done as B-064, shift 20261016-010501. Slice 2 drafted, not yet applied or verified, shift 20261016-072501: `qa/patches/Q-001-slice2a-batch-close-per-file.diff` (tab menu) and `…slice2b-quit-per-file.DRAFT-on-top-of-2a.diff` (quit). Default button: Q-035.
→ slice 2a (tab menu Close Others / to the Right / All ask per file) APPLIED and verified, shift 20261016-103501: spex 69 (4 batch scenarios) + 113 + 16 green, unit 752/752; by hand (mouse) an untitled tab's Save → Save As → batch resumes, a read-only Save fails and stops the batch, Esc stops it. Checkpoint quillex 100fedb. Slice 2b (quit) still a draft.

### Q-004 — CRLF files: normalise line endings on load, restore on save? (shift 20261015-025501, B-014, S1)
Quillex keeps each CRLF line's `\r` in the buffer as an invisible last
character, so End / a click past the end put the caret after it and typing
there saves `one\rZ\n`; new lines in a CRLF file are saved LF-only (B-014).
Sublime detects the file's line ending on load, edits plain lines, and
writes every line back with that ending (View ▸ Line Endings changes it).
A mixed-ending file is normalised to the detected ending on its first save.
**Recommendation:** on load, if the file contains `\r\n`, strip the `\r`
before each `\n`, and record `line_ending: :crlf` in BufState (else `:lf`);
on save, join with `"\r\n"` for `:crlf`. Detect by the FIRST line ending,
as Sublime does. Pure CRLF and pure LF files round-trip byte-for-byte (a
spex must prove it); a mixed-ending file is normalised the first time it is
saved, which is the behaviour change that needs your yes. The
external-change compare and Reload must use the same split. Touches
BufState, buffer_supervisor, file_api (open/save/save_as/reload/compare),
buffer_api (save/save_as), external_file_sync: about 6 files. Alternative
(narrower, but fiddly and leaves mixed files as they are): teach TextField
that a trailing `\r` is part of the line ending (End, Right, clicks, Enter
copying the `\r` to the new line).

ANSWER (user, 2026-10-15): normalise on load and restore on save, as recommended (detect by the first line ending; a mixed-ending file is normalised on its first save). Prove the pure-CRLF and pure-LF byte-for-byte round trip with a spex. Unblocks B-014.
→ acted on, shift 20261015-204501: B-014 fixed as recommended (spex 83 proves the byte-for-byte round trip). No View ▸ Line Endings menu yet: not asked for.

### Q-005 — Reload from Disk with unsaved edits: ask first, or just make it undoable? (shift 20261015-025501, B-017)
File ▸ Reload from Disk on a dirty buffer throws the unsaved edits away
without asking, and Ctrl+Z can't fully bring them back (B-017).
Sublime's File ▸ Revert File doesn't ask either, but the revert is a single
undo step, so Ctrl+Z restores the unsaved text exactly. VS Code's "Revert
File" behaves the same way.
**Recommendation:** follow Sublime: no prompt, but make the reload one undo
step (B-017's fix candidate), and say so in the status ("Reloaded tabs.txt
from disk; Ctrl+Z restores your edits"). If you'd rather have a prompt,
reuse the single-file Save/Discard/Cancel dialog ("Reload and discard
unsaved changes?").

ANSWER (user, 2026-10-15): no prompt; make the reload a single undo step, with the status line saying Ctrl+Z restores the edits, as recommended. Unblocks B-017.
→ acted on, shift 20261015-204501: B-017 fixed as recommended (spex 84).

### Q-007 — Ctrl+Y: redo in the document too? (shift 20261015-062501, C-10)
The find bar takes Ctrl+Y as Redo (contrib `search_bar.ex` ≈290), but in
the document Ctrl+Y does nothing: TextField has no `key_y` clause and the
root has none either. The command list and Edit menu only advertise
Ctrl+Shift+Z. Sublime on Linux and Windows binds both Ctrl+Shift+Z and
Ctrl+Y to Redo; so do VS Code, gedit and most Linux editors.
**Recommendation:** bind Ctrl+Y to Redo in the document as well (a
`:redo` mapping beside Ctrl+Shift+Z in TextField's `input_to_buffer_action`),
and list "Mod+Y" as a second shortcut in Help. It adds a binding, so not
done. Ctrl+Y would never type a "y" (Ctrl chords send no codepoint).

ANSWER (user, 2026-10-15): yes, bind Ctrl+Y to Redo in the document, and list it in Help beside Ctrl+Shift+Z.
→ acted on, shift 20261015-204501: contrib TextField `input_to_buffer_action` maps Ctrl+Y → `:redo` (every TextField, as Ctrl+Shift+Z); `Commands` redo gains `also: ["Mod+Y"]`, printed as its own `Ctrl+Y  Redo` line in Help ▸ Keyboard Shortcuts (the menu label stays `Redo (Ctrl+Shift+Z)`). Tests: contrib reducer unit, `test/commands_test.exs`, spex 85 `ctrl_y_redo` (break-test: clause removed → red `["text"]`; restored). Spex 05+85 8/8, unit 717/717. Checkpoint: quillex e97f24b + contrib 59fa4a0.

### Q-008 — Find options (Match Case / Regex): where do they live, and do they survive a restart? (shift 20261015-071501)
Today the two toggles live only in RootScene's `search_opts`
(`qlx_root_scene_state.ex:127`, set at `qlx_root_scene.ex:1265`). They
survive closing and reopening the bar (as in Sublime), but are lost on
quit, and no store holds them, so the spex reset (`AppReset`) cannot turn
them off: a spex that leaves Regex on makes the next file's plain find
match a pattern (it happened: 51 → 53, shift 062501).
Sublime keeps both toggles across closing the panel AND across restarts
(they are saved in the session).
**Recommendation:** move them into ViewStore beside the other overlay
state (no visible change), give AppReset a public reset through it, and
leave saving them across restarts for later unless you want it now (that
would add two keys to the settings file, a format change). Not done: it
moves root state into a store (shared plumbing, ~4 files).

ANSWER (user, 2026-10-15): move them into ViewStore, not saved across restarts, as recommended; give AppReset a public reset through the store.
→ acted on, shift 20261015-224501: done. ViewStore holds `search_opts` (not in the settings file), with `set_search_opts/1` and `reset_search_opts/0`; the bar's toggle casts to the store and RootScene mirrors it from the snapshot, re-running an open bar's search when it changes. `AppReset.reset_display!` calls `reset_search_opts`. Unit: view_store_test; spex 92 (red before: `["X X"]`); spex 51 + 87 green; by hand on :78 (mouse toggles re-run the live search, Regex survives close/reopen). Checkpoint quillex 09d9057.

### Q-009 — Regex replace: should `$1` / `\1` in the replacement insert the captured group? (shift 20261015-074501, C-10)
With Regex on, Replace and Replace All write the replacement literally:
query `(b)`, replacement `[$1]` on `abc abc` gives `a[$1]c a[$1]c`;
`[\1]` gives `a[\1]c` (by hand on :78, `qa buf`). Nothing in the app or
README claims backreferences, so it is not a broken promise. Sublime
expands `$1` and `\1` (and `$0`/`$&` for the whole match) when regex is on;
VS Code expands `$1`; both treat the replacement literally with regex off.
The replace path is `lib/buffers/core/search.ex` `replace_at(…, matched,
replacement)`, called from `replace/2`, `replace_all/2` and
`replace_matches/3` (project replace goes through the same splice in
`lib/utils/search/project.ex`).
**Recommendation:** expand `$n`, `\n` and `$0` with Regex on only (keep
plain mode literal), in buffer find AND project replace, computing each
replacement from that match's captures (`Regex.run` at the match), with a
unit test per form and a spex. It adds behaviour, so not done. A literal
`$` would then need `$$`, as in Sublime.

ANSWER (user, 2026-10-15): expand `$n`, `\n` and `$0` with Regex on only, in buffer find AND project replace; `$$` is a literal `$`; plain mode stays literal. As recommended.
→ acted on, shift 20261015-211501: done. `Search.replacer/4` expands per match by re-running the regex AT the match in its line (lookarounds hold), all texts computed before any splice; buffer Replace / Replace All / `replace_matches/4` and project replace (disk + open buffers, 4-tuple `{:replace_matches, occ, repl, {query, opts}}`). Unit: search_test 6 + project_search_test 2; spex 87 (break-tested red). `\\1` (escaped backslash) is not special-cased. Checkpoints quillex 5bcc121 + contrib bbd0022 (code), quillex 98ab262 (spex 87).

### Q-010 — Find bar: bind Replace All to Ctrl+Alt+Enter? (shift 20261015-074501, B-034)
In the buffer find bar Replace All is mouse-only. Sublime and VS Code
both use Ctrl+Alt+Enter for Replace All in their replace panels (Enter
replaces one, as in Quillex). Ctrl+Alt+Enter does nothing in Quillex
today, so binding it takes nothing away.
**Recommendation:** bind Ctrl+Alt+Enter (and with Keypad Enter) to Replace
All while the replace row is open, in either field; show it in the button's
tooltip ("Replace All (Ctrl+Alt+Enter)") and in Help. Patch outline in
B-034. Not done: it adds a binding.

ANSWER (user, 2026-10-15): bind Ctrl+Alt+Enter (and with keypad Enter) to Replace All while the replace row is open, in either field; show it in the tooltip and Help. Unblocks B-034.
→ acted on, shift 20261015-204501: B-034 fixed as asked (spex 86).

### Q-012 — Undo granularity: one step per keystroke, or per typed run? (shift 20261015-204501)
Typing `abc` then Ctrl+Z gives `ab`: every keystroke is its own undo step
(by hand on :78). With `undo_max_size: 100` (`buf_state.ex`), only the last
100 KEYSTROKES can be undone, so after typing a 150-character paragraph the
start of it can never be undone (INVENTORY [T5-S4]). Sublime groups a run
of typed characters into one step (it breaks the group on a word boundary
after a pause, on a caret move, or on a different kind of edit); VS Code
and gedit do much the same.
**Recommendation:** coalesce consecutive single-character inserts on the
same line (no caret move between them, same kind of edit) into one undo
step, breaking on whitespace after a word, as Sublime does; keep the cap at
100 steps. It changes what Ctrl+Z does everywhere, so not done.

### Q-013 — Find bar: keyboard route to Match Case / Regex? (shift 20261015-211501, C-03 keyboard-only)
The find bar's Match Case and Regex toggles take only a click: no key turns
them on or off (no Alt binding anywhere in `search_bar.ex`; the only chord
it knows is Ctrl+Alt+Enter, B-034). Keyboard-only, a regex search or a
case-sensitive Replace All is impossible. Sublime and VS Code both use
Alt+C (case) and Alt+R (regex) while the find panel has focus. Caveat
(INVENTORY [T2-S10]): on X11 an Alt+letter also delivers the letter as a
codepoint, so the bar must swallow it or `r` lands in the query.
**Recommendation:** bind Alt+C / Alt+R in either field of the find bar
(and the project search pane), swallowing the codepoint; name them in the
toggles' tooltips ("Use Regular Expression (Alt+R)") and in Help. It adds
bindings, so not done.

### Q-014 — Project search: keyboard route to the results? (shift 20261015-224501, C-04, B-051)
In the project search pane no key reaches a result: Enter in the query
does nothing (`search_pane.ex` `handle_event({:enter_pressed…})`: "the
search already ran"), and Down, F4, Shift+F4 and Tab do nothing (the pane's
`route_input` drops every other key). Only clicking a row or the ‹ › buttons
opens a match in the preview tab. Sublime and VS Code both bind **F4 /
Shift+F4** to next / previous search result (from the results AND the
editor); VS Code also lets Down move from the query into the results.
**Recommendation:** F4 / Shift+F4 do exactly what › / ‹ do (open the next /
previous match in the preview tab, keyboard stays in the pane), from the
pane's fields and from the document while the pane is open; name them in
the buttons' tooltips and Help. Optionally Enter in the query = F4, which
matches the find bar's Enter (next match). It adds bindings, so not done.

### Q-015 — Project search: should the per-file Replace button confirm? (shift 20261015-224501, C-04, B-054)
A file group's Replace (hover a file header in the results) rewrites
every match in that file at once, with no prompt; for a file that is not
open the write goes straight to disk with no undo. After any replace the
results re-render and shift up under the pointer, so a quick second click
on a row's Replace hit the next file's header Replace and rewrote
`alpha.txt` whole (B-054). Sublime has no per-file button (Replace All
opens changed files as unsaved buffers, so Ctrl+Z works); VS Code has one
with no prompt, but its replaces are undoable edits.
**Recommendation:** per-file Replace goes through the Replace All
ConfirmDialog ("Replace 4 occurrences in alpha.txt?", Cancel the default,
as Replace All already does); row Replace (one match, shown in the row)
stays immediate. Separately, worth deciding later: whether project
replace should open unopened files as dirty buffers (Sublime) so every
replace is undoable. Not done: it changes product behaviour.

### Q-016 — Enter with the caret before or inside a line's leading whitespace: where does the caret go? (shift 20261016-004501, C-07, B-061)
Auto-indent copies the WHOLE current line's leading whitespace, even the
part after the caret. So Enter at column 1 of `    foo` gives `` /
`    foo` with the caret at {2,5}, after the indent. And after deleting a
selection that started at column 1 (double-click `foo` in `foo bar baz`,
Enter), the leftover ` bar baz` counts as indented: the caret lands at
{2,2} and the next `x` gives ` xbar baz`. VS Code indents from the
whitespace BEFORE the caret only, so Enter at column 1 pushes the line
down untouched with the caret at {2,1}; I have not been able to check
Sublime here.
**Recommendation:** indent from the whitespace before the caret only
(`String.slice(line, 0, col - 1)` in `buffer_reducer.ex` `insert_newline`,
and don't strip what moves down). Enter in the middle of a line is
unchanged; only a caret at or inside the indent behaves differently.

### Q-017 — Save As picker: what should a click and a double-click on a FILE do? (shift 20261016-010501, B-065)
Since B-065 a click on a row is one click. In the Save As picker a click on
a file only highlights it (the File name box keeps `untitled-2`), and a
double-click on a file OPENS that file in a new tab and drops the Save As
(the dirty buffer stays, nothing is written; from the close prompt the
close is dropped too). GTK, macOS and Windows save dialogs (Sublime uses
the native one): a click copies the file's name into the File name box; a
double-click chooses it as the target, which then asks "Replace it?".
**Recommendation:** in save mode only, a click on a file puts its name in
the File name box (stem selected, as Q-003); a double-click saves onto it
through the existing "Replace it?" prompt (B-021), never opening it.
Folders unchanged (double-click enters). Contrib FilePicker reducer
(`process_click` / `process_double_click`) + a spex; ~2 files.

### Q-018 — Ctrl+arrows / Ctrl+Backspace: is punctuation a word break? (shift 20261016-010501, C-07, B-066)
Words break only at whitespace (spaces, and tabs since B-066). So at the
end of `x = foo.bar(baz)` one Ctrl+Backspace deletes all of
`foo.bar(baz)`, and Ctrl+Left jumps to before `foo`. Sublime splits a line
into three classes (word characters, punctuation, whitespace) and stops at
each change: from the end, Ctrl+Backspace deletes `)`, then `baz`, then
`(`, and so on; `foo_bar` stays one word. VS Code does much the same.
**Recommendation:** adopt Sublime's three classes in
`lib/buffers/buffer_utils.ex` (word = letters, digits, `_`, any non-ASCII
letter; whitespace = space/tab; everything else punctuation), for
Ctrl+Left/Right, Ctrl+Shift+arrows and Ctrl+Backspace/Delete, with unit
tests and spex 15. Double-click selection (contrib TextField) should
agree. It changes every word gesture, so it is your call.

### Q-019 — Home: column 1, or the first non-blank character first ("smart Home")? (shift 20261016-012501, C-07)
Home always goes to column 1 (Help: "Move the cursor to the first column of
the current line"). On `    indented line` the caret lands before the
indent, so getting to the code takes Home then Ctrl+Right. Sublime, VS
Code and most code editors do "smart Home": the first Home goes to the
first non-blank character; Home again (already there) goes to column 1;
Shift+Home selects the same way. On a line with no indent nothing changes.
**Recommendation:** adopt smart Home for Home and Shift+Home (reducer
`:line_start` / its select twin, plus the Help line and spex 14); End
unchanged. A behaviour change, so your call.

### Q-020 — Left / Right with a selection: collapse only, or collapse and move one more? (shift 20261016-012501, C-07, B-068)
Select `ab` in `abcd` (caret after `b`) and press Right: the selection goes
and the caret lands after `c` (column 4), one past the selection's end;
Left from a selection lands one before its start. Sublime, VS Code and
every native text field only collapse: Right puts the caret at the
selection's end, Left at its start. `test/reducers/buffer_reducer_cursor_selection_test.exs`
asserts "end of selection + 1", so someone chose it.
**Recommendation:** collapse only (as Sublime), in
`Navigation.move_cursor/3`'s selection clause (`lib/buffers/core/editing.ex`)
for `:left` / `:right` (Up/Down unchanged), updating that unit test and a
spex. Your call, since a test says it is intended.
*Added shift 20261016-035501 (C-11, mouse):* since B-068 (arrows cross
line ends) it bites harder: double-click `firefox` at the start of
notes.txt line 10, press Left, and the caret lands at the END OF LINE 9;
double-click it and press Right and it lands at column 9, one past the
word. Both also happen after Shift+arrow selections (`{1,1}-{1,4}` +
Right → column 5).

### Q-021 — Ctrl+C / Ctrl+X with nothing selected: do nothing, or copy / cut the whole line? (shift 20261016-015501, C-08 prep)
Today both do nothing when there is no selection: the buffer process
returns early (`lib/buffers/buf_proc/buffer_process.ex:139-140`,
`apply_effect_boundary(%{selection: nil}, {:copy | :cut, :selection})`),
so no message and the clipboard keeps its old text. (Found by reading the
code while the full spex run held the app; C-08 should confirm it by
hand.) Sublime, VS Code and most code editors copy (or cut) the caret's
whole line including its line break when nothing is selected, and Paste of
such a "whole line" copy inserts it ABOVE the caret line rather than at
the caret. Quillex already has the pieces: `{:yank, :line, :under_cursor}`
and `{:paste, :line, :at_cursor}` (same file, :165 and :183).
**Recommendation:** adopt Sublime's: Ctrl+C / Ctrl+X (and Edit ▸ Copy /
Cut) with no selection copy / cut the caret line with its `\n`; Cut
leaves the caret at the same column of the next line; one undo step.
Keep paste as today (at the caret) unless you also want Sublime's
line-paste-above, which needs the clipboard to remember it was a line.
A behaviour change, so your call.

### Q-022 — Tab over a selection spanning lines: indent the empty lines in it too? (shift 20261016-022501, B-063)
B-063 is fixed: Tab / Shift+Tab with a selection spanning lines indent /
unindent every selected line (a last line touched only at column 1 is
left alone), one undo step, selection kept. As built, **empty lines are
not indented** (no trailing whitespace is made). VS Code does the same;
Sublime Text, as far as I know, indents them too.
**Recommendation:** keep skipping empty lines (no whitespace-only lines
written to disk). Indenting them is a one-line change in
`buffer_reducer.ex` (the `"" -> {"", 0}` clause of `{:indent, :selection}`).

### Q-023 — A line break pasted into a one-line field: drop it, or turn it into a space? (shift 20261016-022501, B-072)
Contrib's one-line fields (find query, replacement, project query, Save
As name, tree rename) accept a pasted `\n`: the lines overprint, and Save
As then writes a file whose name contains a newline (B-072, S2). Sublime
lets its find field grow and match across lines, which is new UI here.
**Recommendation:** in a one-line field, replace each pasted line break
(`\r\n`, `\n`, `\r`) with a space in the find / replacement / project
query (so `foo⏎bar` reads `foo bar`), and in the Save As / rename name
boxes too (a name with a space is visible and fixable; one with a newline
is neither). One guard in contrib's direct-mode paste for fields with
`mode: :single_line` (if every one-line field sets it: check). Searching
across line breaks would be a separate feature.
(Shift 20261016-025501: the one guard is ready as
`qa/patches/B-072-single-line-paste.diff`; all three contrib one-line
TextFields do set `mode: :single_line`. Note the find bar already declines a
multi-line SELECTION as its seed, `qlx_root_scene.ex:3560`, "a query field
holds one line", so flattening a paste is consistent with that.)
(Shift 20261016-033501: the tree rename box's new paste, B-075, follows
this recommendation already: line breaks become spaces. One regex in
`side_nav.ex` to change if you answer "drop".)
(Shift 20261016-033501, B-076: the commonest case is a copied WHOLE line,
`hello⏎` or `hello\r⏎`: today that query finds nothing (0/0) and the break
is invisible. Spacing it gives `hello `, still wrong at a line end.
**Refined recommendation:** strip trailing line breaks, then turn the inner
ones into spaces. The staged patch needs that one extra `String.trim_trailing`.)

(Shift 20261018-020501: by code reading the REPLACEMENT field is the dangerous one: a pasted break ends up inside one
buffer line on Replace, and a CRLF file gets a bare LF from the pane's Replace All (B-072 note; to be reproduced).
Either answer fixes that; only an answer is missing.)
(Shift 20261018-025501: that part reproduced as an S1 and is FIXED as B-272 in the core splice: a pasted break in
the replacement is now a real line break, CRLF kept. What remains for this question: what the one-line FIELD shows
for a pasted break, and the Save As name with a newline, B-072.)

### Q-024 — Right-click in the text: a Cut / Copy / Paste menu? (shift 20261016-025501, raised 033501, C-08 mouse route)
Right-clicking in the document's text does nothing (`text_field.ex:303`
only opens the fold menu in the gutter). So the clipboard has no
mouse-only route except the Edit menu in the top bar, and a mouse user has
to travel there and back for every copy. Sublime (and every GTK text view)
opens a context menu on right-click: Cut, Copy, Paste, then Select All
(Sublime adds file items). It is new UI, so your call.
**Recommendation:** add one: Cut, Copy, Paste, a rule, Select All; Cut and
Copy dimmed with nothing selected (or per Q-021's answer); a right-click
outside the selection first moves the caret there, inside it keeps the
selection (VS Code; Sublime keeps the caret). Built on the Dropdown the
tab context menu already uses (`qlx_root_scene.ex:2364`), routed to the
same buffer actions as the Edit menu (`qlx_root_scene.ex:1677-1685`).
(Confirmed on :78, shift 20261016-033501: right-click at (400, 300) in a
buffer holding `hello world`: no menu, caret and buffer unchanged, no
error. Shot 20261016-034136-rclick_text.png.)

### Q-025 — Ctrl+Z / Ctrl+Y typed in the find bar: undo the query, or the document? (shift 20261016-033501, C-09)
Today they act on the DOCUMENT, by design (`qlx_root_scene.ex:1290`: "the
bar's own fields hold a query, not work worth keeping, and the thing you
want back after a replace is the text"). The cost: fixing a typo in the
query with Ctrl+Z silently edits the text behind the bar. Repro: type
`abc abd`, Ctrl+F, Ctrl+A, type `ab` then `d`, Ctrl+Z → the DOCUMENT
becomes `abc ab`, the query stays `abd`, 0/0 (shot
20261016-034734-findbar_ctrlz.png). Ctrl+Y redoes the document the same
way. The project pane's fields do not do this (Ctrl+Z there leaves the
document alone). Sublime and VS Code give their find inputs their own
undo; to undo a Replace All you click back into the text.
**Recommendation:** field first: Ctrl+Z in a find-bar field undoes that
field's own edits while it has any; with none left (or straight after a
Replace / Replace All from the bar) it goes to the document, as today.
That keeps the replace-then-undo flow and stops the silent document edit.
If you prefer the plain Sublime model (field only), say so.

### Q-026 — Tab in a file indented with spaces inserts a literal tab: detect the indentation? (shift 20261016-033501, C-09 in passing)
Tab (and Tab over a selection) always inserts `\t`; `tab_width` (View
menu) only changes how wide a tab is drawn. In a file indented with four
spaces, Enter's auto-indent copies the spaces but Tab adds a tab, so the
file ends up mixed: `qa type '    indented'; qa key enter; qa type 'second';
qa key ctrl+a tab; qa buf` → `"\t    indented"`, `"\t    second"`.
Sublime's defaults: `translate_tabs_to_spaces: false` but
`detect_indentation: true`, so a space-indented file gets spaces.
**Recommendation:** a feature, so your call: detect on load (the first
indented line decides: tab, or N spaces) and indent with that; new and
undetectable buffers keep the literal tab. A per-buffer "Indent using
spaces" toggle in the View menu could come later. Today's behaviour is
consistent and loses nothing, so no bug is filed.

### Q-027 — Switching tabs from the keyboard: which keys? (shift 20261016-033501, B-078)
No key switches tabs today (B-078), so keyboard-only use of several
files is impossible; B-006 left the binding as "a feature". Sublime has
Ctrl+Tab / Ctrl+Shift+Tab (most-recent order by default), Ctrl+PageDown /
PageUp (left-to-right order) and Alt+1..9 (tab N).
**Recommendation:** Ctrl+PageDown / PageUp and Ctrl+Tab / Ctrl+Shift+Tab
all move to the next / previous tab in bar order, wrapping (simple and
predictable; MRU can come later), plus Alt+1..9. List them in the
commands list and Help. Make them work from the document, the find bar
and the side panes.

### Q-028 — A file reloaded because it changed on disk: can Ctrl+Z bring back the old text? (shift 20261016-035501, C-09)
When a CLEAN open file changes on disk (another program, `git checkout`,
a formatter), Quillex reloads it by itself ("Reloaded notes.txt from
disk") and **wipes the undo history**: Ctrl+Z then does nothing, so the
text you had (and every earlier step) is gone from the editor. This is
deliberate (`buffer_reducer.ex:135`, "External reloads are a new
baseline, not an undoable user edit"). The explicit File ▸ Reload from
Disk is already one undo step (Q-005). Sublime Text and VS Code both keep
the history and make the external reload one undo step, so Ctrl+Z after
an accidental `git checkout` gets your version back.
Repro: `qa reset`; open notes.txt (Ctrl+O, double-click it); change it on
disk from a shell; wait 3 s ("Reloaded … from disk"); `qa key ctrl+z` →
nothing changes; `qa buf` shows only the new text.
**Recommendation:** make the automatic reload one undo step like Reload
from Disk (`History.push` and keep both stacks; after Ctrl+Z the buffer
is dirty against the new disk text, as today after undoing an explicit
reload). Small, two files (`buffer_reducer.ex` + a spex), but it changes
behaviour the code chose on purpose, so not done.

### Q-029 — The tree's rename box: pre-select the name? (shift 20261016-035501, C-09 in passing; B-032 left it open)
Right-click a file ▸ Rename opens the box with the whole name and the
caret at the END, nothing selected: typing `X` gives `notes.txtX`, and a
new name means Ctrl+A (B-032) or backspacing. Sublime Text 4 and VS Code
both pre-select the name without its extension, and Quillex's own Save As
box already does (Q-003: `notes` of `notes.txt` selected). B-032 noted
"whether Quillex should pre-select is a product question" but it was
never asked.
**Recommendation:** select the stem on open, exactly as Save As does
(all of an extensionless name or a dot-file such as `.hidden.txt`'s
`.hidden`? Save As's rule, whatever it does, for consistency). Contrib
`side_nav` rename already has an anchor since B-032, so it is a small
contrib change plus a spex.


### Q-030 — Double-click a word: caret at its start or its end? (shift 20261016-035501, C-11)
Double-clicking a word selects it with the caret at the word's START (a
backwards selection: `qa buffers` shows `start {10,8} end {10,1}`, caret
`{10,1}` for `firefox`). Contrib's `text_field/reducer.ex` ≈1078 chose
this on purpose ("the cursor sits at the word's start, the nearer of its
two ends to the click"). Sublime Text and VS Code put the caret at the
word's END, anchored at its start, and that is what extending relies on.
Today, after double-clicking `firefox` in `firefox is not a fox`:
- Shift+End selects ` is not a fox`: the word itself drops OUT of the
  selection (Sublime: `firefox is not a fox`);
- Shift+click on `not` selects ` is not`, again without the word;
- Shift+Right shrinks it to `irefox` (Sublime: `firefox `);
- Left jumps to the end of the previous line (Q-020).
Triple-click already selects with the caret at the end of the line.
Repro: `qa reset`; open notes.txt; `qa dclick 94 267` (line 10, `firefox`);
`qa key shift+end`; `qa buffers` → `sel=%{start: {10, 8}, end: {10, 21}}`.
**Recommendation:** caret at the end, as Sublime: emit
`{:select_range, {line, start_col}, {line, end_col}}` (one line in
contrib's reducer, plus updating its comment and any reducer test that
asserts the order), and a spex: double-click, Shift+End, assert the whole
`firefox is not a fox` is selected. Not done because the code chose the
opposite deliberately.

### Q-031 — Ctrl+S on a buffer whose file changed on disk: overwrite silently, or ask? (shift 20261016-052501, C-12)
A file that changes on disk while its buffer has unsaved edits gets the
`!` on its tab and the orange "notes.txt changed on disk; unsaved edits
preserved" status. Ctrl+S then writes the buffer over the file with no
question: the other program's edit is gone (or, with B-089, the edit
saved from Quillex's own second tab of the same file).
Repro: `qa reset`; Ctrl+O, double-click notes.txt (385,765); `qa type 'MINE '`;
prepend `THEIRS ` to `/tmp/quillex_qa/files/notes.txt` from the shell;
`qa buffers` → `dirty=true ext=:modified`; `qa key ctrl+s`; `qa disk notes.txt`
→ `MINE Meeting notes…`, THEIRS gone, `ext=nil`, no prompt.
Sublime asks on focus whether to reload, and then saves silently; VS Code
refuses the save with "the content of the file is newer" and offers
Compare / Overwrite; gedit asks "The file has been changed since reading
it. Save anyway?"
**Recommendation:** ask on save, gedit-style: "<name> changed on disk
since it was opened. Save over it?" with Save / Cancel, **Cancel** the
default (Enter = Cancel, Esc = Cancel, as Q-002 set for destructive
prompts); Cancel leaves the buffer dirty. The `!` + status already tell
the user; the prompt only adds a stop before the other side's work is
lost. Same prompt for Save from the close prompt and quit. Not done:
it adds a dialog (product behaviour) and touches the save path.

### Q-032 — Tab bar mouse conventions: middle-click closes, double-click the empty bar opens a tab, "Close" in the tab menu? (shift 20261016-052501, C-12)
Three Sublime (and browser) tab gestures Quillex lacks; all do nothing
today, with no error:
- middle-click a tab (`qa click 71 18 middle`): Sublime closes it (with
  the usual prompt if it is dirty). No `:btn_middle` handling anywhere
  in contrib's tab_bar or the root scene.
- double-click the empty part of the tab bar (`qa dclick 900 18`):
  Sublime opens a new untitled tab.
- the tab's right-click menu offers Close Other Tabs / Close Tabs to the
  Right / Close All Tabs, but not "Close" for the clicked tab (Sublime's
  first item; useful for a tab that is not active).
**Recommendation:** add all three, routed through the existing single-tab
close path (so a dirty tab gets the same prompt) and the existing Ctrl+N
path. Each is small (contrib tab_bar emits the event; root scene handles
it) with a spex each. Not done: new behaviour, needs your yes.

### Q-033 — Where should Ctrl+O's Open picker start? (shift 20261016-055501, C-12)
Ctrl+O (and File → Open) always opens at the project root:
`show_file_picker` (`qlx_root_scene.ex` ≈3976) passes `start_path:
File.cwd!()`. After opening `nested/deeper/x.txt`, the next Ctrl+O is
back at the top, so opening its neighbour means walking down again
(shift 052501 opened 33 tabs this way). It also disagrees with Ctrl+P,
which starts at the file tree's root (`state.file_nav_path || cwd`).
Sublime's Open dialog (the OS one) starts in the folder last used, or the
active file's folder; gedit and VS Code start in the active file's folder.
**Recommendation:** start in the ACTIVE buffer's folder when it has a
file (and that folder still exists), else the tree's root, else the cwd.
Save As already prefills from the buffer's own path. One function, plus a
spex (open `nested/…`, Ctrl+O, assert the picker lists its siblings). Not
done: it changes what the picker shows first.

### Q-034 — Invisible characters (zero-width space, other format characters): show a placeholder? (shift 20261016-070501, C-13)
`unicode.txt` line 7 is `zero\u200Bwidth\u200Bspaces…`. It draws as
`zerowidthspaces`, and the caret takes a step over each U+200B that does not
move on screen: `qa key down×6 home; qa key right ×4` → `{7, 5}`, one more
Right → `{7, 6}`, and both draw the caret after `zero`. So Backspace there
deletes something you cannot see, and a search for `zerowidth` finds
nothing in text that visibly reads `zerowidth`. Sublime draws such
characters as a boxed `<0x200b>` placeholder (one caret step, as here);
VS Code highlights them ("invisible unicode characters").
**Recommendation:** draw a small placeholder for zero-width and
bidi-control characters (U+200B–U+200F, U+202A–U+202E, U+2060–U+2064,
U+FEFF), one caret step each, as Sublime does. It changes how text is
drawn (contrib renderer + measuring), so not done. Severity if a bug: S4.
*Addendum, shift 20261018-013501:* C0 control characters (form feed `\f`,
vertical tab `\v`, BEL `\a`, ESC `\e` from ANSI logs, DEL `\x7f`) are
VISIBLE but anonymous: the editor and the project pane's result rows both
draw each as the font's missing-glyph box, one column wide; caret, match
highlights and offsets all stay aligned (`qa/.runtime/scratch/cc1.png`
pane, `cc4.png` editor). Not filed as a bug (the two agree, nothing is
lost). If you choose placeholders above, the same `<0x0c>` treatment would
cover these too (Sublime does so); the pane's `shown/1`
(`search_pane_model.ex:287`, which already maps a tab to a space) is the
place for the rows.

### Q-035 — The tab menu's per-file close prompts: default button Cancel or Save? (shift 20261016-072501, Q-001 slice 2a)
Q-001's answer turns Close Others / to the Right / All into one prompt per
unsaved tab (Save / Discard / Cancel), the single-file prompt's buttons.
Q-002's answer gave defaults per dialog: **Save** on the single-file close
prompt, **Cancel** on "the batch close prompts". The batch now *is* a run
of single-file prompts, so the two rules disagree. Enter = Cancel stops
the whole batch; Enter = Save writes each file and carries on (Sublime's
per-file dialog defaults to Save).
**Recommendation:** keep **Cancel** (what the draft does), since one
Enter press can't save or close a whole run of tabs, and the user can
still click Save. If you prefer Save, it's one word in
`show_tab_context_close_prompt` (`default: :save`). The draft is
`qa/patches/Q-001-slice2a-batch-close-per-file.diff`.
**Added (shift 20261016-103501, 2a now applied):** ConfirmDialog has no
Tab focus between buttons (Q-002 left it out), so with Cancel the default
a keyboard-only user can only cancel the batch: Save and Discard are
mouse-only. With `default: :save`, Enter would at least save each file.
That tilts it towards Save, or towards adding Tab focus to ConfirmDialog.

### Q-036 — Should the batch close bring each tab it asks about to the front? (shift 20261016-103501, Q-001 slice 2a)
Close All Tabs over `untitled` (dirty), `main.py`, `untitled-2` (active):
the prompt says `Save changes to "untitled"` while the document behind it
still shows untitled-2's text, so you are asked about a file you cannot
see. Sublime switches to each file as it asks. Only Save on an untitled
tab activates it today (for the Save As picker).
**Recommendation:** activate each target as its prompt opens (one line in
`show_tab_context_close_prompt`: `BufferManager.activate_buffer(target)`);
after Cancel, that tab stays active, as in Sublime. Not done: it changes
which tab is left active.

### Q-037 — How may a spex drive Quit? (shift 20261016-103501, Q-001 slice 2b)
Slice 2b (quit asks per file) is drafted
(`qa/patches/Q-001-slice2b-quit-per-file.DRAFT-on-top-of-2a.diff`) but
has no honest spex. The only quit gesture is the OS window close: the
driver calls `Quillex.App.request_close/1` → `Lifecycle.Coordinator`,
which asks RootScene (`{:quit_requested, unsaved}`) and, once answered,
runs `System.stop(0)`. On `:78` there is no window manager to send that
close, a spex may not name `Quillex.App` / the Coordinator (boundary,
exit 3), and a completed quit would stop the spex VM (no `shutdown`
override in test config). Main's spex 26 sends `{:quit_requested, …}`
straight to `Quillex.RootScene`, which is behind the curtain (U-001), and
the Coordinator never hears of it, so Discard there quits nothing.
**Options:** (a) a `Quillex.TestHelpers` export standing in for the OS,
e.g. `Window.request_close/0` calling the app's `on_close` callback, plus
test config giving the Coordinator a `shutdown` that notifies instead of
stopping the VM (2 lib lines read the config, 1 config line); (b) copy
spex 26's direct message (cheap, but behind the curtain, and it can't
check the quit completes); (c) unit-test the queue only and leave the UI
to hand testing.
**Recommendation:** (a). It drives the same path a real close does and
can assert "quit completed" without killing the VM. Slice 2b waits here.

### Q-038 — Double-click on punctuation or an emoji: select it, or the word beside it? (shift 20261016-103501, C-13)
`unicode.txt` line 5 (`emoji: 👍 👍🏽 👨‍👩‍👧 🇳🇿 (ZWJ and flags…`), by mouse:
double-click on `👍` or `👍🏽` selects **nothing** (caret only, `{5, 10}`);
on the left half of `:` it selects `emoji` (the word to its left); on the
right half of `(` it selects `ZWJ`. So a double-click picks the word
touching the caret's boundary and never the character under the pointer;
an emoji between spaces touches no word, so the gesture does nothing.
Single clicks on that line land right (`{5, 16}` before `(`).
Sublime selects by the class of the character under the pointer: a word
run, a run of punctuation (`::`, `=>`), and (I believe) an emoji on its
own; VS Code selects the emoji.
**Recommendation:** select the run under the pointer, by class (word /
punctuation / whitespace, with an emoji or symbol grapheme as one unit);
fall back to the boundary rule only between two classes. Contrib
TextField's double-click (B-082's code). Not done: changes behaviour.

### Q-039 — After a dialog closes, should the keyboard go back to the tree (or the find bar) it came from? (shift 20261016-194501, B-129)
Every modal close (About, Keyboard Shortcuts, the unsaved / quit / tab-menu
close prompts, the Open picker cancelled) hands the keyboard to the
DOCUMENT. B-094 chose that on purpose for a focused tree (spex 33 pins it:
"After the About box from a focused tree is closed, the keys go to the
document only"). B-129 (fixed) made About and Shortcuts return it to the
find bar, because there the next keys were typing into the file. Sublime
returns focus to wherever it was: the sidebar, the find panel.
**Question:** should About / Shortcuts (and a cancelled picker or prompt)
also give the keyboard back to a focused tree, as Sublime does?
**Recommendation:** yes for About / Shortcuts / a cancelled Open picker
(nothing changed, so nothing should move); keep the document for prompts
that closed or saved a buffer. It is a one-clause change per handler
(`help_dialog_return_owner/1` gains `:side_pane`) plus flipping spex 33's
B-094 scenario. Not done: it reverses B-094's stated expectation.

### Q-040 — May TextField gain a "clicks only" exclusion area for the find bar? (shift 20261016-201501, B-136, B-134)
With the document holding the keyboard, a click on any find-bar button also
clicks the document under it (B-136): both request `:cursor_button`
non-positionally, and TextField's only filter, `overlay_open`, also drops
KEYS (text_field.ex:401) and is cleared by every focus (state.ex:641), so it
cannot stay on while the bar is open. Since B-133 (F3 from the caret) this
makes the bar's × move the caret to the row under it (the next keys type
there), and the bar's Next / Previous buttons step from the ROW UNDER THE BUTTON
after a document click (caret on line 4, click → : lands on line 3, not
line 1), and it blocks B-134 (Replace at the caret), whose fix would leave
mouse Replace never replacing after a document click.
**Question:** may contrib's TextField gain a small public addition: a
`{:set_pointer_exclusions, [rect]}` put (pane-local rects; clicks and drag
starts inside them are ignored; keys untouched; NOT cleared on focus), which
Quillex's root puts whenever the find bar shows, hides, or moves (resize,
chrome zoom, side pane)?
**Recommendation:** yes. The rect form of `overlay_open` (unused by any host)
already claims "ignore clicks inside the overlay's area only"; a separate
field keeps that meaning without touching the menu/dialog paths. Then land
B-136 with a spex (click line 4, click the bar's →, expect line 1's match),
then B-134 from `qa/patches/B-134-replace-at-caret.HELD.txt`. Not done: it
is a TextField public-API change.

Addendum (shift 20261017-143501): a click INTO the query field moves the document caret too (B-136 "Also"): click
the text on line 5, click the query to fix a typo, Esc, type → the text lands on line 2, under the field.
### Q-041 — Should a project Replace act on rows that are still "searching…"? (shift 20261016-211501, B-138)
After a keystroke in the pane's query, the rows of the PREVIOUS query stay on
screen (faded, under "searching…") until the new search reports, which on a
big project and a query that matches nothing is the whole walk. B-138 stopped
the crash: a Replace click on those rows now rewrites exactly those rows, by
the query they were found with (what the screen shows).
**Question:** is that right, or should Replace / Replace All do nothing (with
a status line "still searching") until the rows answer the query in the box?
**Recommendation:** keep B-138's behaviour (replace what is on screen, as the
rows say). Sublime's Find in Files has no live rows to compare; VS Code
replaces the results it shows. If you prefer "wait", it is a small store
change (refuse while `raw_search != task_query`).

### Q-042 — Should one-line fields draw matching-bracket boxes? (shift 20261016-211501, B-141)
Every TextField defaults to `show_matching_brace: true` (contrib `text_field/state.ex:295`,
from upstream bb959de), and no one-line host turns it off. So the find bar, the
project-search query and replacement, Save As, rename and Go to Line all draw
the document's yellow boxes round `(`…`)` / `[`…`]` beside the caret: in the
pane's replacement `[$1]` they stay drawn after the field loses focus.
**Question:** may one-line fields stop drawing them?
**Recommendation:** yes: default `show_matching_brace` to `mode == :multi_line`
when the host does not pass it (backward compatible for the editor, which
passes it explicitly from the View setting). It changes a TextField default,
so not done. Sublime's find and input panels show no bracket highlight that
I know of.

### Q-043 — Give the file tree a keyboard route to rename and delete? (shift 20261016-215501, B-145)
With B-145 fixed the tree is fully navigable by keyboard (Up/Down/Left/Right/Home/End,
Enter opens), but rename and delete are right-click only (`side_nav.ex`: Delete/F2 are
bound only inside the rename box; INVENTORY §5). After a click on `twins/` and Down ×2 the
ring is on `twins/right` while the click's grey selection stays on `twins/`; Delete does
nothing. The context menu's Delete acts on `selected_ids` (the clicked rows), not the ring.
**Question:** add F2 = rename and Delete = delete in the focused tree, and if so, which rows?
**Recommendation:** yes, VS Code-style: F2 renames the ringed row; Delete opens the existing
Delete prompt (Cancel default, names the entries since B-010) for the selection if the ring is
inside it, else for the ringed row alone. Sublime's sidebar binds neither by default, so this
is new behaviour: not done. Related S4: B-147 (no PageUp/PageDown in the tree).

### Q-044 — Which keys show the file tree and move the keyboard into and out of it? (shift 20261016-232501, B-151)
Keyboard only, the tree is unreachable: no key shows it, View ▸ File Navigator shows it but
leaves the keyboard in the document, and only a click hands it the keyboard. Once there, Esc
does not hand it back (Enter on a file, Ctrl+P or Ctrl+O do). Sublime's own keys don't fit:
its Ctrl+0 (focus side bar) is Quillex's zoom reset, and Ctrl+K Ctrl+B is a two-key chord
Quillex has no notion of.
**Question:** add a binding, and which?
**Recommendation:** VS Code's: Ctrl+Shift+E shows the tree if hidden and gives it the keyboard
(ring on the open file's row, else the first row); Ctrl+B toggles the tree (hiding it hands the
keyboard to the document, as B-046 already does for the View menu); Esc in the tree (outside
the rename box) gives the keyboard back to the document. Listed in View ▸ and in Help through
`commands.ex`. About 3 files (commands.ex, the root scene keymap, side_nav's Esc). Not done:
new behaviour. Pairs with Q-043 (F2 / Delete in the tree).

### Q-045 — A status message is drawn over the document's bottom row: how should the view make room? (shift 20261016-234501, B-080)
While a status message is up (8 s: "Saved", "Applied undo", any error), the green status line
(~24 px) is laid OVER the editor pane. When the caret's line is the bottom row (Ctrl+End, or
typing at the end of a long file) that row is cut in half and the caret under it can't be seen
until the message clears. Three ways out, each a layout choice:
(a) a permanent status bar (Sublime's: Ln/Col, file type, messages), and the pane always ends
above it: the document never moves, but it permanently loses ~24 px;
(b) the pane shrinks while a message is up: nothing is ever hidden, but the text jumps a row
each time a message comes and goes;
(c) keep the overlay, but keep the caret at least one status-height above the bottom while a
message is up (a scroll margin): no permanent cost, but the view scrolls a row on a save at
the end of a file, and the last row is still hidden when the caret isn't on it.
**Question:** which one?
**Recommendation:** (a), as Sublime: one stable layout and nothing ever under the bar (Ln/Col
can stay where it is, in the top bar beside the tabs). If you'd rather not give up the row, (c).
Not done: it changes the layout of every window.

### Q-046 — Should Ctrl+S save from the Go to Line box and the tree rename box? (shift 20261017-004501, C-03/C-06 lead)
Since B-155, Ctrl+S saves (and Ctrl+G opens Go to Line) while the find bar has the keyboard;
the project search pane already let both through. Two other boxes still swallow them, silently:
- **Go to Line** (`qlx_root_scene.ex:136`, "owns the keyboard entirely while it is open"):
  `qa reset; qa key ctrl+o; qa dclick 390 885; qa type X; qa key ctrl+g; qa key ctrl+s` →
  tabs.txt stays dirty, disk unchanged, the box stays open, nothing said.
- **Tree rename box:** same buffer dirty, right-click a row ▸ Rename, `qa type zz; qa key ctrl+s`
  → nothing saved, the box keeps `empty_dirzz`. No errors in the log either way.
Sublime saves the active file from its Goto Line overlay (the save binding has no context), and
its sidebar rename is a panel that leaves Ctrl+S working too. The Save As / Open pickers are
real modals: Ctrl+S there should stay a no-op.
**Question:** let Ctrl+S through from Go to Line and the rename box (save the active document,
leave the box open with what was typed), or keep both boxes owning every key?
**Recommendation:** let Ctrl+S through from both (Ctrl+Shift+S too), matching the find bar and
the project pane; leave every other key with the box, and the pickers as they are. Go to Line
is one clause in the root scene's `show_goto_line: true` route; the rename box is contrib
SideNav's TextField event catch-all (the B-155 pattern). About 3 files, plus a spex.
Not done: it changes a documented "owns the keyboard" contract.

### Q-047 — Edit ▸ Cut / Copy / Paste / Select All while a search field has the keyboard: act on the field? (shift 20261017-014501, B-157)
With the caret in the find bar's query, the project pane's query or the tree rename box, Edit ▸ Paste inserts the
clipboard into the DOCUMENT ("Pasted 'XYZ'", buffer dirty) and Select All selects the whole
document, while the field keeps the keyboard and its blinking caret. The menu lists Ctrl+V /
Ctrl+A as their shortcuts, and those keys act on the field. Sublime's Edit menu acts on the
focused widget (its find panel input included). Repro in B-157.
**Question:** should the four Edit items follow the keyboard (the focused find-bar / pane /
rename field), as their shortcuts do, with Undo/Redo left on the document as today?
**Recommendation:** yes. The root's menu branches (`qlx_root_scene.ex:1751-1765`) send the
action to whichever of the find bar / project pane / rename box holds the keyboard. It needs an
additive contrib API: TextField's `handle_put({:action, …})` in direct mode does not take
`{:clipboard_paste}` / `{:copy, :selection}` / `{:cut, :selection}` today (only `:select_all`;
the keys go through `input_to_buffer_action`), and SearchBar / SearchPane need a put that
forwards to their focused field. About 5 files across both repos, plus a spex (staged idea in
B-157). Not done: it widens TextField's public action API.

### Q-048 — Regex replace: should `\n` / `\t` in the replacement insert a line break / tab? (shift 20261017-014501, C-04 pass 2)
With Regex on, a replacement's `$1`, `\1`, `$0` and `$$` expand (Q-009), but `\n` and `\t` are
written as the two characters: project search `h(a)y`, Regex on, replacement `x\n$1$$`, the
row's Replace → `search/alpha.txt` line 3 on disk is `x\na$` (`qa disk`: `x\na$$`). The buffer
find bar goes through the same `Search.replacer/4` (`lib/buffers/core/search.ex:167`), so it
does the same. Sublime (Boost format strings) writes a real line break for `\n` and a tab for
`\t` with Regex on, and a literal `\` for `\\`; "replace `, ` with `\n`" is a common use.
Q-009's answer named `\n` meaning the digit form (`\1`), so today's behaviour follows it.
**Question:** with Regex on, should `\n` insert a line break and `\t` a tab (`\\` a backslash),
in the find bar and the project pane alike? Plain mode stays literal either way.
**Recommendation:** yes, as Sublime does. One clause pair in `expand/4`'s template walk plus a
unit test per form; a replacement with a line break splits the line in the buffer (one undo
step) and on disk, and the CRLF files keep `\r\n` (Q-004's save path does that already). Spex:
spex 87 gains a `\n` scenario. Not done: it adds behaviour.

### Q-049 — Ctrl+V with an empty clipboard: paste nothing quietly, or say why? (shift 20261017-021501, B-161)
When the clipboard tool exits non-zero (`xclip -o` with no selection owner; on Wayland
`wl-paste` with nothing copied: "Nothing is copied", exit 1), every paste (document, find bar,
project pane, rename box) shows a RED "Paste failed: " with nothing after it. The reason is the
tool's stdout (`lib/buffers/buf_proc/clipboard.ex:200-205`, `System.cmd` without stderr), which
is empty. Sublime pastes nothing, silently, from an empty clipboard.
**Question:** for a tool that ran but failed with no output, should Ctrl+V (a) do nothing
quietly, as Sublime does, or (b) say so, e.g. "Nothing to paste: the clipboard is empty"
(neutral, not red)? A MISSING tool ("Cannot find xclip") stays a red error either way.
**Recommendation:** (a) for exit status 1 with empty stdout (both tools' "nothing there"
answer), keep the red error with the exit status for anything else ("Paste failed: xclip
exited with status 2"), so the reason is never blank. Not
`stderr_to_stdout`: a tool's stderr warning on a SUCCESSFUL paste would land in the text. One
file (`clipboard.ex` execute/1) + a unit test; spex: delete `/tmp/quillex_test_clipboard`
(`cat` exits 1), Ctrl+V in the document and the find bar, assert no red "Paste failed: ".

### Q-050 — A click outside the Save As picker cancels it and drops the typed name: keep? (shift 20261017-021501, C-08 pass 2)
`qa reset; qa type 'doc text'; qa key ctrl+shift+s; qa key ctrl+a; qa type 'zname'; qa click
1910 17` (the Edit icon): the picker closes (`show_file_picker: false`), the typed name is gone,
and the click does not open the Edit menu either. It is deliberate (`file_picker.ex:125`: a click
on the overlay outside the modal = Cancel), for Open and Save As alike. Sublime's Save dialog is
a native modal: clicks outside it do nothing. It also means a mouse-only user has no way to
paste into the Save As name (no Edit menu while it is open, no right-click menu: Q-024).
**Question:** should a click outside the picker (a) keep cancelling it, as today, or (b) do
nothing, leaving Esc / Cancel / × as the ways out? Either for Save As only, or for Open too?
**Recommendation:** (b) for Save As (a typed name is work; a stray click should not throw it
away), keep (a) for Open (nothing to lose). One clause in `file_picker.ex` (`mode == :save`)
+ a spex (type a name, click the backdrop, picker still up with the name). Not done: it changes
behaviour.

### Q-051 — CJK and emoji draw as empty boxes: bundle a fallback font? (shift 20261017-023501, B-001)
`qa type '名前 漢字かなカナ ☕'`: the buffer holds the text, but every CJK character and the emoji
are drawn as hollow boxes, in the document and in tab labels (`ünïcödé dir/名前.txt` → `□□.txt`).
Accented Latin draws fine. Facts found this shift:
- Quillex bundles ONE family, IBM Plex Mono, 16 faces, 2.8 MB (`lib/gui/assets.ex`,
  `assets/fonts/IBM_Plex_Mono`); Plex Mono has Latin/Greek/Cyrillic, no CJK, no emoji.
- Fonts reach the driver only as Scenic static assets (hash-checked), so system fonts are never
  used. The pinned `scenic_driver_local` (glfw/NanoVG target) has NanoVG's
  `nvgAddFallbackFont` but never calls it: there is no fallback chain at all. So any fix needs
  an `upstream` driver change (register a fallback face for each loaded font) PLUS a bundled
  font; Quillex alone can't do it (rule 6: the driver is pinned).
- Sizes (approximate, from memory, not checked online): Noto Sans Mono CJK SC Regular ~16 MB
  per weight; Droid Sans Fallback ~4 MB (CJK, one weight); Noto Emoji (monochrome) ~1-2 MB.
  NanoVG (stb_truetype) can't draw colour emoji (CBDT/COLR), only monochrome outlines.
**Question:** (a) leave it (Quillex is Latin-only; document it), (b) bundle a small fallback
(Droid Sans Fallback + Noto Emoji mono, ~5-6 MB) and wire NanoVG fallback in the driver
upstream, or (c) a full CJK face (~16 MB+ per weight)?
**Recommendation:** (b), as an upstream driver PR first (one call per loaded font, if the
fallback asset is present), then the Quillex asset + alias. Caret and selection already step
by grapheme over CJK and emoji (C-13), so only the drawing is missing. Also note the width
problem (UNVERIFIED, from the C-13 notes, not the code): CJK glyphs are wide (2 columns in most
monospace editors); if the editor places the caret by Plex advances, text after CJK may be drawn
misaligned with the caret once a wide fallback glyph is drawn. Check that with the fix.

### Q-052 — Project search: honour a .gitignore in a SUBfolder too? (shift 20261017-025501, B-012)
Project search and Ctrl+P read `.gitignore` / `.ignore` at the project ROOT only
(`lib/utils/search/ignore_file.ex` `rules/1`). The fixture's `ignored_tree/.gitignore`
(`build/`, `*.log`) is not read, so `ignored_tree/build/output.txt` and `debug.log` are searched,
listed by Ctrl+P, and project Replace All would rewrite them (B-012; not run). With `rg` installed it would differ by
backend: ripgrep honours nested ignore files itself, but only inside a git repository. From memory, not
checked: Sublime's Find in Files uses its own exclude settings, not .gitignore; VS Code (ripgrep)
honours nested .gitignore files.
**Question:** should a `.gitignore` / `.ignore` in a subfolder hide files from project search,
Replace All and Ctrl+P, (a) always, (b) only inside a git repository, as ripgrep does, or
(c) not at all (root only, as today, which leaves B-012 a wontfix)?
**Recommendation:** (a): the root file already counts with or without git, so a nested one
should too, and both backends then agree. `IgnoreFile` walks the tree for ignore files (skipping
directories already excluded) and scopes each pattern to its folder (`build/` in
`ignored_tree/` → `ignored_tree/**/build/**`; a pattern with a `/` → anchored at that folder).
One module plus unit tests, plus a nested case beside spex 58's root-.gitignore steps
(58 needs `rg`, absent here). The file TREE keeps showing ignored files.

### Q-053 — Project results tree: fold a chain of one-child folders into one row? (shift 20261017-025501, B-102)
The project pane nests one indent level per directory. A match 17 folders deep in a 360 px pane
is indented so far that its row shows only the line number and `…`: none of the matched text is
readable (`qa/.runtime/shots/20261016-110428-deep_search_fixed.png`). Sublime's Find Results
shows each file's path on one line (no tree); VS Code's Explorer folds a chain of folders that
each hold one folder ("compact folders": `deep/package_level_00/…/level_16` as one row; from
memory, not checked: its search tree view may do the same).
**Question:** (a) fold single-child folder chains into one row, as VS Code does, (b) cap the
indent (e.g. at 6 levels) and let deeper rows sit at the cap, or (c) leave it?
**Recommendation:** (a): it is what makes deep trees readable in VS Code's Explorer, it keeps every
folder visible in the folded row's text, and it changes nothing for shallow projects. Contrib
search pane (tree building + the row label); a unit test on the folding and the B-100/B-102
replay. (b) is the smaller patch if (a) is too much.

### Q-054 — Double-click a word: caret at the word's START (today, on purpose) or its END (Sublime)? (shift 20261017-042501, spex 60 baseline)
A double-click selects the word with the range given END first, so the caret sits at the word's
start (contrib `text_field/reducer.ex` ~:1177-1187; its comment: given start-to-end "the cursor
after the word, jumping it away from where the user had just clicked"). The buffer keeps the
reversed range (`{start: {1,5}, end: {1,1}}`). Consequences: Shift+Right after a double-click
SHRINKS the selection from the left instead of extending it to the right, and Shift+Left extends
leftwards; in Sublime (and VS Code) the caret is at the word's end, so Shift+Right extends and
Shift+Left shrinks. Spex 60_demo asserts the forward range ("double-click should select a word,
got %{start: {1, 5}, end: {1, 1}}"): that was its failure in the shift-76 full run (60 is on the
baseline list): the spex and the code disagreeing, not a flake. (Shift+Right shrinking is read from
the code, not yet replayed on :78.)
**Recommendation:** follow Sublime (caret at the word's end: give the range start-to-end); typing
over the word is the same either way, and the caret-jump worry is only visible before the first
key. If you prefer today's behaviour, say so and I will change spex 60 to accept the reversed
range instead. Either way it is a one-line change (contrib reducer, or spex 60).

### Q-055 — QA harness: project-search spex search the loop's own 230 MB of old logs (shift 20261017-100501, spex 94)
Spex run with the worktree as the project. `qa/.runtime/` (ignored only by the NESTED `qa/.gitignore`, which
project search does not honour: B-012 / Q-052) now holds 1,032 logs (230 MB), and 1,027 of them contain
`spinozas_ethics`, spex 94's query. So that search no longer finishes inside its 5 s wait: spex 94 is red alone
(shift 100501) and in full run 90. The other project-search spex (41, 57, 58, 128, 173) pay the same cost and
grow slower with every run. This is the loop's environment, not the product: your checkout has no `qa/.runtime`.
**Recommendation:** have `qa spex` / `qa test` keep only the newest ~50 logs in `qa/.runtime` (a plain rotation in
`qa/bin/qa`), or put the logs outside the worktree (`/tmp/quillex_qa/logs`). Either one changes `qa/bin/`, so it
needs your go-ahead. Answering Q-052 "yes" would also fix it, and on the product side.

### Q-056 — App chords while renaming in the tree: should Ctrl+S / Ctrl+P / Ctrl+W act, or stay dead? (shift 20261017-110501, B-208)
While the tree's rename box is open, every app chord does nothing: Ctrl+S
(with a dirty untitled buffer, would open Save As), Ctrl+P (Open), Ctrl+Shift+F
(project search), Ctrl+W, Ctrl+N and Ctrl+Tab were all checked by hand on :78. The rename box keeps the typed name and nothing is lost. The find bar
and the project pane pass these chords on (B-155). Cause: SideNav captures
`[:key, :codepoint]` while renaming, and a Scenic capture is exclusive, so the
root never sees them.
**Options:** (a) keep dead: safe, and the rename box is short-lived;
(b) a chord first CANCELS the rename (as a click away does, Q-011), then acts.
**Recommendation:** (b) for Ctrl+S / Ctrl+Shift+S / Ctrl+P / Ctrl+Shift+F /
Ctrl+Tab, leave Ctrl+W dead (closing a tab from inside a rename is surprising).
It is one clause in contrib `side_nav.ex` (a Ctrl/Alt chord while renaming
cancels and is forwarded to the host). (a) is a fine answer too: then nothing changes.

### Q-057 — App chords under the Save As dialog: act, or stay dead like the Open picker? (shift 20261017-115501, B-209/B-211/B-213/B-214)
With Save As open, the app's chords still act: Ctrl+N makes a new buffer behind the dialog, Ctrl+W closes (or
asks about) the buffer behind it, Ctrl+P stacks the file finder ON the dialog and can open a file behind it, and
Ctrl+O stacks an Open picker on it (its Esc / Cancel then silently cancels the Save As too). Ctrl+Q and Ctrl+G
already do nothing there. The OPEN picker is the opposite: it captures the keyboard, so every chord is dead while
it is up. Four bugs so far (B-209 S1, B-211 S2, B-213 S3, B-214 S2) came from chords acting under the dialog; each
is fixed, but each new chord × dialog pair is a new place for the next one.
Sublime's Save As is the OS's modal dialog: nothing in the editor reacts until it closes.
**Options:** (a) keep them live (today; every pair must be made safe one by one);
(b) make Save As modal like the Open picker: the root ignores Ctrl/Alt chords while `show_file_picker` is set, the
name box keeps its own (Ctrl+A/C/X/V/Z, Ctrl+Left/Right, Ctrl+Backspace).
**Recommendation:** (b), as Sublime and as Quillex's own Open picker. It is one root-scene clause ahead of the
Ctrl+N/O/P/W clauses (`qlx_root_scene.ex` ~:348) plus a spex; the B-209..B-214 fixes stay as belt and braces.
*Added shift 20261017-121501 (code read, not replayed):* one more pair: Ctrl+W under Save As for an UNTITLED
buffer, then Save on the close prompt, adds a second Save As picker on top of the first (B-213's note): both name
boxes take the keys and Enter looks like it saves once and then asks "Replace it?" for the file it just wrote.
Two more pairs by the same read: Ctrl+Shift+S under Save As calls `show_file_picker_save/1` again (a second
picker, same id), and Ctrl+Shift+F/H open the project pane behind the modal. (Ctrl+D/Home/End and the fold chords
are already gated by `dispatch_to_active_buffer/2`; ConfirmDialogs capture the keyboard, so prompts are safe.)
**Ready patch for (b):** `qa/patches/Q-057-save-as-modal.DRAFT.diff` (one guarded `route_input` clause ahead of
Ctrl+N; mods are normalized, so `mods not in [[], [:shift]]` = a Ctrl/Alt/Meta chord); dry-run clean, not compiled.
It needs a spex (Ctrl+N/P/W/Shift+S under Save As, then the name typed and saved) when answered.

### Q-058 — A long file name hides the tab's dirty `*`: keep the marker when the name is cut? (shift 20261017-131501, C-01 pass 2)
A tab is at most 200 px wide (contrib `tab_bar/state.ex:89`, `max_tab_width: 200`) whatever the window width or
the number of tabs, and TabBar truncates the WHOLE label from the tail (`renderer.ex:531`). Quillex builds the label
as `name <> " *"` (`qlx_root_scene_renderizer.ex` `tab_label/1`), so any name of about 17 characters or more loses
its dirty marker: with just two tabs in a 2000 px window, `file with spaces.txt` edited shows `file with spac...`
(the leading `!` survives, by design). No hover tooltip shows the full name, and nothing else on screen says the
buffer is unsaved. Real names are often longer than 17 (`qlx_root_scene_renderizer.ex` would NEVER show its `*`).
The comment above `tab_label/1` chose this on purpose ("tabs are narrowest exactly when many files are open"), but
the cap is fixed, not shared out, so it bites with one tab open too. The close prompt still catches unsaved work.
Sublime draws the dirty mark in the close-button slot (a dot that turns into × on hover), so it is never truncated.
Repro: `qa reset; qa key ctrl+o`, double-click `dir with spaces`, then `file with spaces.txt`; `qa type 'EDIT '`;
`qa text | head -3` → `file with spac...` (shot `qa/.runtime/shots/20261017-131742-c01-vanished-after.png`, which
also has the `!` after the folder was deleted).
**Options:** (a) keep as is; (b) cut the NAME and keep the suffix: `file with sp... *` (TabBar learns a `dirty`
flag on a tab, or a `suffix` it never truncates: a backward-compatible contrib addition, plus `tab_label/1`);
(c) Sublime's dot in the close slot (bigger TabBar change); (d) also let tabs grow to fit a long name (raise the cap).
**Recommendation:** (b): small, keeps today's look, and the `*` always shows. A hover tooltip with the full path would
help too, but is a separate feature.
**Addendum (shift 20261017-135501, code-read; replay by hand):** the same cut makes names that differ only at
their END identical. Quillex's tab text box is 200 − 2×12 padding − (16 + 8) close = 152 px at 13 × 0.6 = 7.8 px a
character → 19 characters (`tab_bar/renderer.ex:517` `truncate_label/3`, sizes from `renderizer.ex:687-693`); a
longer label keeps its first 16 + `...`. So `quarterly_report_v1.txt` and `quarterly_report_v2.txt` (23) both draw
`quarterly_report...`, and so do `user_controller_test.exs` / `user_controller_spec.exs`. Option **(e)**: cut in the
MIDDLE and keep the tail with the extension (`quarter..._v1.txt`, macOS Finder style); it composes with (b).
Recommendation unchanged, plus (e) if (b) is taken: same function, same file.
Replayed by mouse (shift 20261017-143501): the two files double-clicked open from the tree draw two identical tabs
`quarterly_report...` (crop `qa/.runtime/scratch/q058-tabs.png`, shot `qa/.runtime/shots/20261017-144952-q058-tabs.png`).

### Q-059 — After Esc (or Cancel) on Save As opened from the find bar, who gets the keyboard? (shift 20261017-131501, B-216)
Find bar holding the keyboard (query typed), Ctrl+Shift+S, then Esc or Cancel: since B-216 the bar stays open, but
the keyboard goes to the DOCUMENT (every Save As exit calls `grant_keyboard(:buffer)`, B-215), so the next letters
are typed into the text, not the query. Repro: `qa reset; qa type 'one word two'; qa key ctrl+f; qa type wor;
qa key ctrl+shift+s; qa key esc; qa type d; qa buf` → `one dword two`. Sublime returns focus to whatever had it
before the dialog (its Save dialog is the OS's, and focus goes back to the find panel).
**Options:** (a) keep: the document after any Save As exit (simple, predictable); (b) give the keyboard back to its
previous owner on Cancel/Esc (the find bar, the project pane, the tree), and to the document after a successful save.
**Recommendation:** (b) for Cancel/Esc only: remember `keyboard_owner` when Save As opens (`show_file_picker_save/2`)
and `grant_keyboard/2` it back in the cancel path; ~1 file plus a spex. Low stakes either way, hence a question.

### Q-060 — Confirm dialogs: let the keyboard reach every button (Tab / arrows move the ring)? (shift 20261017-133501, C-02 pass 2)
Driven by hand this shift on :78: every dialog takes exactly two keys, Enter (its safe default, Q-002) and Esc; Space
and letters do nothing (B-013). So from the keyboard alone you CANNOT: close a dirty buffer without saving (close
prompt: Enter = Save, Esc = Cancel, Discard is mouse-only); delete anything from the tree (Delete key → prompt, Enter
= Cancel); run project Replace All (Enter in the replacement field → prompt, Enter = Cancel); Save or Discard on any
per-file batch prompt (Close Others / to the Right / All: Enter = Cancel stops the batch). Q-035 noted the batch half.
Sublime on Linux uses GTK dialogs, where Tab / Shift+Tab (and ← / →) move the focus ring between buttons and Enter
or Space activates the ringed one; the ring starts on the default.
**Recommendation:** do as GTK: ConfirmDialog keeps a `focused` action (starts at `:default`, or the first button if
none); Tab / → move it right, Shift+Tab / ← left (wrapping); Enter fires the FOCUSED button; the existing ring
(`render_default_ring/4`, `confirm_dialog.ex:287`) is drawn on it. Space stays dead (type-ahead safety, B-013).
Contrib only, 1 file (`confirm_dialog.ex`: assign + 2 `handle_input` clauses + re-render) plus its unit test and a
spex driving Ctrl+W, Tab, Enter → closed unsaved. Behaviour-adding, hence a question.

### Q-061 — Two open files with the same name: tell them apart in the tab and the prompts? (shift 20261017-133501, C-12 pass 2)
By mouse on :78: `twins/left/same_name.txt` and `twins/right/same_name.txt` opened from the tree show as two
identical tabs `same_name.txt` (no tooltip on hover, no path anywhere on screen), and with both dirty Close All
Tabs asks `Save changes to "same_name.txt" before closing?` twice: you can't tell which file Save will write
(shot `qa/.runtime/shots/…-c12-twins-prompt.png`). Tab labels are the bare basename (`renderizer.ex`
`tab_label/1`). VS Code adds the distinguishing folder to colliding tab names (`same_name.txt  left`), and Sublime
4 does the same; both name the full path in their save prompts. Q-036 (bring each asked-about tab to the front)
would also help here.
**Recommendation:** when two open buffers share a basename, add the shortest distinguishing parent folder to both
tab labels (`same_name.txt — left`), and name the file relative to the project root in the close and batch
prompts when its basename is not unique (`twins/left/same_name.txt`). Quillex only (tab labels + 2 prompt
messages), ~2 files + a spex. A visible-label change, hence a question.

### Q-062 — F3 / Shift+F3 after the find bar is closed: find the last query again? (shift 20261017-143501, B-223)
On :78: ten `foo N` lines, Ctrl+F, `foo`, Esc, then F3 (pressed once or held): nothing moves, and the buffer's
search is `%{matches: [], query: nil}`. Closing the bar clears the search (`hide_search_bar/1`,
`qlx_root_scene.ex:4146`, puts `{:action, :clear_search}` and blanks `search_query`), so F3 / Shift+F3 in the
document only work while the bar is open. Sublime keeps the last query after the find panel closes: F3 /
Shift+F3 go on finding it (with no highlights), and reopening Ctrl+F shows it again.
**Recommendation:** keep the last query (and case / regex) in the root's state when the bar closes; drop only the
highlights; let the document's F3 / Shift+F3 search for it from the caret. Quillex only (the hide handler + the
F3 route), ~2 files + a spex. A behaviour change, hence a question.

Addendum (shift 20261019-013501, MOUSE): Edit ▸ Find Next with the bar closed does nothing too (caret kept), the
same as F3 by key: the menu and key routes agree, so the question stands for both.

### Q-063 — The Linux clipboard keys: Shift+Insert paste, Ctrl+Insert copy, Shift+Delete cut? (shift 20261017-145501, C-08 pass 2)
Code read (during full run 101, so NOT yet replayed on :78): no `:key_insert` clause anywhere in Quillex or contrib
(`grep -rn key_insert lib ../scenic-widget-contrib/lib` is empty; the driver does send `:key_insert`,
`scenic_driver_local/lib/from_port.ex:597`), so Shift+Insert and Ctrl+Insert do nothing, in the document and in
every one-line field. Shift+Delete is a plain forward Delete (`text_field/reducer.ex:881`: only Ctrl changes it),
so a user expecting a cut loses the character and gets nothing on the clipboard. Sublime's Linux and Windows
keymaps bind all three (shift+insert paste, ctrl+insert copy, shift+delete cut), as do GTK / Qt text fields and
most Linux editors; Shift+Insert is the paste many terminal users reach for first.
**Recommendation:** bind all three in TextField's store-backed key map, as aliases of the existing paste / copy /
cut actions (so they follow B-224's key-repeat rules and whatever Q-021 decides for no selection), in the
document and the one-line fields; add them to the Keyboard Shortcuts list. Contrib `reducer.ex` (+ the one-line
field path) and quillex `commands.ex`, ~3 files + a spex with real key events. Adds behaviour, hence a question.
Replay first: `qa reset; sleep 0.5; qa type abc; qa key shift+home; qa key ctrl+insert; qa key end; qa key
shift+insert; qa buf` (today: `abc`), and `qa key shift+delete` over a selection.
**Replayed on :78 (shift 20261017-153501), as the code read said:** document: `qa clip-set CLIP`, type `abc`,
Shift+Home, Ctrl+Insert → clipboard still `CLIP` (no copy); End, Shift+Insert → buffer `abc` (no paste); Shift+Home,
Shift+Delete → buffer EMPTY, clipboard still `CLIP` (the selection is deleted, not cut: a user expecting cut has
nothing to paste; Ctrl+Z brings it back). Find bar: `qa clip-set zq`, Ctrl+F, Shift+Insert → query empty; Ctrl+V
→ `zq` (pasting works, only the key is missing). No errors in the log. Recommendation unchanged.

### Q-064 — A click on the scrollbar track: page towards it, or jump there? (shift 20261017-155501, B-227)
B-227: a click on the editor's scrollbar track (off the thumb) was a TEXT click (the caret jumped to the line
under the pointer, a press-drag there selected text). Fixed so the caret stays and the view moves; HOW it moves
is a convention: (a) page one viewport towards the click, the default in Sublime Text, Windows and macOS, and
what B-227's fix does now (one page per press; holding does not repeat); or (b) jump so the thumb centres on the
pointer (GTK's "primary click warps slider"; Sublime / GTK do this on Shift+click or middle-click).
**Recommendation:** keep (a); optionally add (b) on Shift+click later, and auto-repeat paging while the button is
held (Sublime does). Both are small changes in contrib `text_field/reducer.ex` (`page_towards/3`).

### Q-065 — The file tree's right-click menu: should ↑ ↓ Enter drive it? (shift 20261017-161501, B-234)
Since B-234 every key but Esc does nothing while the tree's Rename / Delete… menu is up (before, Down and Enter acted
on the rows BEHIND the menu: Enter opened a file and the menu stayed up). The tab bar's right-click menu works the
same way (mouse only). Sublime's (native) context menus take the keyboard: ↑ ↓ move a highlight, Enter runs the
item, Esc closes; GTK and macOS menus too.
**Recommendation:** ↑ ↓ highlight an item (none highlighted at first; ↓ goes to the first), Enter runs the highlighted
one (no highlight: nothing), Esc closes; the same for the tab context menu. New keyboard behaviour in contrib's
SideNav (its menu is drawn there) and the root's tab menu, so not done without a yes.

### Q-066 — Dragging a background tab: should it also become the active tab? (shift 20261017-175501, C-12 mouse pass)
Drag a tab that is not active to a new place (`qa drag 170 18 450 18 12` with notes.txt behind readonly.txt): the tabs
reorder, but readonly.txt stays active and notes.txt stays in the background. TabBar selects a tab on the button's
RELEASE, and only when the press did not turn into a reorder (contrib `tab_bar/reducer.ex` release clause:
`tabs_reordered` else `select_tab`). Sublime, VS Code and Chrome activate a tab on the PRESS, so the tab you drag is
the one you see. Not a bug as such; the user may like dragging tabs without switching.
**Recommendation:** follow Sublime: a reorder drag also activates the dragged tab (on release, so a plain click keeps
its current timing): send `tabs_reordered` and then select the dragged tab. A one-clause contrib change plus the
root's handling of the second event; a spex drags a background tab and checks the active tab and the order.
(b) Same shift: a tab dragged past the bar's visible edge (`qa drag 177 18 720 18 20` at 900 wide, 12 tabs) lands in
the last visible slot; the bar does not scroll on, so moving a tab further takes several drags with wheel scrolling in
between. Sublime and Chrome scroll the strip while a dragged tab is held at its edge. **Recommendation:** add the edge
auto-scroll only if you want it (new behaviour in contrib TabBar); low priority.

### Q-067 — File ▸ Verify File / Reload from Disk on an untitled buffer (shift 20261017-181501, C-03 mouse pass)
Both items stay enabled for an untitled buffer and answer with "Buffer has no associated file path" in the status
bar (wording asserted by spex 11). Sublime greys out File ▸ Revert File for a never-saved view. The wording is
developer language ("buffer", "associated file path").
**Recommendation:** keep the items enabled (the IconMenu has no disabled state today) and reword to "untitled has not
been saved to a file yet" (the tab's own name), updating spex 11's assertion. One string in `qlx_root_scene.ex`
(both the Verify and the Reload clause) and one spex line. Low priority (S4).

### Q-068 — Save As: should the name box take a relative path like `sub/name.txt`? (shift 20261017-181501, B-241)
Today a name holding `/` or `\\` (and an empty name) is refused silently: Save and Enter do nothing (B-241). GTK's
save dialog (which Sublime uses on Linux) accepts `sub/name.txt` relative to the shown folder and saves there; it
refuses a missing folder with a message, and greys Save out while the box is empty.
**Recommendation:** accept a relative path when its folder exists (save there, through the usual Replace? check), and
for anything still refused (empty, a missing folder, `\\`) show one line under the box saying why. Contrib FilePicker
(`valid_filename?/1`, the reducer's save clauses, a hint line in the renderer): new behaviour, so not done without a
yes. If you would rather keep bare names only, the message alone fixes B-241.

### Q-069 — Search: may a query match HALF a grapheme (the `e` of a decomposed `é`, `👍` of `👍🏽`, a lone accent)? (shift 20261017-194501, B-245)
Today it does, and Replace then corrupts the text around it (B-245, S2): `zebrae` → `ZEBRA` in decomposed `zebraé` deletes
the accent; a lone U+0301 → `X` replaces the space after it; `qq👍` → `QQ` drops the skin tone. Sublime matches
codepoints and splices them exactly (the accent survives, landing on the replacement's last letter). Quillex's caret,
selection and highlights only know whole graphemes, so it cannot even show half of one.
**Recommendation:** match whole graphemes only (`zebrae` does not find `zebraé`; `zebraé` and `👍🏽` do). Ready patch, 2
files with unit tests: `qa/patches/B-245-match-whole-graphemes.DRAFT.diff` (red then green on :78's tree, then
reverted). Sublime's codepoint matching instead would mean carrying byte offsets through every match consumer (find bar,
project pane, replace, highlight): many files, not drafted. Either way the corruption goes; this decides what search
finds.

### Q-070 — Project search limits (4 MB per file, 5,000 matches): keep them, and how should they show? (shift 20261017-194501, B-246, B-247)
Today both limits are silent. A file over 4 MB is never searched, even open in a tab: "no matches" (B-246). A search
stops at 5,000 matches and the footer says "1 of 5000"; Replace All then says "Replace 5000 occurrences across 1 file?"
and "Replaced 5000 matches in 1 file" while 45,000 remain on disk (B-247, S2). Sublime has neither limit.
**Recommendation:** keep both limits for the LIST (they keep the pane fast), but (1) Replace All with no row dismissed
replaces every match in each listed file: it re-reads each file at replace time anyway (`splice_file/5`), so it can
re-scan the whole file instead of splicing only the listed rows; (2) a capped list says so everywhere it states a
count: "1 of 5000+", the dialog "… across 1 file (list capped at 5000; every match in these files is replaced)?";
(3) open buffers are searched as the editor holds them whatever their size, and the footer names what it skipped:
"no matches · 1 file over 4 MB not searched". (1) is quillex-only (`project.ex` + the store's dialog wording);
(2)–(3) add a `capped?` / skipped count through the store to contrib's pane footer. Not drafted: tell me which parts.

### Q-071 — Classic-Mac CR-only files, and a lone `\r` inside a line: how should they load, draw and save? (shift 20261017-220501, B-255)
Today a `\r` that is not part of `\r\n` stays text (Q-004 detects LF vs CRLF only), and TextField draws it as a LINE
BREAK while counting it as one column. A CR-only file (`alpha\rbeta\rgamma\r`) shows three rows under one line number;
a click on `gamma` puts the caret in `alpha`, and typing goes there (B-255, S2). A lone CR inside an LF file overprints
the next line.
**Recommendation (Sublime's behaviour):** (1) treat CR-only as a third line ending in Q-004's detection: a file whose
first line ending is a bare `\r` is split on `\r` on load and written back with `\r` on save (byte-for-byte round trip,
spex like Q-004's); quillex `text_file.ex` only. (2) A lone `\r` left inside a line (LF or CRLF file) is drawn as a
one-column placeholder, not a break: contrib `State.expand_tabs/2` + the renderer's `expand_tabs_positions/2`, so caret,
clicks and wrap need no change. Which placeholder: `␍` (U+240D) drawn dimmed would be clearest but Roboto Mono may lack
it (it would draw as an empty box, like B-001's emoji); a plain blank is safe but hides the CR. I'd take `␍` and accept
the box. (2) alone fixes the wrong-row clicks for CR-only files too (they then show as one long line with markers), so
it can go first if (1) needs more thought. Not drafted.

### Q-072 — Word wrap on: does End go to the end of the visual row, or of the whole line? (shift 20261017-231501, C-13 NOT-yet)
With Word Wrap on, End on the FIRST row of a wrapped line jumps to the end of the whole source line (two rows down:
`qa reset`; View ▸ Word Wrap by mouse; `qa type` 132 a's + `  def ghi`; Ctrl+Home, End → cursor `{1,142}`, drawn on
row 2). Home is the mirror (row 2 → `{1,1}`). Sublime Text moves to the end (start) of the VISUAL row; VS Code does
too, and a second press goes on to the line's end (start). Today's behaviour is consistent (End = line end, wrap or
not) and a user who wants row ends has no key for them.
**Recommendation:** VS Code's two-step: the first End goes to the visual row's end (the caret drawn there, hanging
past any swallowed spaces, B-256), a second End to the line's end; Home likewise, keeping smart-home on the first row.
Not drafted (contrib TextField's End/Home handlers + the wrap map; a spex like 208).

### Q-073 — A very narrow find bar: which controls give way? (shift 20261017-234501, B-166)
In an editor ~280 px wide (a 640-wide window with the side pane open) the find bar's query box shrinks to its 60 px
floor, which is all Aa/.* toggle: the typed query cannot be seen and `.*` lies over ← (B-166, S4, repro in the
entry). Something has to give; which is a layout choice. Options: (a) below ~380 px drop the match count, then put
← → on the replace row; (b) give the bar a minimum width (~380 px) and let it cover the editor's left edge (before
B-165 it covered the side pane, whose controls went dead: worse); (c) two rows: query + toggles on one, count and
arrows on the next. Sublime's find panel spans the whole window, so it never meets this.
**Recommendation:** (a): the query text keeps ≥ 80 px, the count is the first to go (Enter still steps through the
matches), then ← → move to the replace row. Contrib `search_bar/state.ex` `widgets/1` only. Not drafted.

### Q-074 — After a CLICK on a project-search result, should the next key go to the opened file or stay in the query? (shift 20261018-013501, C-04)
Today the keyboard stays in the pane's QUERY (deliberate: `qlx_root_scene.ex:4036`, "browsing results is the
point"). So `qa key ctrl+shift+f; qa type word0244`, click the row BY MOUSE (the file opens at {2, 2431}), `qa type
Z` → the query reads `word0244Z`, "no matches", every result row gone (`qa/.runtime/scratch/fk1.png`); the file is
untouched. Someone who clicks a result to fix it types into the search instead and loses the list. Sublime: a
result opened from Find Results focuses the FILE. VS Code: focus stays on the RESULTS LIST (keys there navigate,
they never edit the query); only Enter / double-click moves it to the editor.
**Recommendation:** a row CLICK hands the keyboard to the document (Sublime), the caret already sits on the match;
‹ › (and F4 / Shift+F4 if Q-014 adds them) keep it in the pane, since those are the walking gestures. A click on the
query field takes it back. One clause in `open_preview_at/3` (grant the document the keyboard when the visit came
from a row click); the spex: click a row, type, assert the file changed at the match and the query did not. Not
done: it reverses a stated design. Severity if a bug: S3.

### Q-075 — Should a file's × in the project pane wipe the skip marks on every OTHER file? (shift 20261018-020501, B-271)
Today the × on a file header takes the file out of SCOPE (`qlx_root_scene.ex:3003` → `toggle_scope/1`, deliberately so
since "Replace review", b011b72; the store's own `dismiss_file/1`, which only hides it, is now unused). A scope change
re-runs the search, and `restart_search/2` (`project_search_store.ex:~432`) clears `dismissed` ("judgements about a
particular result set"). So: skip 2 matches in `b.txt`, then × `a.txt` → `b.txt`'s skips are gone, and Replace All
(whose prompt says "Skipped occurrences are left unchanged") writes the 2 matches you skipped; unopened files have no
undo. The same happens when a folder is unticked in the scope tree. VS Code: dismissing a file keeps every other
dismissal.
**Recommendation:** a scope change keeps the skip marks of the files still in scope (the query and options are the
same, so their matches are the same); only a query, option or root change starts over, as the comment intends. A
few lines in the store's `:toggle_scope` clause (carry `dismissed` minus the paths under the toggled one through the
restart) + a store unit test + a spex (skip one in `b`, × `a`, Replace All, `b`'s skipped line untouched on disk).
Severity if a bug: S2 (B-271).

### Q-076 — Save As picker: what should Up / Down do? (shift 20261018-041501, B-281, code read)
In save mode Up / Down move the list's highlight (contrib `file_picker/reducer.ex:20-24`, `State.select_next/prev`)
and nothing else uses it: Enter saves under the name in the File name box (`:26-32`), so highlighting a FILE and
pressing Enter does not save onto it, and highlighting a FOLDER and pressing Enter does not enter it (it saves the
typed name in the current folder). The highlight looks like a choice and is not one. Native save dialogs (Sublime uses
them) keep the keyboard in the name box: Up / Down there do nothing or move through autocompletions; a file in the
list is chosen by clicking it, which copies its name into the box.
**Recommendation:** make the keys the keyboard twin of Q-017's click: in save mode, Up / Down move the highlight AND
put a FILE's name in the File name box (stem selected, as Q-003); a FOLDER highlighted leaves the box alone, and
Enter then enters that folder (as in the Open picker) instead of saving. If Q-017 is declined, the simpler honest
option is that Up / Down do nothing in save mode (no highlight to misread). ~2 files in contrib (reducer + state) and a
spex; spex 09's "Arrow keys navigate the file list" (B-281) then asserts the name box.

### Q-077 — File tree ids: stop minting an atom per path? (shift 20261018-063501, B-293 follow-up, code read)
B-293 is fixed (a path past 255 characters no longer crashes the tree), but every path the tree ever shows still
mints 4-5 atoms (`row_`, `item_bg_`, `item_label_`, `item_text_`, and `chevron_` for folders), and atoms are never
freed. The VM dies outright at 1,048,576 atoms, so a long session that opens ~200,000 distinct tree rows (a big
monorepo's `node_modules`, several checkouts) would take the whole editor down. Not reproduced: it is latent.
**Recommendation:** graph ids become tuples (`{:row, path}`, `{:item_bg, path}`, `{:item_label, path}`, like the tree's
existing `{:row_click, path}`), and the two semantic ids become strings (`"item_text_" <> path`): the probes and
`Probes.click_element/1` already resolve strings first, so the ~40 spex that click by `"item_text_#{path}"` keep
working. What changes: 18 spex check `:"item_text_#{path}" in SemanticProbe.ids(..).index` (they would compare
strings), spex 27 and 33 read `row_`/`item_bg_` atoms, and contrib's `side_nav_keyboard_focus_test.exs`. That is ~22
files, over the loop's 6-file limit, so it needs your go-ahead (or a PR of its own on main). Leave as is if the leak
is not worth the churn.

### Q-078 — The full spex run no longer fits in a shift (shift 20261018-075501)
Full run 108 took 2,643 s (44 min) and the suite has grown since; a shift is 40 min. Run 132 was started mid-shift in
the background, the shift then timed out (cron exit 124, `qa down`), and the run died at 07:25 with ~95 % done (3 red
seen: 226 = B-296 + a spex toggle bug, now fixed; 41 "Skipped…" = B-289; 60_demo, known flaky). **Recommendation:** the
loop splits the full run into two halves on consecutive shifts (`qa spex` with the first/second half of the sorted
file list, ~22 min each), unless you would rather give a full-run shift a 60-minute budget in cron. Until you answer,
shifts do the halves.

### Q-079 — PageDown / PageUp: page the VIEW with the caret, or only drag the caret to the edge? (shift 20261018-102501, B-308)
Today PageDown moves the caret one page (48 rows at 1200 px) and scrolls only as far as needed to show it: from
Ctrl+Home the caret lands on row 49 at the bottom edge and the view moves ~1.5 rows, so the reader sees nearly the
same page (`qa/.runtime/shots/20261018-103844-pgdn_from_top.png`); only the second PageDown shows new text. PageUp
from Ctrl+End is the mirror (caret to the top edge, view barely moves). Sublime Text, VS Code and OS text views scroll
the view by a page AND move the caret by the same amount, so the caret keeps its row on screen and every press shows a
new page (clamped at the ends, where the caret then goes to the first / last line).
**Recommendation:** page the view with the caret (keep the caret's screen row), as Sublime. The page size already
lives in TextField since B-204 (display rows, folds and wrap aware); the change is to set the scroll offset by the
same page instead of `ensure_cursor_visible`, in contrib TextField (~2 files + a unit test + a spex on the drawn
rows). Not done: it changes how a core key behaves.

### Q-080 — Ctrl+W held down: close one tab, or one per key repeat? (shift 20261018-125501, from B-317)
Quillex's Ctrl+W acts on the PRESS only: a held Ctrl+W closes one tab, and the key repeats are ignored. Sublime
Text (and VS Code, gedit) close one tab per repeat, so holding Ctrl+W walks through the tabs, stopping at an
unsaved one to ask. Taps are a separate matter: since B-317 a tap that arrives before the first close has reached
the tab bar (a few ms) is dropped instead of crashing; no person types that fast, so only a held key would notice.
**Recommendation:** keep one tab per press (today's behaviour): a held Ctrl+W that empties the window is easy to
do by accident, and the tab menu's Close All / Close Other Tabs cover the bulk case. If you would rather match
Sublime, the root's Ctrl+W clause takes action 2 as well (one line), plus a spex holding it over three tabs.

### Q-081 — A clean file deleted and then recreated by another program: reload it, or keep the old text as unsaved edits? (shift 20261018-164501, from B-332)
Today (since B-253) a buffer whose file was deleted keeps its text as the only copy, and when ANY file then appears
at that path, the old text becomes unsaved edits against it: the tab gets `*` and `!`, the status says "notes.txt
changed on disk; unsaved edits preserved". That protects text the user typed. But it also fires on a buffer the
user never touched, whenever another program regenerates a file by delete + create (a code generator, a formatter,
`git checkout`, a build step) and the 500 ms poll lands in the gap: `qa reset`, open notes.txt clean, delete it,
1.2 s later write `regenerated` → the buffer still shows the OLD text, dirty, and claims "unsaved edits" there are
none of. The close prompt's default (Enter) is Save, so the stale text then overwrites the regenerated file.
Sublime reloads a file that reappears when the view had no modifications of its own.
**Recommendation:** when the file reappears and the buffer had NO edits since its last load/save, reload it as
ONE undoable step (the Q-005 model: status "notes.txt was replaced on disk; Ctrl+Z restores the old text"), so the
buffer is clean and matches the disk, and the old text is still one Ctrl+Z away. Keep B-253's behaviour exactly as
it is for a buffer with edits of its own. Minimum if you prefer today's rule: change the wording to "notes.txt
was replaced on disk; the old text is kept as unsaved edits" (B-332's S3 part).

### Q-082 — Regex replace: should `\n` and `\t` in the replacement insert a line break and a tab? (shift 20261018-170501, C-04/C-10 NOT-yet "`\n` in a replacement")
With Regex on, a replacement is a template since Q-009 (`$1`, `\1`, `$0`, `$$`), but a backslash before a LETTER is
written literally: `qa reset`, `qa type 'a,b,c'`, Ctrl+H, click `.*` (1795,66), query `,`, Tab, `qa type '\n'`,
Ctrl+Alt+Enter → `qa buf` = `"a\\nb\\nc"` (one line, literal backslash-n; Ctrl+Z restores, no errors). The project pane
uses the same `Search.replacer/4`: by MOUSE (Edit ▸ Replace in Project, `.*`, query `zq1,`, replacement `A\nB`, All +
confirm) a CRLF file `zq1,zq2⏎end⏎` became `A\nBzq2^M$` on disk (`qa disk`: literal backslash-n, CRLF kept). Sublime (regex on) turns
`\n` into a line break and `\t` into a tab in the replacement, and `\\` into one backslash; VS Code does the same.
Today the only way to replace with a line break is to PASTE one into the field (B-272 made that work). Not a bug by
Q-009's answer (whose `\n` meant backslash-DIGIT), and it adds behaviour, so not done.
**Recommendation:** with Regex on only, expand `\n` → line break, `\t` → tab and `\\` → `\` (so `\\1` is a literal
`\1`, a change from today, where it is `\` + group 1); plain mode stays literal. Ready patch (3 lines, untested:
`render/3` clauses before the `$n`/`\n` digit clause): `qa/patches/Q-082-regex-replacement-escapes.DRAFT.diff`.
The line break then goes through `Search.splice_lines/2`, which already splits it into lines (B-272), so a CRLF
file keeps CRLF on save. Wants a unit test per form in `test/buffers/search_test.exs` and a step in spex 87.

### Q-083 — File names with a leading or trailing space: tree rename TRIMS them, Save As keeps them. Which way? (shift 20261018-172501, C-05 pass 2, B-336)
Tree rename (`NavigatorOps.rename/2`) trims what is typed: ` lead space.txt` + `x` at the end → `lead space.txtx`
(the leading space the user did not touch is dropped; B-336 stopped the same trim firing on an UNCHANGED name).
Save As writes the typed name verbatim: ` sp.txt ` (both spaces) on disk. Both by mouse/keys on :78, no errors.
Linux allows both; Sublime's rename and save dialogs keep the name as typed. A trailing space is almost always an
accident, a leading one occasionally deliberate (sorts first).
**Options:** (a) both keep the name verbatim (Sublime); (b) both trim; (c) leave as is.
**Recommendation:** (a) for an edited rename: trim nothing, but refuse a name that is ALL spaces (today: silently
cancelled). One line in `navigator_ops.ex:24` (`name = new_name` + `validate_name` rejecting `String.trim(name) == ""`),
a unit test, and spex 250 extended with an edit. Not done: it changes how files are named on disk.

### Q-084 — The Ctrl+O picker and the Ctrl+P popup draw names in Roboto: switch them to IBM Plex Mono? (shift 20261018-182501, B-338 / B-341)
B-338 and B-341 draw a control character in a file name as its Control Picture (`␊`, `␉`) on one line. The tree,
tabs and project pane draw in IBM Plex Mono, which has those glyphs; the Ctrl+O picker (contrib `file_picker/renderer.ex`,
no `font:` on any text) and the Ctrl+P popup draw in Scenic's default Roboto, which has none (checked with
`qa/.runtime/tools/cmap.py`: Roboto has `·` and `¶`, no `␊ ␉ ↵ ⏎ →`), so there the picture is a missing-glyph box.
Names stay on one line either way; only the glyph differs.
Also (shift 20261018-192501, B-346): a DECOMPOSED name (`e` + U+0301) is drawn `e▯` in the Ctrl+P popup (Roboto, no
combining acute in Scenic's unshaped text); check (a) would draw it whole before deciding.
**Options:** (a) pass `:ibm_plex_mono` to the picker's and the popup's name texts (the picker already takes a `font`
option, used today only by its Save As name box): the names change typeface, the buttons stay Roboto; (b) a Roboto
fallback in `DisplayText` (`·` for any control character): no look change, but `\n` and `\t` look the same;
(c) leave the box.
**Recommendation:** (a), names only: every other list of file names in Quillex is in Plex Mono, so the picker
and popup are the odd ones out today. Not done: it changes how two dialogs look.

### Q-085 — What should a pasted line break become in a one-line field? (shift 20261018-192501, B-345)
Today each one-line field does its own thing with a paste of `pa⏎ste`: the Save As name box, the find bar and the
project search query KEEP the newline (since B-345 drawn `pa␊ste` on one line; Save As then writes a file named
`pa⏎ste`, and the find bar's query matches nothing, as the buffer search is per line); Ctrl+P keeps only the FIRST line
(`pa`); Go to Line refuses with "Paste failed: the clipboard does not hold a line number"; the tree's rename box turns
it into a SPACE (`pa ste`); the REPLACE field keeps it and Replace All inserts a line break (B-272, spex 217:
that one is meant). Browsers strip line breaks from a one-line `<input>`; Sublime's find panel keeps them and
finds across lines.
**Options:** (a) one rule for every field: each line break becomes a space (the rename box's rule; nothing hidden,
nothing lost); (b) by purpose: NAME fields (Save As, rename) take a space, SEARCH fields keep the newline, Ctrl+P keeps
the first line, Go to Line as now; (c) leave as is (all now drawn on one line).
**Recommendation:** (b) for names: a newline in a new file name is almost never meant, so Save As should do what rename
already does (one contrib change, in the picker's name box; `TextField` could take a `paste_newline: :space` option).
Search fields: keep the newline, and a multi-line find is a separate feature (Sublime has it; not asked for).

### Q-086 — Ctrl+P and Go to Line: should Shift+arrows select and a click place the caret? (shift 20261018-210501, B-348)
Since B-348 both boxes have a drawn caret that Left/Right/Home/End (and Ctrl+Left/Right) move, and Delete /
Backspace / typing act at it. Two text-field habits still do nothing there (checked on :78): Shift+Left / Shift+Home
select nothing (Ctrl+P `abcdef`, Shift+Left ×2, `X` → `abcdefX`); a click inside the field leaves the caret where it was
(a click on the `a`, then `Y` → `abcdefXY`). Sublime's Goto Anything and Goto Line do both, as does every contrib
TextField in Quillex (find bar, Save As name, rename). Ctrl+A already selects all (B-334).
**Options:** (a) add both: a partial selection (an anchor beside the caret, drawn as B-334's band over part of the
text; Shift+arrows/Home/End extend it, typing replaces it) and a click hit-test on the field (the grapheme nearest the
pointer); (b) Shift+arrows only (keyboard users; no hit-test); (c) leave as is: these are throwaway queries a few
characters long, and the root draws them precisely because a full field was judged "more machinery than the
interaction deserves" (`qlx_root_scene_state.ex`).
**Recommendation:** (b) now: `QueryEdit` gains an anchor and stays pure and unit-tested (~2 files + spex 261 scenario);
(a)'s click later if it is ever missed. Not built: it adds behaviour.

### Q-087 — The loop's own `qa/.runtime` (373 MB, 4,325 files) is searched by every project-search spex: may the loop prune it? (shift 20261018-214501)
Full-run half 1 (shift 214501): spex 136's setup timed out on "searching…" for `needle`; the results it had drawn came
from `qa/.runtime/scratch/b177/contrib/…` copies and multi-MB spex logs. The spex search the whole sandboxed worktree,
and `qa/.gitignore`'s `.runtime/` is not read because project search honours only the ROOT's .gitignore (B-012, Q-052).
The pile only grows: screenshots 42 MB, ~150 spex logs, old scratch trees. A shift may not delete what it did not create.
**Options:** (a) answer Q-052 (nested .gitignore honoured): fixes this AND the product bug; (b) let `qa reset`/a new
`qa prune` delete `qa/.runtime` shots, logs and scratch older than 2 days; (c) both.
**Recommendation:** (c). (a) is the real fix; (b) keeps the loop's disk use bounded either way.

### Q-088 — B-352's last third: give TextField's display cache an index (a tuple), or stop at the partial fix? (shift 20261018-232501, B-352)
A drag held past the top of a 100,000-line file now scrolls 53 lines in 2 s (was 23; a 2,000-line file: 79). The
partial fix (contrib, 3 files) is checkpointed and spex 119 holds it at ≥ ½ of the short file. Measured this shift on the
live state: a selection-only render still costs ~24 ms at 100k lines vs 2.9 ms at 2k, and NO single pass is the cause:
about six whole-document list walks of 1-5 ms each (`source_to_display_cursor` ×2-3: `find_index` + two `Enum.drop` +
`Enum.at`; `collect_runs` from row 1 per pass; `length(display_lines)` per pass; `Enum.at(wrap_lines, row)`). Turning
the brace pass off made no difference; an `Enum.at`-based "index path" (shift 225501) gained nothing, as it still walks.
**Options:** (a) the display cache also keeps `List.to_tuple` copies of `display_lines`, the mapping and `lines` plus
their lengths (built once per text/wrap change, which already walks everything), and the hot lookups use `elem/2`:
~2 files in contrib (`renderer.ex`, `state.ex`), no API change, every TextField render touched; (b) stop here: S4,
only 100k-line files feel it, and only when autoscrolling.
**Recommendation:** (a), as its own small PR after the partial one, with spex 119's bar raised back to ¾.

### Q-089 — Draw the selected NEWLINE: a one-space band at the end of each selected line, blank lines included? (shift 20261018-234501, B-205's leftover)
A selection running over several lines lights each line's TEXT only. A blank line inside it gets a deliberate **1 px**
sliver (contrib `renderer.ex` ≈1087), which reads as nothing: `hello.ex`, select `{2,18}..{8,18}` by Shift+click, and
lines 3 and 7 look unselected, so the band looks broken in three (`qa/.runtime/scratch/fold_undo.png`; the pixels at
the row's start are the plain background). A selection that STARTS at a line's end draws nothing at all on that line
(B-205 "NOT done", S4, "all multi-line selections would change look: ask first"). Sublime Text and VS Code draw the
selected newline as a block about one space wide after each selected line's text (a blank line shows just that block).
**Options:** (a) Sublime's look: in `render_selection_rectangles/4`, on the last display row of every source line with
`source < sel_end_line`, widen the band by one space cell (`State.string_width(state, " ")`) and draw it even when no
character is covered (a selection starting at the line end; a blank line: a space-wide block instead of 1 px). One
contrib file + a renderer unit test; every multi-line selection gains the end cell. (b) Keep today's look.
**Recommendation:** (a). Filed as a question because it changes how every multi-line selection looks.
Seen again shift 20261019-021501 from two more routes: `ab⏎⏎cd`, Ctrl+Home, Shift+Down ×2 looks exactly like `ab` alone selected (line 2's 1 px sliver is invisible even in a 3× crop, `qa/.runtime/scratch/sliver.png`); Shift+Right at the end of `ab` (only the line break selected) draws nothing at all, and the next key joins the lines. Still (a).

### Q-090 — A click on a fold's "… N lines" row: unfold it (Sublime, VS Code) or place the caret at the header's end (today)? (shift 20261019-000501, C-11 pass 2, mouse × folds)
Today a click anywhere on the summary row puts the caret at the end of the header line; a DOUBLE-click there selects the
header's last word (`do` in hello.ex's `def greet(...) do`), a word on the row ABOVE the pointer. Drag and Shift+click
from/onto the row are consistent with "the row = the header's end" (checked by mouse: drag from it down → `{4,42}..{9,3}`,
fold kept; Shift+click onto it from line 1 → `{1,7}..{4,42}`; drag up onto it from line 9 → the hidden line included,
summary lit). Sublime's fold marker and VS Code's inline `…` UNFOLD on a click.
**Options:** (a) a single click on the summary row unfolds that fold (caret at the header's end, as today); drags and
Shift+clicks keep today's mapping; (b) leave as is (the gutter triangle and Ctrl+Alt+[ unfold).
**Recommendation:** (a): the row looks like a control and the gutter triangle is small; one clause in the contrib
reducer's single-click branch (the display row is a summary row → `{:toggle_fold, header}` as the gutter click does).
Not done: it changes what a click does.

### Q-091 — F3 from a caret the user put on a match's START: find that match (Sublime) or step past it (today)? (shift 20261019-005501, code read during a full run; C-04/C-10 pass 2)
With the find bar's matches marked, click (or arrow) the caret to just before a match, say line 3's `a` of five
`xa` lines, counter still `1/5`. F3 (or Enter in the bar) goes to line 4 (`4/5`): line 3's match, the one the caret
is on, is skipped. `Search.next/1` (`lib/buffers/core/search.ex:79`) takes the first match strictly after the
caret, because after a Find Next the caret also sits on the match's start (Quillex moves the caret there and
selects nothing). Sublime and VS Code find the match AT the caret (Sublime selects it; typing then replaces it).
Not reproduced by hand yet (the full run held the app): the repro is at the top of the patch below.
**Options:** (a) F3 makes a match current when the caret is on its start and it is NOT the match last visited
(the stored index tells them apart): the caret stays, the counter and current highlight move to it (`3/5`), a
second F3 goes on to line 4; (b) leave as is: the caret is already there, and with nothing selected a "find"
that does not move the caret could look like F3 did nothing.
**Recommendation:** (a): the counter and the current highlight then name the match under the caret, so
Replace (once B-134 lands) acts on what the user is looking at. A tab switch's `mark/3` is unchanged (its
current match already IS the one at the caret, so F3 steps past it, as its counter says). Ready patch +
unit test + spex 132 scenario: `qa/patches/Q-091-f3-from-caret-on-match.DRAFT.diff`. Not done: it changes what
F3 does.
**Reproduced by hand (shift 20261019-013501, :78):** five `xa` lines, Ctrl+F `a` (`1/5`). KEYBOARD: click end of
line 3 + Left → `{3,2}`, F3 → `{4,2}`, `4/5` (shot `20261019-013538-q091b`: line 4's `a` is the current one, line 3's
skipped). MOUSE: Ctrl+Home, click (73,99) just left of line 3's `a` → `{3,2}`, F3 → `{4,2}`; click (74,75) → `{2,2}`,
the bar's → button (1926,66) → `{3,2}`: line 2's match skipped by the button too. No errors logged.

### Q-092 — Find bar open + a project-search result clicked: whose query marks the result? (shift 20261019-005501, code read; seen by hand shift 20261019-003501)
With the find bar open on `foo`, run project search for `needle` and click a result. The file opens with the caret on
the clicked `needle` (ok), but the highlights and the bar's counter are `foo`'s: `open_preview_at`
(`qlx_root_scene.ex:4418`) marks the pane's query, "so you need not find by eye the thing you just clicked on", and
the tab switch that follows re-marks the bar's query (B-357/B-358's `:mark_search`, `qlx_root_scene.ex:1596`), so the
clicked match is not highlighted at all. Today's rule is consistent ("the bar searches the document under it") but
hides the most recent search.
**Options:** (a) while the bar is open, a result click also puts the pane's query and its Aa / .* into the bar (the
box then reads `needle`): bar, counter and highlights agree, and the clicked match is the current one; (b) the pane's
marks win and the bar closes; (c) leave as is.
**Recommendation:** (a): the user's latest search is the one shown, and F3 then walks the result file's `needle`s as
Sublime's Find Results do. Small root-scene change (set the bar's query before the switch's `:mark_search`), one spex.
Not done: it changes what the bar shows.

### Q-094 — UTF-8 BOM files: keep the BOM out of the text, and write it back on save? (shift 20261019-034501, B-371, S2)
A file starting `EF BB BF` opens with U+FEFF as the first character of line 1 and the caret before it, so typing straight
after opening (or after Ctrl+Home/Home) writes the text AHEAD of the BOM: the saved file starts `X` + BOM + `hello`, loses
its BOM and carries an invisible U+FEFF mid-line (B-371). Sublime treats the BOM as part of the encoding ("UTF-8 with
BOM"): it is never in the text, and a save writes it back.

**Recommendation:** the same shape as Q-004's line endings: `TextFile.split/1` strips a leading BOM and reports it beside
the ending (e.g. `{lines, ending, bom?}`, or an `encoding: :utf8_bom` field next to `line_ending` in the buffer state and
snapshot), and `join` puts `EF BB BF` back on save; Save As keeps it; a BOM anywhere else stays text. The caret then opens
at the first real character and Home/Ctrl+Home cannot get in front of it. It touches the file read/write path, buffer
state and snapshot (likely more than 6 files), so it waits for you. Alternative (smaller, but a hack): keep the U+FEFF in
the text and make column 1 of line 1 unreachable for the caret; not recommended.

### Q-093 — Keyboard-only gaps around opening and closing tabs: type-ahead in the Open picker, and Ctrl+Shift+T to reopen a closed tab? (shift 20261019-015501, C-12 pass 2 keyboard-only)
Driven on :78. (1) Ctrl+O, type `readonly`, Enter: the letters go nowhere and Enter enters the first row (`code/`). The
Open picker reads only Up/Down/Home/End/PgUp/PgDn/Enter/Backspace/Esc (contrib `file_picker/reducer.ex:74-120`, no
`:codepoint` clause in open mode), so reaching `readonly.txt` at the root takes 19 Downs. The GTK chooser Sublime uses on
Linux jumps to the first name starting with what you type (and `/` or `~` opens a path box). Ctrl+P covers files inside
the project, so this matters for files outside it. (2) Ctrl+Shift+T does nothing: no way to bring back a tab closed by
mistake (Sublime, VS Code and browsers all reopen the last closed file with Ctrl+Shift+T).
**Options:** (a) both; (b) only (1), type-ahead: a letter moves the highlight to the next entry whose name starts with
the letters typed in the last ~1 s, case-insensitive, no filtering; (c) neither (Ctrl+P is the keyboard route).
**Recommendation:** (b) now, as contrib-only: one `:codepoint` clause in open mode plus a buffer-and-timestamp in
`State`, a unit test and a spex (Ctrl+O, type `rea`, Enter opens `readme`/`readonly`). (2) is a new feature (a closed-tab
stack in the root, reopen at the old index): ask first. Not done: both add behaviour.

## Resolved

### Q-003 — Save As: select the prefilled name? (shift 20261015-023501, B-005)
B-005 put the caret after the prefilled name (it was before it). Typing a
new name still appends to `untitled-2` unless you Ctrl+A first. Sublime and
GTK select the stem (`notes` of `notes.txt`), so typing replaces the name and
keeps the extension.
**Recommendation:** select the stem. Untitled names have no extension, so
TextField's existing `initial_selection: :all` covers them today (a
one-line change in `file_picker/renderer.ex`); the stem of `notes.txt` needs
a range form of `initial_selection` (a TextField API addition), so not done.

ANSWER (user, 2026-10-15): select the stem, as recommended (`notes` of `notes.txt`; all of an extensionless name). The range form of TextField's `initial_selection` is authorised (a contrib API addition: keep it backward compatible).
→ acted on, shift 20261015-202501: B-005 (stem selected via a backward-compatible `{anchor, head}` form of TextField `initial_selection`; spex 09, unit test). Checkpoints contrib a2b1064 + quillex 87836b1.

### Q-006 — Save As onto an existing file: ask "Replace?" first? (shift 20261015-033501, B-021)
Save As with the name of a file that exists (`notes.txt`) overwrites it at
once, with no prompt and no message (B-021, S1: one wrong name destroys a
file). Sublime, GTK and every OS save dialog ask "already exists. Replace
it?". Adding the prompt is new UI, so it's your call.
**Recommendation:** ask, with the existing ConfirmDialog: "notes.txt already
exists. Replace it?" with **Replace** and **Cancel**, Cancel the default and
Escape = Cancel; Cancel returns to the picker with the name kept. No prompt
when the target is the buffer's own file (plain re-save). If a target is
open in another tab, keep today's `:path_already_open` refusal but say so
(that is B-020's silent-failure path).

ANSWER (user, 2026-10-15): ask, as recommended: "<name> already exists. Replace it?" with Replace / Cancel, Cancel the default, Esc = Cancel, Cancel returns to the picker with the name kept; no prompt when the target is the buffer's own file. Unblocks B-021.
→ acted on, shift 20261015-195501: B-021 fixed (spex 82). "Cancel the default" (Enter) lands with Q-002's ConfirmDialog default-button work; today Enter on the prompt does nothing.
→ shift 20261015-202501: Enter = Cancel now done too (B-013's ConfirmDialog default; spex 82). Fully resolved.

### Q-002 — Which keys may answer a confirm dialog? (shift 20261015-023501, B-009)
Every ConfirmDialog takes a bare `d` as its `:discard` button and `s` (with
any modifiers, so also Ctrl+S) as `:save`. Quillex wires `:discard` to Quit
Without Saving, Close Without Saving, Delete (file tree), project **Replace
All**, and Save as Default. No dialog shows that a key does anything. Enter
does nothing in any of them (the moduledoc claims Enter saves), and there is
no Tab focus, so from the keyboard the letter is the only way to say yes.
B-009 (fixed) stopped Ctrl/Shift/Alt/Meta+D from answering; a bare `d` still
deletes files or runs Replace All.
Sublime (GTK on Linux): Enter takes the default button (Save on the close
prompt), Escape cancels, Tab moves a visible focus ring, Alt+underlined
letter is a mnemonic; a bare letter does nothing.
**Recommendation:** (1) keep bare `s`/`d` only on the single-file
Save/Discard/Cancel prompt, and draw the hint (underline or "(S)"/"(D)");
(2) the Delete, Replace All, batch-close and quit dialogs get no letter key:
Escape = Cancel, Enter = Cancel until Tab focus exists (Enter must not
confirm a delete); (3) Enter = Save on the single-file prompt, as the
moduledoc already claims. (1)–(3) need a per-button `key:` option in
ConfirmDialog (contrib API) and new spex, so not done.
**Update (same shift): B-013, S1.** `Ctrl+W` then typing `dog` discards the
unsaved buffer and types "og" into the next tab. So a bare letter is not
safe even on the single-file prompt. Revised recommendation: no letter
keys at all until there is a visible focus ring; Escape cancels, mouse
answers. Patch in B-013 (one clause removed, five spex lines changed).

ANSWER (user, 2026-10-15, interactive session): Enter takes the SAFE default, Esc cancels, no bare letter answers any dialog (the GTK/Sublime model, not the loop's "Esc only"). Safe default per dialog: Save on the single-file close prompt; Cancel on Delete, Replace All, Quit, the batch close prompts and Save as Default. That needs a per-button default option in contrib's ConfirmDialog; draw the default button so it's visible. This unblocks B-013 (it goes away with the letters).
→ acted on, shift 20261015-202501: B-013 fixed (contrib ConfirmDialog `:default` + Enter, letters removed; Quillex sets Save on the single-file prompt, Cancel on the other six). Checkpoints contrib 7f447d9, quillex 45ce94e + 75a1951. Tab focus between buttons not done.

### Q-011 — Tree rename: when you click away mid-rename, commit the new name or cancel it? (shift 20261015-080501, B-036)
B-036 (fixed) stopped the rename box keeping the keyboard after a click
elsewhere. Clicking away now **cancels** the rename, as Esc does, so
nothing on disk changes unless you press Enter. VS Code, Nautilus, Finder
and Windows Explorer instead **commit** on blur (keep the typed name if it
is valid). Sublime renames through a separate input panel, so it gives no
guidance.
**Recommendation:** keep cancel. It never writes a name the user didn't
confirm, and Esc/Enter stay the only two outcomes. Commit-on-blur would be
a one-clause change in contrib `side_nav.ex` (`handle_put(:blur)` during a
rename sends `{:sidebar, :rename_requested, id, value}` first, as the
Enter clause does), if you prefer the file-manager convention.

ANSWER (user, 2026-10-15): keep cancel (today's behaviour since B-036). Nothing more to do; move it to Resolved.
→ resolved, shift 20261015-195501: nothing to change (B-036's cancel-on-blur stays).
