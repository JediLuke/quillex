# Charters: the coverage map

Each charter takes one or two shifts of hands-on exploration with `qa`.
Core charters are numbered in the order to work them, riskiest first. Each
cites sections of `qa/INVENTORY.md`: `§n` for the app (§11 is its ranked
suspicion list) and `§Tn` for text editing (§T10 is its ranked list). All of
it is **unverified** until you reproduce it.

**Status:** `todo` · `active` (shift id) · `explored` (bugs filed; open work
remains) · `done` (explored; nothing open at S1–S3) · `pass2`.

When you finish a charter, set its status and the shift id, list the bugs it
produced, and note what you did **not** get to. A charter isn't done because
the checklist is ticked; the list is a starting point. Follow what you see.

**Focus (the user's direction, 2026-10-15; PROMPT §2):** the four core areas
are typing and editing, open/save/tabs, the file tree, and search. Work
C-01 to C-15 in order, then pass 2 over them, before any of C-16 to C-20.
**Keyboard and mouse count equally:** exercise each gesture by both routes,
and by the menu where there is one. **Oracle:** Sublime Text, loosely; a
genuine judgement call is a question for the user, not a bug. **S1
suspicions first:** each charter lists the ranked suspicions it covers;
check those before anything else in it.

## Pass 1: the core, riskiest first

### C-01 · Unsaved changes: every way to close a dirty buffer (§4, §9; §11 #1, #2, #6)
Status: explored (shift 20261015-013501). **Pass 2, shift 20261017-131501 (MOUSE-first: tab ×, prompt buttons, tab
menu, File menu, Open picker; keys for typing + Ctrl+W/Ctrl+Shift+S):** ok by mouse: Discard on the ONLY dirty tab
(a fresh empty untitled replaces it, keys live); prompt Save on untitled → picker → Cancel (buffer stays dirty and
open, keys live); tab menu ▸ Close All over 3 dirty tabs → Save on untitled → picker Cancel stops the batch, all 3
kept; the dirty file's FOLDER deleted on disk, tab × → Save → "Save failed: no such file or directory", tab + edits
kept (no data loss); File icon click under the prompt opens nothing. Found **B-217** (S4, FIXED: a long name ran out
of the close prompt; spex 182), **B-218** (S4, FIXED: the picker's row band was a fixed 600 px; spex 183), **Q-058**
(a name ≥ ~17 chars hides the tab's dirty `*`: the tab is capped at 200 px). C-10 leftover replayed → **B-216** (S3,
FIXED: one Esc on Save As also closed the find bar; spex 181) + **Q-059** (who gets the keyboard after that Esc).
Hover tooltip over the prompt's scrim → **B-219** (S4, open). NOT yet (pass 2): the
quit prompt with MANY dirty buffers (height, INVENTORY §Quit) and quitting at all (Q-037: no route on :78);
persistence across `qa restart` (nothing is restored today: check what Sublime-like users expect → question?);
a CJK name in the prompt draws boxes (Q-051). Bugs: B-002 (S1, fixed), B-003
(S3, fixed), B-004 (S1, fixed), B-005 (S3, fixed 023501; Q-003), B-007, B-008 (save wording fixed shift 20261016-192502; rename wording open); Q-001.
Shift 20261016-143501: B-007 code read + a reverted fix (break-test did not break); see the entry.
Shift 20261016-010501: Q-001 slice 1 done as B-064 (close prompt Save on an
untitled buffer closes it after Save As; picker Cancel keeps it, spex 100;
mouse + keyboard). Q-001 slice 2 (per-file batch prompts: quit, Close
Others / to the Right / All) NOT started. Found on the way: B-065 (S2,
fixed: every picker click arrived twice, spex 101), Q-017.
Shift 20261016-072501: Q-001 slice 2 DRAFTED as two patches in
`qa/patches/` (2a tab menu per file + spex 69 rewrite; 2b quit per file
on top of 2a + spex 26 assertion; 2b still needs its own spex). Q-035.
Shift 20261016-103501: slice 2a APPLIED + verified (spex 69: 5 batch
scenarios incl. an untitled tab saved mid-batch, break-tested; 113, 16;
checkpoints 100fedb, dfd3a52). By mouse: Close All over untitled +
main.py + untitled-2 (Save → Save As → batch resumes), Close Others with a
read-only file (Save fails → batch stops, `Save failed: :eacces`), Esc.
Keyboard: no Tab focus in the prompt, so only Enter (= Cancel) and Esc
(Q-035 note). Found B-097 (S3, FIXED c794351: prompt button clicks went
through to the document), Q-036 (bring the asked-about tab forward),
Q-037 (how a spex may drive Quit; slice 2b waits on it).
Done: tab × on an inactive dirty tab + mouse Save; File → Close Buffer + `s`
on read-only; Ctrl+W + Save on untitled (picker, buffer kept); Close Other
Tabs over a deleted-on-disk tab; Cancel/Escape on the batch prompt.
NOT yet: quitting with dirty buffers (no WM on :78 to send a native close;
find a legitimate route first), Close Tabs to the Right / Close All with a
dirty untitled buffer, the Save As picker then Cancel (does the buffer stay
dirty and open?), Discard on the only tab (§4 S3), keyboard-only route
through every prompt (Tab between buttons? Enter?).
- Close a dirty tab by its × while **another** tab is active, then pick Save
  in the prompt. Which buffer was saved, which was closed? (`qa buffers`,
  `qa disk`.)
- The prompt's Save on an untitled buffer (does it vanish while the Save As
  picker opens?), and on `readonly.txt` (does a failed save still close it?).
- Every close route with unsaved work: tab ×, Ctrl+W, File menu, tab context
  menu (Close Others / to the Right / All), quitting the app. Clean buffers
  whose file was deleted on disk count as unsaved.
- Cancel and Escape at each prompt; is the buffer exactly as it was?

### C-02 · Confirm dialogs and modal keys (§2 "Modal prompts"; §11 #5)
Status: explored (shift 20261015-023501); Q-002 applied (shift
20261015-202501). Bugs: B-009 (S2, fixed: Ctrl/
Shift/Alt/Meta+D no longer answer), B-013 (S1, fixed 202501: no letter
answers any dialog; Enter = the dialog's safe default, drawn with a ring:
Save on the close prompt, Cancel on the other six), B-010 (S3, Delete dialog doesn't
name the file), B-011 (S2, fixed: Replace in Project hid its field); Q-002.
Done: Ctrl+D/Shift+D on the close prompt and the tree Delete dialog;
type-ahead after Ctrl+W; Enter in the replacement field (opens the "Replace
N occurrences across M files?" confirm, writes nothing; Escape cancels).
NOT yet: Space on each dialog (code: ignored); Tab focus between buttons
(none; GTK has it: would need a movable ring); Enter by hand on the quit,
batch-close, Replace All and Save as Default prompts (code + unit test say
Cancel; only close, Delete and Replace? were driven); mouse route for every
button of the batch prompts; the ring on a light theme.
- Does a bare letter (`d`, `y`, `n`, Enter, Space) trigger a destructive choice
  (Delete, Replace All, Quit Without Saving, Close Without Saving)? Type it
  as part of normal text right before a dialog opens, too.
- Enter in the project pane's replacement field: does it open Replace All?
- Focus: what does each dialog's default button do, and can Escape always
  back out? Mouse route for every button.
**Pass 2, shift 20261017-133501 (MOUSE-first + the keyboard NOT-yets):** batch prompt opened by MOUSE (tab menu ▸
Close Other Tabs over 3 dirty files): Save / Discard / Cancel each clicked: saved, discarded, Cancel stops the batch;
no click-through, keys to the document after. Close All by mouse: the clean tab closes at once, the dirty one asks.
Space: ignored on the close, batch, tree Delete and project Replace All prompts. Enter by hand: Save on the close
prompt (written, closed); Cancel on the batch (stops it), Delete (file kept) and Replace All (disk unchanged, keys
back to the query) prompts. → **Q-060** (no keyboard route to Discard / Delete / Replace All / batch Save at all:
add Tab / arrows to ConfirmDialog as GTK does). Under the prompts the menubar tooltip + tab × hover leaked →
**B-219** FIXED (spex 184). NOT yet: Enter on Save as Default (Settings, peripheral) and the quit prompt (no quit
route on :78, Q-037); the ring on a light theme (peripheral).

Shift 20261017-234501 (full run 106 triage, code read): **B-262** (S3): B-216's "one Esc closes one layer" holds only
when the SearchBar's `search_close` reaches the root before the FilePicker's `:cancelled` (two processes, one Esc).
Spex 181 red once in run 106. NOT yet: the same two-cast race for other modals over the bar (Ctrl+O picker, Go to
Line, confirm dialogs): which of them also cast on Esc?

Shift 20261018-003501 (bug fix): **B-262 FIXED** (reproduced 2/20 by hand; the bar now leaves Esc alone while the root
marks Save As over it; spex 181 +20 rounds by keyboard AND the File menu by mouse). Answer to the NOT-yet above: the
Ctrl+O picker, Go to Line and the confirm dialogs CAPTURE `:key`, so the bar never hears their Esc; only Save As
(name box does not capture) raced. NOT yet: Esc with the Save As name box clicked by mouse (it refocuses on blur).

### C-03 · Save, Save As, reload: the disk round trip (§4, §8, §9; §T8; §11 #7, #10; [T1-S1], [T5-S5], [T5-S6])
Shift 20261017-192501 (pass 2, MOUSE): **B-232 FIXED** (spex 202; Verify ▸ Save by mouse + Ctrl+S both clear the stale
warning), **B-244 FIXED** (Save As onto a folder: "Save failed: that is a folder, not a file"; spex 201). Checked OK by
MOUSE: File ▸ Save keeps `code/script.sh` 755 (80 → 85 bytes); a file opened through `links/notes_link.txt` (`qa hostile`)
opens as `notes.txt` (the link resolved), File ▸ Save writes the target and leaves the link a link, and opening the real
`notes.txt` from the tree reuses the tab. NOT yet: Save As single click on a FILE row (Q-017); Save over a `!` (Q-031).
Status: explored. **Pass 2 MOUSE-only, shift 20261017-181501** (+ 20261017-183501, code read during full run
103: **B-232** draft ready, a successful save takes down a disk warning about its own buffer, both repros; Save keeps a
file's mode BY CODE: `TextFile.write/2` is `File.write/2`, truncate-in-place, no temp file + rename, so
`code/script.sh` stays 755: confirm once with `qa files` after a Save) (File menu Open / Save / Save As / Verify / Reload, picker
rows by double-click + wheel, prompt buttons, Edit ▸ Undo; keys only to type text): ok: trailing_whitespace + unicode +
CRLF (Save As a copy) round trips byte-exact; Save over readonly.txt → "Save failed: permission denied", stays dirty;
Save As it to a new name; dirty `!` buffer → Reload → Edit ▸ Undo → Save (writes the user's text, as asked); deleted on
disk → Verify / Reload say so, Save recreates the file; opening `links/notes_link.txt` opens notes.txt (write-through,
link kept); Save As onto a dangling link creates its target (POSIX write-through, tab named after the target: noted,
not filed); File ▸ Save on untitled → Save As; Replace? Cancel by mouse → picker with the name kept. Found **B-239**
(S4, FIXED 8375836: Replace? asked about a file open in another tab, then failed; spex 200), **B-240** (S4, FIXED c7420bf:
Replace? asked about a folder / FIFO; spex 201, spex 197 updated), **B-241** (S4, open: empty or `/` name = silent
no-op) + **Q-068**, **Q-067** (Verify / Reload wording on untitled), B-232 second repro (deleted file: "deleted from disk"
outlives the save; fixable without Q-031). NOT yet by mouse: Save of `code/script.sh` keeps mode 755?; Save As single
click on a FILE row (Q-017); "illegal operation on a directory" wording. (Earlier: 20261017-161501: Q-031 re-confirmed (Ctrl+S over a dirty `!` silently drops the other side's edit) + **B-232** (S4, open: the "unsaved edits preserved" status outlives the save; fix with Q-031). Shift 20261017-004501: **B-153** (S4, FIXED: watcher/Reload read errors in
words, spex 29); Reload from Disk on a chmod-0 file BY MOUSE replayed; the close prompt's Save
goes through `Buffer.save/1` (B-154-safe), lead closed; Ctrl+S in Go to Line / tree rename →
**Q-046**.) Shift 20261017-081501: **B-199** (S2, undo back to clean after an outside change kept the
stale text and Save clobbered the disk) replayed + FIXED, spex 29 (undo by MOUSE via Edit ▸ Undo).
**Q-046**.) (shifts 20261015-025501, -033501; pass-2 mouse touch 20261016-151501:
Save As picker by mouse then keyboard → B-117 S3 FIXED (a list click killed the keyboard,
spex 121); B-007 re-checked by hand, no longer reproduces, closed). NOT yet by mouse: Save As
single-click on a FILE row (Q-017 open). (Up / Project root / Home buttons + wheel-scroll `many/` then type a name
+ Save button, all by MOUSE: done 20261017-173501, all correct, saved `many/wheel` byte-exact.) Bugs: B-014 (S1, CRLF caret after
`\r`; FIXED 204501 per Q-004: line ending stripped on load, restored on save,
spex 83; B-044 S1 CRLF paste, fixed 204501), B-015 (S3, fixed: own save flagged as external
change), B-016 (S1, fixed: Reload loaded a binary file and crashed the GUI),
B-017 (S2, Reload discards edits, undo loses last key; FIXED 204501 per Q-005:
reload is one undo step, spex 84), B-018 (S2,
fixed: Ctrl+Shift+S did nothing), B-020 (S2, fixed 040501: failed Save As silent, keyboard lost), B-042 (S3, open 202501:
Save As on a clean empty untitled leaves the tab "untitled"), B-005 stem
selection (Q-003, fixed 202501), B-021
(S1, Save As overwrites an existing file unasked; Q-006 answered; fixed
shift 195501: "Replace it?" prompt, spex 82; Enter = Cancel waits on Q-002).
Shift 033501: both code suspicions below REPRODUCED (B-020, B-021).
Done: [T1-S1] does NOT reproduce (click into the Save As box, typing goes to
the box); Save As with a spaced unicode name; byte-exact round trip of
no_newline, mixed_endings, tabs (forced real writes); Open refuses
invalid_utf8.txt and binary.bin with a clear message; Reload with unsaved
edits (B-017); Reload after the file turned binary (B-016).
NOT yet: Save As into a missing directory (the picker box takes no paths:
maybe unreachable), onto a path open in another tab (:path_already_open;
should now say "Save failed" after B-020, unverified); trailing_whitespace / unicode round trip; external delete /
rename / replace-by-directory (clean and dirty), then undo-to-clean and save
(is the external edit overwritten?); [T5-S5] race (unreproduced, see B-015);
relative symlinks (`qa hostile`: by code every save is `File.write`, which writes THROUGH a link to its
target, as Sublime does; shift 20261017-092501, unreplayed).
Code suspicions to reproduce FIRST (read during the full spex run, not yet
seen on :78): (1) a failed Save As (missing dir → :enoent, readonly.txt →
:eacces, a path open in another tab → :path_already_open) is only
`Logger.warning`ed in `save_buffer_as` (`qlx_root_scene.ex:4189`): no status
for the user; does the picker close as if it worked? (2) no overwrite check
anywhere (root scene, `Buffer.save_as`, contrib file_picker): Save As onto
an existing name silently replaces that file (GTK/Sublime ask first: S1 if
so, or a Q).
- Save As: click into the filename box and type. Do the letters go into the
  document instead ([T1-S1])? Does Backspace delete in both?
- Ctrl+S and keep typing straight away: a false "changed on disk" conflict,
  or a keystroke reloaded away ([T5-S5], [T5-S6])?
- Open, edit, save each fixture file and compare `qa disk` before and after:
  CRLF, mixed endings, no final newline, tabs, trailing whitespace, unicode,
  invalid UTF-8, binary. Nothing the user didn't change may change.
- Save As onto an existing file, into a directory that doesn't exist, onto
  `readonly.txt`, with unicode and spaces in the name. Failures must say so.
- External changes (write to the file from your shell): clean buffer, dirty
  buffer, file deleted, file renamed, file replaced by a directory. Then undo
  back to clean and save: is the external edit silently overwritten?
  → 20261017-073501 code read: YES by code → **B-199** (S2, fix + spex drafted, replay pending).
- File → Reload from Disk with unsaved edits; on binary/invalid UTF-8.
- Relative symlinks (`qa hostile` first): open `links/notes_link.txt`, edit,
  save. What got written, and where?

Pass 2 (speed angle), shift 20261017-002501: keys typed DURING a big file's Ctrl+S write were
marked clean without being on disk and the watcher reloaded them away → **B-154 (S1, FIXED**,
spex 143, keyboard). NOT yet: the same race through Save As onto a big file, and through the
close prompt's Save (both now pass the written lines; not driven by hand).
- LEAD (code read 20261017-145501, NOT reproduced): an OPEN file that turns binary / invalid UTF-8 / mode 000 /
  a directory on disk gets only the 8 s status ("Cannot read X: …", `external_file_sync.ex` `reconcile/2` for
  `{:error, _}` ~:164): no `!` on the tab and no `external_change` mark, unlike `:modified` / `:deleted`; so a
  dirty buffer's Ctrl+S then overwrites the other program's bytes with no conflict state shown. Replay: open
  notes.txt, type a char, `printf 'x\0y' > /tmp/quillex_qa/files/notes.txt`, wait 1.2 s, shot (tab marker?),
  `qa view` status, Ctrl+S, `qa disk notes.txt`; again clean; again with `chmod 000` (python3 os.chmod). Compare
  with an ordinary outside edit of a dirty buffer (`!` + "changed on disk"). If it reproduces: S3 (misleading UI);
  whether Save should then ask is Q-material. `Buffer.save/1` (`buffer_api.ex:122`) ignores the mark anyway.
  Sharper case: the file REPLACED BY A DIRECTORY (python3: os.remove + os.mkdir, same name) reads `:eisdir`, not
  `:enoent`, so the buffer is never marked `:deleted` and `Buffer.close/1` (`buffer_api.ex:111`) closes the
  clean buffer with no "only remaining copy" prompt (B-004's protection skipped). Replay that by tab ×.
  → **Replayed shift 20261017-155501 (keyboard + tab × by mouse): both REPRODUCED and FIXED.** Directory →
  **B-228** (S1: closed with no prompt; `:eisdir` now counts as deleted). Binary / mode 000 → **B-229** (S3: no `!`;
  now marked `:modified`, status kept). Then `:enotdir` (the file's folder replaced by a file) → **B-230** (S1, FIXED
  the same way as B-228). A symlink whose target turns into a dir: NOT driven (its read fails `:eisdir` either
  way, now "deleted"). NOT yet: Save over a `!` asking first (Q-material).

### C-04 · Project search and replace (§6b, §6c; §9; §11 #4)
Shift 20261018-063501 (sibling of B-293, by MOUSE + Ctrl+Shift+F): a 230-char name at the root → ⚙ ▸ Choose search
Shift 20261018-075501 (spex 226 red in full run 132): **B-296 FIXED** (S3: a file made or deleted while the pane was CLOSED never reached the scope tree; `NavigatorTreeSync` re-baselined on show; spex 223 extended). The scope tree's open state and the ⚙ outlive the pane (Esc ×2 = settings, then pane): spex must click on the DRAWN state.
scope crashed the pane (SystemLimitError, scope ids minted raw) → **B-294 FIXED** (spex 226; contrib f57347a). The
long row unticks by mouse. NOT yet: a long-path file in the RESULTS (B-100, fixed long ago) re-checked by mouse; a
search + Replace All over a >255-char path; renaming to a >255-byte name from the tree (ENAMETOOLONG wording).
Shift 20261018-100501 (those NOT-yets, BY MOUSE: Edit ▸ Replace in Project, query/replace fields, a match row, All, the
confirm button): a 434-char path (`longdir_d×190/longfile_f×200.txt`) + a short file → results draw both ("1 of 3"), the
file row's name is cut for the hover "Replace all" / × (by design); a match row click opens it at the match ({2, 8});
Replace All → "Replaced 3 matches in 2 files; 1 open file changed in its tab, not saved", the short file written, the
open one changed in its tab only; Ctrl+S wrote it. No errors. The tab read `longfile_fffffff...` → **B-306** (S4, FIXED
contrib 3883c98: one `…`; spex 229). ENAMETOOLONG rename: worded well (see C-05). NOT yet: the Open picker's long-path
crumb still uses `...` (`file_picker/renderer.ex:573`, not filed: peripheral wording). Then (MOUSE: Edit ▸ Find in
Project, a match row): `long_line.txt`'s `word0287` → row `… word0286 [word0287] word0…`, click → caret {2, 2861} exact,
view scrolled sideways to the highlighted match; re-opening the pane by menu SELECTS the old query (typing replaces: ok);
the next key after a row click goes into the QUERY (= Q-074, unanswered). Arabic `بالعالم` → "1 of 1", caret {6, 26} =
the match start (tofu = B-001). Those two NOT-yets done.
Shift 20261017-211501 (RTL NOT-yet, short): Ctrl+Shift+F, `qa type 'עולם'` → "1 of 1", unicode.txt row 6 with the 2nd Hebrew word highlighted (logical order; glyphs are tofu = B-001/Q-051); row click by mouse → caret {6, 11} = the match start, `sel=nil`, same as an accented query (`naïve` → {2, 6}). No bug. NOT yet: `long_line.txt`'s 3000-char match row by mouse; Arabic (joining) query.
Shift 20261018-020501 (code read, full run 107 held :78; scope/excludes NOT-yet): **B-268** (S3, draft: `/build` in a
root .gitignore hides EVERY `build` folder, `/build` in the excludes file hides nothing, an OPEN file in an ignored
NESTED folder is searched; the test claiming the anchor asserts the floating pattern), **B-269** (S3, draft: dirty
overlay drops `!negations`), **B-270** (S3, draft + spex 216 draft: Replace All prompt never names the query or the
replacement; an empty one deletes), **B-271** (S2, Q-075: a file's × wipes other files' skip marks). Closed by
reading: a replacement never expands to a line break (`\n` = group n), but a PASTED break in the replacement field
lands inside one buffer line / a bare LF in a CRLF file (B-072 note, Q-023). NOT yet: all four replayed on :78 (by
MOUSE); scope tree untick by mouse; excludes file opened from the pane's settings and edited.
Shift 20261018-025501 (the four replayed on :78, MOUSE: Edit ▸ Find / Replace in Project, query + replacement clicks,
result-row click to open, All + confirm/Cancel; keys for the find bar): **B-268 FIXED** (8d02fb4), **B-269 FIXED**
(624e581), **B-270 FIXED** (6a35d15, spex 216; checked at 900×600), **B-272** (S1, the B-072 note: pasted `a⏎b` in a
replacement → `\n` inside a buffer line, bare LF in a CRLF file) **FIXED** (492c2b8, spex 217). B-271 waits on Q-075.
NOT yet: scope tree untick by mouse; excludes file opened from the pane's settings and edited; a `build/` rule vs a FILE
named `build` (gitignore: dirs only; Quillex hides both); (find-bar Replace (one, Enter) with a pasted break: DONE,
it was a 2nd B-272 path, fixed); the prompt draws a replacement holding a break on two lines (cosmetic).
Shift 20261018-032501 (NOT-yets, MOUSE: Edit ▸ Find in Project, ⚙, every settings row, "list"/"tree", the document;
keys for typing): ⚙ ▸ Edit the exclude list… left the keyboard in the query → **B-273** (S3, FIXED 2ad9e9e, spex 218).
The dropdown overhangs the editor: a click on its right part also clicked the DOCUMENT (caret jump, next key typed into a
hidden line) → **B-275** (S3, FIXED 44b4acc + contrib 3144820, spex 219); it stayed open after a document click →
**B-274** (S4, FIXED cf2bea4 + contrib ea7dd24, spex 220). `zzbuild/` in the excludes file hides a FILE `zzbuild`
→ **B-276** (S3, open: needs file-vs-dir in the matcher). The excludes file edited + saved is honoured on the next
search (by hand, rule added/removed). NOT yet: scope tree untick BY MOUSE (the tree rows over the editor are now gated:
recheck a tick there); leading/trailing spaces in an excludes line (trimmed; gitignore keeps leading ones). DONE same
shift: the list `chmod 0` then ⚙ ▸ Edit → **B-277** (S1, root CRASH; FIXED 0534efa, spex 221).
Shift 20261018-035501 (keys + MOUSE: ⚙, Choose search scope, row ticks at x 450 over the editor, query double-click):
**B-276 FIXED** (013cf96, spex 222: `build/` now keeps a FILE `build`; exclude list, .gitignore and Ctrl+P checked).
Scope tick BY MOUSE over the editor: ok (untick → "no matches", "(1 off)", caret unmoved, next key into the query).
The scope tree never followed the disk (new file: searched, no row; deleted: row kept; even across a pane reopen) →
**B-278** (S3, FIXED 88c9134, spex 223). C-04 pass-2 NOT-yets now: leading/trailing spaces in an excludes line
(trimmed; gitignore keeps trailing-escaped/leading ones: likely a Q); the ripgrep backend with a `dir/` rule
(walks into it, untestable here, no rg); "Show .gitignore files in search" wording (means ignored files: S4 lead).
Unicode/spaces angle by MOUSE: unticking `ünïcödé dir` then `dir with spaces` (query `path`) → 1 of 3 → 2 → 1, "(2 off)",
labels drawn right: ok. NOT yet: do scope ticks survive `qa restart` (persistence angle; may be a Q).
Status: explored (pass 1: shifts 20261015-221501 + 224501, two-shift cap;
touched in shift 20261015-023501: B-011 fixed; B-012 triage, nested
.gitignore not honoured: decide whether it should be without `.git`).
Bugs: B-049, B-050, B-051 (Q-014), B-052, B-053, B-054 (Q-015).
Shift 20261017-110501: **B-207 FIXED** (Ctrl+Alt+Enter = Replace All in the project pane too; spex 174).
Shift 20261017-183501 (code read, full run held :78): **B-242** (S3, draft ready, NOT reproduced; see C-14).
Shift 20261017-192501: the 150 ms debounce lead (CHARTERS C-10 shift 20261016-203501) CLOSED: `do_replace` splices with
`state.raw_search` (the results' own query) now; :78 by MOUSE, regex on, `zebracorn(` typed + the pane's ⇥ clicked in ONE
`qa eval` → no replace, no MatchError, file untouched; control (no race) ⇥ → "Replaced 1 match in 1 file".
VALID new query inside the debounce + ⇥: the click is dropped (nothing written, no status); safe, not filed.
Shift 20261017-192501: **B-242 FIXED** (draft applied; 3 unit tests red → green; :78 by MOUSE: a result file swapped for a
FIFO → "couldn't write b242_a.txt (not a regular file)", the other file written, no hang).
Shift 20261017-194501 (pass 2: UNICODE + SCALE, by MOUSE: Edit ▸ Replace in Project, fields, Aa toggle, Replace All +
confirm, a row's hover Replace; find bar by keys): **B-245** (S2, blocked Q-069, patch + unit tests ready: half a grapheme
is a match; find-bar Replace All of `zebrae` in decomposed `zebraé` deletes U+0301, a lone U+0301 query replaces the space
after it, `qq👍` drops the skin tone; the project pane refuses it with a false "changed on disk since the search").
**B-246** (S3, Q-070: files over 4 MB silently not searched, even open in a tab). **B-247** (S2, Q-070: 5,000-match cap
shown as "1 of 5000"; Replace All writes 5,000 of 50,000 and says "Replaced 5000"; an open DIRTY copy is uncapped).
**B-248** (S4, FIXED quillex a1bb914: per-match `Enum.at` made search quadratic, 3,480 → 238 ms on 50,000 lines).
Checked OK: CJK / emoji / tab / accented rows highlight in the right place (the rows end short to leave room for the
hover Replace / Skip buttons: by design); a non-ASCII replacement `Ünï☕名` written to disk byte-exact; caseless `üNÏ☕`
finds `Ünï☕名`, Aa on finds none; a result under `ünïcödé dir/名前.txt` opens by click, its row Replace edits the open
tab only (disk kept, status says so). **B-249** (S4, FIXED quillex d22b8f2: Replace All's per-match `found_at?` `Enum.at`, 5.2 → 1.0 s). NOT yet: NFC query vs NFD text (and back) in both finds (likely a Q, Sublime does not normalise); RTL text in rows; a
3000-char line's match row (`long_line.txt`) by mouse.
Shift 20261017-213501 (that NOT-yet, MOUSE: Edit ▸ Find in Project, query click, result row click; keys: Ctrl+F, Enter): the
pane's row is fine (`… word0298 [word0299] word0…`), the caret lands right ({2, 2981}), but the view showed only the match's
first letter at the right edge → **B-254** (S3, FIXED contrib: `reveal_cursor_centered/1` now centres sideways too; spex 207). Arabic query by mouse (`بالعالم`, a hand-made
`arabic_q.txt` + unicode.txt row 6): "1 of 2", logical-order highlight, row click → caret {2, 11} (right); tofu = B-001.
The pane keeps the keyboard after a result click (preview design, spex 41). NOT yet: NFC query vs NFD text (Q-069 / B-245 first).
- 20261017-100501 (MOUSE: Edit ▸ Replace in Project, Regex toggle, fields, Replace All, confirm): **B-206 FIXED**
  (quillex 94a4c92, spex 173, 2 unit tests); replayed red then green by mouse. Mixed-ending file by mouse
  (`then windows` → `NOW windows`): file normalised to LF (its first ending), as a save is (Q answered
  2026-10-15); no errors. Spex 94 red because the spex project includes qa/.runtime (Q-055).
  Keyboard only: Ctrl+Shift+H, Tab, Enter → prompt, Esc → cancel all OK; **B-207** (S4): Ctrl+Alt+Enter dead in the pane.
- 20261017-092501 (pass 2, hostile files; code read during the full run): **B-206** (S2, patch + unit tests +
  spex 173 DRAFTED, replay pending): Replace on a CLOSED CRLF file matched lines with their `\r` on (`.*` /
  `\s+$` strip it; `$` misses). NOT yet: the same for a mixed-ending file by hand (fix normalises it, as save
  does); ripgrep backend's `$` on CRLF (`--crlf`; rg not in the sandbox).
- 20261016-213501 (mouse: B-045/B-137 follow-up): **B-143** (S3, FIXED in contrib, spex
  137: a click on the pane's Aa / .* was also a click in the query, caret under the toggle,
  typing landed mid-query; a long query ran under the toggles). Gap clicks checked.
- 20261016-203501 code lead → shift 211501: reproduced by store unit tests and FIXED:
  **B-138** (S1: Replace after a query change ran the NEW query over the OLD rows →
  store crash; now the rows' own query; Q-041 asks if stale rows should act at all)
  and **B-142** (S1: open-buffer splice was blind → `Xand yetae`; now `found_at?`).
  By hand on :78 the race windows are shorter than one `qa` call. Also found:
  **B-140** (S3, FIXED in contrib, spex 136: a click on the pane's › / ‹ or empty
  background dropped the keyboard; the file tree's empty area NOT checked yet),
  **B-141** (S4 triage: bracket-match boxes in the replace field); B-049 FIXED shift 20261017-054501 (spex 156).
- 221501 done: Edit ▸ Find in Project, `needle` (51 in 7 files, case-off
  matches NEEDLE, `needles`); plain `needle.needle` literal (1 of 1);
  Regex on + `needle(` → error shown but overflows (**B-049**, S4).
  Edit ▸ Replace in Project → `pin`, Replace All with search/alpha.txt open
  and dirty: buffer replaced in place, user's edit kept, its file untouched,
  unopened files right on disk, one doc Ctrl+Z undoes it all. The caret
  jumped, but from the prompt's button click reaching the document
  (**B-050**, S3, fixed, spex 91). Ignored files written (B-012).
- 224501 done: keyboard route Ctrl+Shift+F (query) / Ctrl+Shift+H
  (replacement focused; Shift+Tab to the query) both work; NO key reaches
  a result (Enter/Down/F4/Shift+F4/Tab: **B-051**, Q-014). Replace-mode
  rows hid deep matches (**B-052**, fixed, spex 93); counter `2 of 4`
  with a filename hit (**B-053**, fixed, spex 94). Mouse: row Replace on
  gamma 2:1 right on disk; a quick 2nd click hit alpha.txt's per-file
  Replace after the list shifted: whole file rewritten, no prompt, no undo
  (**B-054**, S2, Q-015). Empty replacement (`hay`, Replace All by mouse,
  prompt All) right on disk (`just ` keeps its space). Regex `(needle)
  (one|two)` → `$2-$1` right on disk (`one-needle`).
- NOT yet (pass 2): edit a file between search and replace (INVENTORY S1:
  stale splice); `\n` in a replacement on disk; undo for unopened files
  (none: see Q-015); Enter in the pane's replacement (= Replace All);
  Ctrl+P; scope/excludes settings; replace on a read-only / deleted file
  DONE shift 20261016-192502 (B-128 reproduced by mouse and fixed: the file is
  named in an error status, the rest replaced; spex 128); the prompt never says what it replaces
  WITH (empty replacement reads like any other).
- Search `needle` in `search/`: counts, case, regex on/off, `needle.needle`.
  `ignored_tree/`: ignored dir and file excluded, `kept.txt` found.
- Replace and Replace All, then **check every file on disk** (`qa files`,
  `qa disk`). Repeat a Replace on the same line; edit a file between search
  and replace; replace in a file that is open and dirty in a tab.
- Replacement text of empty string, `$1`, `\n`, something containing the
  query. Undo afterwards, for open and unopened files.
  (Shift 211501, Q-009: `$n`/`\n`/`$0`/`$$` now expand with Regex on in
  project replace too; unit-tested; check by hand on disk during C-04.)
- Ctrl+P (Search Filename): unicode and spaced names, `twins/`.
- Pass 2, shift 20261017-014501 (mouse: row Replace, Replace All + prompt; keyboard: Ctrl+Shift+H,
  Tab, Enter): the INVENTORY S1 "stale splice" is REFUTED: a file edited on disk after the search
  (lines inserted above; the match moved along its line) is skipped by both row Replace and
  Replace All ("Replaced 0 matches in 0 files; skipped 1 that changed on disk since the search"),
  the disk untouched, the pane re-searched, and the next Replace hits the right line. Enter in
  the replacement = the Replace All prompt; Enter there = Cancel; the keyboard goes back to the
  replacement. Ctrl+Shift+H opens with the REPLACEMENT focused (by design, `qlx_root_scene.ex:371`).
  Ctrl+P: twins listed by path, unicode and spaced names open (CJK drawn as tofu: added to
  B-001). Regex `\n` in a replacement is written literally → **Q-048**. The preview slot closes
  the previous Ctrl+P tab (italic, by design, C-12). NOT yet: scope/excludes settings.

Shift 20261017-102501 (code read): **B-207** fix + spex 174 DRAFTED (`qa/patches/B-207-*`), not applied.

Shift 20261017-234501 (code read): NOT yet, a lead: a result row whose line has a MID-LINE tab (`excerpt/2` in
`lib/gui/search_pane_model.ex` trims only the LEADING whitespace) sends a raw `\t` to the pane's text primitive,
while the highlight sits at `match_start * cw` (contrib `search_pane/renderizer.ex:1156`). Try: project search
`values` (unicode.txt's `tab<TAB>separated<TAB>values` line): is the tab drawn (box? zero width?) and does the
highlight sit on `values`? The TextField never sends a raw tab (it expands them), so this is the pane's alone.
Shift 20261018-010501 (that lead, keys + MOUSE on ▸ and the replace field): highlight aligned (lead did not hold);
each tab drawn as a box → **B-264** (S4, FIXED quillex ab33b9c, spex 212). Replaying it: a click on ▸ re-selects the
whole query the user had deselected (End), so the next key wipes it → **B-265** (S3, FIXED same shift, spex 213;
quillex b421176 + contrib ac4bc53). Checked after the fix: closing the row by ▸ keeps the caret (`valuesxy`); Ctrl+H inside the pane opens the
BUFFER's replace bar and takes the keys (consistent keymap, not filed). NOT yet: control characters other than tab
in a result row; Ctrl+Shift+H with the pane already open (does it open the row, keep the caret?).
Shift 20261018-013501 (those NOT-yets; keys + MOUSE on ▸, ×, rows, the document): Ctrl+Shift+H with the pane open
opens the replace row and focuses the replacement; again keeps its text and mid-text caret (ok). Ctrl+Shift+F into the
OPEN pane (from the document clicked by mouse, or from the replacement) left the old query unselected: `values` + `k`
→ `valuesk` → **B-266** (S3, FIXED, spex 214; the pane's set_query echo guard). C0 controls (`\f \v \a \e \x7f`) in a
result row: one-column missing-glyph boxes, highlight aligned, same as the editor → added to **Q-034** (not filed).
Replace row open: a file header lost its `(N)` first (`ctrl_chars.txt  …`; also a 30-char name without the row) →
**B-267** (S4, FIXED, spex 215). `long_line.txt`'s 3000-char line: `word0244` row reads `… word0243 word0244 word0…`;
a row click BY MOUSE opens a preview at {2, 2431} scrolled sideways onto the match (ok). The replace row shows no
preview of the replacement in rows (Sublime neither: not filed). NOT yet: Arabic (joining) query; scope/excludes
settings by mouse. After a result CLICK the next key goes into the QUERY (by design, wipes the results) → **Q-074**.

### C-05 · File tree operations (§5; §11 #3, #12)
Shift 20261018-075501 (MOUSE: right-click ▸ Rename, View ▸ File Navigator): **B-295 FIXED** (S4, spex 227: an OS-refused rename said "{:rename_failed, …}"; now "could not rename notes.txt: file name too long"); B-293 fast path applied. NOT yet: delete refused by the OS (`:delete_failed` wording is in, not driven: `qa hostile` + a 0o555 dir).
Shift 20261018-093501 (that NOT-yet, ALL BY MOUSE: View ▸ File Navigator, row click opens a folder, right-click ▸ Delete, the prompt's Delete button): a FILE in a read-only folder → refused, worded, kept, keyboard back in the document (ok). A FOLDER in a read-only folder → **B-303** (S2, FIXED 9eeea0c, spex 228: rm_rf emptied it, then "Delete failed"; now a pre-flight refuses before anything goes; empty 555/000 folders still deletable). A writable folder with a nested folder → "Deleted 1 entry" (ok). `qa hostile`'s non-empty mode-000 folder → **B-304** (S4, FIXED bc8a17d: "file already exists" → "permission denied"). Keyboard: Delete / Tab / Enter on a focused tree row do nothing (= Q-043, unanswered). Then by mouse: `notes.txt` (OPEN in a tab) + Ctrl+clicked `locked/sub` ▸ Delete ("Delete 2 entries?") → refused, BOTH kept, the notes.txt buffer not flagged deleted, no errors (ok). NOT yet: a refused delete of a folder that CONTAINS the open file; the same with the open file dirty.
Shift 20261018-100501 (those NOT-yets, ALL BY MOUSE: tree row clicks, right-click ▸ Delete, the prompt's Delete): a writable
`box/` holding the OPEN `open.txt` + a non-empty 555 `ro/` → refused, nothing removed, buffer kept clean; typed into it
(dirty), deleted again → refused, text + dirty kept; `locked/sub` (parent 555) holding the open `deep.txt`, clean then
dirty → refused, kept, Ctrl+S then wrote `Zdeep line` (ok). No errors. The message named the blocker bare ("could not
delete ro") → **B-305** (S4, FIXED 3e17f09: "box/ro", "deepbox/a/b/ro"; spex 228 sc.2). Rename to a 300-char name by
mouse → "Rename failed: could not rename notes.txt: file name too long", file kept, tree keeps the keyboard (ok). After
B-305: the open `notes.txt` + Ctrl+clicked `deepbox` (blocker `a/b/ro`) ▸ Delete ("Delete 2 entries?") → "could not delete
deepbox/a/b/ro: permission denied", BOTH kept, buffer un-flagged (ok). C-05's refused-delete NOT-yets all done.
Shift 20261018-063501 (S1 fix, by MOUSE: View menu, row clicks): **B-293 FIXED** (spex 225; contrib
`Renderizer.element_id/2`: ids stay atoms up to 255 codepoints, longer ones are strings). A 233-char root name and a
folder of 234-char names now draw and open. NOT yet: the per-path ATOM LEAK (3-5 atoms per path ever shown, never
freed; atom table 1,048,576 → a VM kill in a very long session over huge trees): tuples `{:row, path}` end it but
change spex 27/33 + contrib's focus test → **Q-077**; the 40-deep chain's indent past the pane width (not looked at).
Sibling: the project pane's scope tree minted `:"search_pane_scope_<path>"` raw → **B-294 FIXED** same shift (see C-04).
Shift 20261019-062501 (pass 2, SCALE × sideways, code read during full-run half 1, then MOUSE: View ▸ File Navigator,
sideways wheel, row click): a name wider than the pane, the tree wheeled all the way right → NO row took a click or drew
a band → **B-377** (S2, FIXED contrib ccad5cd, spex 273: rows were pane-wide from the CONTENT's left edge). Same root:
right-click ▸ Rename on the scrolled tree draws the box OFF-SCREEN, name typed blind → **B-378** (S3, open). NOT yet: the
deep-chain variant (20 px box past ~12 levels, `qa/.runtime/scratch/mk_deep.py 40`); the focus ring and active accent
bar scroll away sideways (cosmetic); rename/delete inside `huge/` (`mk_huge.py`) still not driven.
Shift 20261019-065501 (code read during full-run half 2, nothing driven): B-378 fix + unit test + spex 274 DRAFTED in
`qa/patches/B-378-*` and `274_*.DRAFT.exs` (covers the deep-chain variant too: the label comes in to where a top-level
name sits). Edit ▸ Paste/Copy into a focused field still = B-157 (Q-047); the clipboard paths split CRLF/LF like load.
Shift 20261018-060501 (pass 2, SCALE angle, by MOUSE: View menu, row clicks, thumb drag, wheel): a 3,000-file folder
expands in ~0.2 s, but every scroll step cost ~210 ms → **B-291 FIXED** (contrib d64b808 + quillex dd15d4b, spex 224:
registration looked each row up with a whole-tree walk, O(rows²)); B-292 (drag lag) not reproduced: drag = wheel cost.
Wheel reaches the last row. A 40-deep chain opened by mouse → **S1 B-293** (open): a path over ~245 chars crashes
the tree (atom ids); a long root file NAME crash-loops it and the window vanishes. NOT yet: virtualised rows
(B-291 lead 1), the 500 ms whole-root `FileTree.signature/1` walk (lead 3), rename/delete/create inside the big
folder, the 40-deep chain (indent past the pane width?), persistence angle: the tree comes back CLOSED after `qa restart`
BY DESIGN (`lib/utils/settings_file.ex:28-32`: sidebar visibility is session state; session restore not in 1.0).
Shift 20261017-211501 (reproduce + fix the 202501 drafts): **B-253 FIXED, now S1** (spex 206; tree right-click ▸ Delete of the open `notes.txt` by mouse, then another program writes the path: the preserved 18 lines were replaced, Ctrl+Z empty). Its **Save As route is refused** ("that file is open in another tab"), so only an outside write (or, not driven, a tree rename onto the name) reaches it. **B-252 FIXED** (spex 205; by mouse hover + Ctrl+O): the draft was wrong (modals bypass the renderizer); `clear_hover_under_modal/1` now idles the pill. NOT yet: the tree-rename-onto route for B-253 (DONE same shift: correct after the fix); Ctrl+S on a rebased `:modified` buffer overwrites the newcomer with no prompt (Q-028 territory).
Shift 20261017-202501 (code read only: full run 104 held :78): the resize-pill NOT-yet → **B-252** (S4, by code, drafted: the pill is never redrawn under a modal, so `clear_hover_under_modal` cannot reach it). ExternalFileSync × tree ops → **B-253** (S2, by code, drafted: a deleted file's "preserved" clean buffer is reloaded over, undo wiped, by any different file arriving at its path: a tree rename onto the name, a Save As, another program). Both: reproduce on :78 first. NOT yet: two buffers sharing one path after B-253's rename/Save As route (which one a tree open activates).
Shift 20261017-200501 (pass 2, MOUSE): the drag-and-drop-ends-OUTSIDE-the-tree lead: notes.txt dragged straight into
the document, and dragged over `search/` (drop band lit) then out and released: no move on disk, drag/drop state all
cleared, no errors (ok). `hovered_id` stays on the dragged row until the next pointer move, hidden by its selection band
(not filed). Down/Enter in the tree after it move the ring / open the ringed row, selection stays (= Q-043's split).
Other hover consumers: tab bar hover clears on leaving for the document (ok); under a KEYBOARD-opened modal it stays lit →
**B-251** (S4, FIXED same shift, spex 204). NOT yet: the resize pill under a keyboard modal with the pointer on it.
Shift 20261017-192501: **B-243 FIXED** (rename caught half done by a poll: unit test red → green; :78 MOUSE rename of an
open file by right-click ▸ Rename repoints cleanly, `ext=nil`). The race itself never reproduced on :78 (~1 ms window).
Shift 20261017-153501 (pass 2, MOUSE: pointer hover): **B-226 FIXED** (a row's hover band stayed lit after the
pointer left the tree, and under a keyboard-opened modal; spex 192). Cause is upstream: the root never gets a
requested `cursor_pos` over a child (scene id "_main_" has no transform), so its hover relays are dead over the
document. NOT yet: other hover-relay consumers of root `cursor_pos` (the resize-handle hover, tab bar hover) over
children; a hover band after a drag-and-drop ends outside the tree.
Shift 20261017-110501: **B-203 FIXED** (rename box: double-click selects a word, drag selects; spex 175; the draft's
`:cursor_pos` clause crashed the SideNav on any move after a rename (nil = nil) → guarded before checkpoint).
Shift 20261017-073501 (code only, full spex run held :78): the rename box's key clauses read
whole. **B-193** fix DRAFTED (qa/patches, 3 files: not applied); filed by code read, replay pending:
**B-194** (S3, held keys don't repeat), **B-195** (S4, Ctrl+Backspace/Delete = one char), **B-196**
(S3, ↑/↓/PgUp/PgDn move the tree's selection under the open box), **B-197** (S3, a click in the box
does not move the caret: B-119's unfiled lead). NOT yet: a name longer than the box (no scissor in
SideNav, no horizontal scroll of the name: does the caret run off the box / over the editor?
rename a file to 60+ characters in a narrow tree and look); Shift+click / drag in the box.
Shift 20261017-081501 (rename box + tree keys, keyboard AND mouse: tree via View menu, Rename via
right-click): **B-193** (Shift/Ctrl on ←/→/Home/End, spex 165), **B-194** (held keys, spex 166), **B-196**
(↑/↓/PgUp/PgDn under the box, spex 167) replayed and FIXED; new **B-200** (S3, the TREE's own held arrows
moved once) found + FIXED (spex 168), **B-195** (Ctrl+Backspace/Delete, spex 169) FIXED. Still open here:
B-197 (S3, click in the box). NOT yet: the document caret drawn while the box holds the keyboard (seen ONCE after
PgDn/↓/PgUp in the box, not in 4 later samples: blink? unfiled); a held Delete/F2 in the tree (press-only
by design?); the long-name items above.
Shift 20261017-084501 (rename box by MOUSE: right-click ▸ Rename, clicks, Shift+click; sideways-scrolled tree):
**B-197** FIXED (click places the caret, Shift+click selects; spex 170; also right in a sideways-scrolled tree);
the long-name lead filed + FIXED as **B-202** (the name never scrolled in the box: caret and typing out of
sight; spex 171). **B-201** (spex 33 order flake) FIXED. Drag-select and double-click-a-word in the
rename box replayed and filed as **B-203** (S4, open). NOT yet: the document caret drawn under the box.
Shift 20261017-025501 (code only, full spex run): B-040 traced (contrib `handle_row_click/5`
toggles a group whatever the mods; fix plan in BUGS). **B-040 FIXED shift 20261017-054501** (spex 155, by mouse). Latent, unfiled: a tree rename/move of an
OPEN file does `File.rename` then `repoint_open_buffers`; an ExternalFileSync poll (500 ms) landing
between them marks the buffer `:deleted`, and the repointed entry never clears it (`reconcile/2`
returns early when the disk state is unchanged): a stuck `!` tab. Window ~1 ms per rename; try
a directory move holding many open files before filing. `validate_name` trims the new name.
(073501 code read: confirmed the stick. `sync_entries/2`'s `_new_or_repointed` branch seeds the new
entry with `disk: disk_state(new_path)`, so the next `reconcile/2` hits the `%{disk: disk}, disk`
no-op clause and never reaches `maybe_clear_conflict`; the false "was deleted on disk" status shows
too. Fix lead: in that branch, when `ref.external_change == :deleted` and the new path reads, dispatch
`:clear_external_change`. Repro idea: 20 open files under one dir, rename the dir by the tree ×10.) (183501: filed as
**B-243**, S3, draft + a unit test that replays the interleaving: `qa/patches/B-243-…DRAFT.diff`.)
Shift 20261016-154501: B-041 icon part written, UNVERIFIED (contrib IconMenu: clicks
hit-tested while menus are shut, so a modal's scrim shields the icons);
spex 89 scenario. Verification state: see STATE.md / BUGS B-041.
Shift 20261016-140501: B-010 FIXED (the Delete prompt's message names the
entries: `"notes.txt"`, `"nested/"`, first three + "and N more"; spex 33).
Multi-selection wording not replayed by hand.
Shift 20261017-004501 (spex honesty): **B-149** FIXED (`SemanticProbe.screen_centre/1` projects
component-local bounds; spex 138 clicks the menu through it); **B-156** filed (S4: after a
right-click, `item_text_*` resolves to the compiled entry, `click_element` lands one row low).
Shift 20261016-232501 pass-2 keyboard-only: **B-151** (S3, blocked Q-044: no key shows the tree or
gives it the keyboard; Esc does not leave it). NOT yet: the tree after Ctrl+P/Ctrl+O from it (B-092 fixed).
Status: explored (shifts 074501, 080501, 083501; two-shift cap; pass-2 mouse touch ·
20261016-213501 pass-2 keyboard-after-mouse: **B-145** (S2, FIXED shift 20261016-215501: the
ring follows Down/Up, no sideways scroll; spex 138). The tree's empty-area click (B-140's twin)
is fine. Left/Right/Home/End after a click: fine (Sublime-like); B-146 (S4, FIXED: End's row
under the h-scrollbar); B-147 (S4, open: no PageUp/PageDown). F2/Delete: unbound (Q-043).
Shift+Down: no range select (B-148, S4). 20261016-221501 (full spex run; code only): B-147
written (unit green, replay pending); B-148 ready patch. Code read: only a click grants the tree
the keyboard, so keyboard-only the tree may be unreachable (NOT reproduced yet).
20261016-225501: B-147 FIXED (replayed: PageDown/PageUp move a page and scroll; spex 10+138),
B-148 FIXED (Shift+Down/Up extend the selection; spex 138 2nd spex via right-click ▸ Delete
"Delete 3 entries?"); B-149 (S4, open: the context menu's semantic bounds are child-local).
NOT yet: a tree focused without a click (reproduce the above). ·
20261016-151501: B-119 S2 FIXED, a click on the rename box opened the file under it). B-032 fixed (Ctrl+A selects the name in the
rename box; Shift+arrows still absent). Rename by hand 074501: onto an
existing name → refused, "Rename failed: spinoza.txt already exists"
(good); `../escaped.txt` and `sub/dir.txt` → refused, nothing written, but
the message is "Rename failed: :invalid_name" (added to B-008).
Also fine 074501: empty name → silent no-op (as Esc); case-only
`notes.txt` → `Notes.txt` works; renaming the OPEN file moves its tab
(name + path), and Ctrl+S then writes the new path only.
Shift 080501 by hand: unicode rename (`café ☕ ñ.txt`) works (the emoji
draws as a box in the tree too, B-001). Renaming `dir with spaces` while
its file was open and dirty re-points the tab; Ctrl+S then writes the new
path only. A file created from the shell appears in the tree within ~3 s.
Click elsewhere mid-rename → B-036 (S2, fixed: the box kept the keyboard,
Enter renamed the file to the stray keys; click-away now cancels, Q-011).
B-037 (S2, fixed: Esc on the Delete prompt left tree + document both
focused; Down moved both, Enter typed a newline AND opened a file).
B-038 (S3, open): Cancel on the Delete prompt clicks through to the doc.
There is no create (no New File / New Folder in the tree menu, which only
has Rename and Delete): question-worthy, not asked yet.
Delete by hand (080501): the open DIRTY file → buffer kept with its
edits, tab marked deleted, warning "tabs.txt was deleted on disk; buffer
preserved"; Ctrl+S writes it back (good). Non-empty `dir with spaces` →
same bare "Delete 1 entry?" (B-010), deleted recursively, tree follows.
Another FILE row clicked mid-rename (after B-036): the file opens, the
rename is cancelled, the next keys edit the opened file (good). A folder
row clicked mid-rename: not tried (the tree keeps focus, so no blur).
Shift 083501 (full spex run held the app; code reading only): B-038
root-caused (the Delete prompt never sets the editor's overlay gate);
B-039 (S1, triage) filed from code: a drag-move of the twins pair onto
one folder overwrites one with the other (`navigator_ops.ex` validates
only pre-existing destinations). Drag it by hand to confirm.
Shift 195501 (B-039, by mouse: expand, click, Ctrl+click, drag): confirmed
S1 (one twin gone, "Moved 2 entries", the open buffer repointed at the
survivor), fixed (validate_moves refuses duplicate destinations; spex 81).
Also by mouse: a directory + a file inside it dragged together moves the
directory once, correctly ("Moved 1 entry"), but the Ctrl+click on the
open directory collapsed it (B-040, S4). Delete of a multi-selection
holding the open CLEAN file: both deleted, the buffer kept (`:deleted`,
warning), Ctrl+W on it asks (only copy): right. With the Delete prompt up,
the tab bar and menu icons still take clicks (B-041, S3).
NOT yet: the tree following shell deletes/renames; B-041's other dialogs
(unsaved close, Quit, Save as Default, project Replace All).
Touched (shift 065501, checking keypad Enter): rename + keypad Enter
commits; B-032 (S3, rename box has no selection: Ctrl+A ignored, typing
appends). Lead, NOT reproduced: in one shot (`shots/20261015-070640-
tree_kp.png`) top-level folders had lost their ▸ and the rows sat ~22 px
left, as if the tree were scrolled sideways; came after a click on a file
row that opened spinoza.txt. Single-click on a file opens it AND gives the
document the keyboard (Down/Enter then edit the file, not the tree):
Sublime-like? Question-worthy.
- Rename: to an existing name, to empty, to a name with `/`, with unicode,
  case-only renames, renaming the open file (does its tab follow?), renaming
  a directory containing open files.
- Inline rename: click elsewhere mid-rename, then type and press Enter.
  Where does the text go, and does the file get renamed?
- Delete: a file, the open file (dirty and clean), a non-empty directory,
  multi-select. Confirmation every time?
- Create files and directories; drag-move, including both `twins/*/same_name.txt`
  into one folder at once.
- Does the tree follow the disk when your shell creates, deletes or renames
  files?

Shift 20261017-102501 (code read): **B-203** fix + unit tests + spex 175 DRAFTED (`qa/patches/B-203-*`; the
double-click word is TextField's `\w` run, not B-193's space rule), not applied.

### C-06 · Keyboard routing while typing (§2; §T1, §T2; §11 #8, #11; [T2-S1], [T2-S3], [T2-S5], [T2-S6], [T1-S2])
Status: **explored** (pass 1: 20261015-230501 code read; 20261015-233501
hands-on, keyboard only). Shift 233501: B-055 + B-056 FIXED (guard follows
`keyboard_owner`; by hand also the tree focused + Ctrl+D/Ctrl+End: document
untouched). [T2-S1] on 6 lines: `xyz` Ctrl+Home, `abc` Enter Ctrl+D 3/3
right. [T2-S1] on `qa bigfile 100000`: **B-059 (S1)**: text typed then
Ctrl+Home/PageDown lands on another line, because **B-060 (S2)**: each key
takes ~2 s to reach the buffer (4 keys 6.5 s; B-060 FIXED in contrib the
same shift: 294 ms; B-059 still open). [T2-S9] (type `PQR` in the
big file, click the other tab at once): text stayed in the right buffer.
NOT yet (pass 2): [T2-S2] Ctrl+F then typing at once; [T2-S3]; §T1's real
keys into every field; key repeat; [T1-S2]; every probe by MOUSE (none
this shift); rerun [T2-S9] after B-060 is fixed (the queue then shorter).
Pass-1 shift 1 notes: The root's `dispatch_to_active_buffer` guard gates on
what is on screen, not `keyboard_owner`: **B-055** (find bar open + document
clicked: PageUp/Dn, Ctrl+D dead, Ctrl+Home/End = line start/end) and
**B-056** ([T2-S6], S1, reproduced by hand: project pane typing → Ctrl+D
deletes a document line). Spex 95 covers both; one-line fix proposed in B-055.
Still to do hands-on: [T2-S1] (type then Ctrl+Home/PgDn/Ctrl+D with no
delay, ideally in `qa bigfile`), [T2-S2] (Ctrl+F then typing at once),
[T2-S9] (type then click another tab at once: PaneStore forwards queued
actions to whichever buffer is active, `pane_store.ex:57`), the tree
focused + Ctrl+D, §T1's real-key table into every field, [T1-S2].
Earlier, by code only:
Touched by code (shift 062501): swept every `:key_*` atom in quillex +
contrib lib against the driver's names. B-026 (fold keys, fixed) and B-031
(keypad Enter dead everywhere; `:key_kp_enter`/`:key_kp_add` typos; S3,
triage, repro pending). Nothing hands-on yet.
Shift 065501: B-031 fixed (keypad Enter in document, find bar, Save As,
Open picker, tree open/rename, Go to Line, file finder, popup; keypad
digits in Go to Line). Left: chrome zoom keypad +/- (S4, peripheral).
- Type text and **immediately** press Ctrl+Home/End, PgUp/PgDn, Ctrl+D or
  Esc: do the shortcuts overtake the characters, so they land at the new
  position or the wrong line is deleted ([T2-S1])?
- Ctrl+F while the find bar is open but the text has focus: where does the
  typing go ([T2-S3])? Typing a value into View ▸ Zoom ([T1-S2]).
- Type every shortcut-bearing character and chord with **real keys** into
  every text field (§T1's table): the editor, find, replace, project search,
  rename, the file picker, number boxes. Does a key and its codepoint both
  land? Does a global shortcut fire while a field has focus?
- With the find bar open and the document clicked: Ctrl+Z, Ctrl+Shift+Z,
  Shift+Enter. With the tree or the project field focused: Ctrl+D,
  PageUp/Down, Ctrl+Home/End. Who receives each?
- Key repeat (held keys) and fast typing right after a click-focus.
Pass 2 MOUSE 20261017-143501: find bar open, click the text then type at once → right line; click INTO the query
field then type → query, but the click ALSO moved the document caret to the row under the field, so Esc + typing
lands there (added to **B-136** / Q-040). Tree: click a file + type at once → all keys in the new file; click a
folder + type → keys dropped, the tree keeps the ring (no type-to-select; as Sublime). Key-repeat sweep APPLIED:
B-221 (Go to Line), B-222 (Open picker), B-223 (find keys, bar AND document routes), B-224 (edit chords), all fixed.
Menubar hover lit before a keyboard-opened modal → **B-225** (S4, open, spex 190 drafted). Closing the find bar
forgets the query (F3 after Esc does nothing) → **Q-062**.
Shift 20261018-170501 (pass 2, §T1 real keys into every field, keyboard): the two root-drawn boxes were the gap:
Ctrl+P finder and Go to Line took `ünï+=-?/ ☕` fine, but Ctrl+A did not select (next key APPENDED) and Ctrl+Backspace
took one character → **B-334** (S3, FIXED 81f556a, spex 248: drawn selection band, replace/clear, word delete); a
long query ran past the popup → **B-335** (S4, FIXED 56860a5, spex 249: the tail is drawn). Rename box already
covered (B-032/B-195). No caret / Left/Right / Home/End in those two boxes → B-348 (FIXED shift 20261018-210501).
NOT yet: the View ▸ Zoom stepper's typed value (peripheral).

### C-07 · Caret, selection and editing commands (§T3, §T4, §T9; [T4-S1], [T3-S1], [T9-S1], [T4-S2])
Status: explored (pass 1 done: 20261016-004501 + 20261016-012501).
Pass 2 code read (20261017-042501, app held by the full run; INVENTORY suspicions never filed):
B-175 (S3: Ctrl+Left at col 1 / Ctrl+Right at EOL / Ctrl+Backspace / Ctrl+Delete never cross a
line break; draft patch + unit tests), B-176 (S3: Shift+PageUp/Down drop the selection, [T3-S5]),
B-174 (S4: spex 15's "Ctrl+Shift+Zight" names). All three still need the `qa` replay on :78.
20261017-050501 (replayed, then fixed): **B-175 FIXED** (spex 15 "word moves cross a line
break", 5 scenarios), **B-176 FIXED** (spex 17, 2 scenarios; also checked by hand with wrap ON
and mixed with Shift+Down), **B-177 FIXED** (C-13, spex 157 + contrib unit test). Keyboard only
this shift (the View-menu toggle by mouse). NOT yet: B-174 (spex names), B-184 (wrap + fast
Up/Down), B-179 (folds), Shift+PageUp at line 1-2 clamps the column (like PageUp; left).
20261017-052501 (replayed, then fixed): **B-184 FIXED** (wrap ON: key-repeat Up/Down lost presses;
spex 158 with new `RealKeys.hold/3`, contrib unit test), **B-179 FIXED** (a fold stayed on its old
line number after lines were added/removed above; spex 159, contrib folding tests). Mouse: View ▸
Word Wrap and the gutter fold triangle. Checked OK by hand: fold follows a reload from disk (+2
lines outside), a Backspace joining the header up, undo ×5. Found B-185 (S4: Enter at a folded
header's end hides the caret in the fold). NOT yet (folds): an edit INSIDE a folded block (Replace
All / project replace), Fold All then typing.
Shift 20261017-064501 (folds, keyboard + MOUSE: gutter triangle, Set Fold Level dropdown, tab
clicks): **B-185 FIXED** (contrib cf8bf94, spex 160); with it, Go to Line and Ctrl+F INTO a fold open
it (checked; INVENTORY said store-backed goto/find did not). [T9-S1] replayed: its S1 part is
REFUTED (typing with the caret hidden in a fold opens it, text visible, nothing lost); real part
filed **B-189** (S3: caret hidden in a fold drawn on line 1, Down jumps it to line 2). **B-188**
(S4: "… 1 lines", FIXED contrib 2f1c3ed). NOT yet (folds): Fold All then typing; Replace All inside a fold;
Set Fold Level with carets in several bodies.
Shift 20261017-070501 (folds; MOUSE: body clicks, gutter triangle, View ▸ Toggle Fold; keyboard:
Ctrl+Alt+[ / ], Up/Down/Shift+Down): **B-189 FIXED** (a fold over the caret moves it to the header's
end; spex 161), found + **FIXED B-190** (S3: Down from a folded header stopped on the "… N lines"
row; spex 162), **B-191** (S3: Toggle Fold from a block's body did nothing, though the command says
"the block containing the cursor"; spex 163), **B-192** (S4, C-10 one-line fields: Ctrl+Home/End;
spex 164; replayed in the tree rename box: Ctrl+Home/End fine there, but found **B-193**, S3,
open: that box ignores Shift/Ctrl on Home/End/←/→). NOT yet (folds): Fold All then typing; Replace All inside a fold; Set Fold Level with
the caret in several bodies; PageDown across folds; a Shift+Down selection over a fold is drawn on
the next line only (the header end / "… N lines" row not highlighted: S4, unfiled).
Shift 20261017-100501: **B-204 FIXED** (quillex 8224cd3 + contrib 37fc40d; spex 172; replayed by hand: folds set by
MOUSE, PgDn/PgUp keyboard, word wrap toggled by mouse). NOT yet: PgDn with the mouse-made selection (now collapses
to its end first, as Down does); after a page the top row can be half clipped (pixel scroll to the caret, S4, unfiled).
Shift 20261017-092501 (code only, full run): B-204 fix + 5 unit tests DRAFTED (`qa/patches/B-204-*.diff`; TextField
owns PgUp/PgDn, root clauses dropped), not applied.
Shift 20261017-090501 (folds NOT-yet; MOUSE: View ▸ Set Fold Level dropdown 1/2/3, project pane fields +
Replace All + confirm; keyboard: Ctrl+Alt+[ / ], PgUp/PgDn, Shift+Down, Ctrl+H + Ctrl+Alt+Enter): checked OK:
find-bar Replace All with a match hidden in a fold (both replaced, fold opens, ONE Ctrl+Z restores clean); Set Fold
Level 3 with the caret in a body (caret → header end); level 1 then typing (appends at the header, fold kept);
project Replace All into an open folded file (buffer edited + dirty, disk untouched, fold stays shut, no errors).
Found **B-204** (S3, open: PgUp/PgDn page by SOURCE lines: half a page with folds, can land inside a fold and
open it; ~4 screens skipped under word wrap; draft spex 172 RED in qa/patches) and **B-205** (S3, FIXED contrib
4a6e3f6: a selection through a fold lit only the line after it; typing then removed the hidden block unseen).
NOT yet (folds): the selected-newline sliver (S4, all multi-line selections: ask first); in-buffer vs project
replace disagree on opening the fold (harmless, unfiled).
Shift 2 (012501): B-067 (S3: Backspace at 1:1 / Delete at the end / Ctrl+D
on empty marked a saved file unsaved, dropped redo; fixed, spex 102),
B-068 (S3: Left/Right didn't cross line ends; fixed, spex 103), B-069
(S3 Shift+click, patch parked), B-070 (S3 triple-click), Q-019 (smart
Home), Q-020 (selection collapse +1). Checked OK: Up/Down + PgUp/PgDn keep
the sticky column; drag-select; double-click a word; find-next leaves no
stale selection (it selects nothing, Esc, typing inserts at the match
start: unlike Sublime, not filed). NOT yet (pass 2): drag past the view
edge (auto-scroll, INVENTORY [T6-S4]); folds [T9-S1]; long_line.txt;
unicode word breaks (Q-018). Shift 1 (004501): found + fixed:
B-061 (S1: Enter / Ctrl+Backspace / Ctrl+Delete over a selection kept it,
next key replaced a stale range; spex 97, mouse double-click + keyboard),
B-062 (S2: Ctrl+Backspace / Ctrl+Left at end of line skipped a 1-char last
word; spex 15). B-063 (S2: Tab over a multi-line selection deleted the
lines; Shift+Tab unindented only the caret line): FIXED 20261016-022501,
spex 106, Q-022 (indent empty lines?). Q-016 (Enter with the caret in the indent). NOT yet: find-next
/ replace leaving a stale selection; folds [T9-S1]; Ctrl+arrows on
punctuation / underscores / unicode (only spaces are word breaks:
`skip_while_left` tests `ch == " "`, so a TAB or `foo.bar` is one word?);
PgUp/PgDn sticky column; smart Home; Backspace/Delete at line edges;
empty buffer / last line / `long_line.txt`; drag-select past the view.
Shift 20261016-010501 (a probe, not shift 2): B-066 (S3, tab not a word
break, fixed, spex 15); Q-018 (punctuation as word break?). Spex 15's scenario names say "Ctrl+Shift+Zight" (a botched rename of
"Ctrl+Right"; the keys sent are Ctrl+Right): S4 spex honesty, unfiled.
- **Stale selection** ([T4-S1], S1): double-click `bar` in `foo bar baz`,
  press Enter, type `x`. Same after Ctrl+Backspace, Shift+Tab, find-next and
  replace. Does the old selection survive and swallow the next keystroke?
- Ctrl+Backspace and Ctrl+Left at the end of `if x {` ([T3-S1]).
- Folds: put the caret inside a fold and type ([T9-S1]); Ctrl+Tab ([T4-S2]).
- Every movement and selection key against Sublime's behaviour: Home/End
  (smart home), Ctrl+arrows (word boundaries on punctuation, unicode,
  underscores), PgUp/PgDn and the sticky column, Ctrl+Home/End, select all.
- Edits: Backspace/Delete at line edges, Ctrl+Backspace/Delete, Enter with
  auto-indent, Tab and Shift+Tab on a selection, typing over a selection.
- Edge cases: empty buffer, first and last line, `long_line.txt`.

Shift 20261018-102501 (pass 2, folds + scroll; MOUSE: tree row clicks, View ▸ Set Fold Level dropdown, drag-select,
clicks / double / triple on the "… N lines" row; keyboard: Ctrl+Alt+[, Ctrl+H, Ctrl+Alt+Enter, PgDn/PgUp, Ctrl+End):
folds NOT-yets DONE, all OK: Replace All inside a fold (both matches written, fold kept; undo/redo keep it), Find Next
into a fold opens it, Set Fold Level 1 then Down/typing/Up (sticky column reset by typing: right), Backspace at the
start of the row after a fold joins into the hidden line and opens it, Shift+Down over a fold selects it whole,
Ctrl+C copies the hidden lines exactly, type-over + undo (the fold does not come back: Sublime-like, not filed).
A click on the summary row → header's end; double-click there selects `do` reversed (= Q-030/Q-054); triple-click
selects the header line and opens the fold. PgDn after a MOUSE drag → **B-307** (S4, FIXED contrib a028023: the
caret row / last line half under the horizontal scrollbar), **B-308** (S3, open, Q-079: PgDn/PgUp move the caret a
page but the view only follows to the edge), **B-309** (S3, FIXED contrib bdb328d: End on a long line hid the caret
under the vertical scrollbar). NOT yet: the wheel/thumb's max X offset vs B-309's margin (can the bar reach a caret
scrolled 22 px past the line?); B-307/B-309 at 150 % chrome zoom; "Set Fold Level with carets in several bodies"
(no multi-caret: moot).
Shift 20261018-104501 (code read during full-run half 1; spex honesty): **B-310** (S4, FIXED contrib db02912 / quillex e42e978: a caret move did not
restart the 500 ms blink, so a move in the off half left the caret hidden for up to 0.5 s AND its `:cursor` semantic
entry at the old place = the "drawn caret lags in spex" lead; spex 230). Upstream half: Scenic keeps ghost semantic
rows for hidden/removed ids (`qa/patches/B-310-upstream-semantic-ghost-entries.DRAFT.diff`). NOT yet: spex for B-307
and B-309 (possible once B-310 is in: the drawn caret is then current).
Shift 20261018-111501 (full run half 2; code read): the wheel/thumb's max X offset vs B-309's margin is FINE by
code: content width = widest line + 40, the follow puts the caret 22 px from the frame edge = scroll W + 32 − vw,
so 8 px spare and nothing is clamped back (no bug). Spex 231 (B-307) and 232 (B-309): see STATE / LOG 111501.
Shift 20261018-114501 (MOUSE: View ▸ Zoom + to 150 %, View ▸ File Navigator, tree row, drag-select; keys PgDn,
Ctrl+End): B-307/B-309 hold at 150 % chrome zoom (the editor's scrollbars are a fixed 10 px, zoom only moves the
frame): PgDn → {53, 1}, caret foot 1127 above the h-track 1135; Ctrl+End caret 1728..1730 left of the v-track 1738.
On the way: **B-311** (S3, peripheral, open: the Zoom + moves under the pointer, the 2nd click sets Tab Stops 12).
C-07 pass-2 NOT-yets: none left.

### C-08 · Clipboard everywhere (§7, §T7)
Status: **explored** (pass 1: 022501 keyboard + mouse, 025501 code read,
033501 by hand: keyboard + mouse; two-shift cap reached). Bugs: B-071
(FIXED), B-072 (S2, Q-023), B-073 (S1, FIXED 033501: invalid UTF-8 paste
crashed the pane), B-074 (S4: refused paste silent in contrib fields),
B-075 (S3, FIXED 033501: tree rename box had no paste), B-076 (S3, Q-023:
a pasted query ending in a line break finds nothing). Q-021 (copy/cut with
no selection), Q-023 (refined), Q-024 (right-click menu) wait. Verified
correct in 033501: unicode paste (ZWJ, flags, skin tones, RTL: caret after
20 graphemes, Shift+Left copies by grapheme); 108 KB / 1,500-line paste
(0.5 s, view follows, one undo, redo); Ctrl+V reaches only the focused
field (find bar open + document clicked → document; field clicked →
field); project query paste; rename paste by mouse. NOT yet (pass 2):
Ctrl+V into the replacement fields and the Save As name by mouse, Edit ▸
Paste while a pane field has focus, copy FROM the find bar / rename box
(Ctrl+C there), clipboard tool missing (`{:error, "Cannot find …"}` path).
Shift 20261017-014501 (pass 2, mouse + keyboard): **B-074 FIXED** (spex 146 + 33, red-checked);
the Edit-menu lead REPRODUCED by mouse → **B-157** (S3, blocked **Q-047**: Edit ▸ Paste / Select
All / Copy act on the document while the find bar or the project pane query has the keyboard);
**B-158** (S3, FIXED, spex 148: Ctrl+V did nothing in the Ctrl+P finder and Go to Line); the rename
box has B-157 too (paste lands in the open file). NOT yet: Ctrl+V into the Save As name by mouse; Ctrl+C
FROM the find bar / rename box; the clipboard tool missing.
Shift 20261017-021501 (pass 2, copy/cut FROM fields): Ctrl+C from the find bar query copies (OK);
Ctrl+X there → **B-159** (S2, FIXED in contrib TextField, spex 149: a cut never sent
`:text_changed`, so the find bar kept the old query and Save As's Save BUTTON wrote the name from
before the cut, `notes-old.txt` under a box reading `notes.txt`; covers the project pane's fields
too). Rename box (tree opened and Rename chosen BY MOUSE): Ctrl+C / Ctrl+X did nothing → **B-160**
(S3, FIXED in contrib SideNav, spex 150, red-checked). NOT yet: Ctrl+V into the Save As name by
mouse (Edit ▸ Paste, cf. B-157); the clipboard tool missing or FAILING. Code read (021501): a
crash via a tuple reason in `clipboard_failed/3` is REFUTED (contrib uses
`Quillex.Buffer.ContribClipboard`, string errors), but `clipboard.ex:200-205` takes the failing
tool's STDOUT as the reason (`System.cmd` without `stderr_to_stdout`), so `xclip -o` with no
selection owner likely shows "Paste failed: " with nothing after it. Repro idea: a copy BY THE APP,
then `qa restart` (kills the app's xclip owner), then Ctrl+V in the document and in the find bar.
→ REPRODUCED same shift: **B-161** (S3, blocked **Q-049**: red "Paste failed: " with no reason, in
the document and the find bar). Save As name: Ctrl+Z does nothing (box + document untouched, OK);
paste BY MOUSE is impossible: a click on the Edit icon CANCELS the picker (backdrop = Cancel,
`file_picker.ex:125`) → **Q-050**. C-08 pass 2 is DONE but for answers (Q-021/023/024/047/049/050).
- Copy, cut, paste in the editor and in every field. Copy/cut with no
  selection (Sublime copies the line). Multi-line and CRLF pastes, pasting
  into single-line fields, very large pastes.
- Is Ctrl+V handled by more than one field at once (unfocused fields too)?
- An empty QA clipboard; a clipboard set by `qa clip-set` with unicode.
- Leads from a code read (shift 20261016-015501, while the full spex ran;
  none reproduced yet, so try each by hand first):
  - Copy / Cut with no selection do nothing (`buffer_process.ex:139-140`);
    Sublime copies the line: raised as Q-021, don't fix before an answer.
  - Multi-line paste into a SINGLE-LINE field (find query, replacement,
    project query, Save As filename): contrib's direct-mode paste
    (`reducer.ex:544` → `insert_text_at_cursor` `:1789`) splits on `\n`
    with no `mode: :single_line` guard, so the field may grow real lines
    (INVENTORY [T1-S3]). A filename with a newline is the worst case.
  - CRLF paste into a direct-mode field: B-044's fix splits on `\r\n` in
    quillex's `editing.ex:233`, the buffer only; contrib's field split on
    `\n` alone would keep a `\r` in the query (then match nothing?).
  - Paste with an empty clipboard: "Pasted ''" feedback, and does an empty
    insert mark a clean file dirty (cf. B-067's `unless_unchanged/2`)?
    Likely: `{:insert, text, :at_cursor}` (`buffer_reducer.ex:285`) pushes
    undo and has no `unless_unchanged`. Repro: open a clean file, `qa
    clip-set ''`, Ctrl+V, `qa buffers` (dirty?), Ctrl+W (prompts?).
  - Tree rename box: is there any paste at all (B-032: no selection model)?
- Leads from shift 20261016-025501's code read (full spex run held the
  app; NONE reproduced yet: repro by hand first, then file):
  - Tree rename box has NO paste: it is hand-rolled (`side_nav.ex:846-921`),
    captures `[:key, :codepoint]` (`:588`), and has no `:key_v` clause, so
    Ctrl+V does nothing (no Ctrl+C/X, Shift+arrows, Ctrl+arrows either).
    Repro: `qa clip-set 'from-clip.md'`, View ▸ File Navigator, right-click
    a row ▸ Rename, `qa key ctrl+a ctrl+v`, shot, Enter, `qa files`. Ready
    patch `qa/patches/C-08-lead-rename-paste.diff`; staged spex scenario in
    `qa/patches/C-08-lead-spex-scenarios.exs.txt` (spex 33).
  - DONE 033501: rename paste → B-075 FIXED; invalid UTF-8 → B-073 FIXED;
    right-click confirmed → Q-024. (Kept below for the record.)
  - REPRODUCED end of shift 025501 → **B-073 (S1)**, patch not applied.
    Invalid UTF-8 on the clipboard: `ClipboardAdapter.paste_result`
    (`clipboard.ex:98`) never checks `String.valid?`, and FontMetrics'
    `String.to_charlist` raises on invalid bytes, so a paste likely CRASHES
    the editor (cf. B-016, S1). Repro: `qa clip-set $'caf\xe9 \xff\xfe'`
    in a buffer, Ctrl+V, `qa errors`, shot, `qa buf`. Ready patch (refuse
    at the boundary: "Paste failed: the clipboard does not hold UTF-8
    text") `qa/patches/C-08-lead-invalid-utf8-paste.diff`; staged spex
    (spex 102). Also try it in the find bar (contrib field path).
  - Right-click in the text does nothing (`text_field.ex:303`: gutter fold
    menu only): no mouse route to Cut/Copy/Paste but the top Edit menu.
    Confirm by hand, then raise Q-024 (draft: `qa/patches/C-08-lead-q024-draft.md`).
Pass 2 code read 20261017-145501 (during full run 101, nothing driven): the Linux / CUA clipboard keys are not
bound anywhere: Shift+Insert and Ctrl+Insert do nothing, Shift+Delete is a plain forward Delete (no cut) →
**Q-063** (recommend binding all three as Sublime does). NOT yet: replay Q-063's repro on :78; the same keys in the
one-line fields (find bar, rename box, Save As name box).
Pass 2 × UNICODE by MOUSE, shift 20261019-073501 (Edit menu for Paste/Copy/Cut/Undo, drags, tree right-click, File ▸
Save As + Save BUTTON; keys only for Ctrl+V/Ctrl+A in fields): all exact, no errors: Edit ▸ Paste of a CRLF clip with
precomposed + combining é, ZWJ family, flag, Hebrew, CJK, 👍🏽 (two lines, caret {2,14} by grapheme); a drag over the
family + flag → Edit ▸ Copy copies exactly those graphemes; Edit ▸ Cut, click, Edit ▸ Paste, Edit ▸ Undo ×2 (the 2nd
restores the selection); find bar query pasted = ZWJ family → 1/1, band over exactly the 3 boxes; Replace All by the
button with a pasted `🇯🇵x́` + one Edit ▸ Undo (count refreshes 1/1); tree Rename + Ctrl+V of a unicode name, Shift+Left
takes e+U+0301 whole, disk name exact; Save As name pasted (`👍🏽 中文 é🇯🇵.txt`) + Save button: name and bytes exact
(pasted CRLF saved as LF in an untitled buffer). Found **B-379** (S4, FIXED: a tab sized by graphemes, its label ran
into the ×; spex 275; = DUPLICATE of open B-316, now fixed by it) and **B-380** (S3, FIXED: the project pane's band was a grapheme count, 2 cells short
over `👨‍👩‍👧 tail`; spex 269 sc.3). Known and not refiled: B-098 (combining accent beside its letter), Q-051 (CJK boxes), Q-062
(find bar reopens empty). Measured: U+FE0F (❤️) draws its OWN box, one cell (`AB❤️CD` = 6 cells), as
`DisplayText.cells/1` counts it. NOT yet: quillex `excerpt/2` (`search_pane_model.ex:306`) on a LONG row with
emoji (grapheme cut); a combining mark in the pane's query.

### C-09 · Undo and redo (§T5)
Status: **explored** (pass 1: 033501 + 035501, two-shift cap; keyboard +
mouse via Edit ▸ Undo/Redo/Delete Line). 035501: found B-079 (S3, Ctrl+D
over a selection deleted only the caret line, undo lost the selection:
FIXED, spex 107), B-080 (S4, a status message covers the bottom row),
Q-028 (an automatic reload of a clean file wipes the undo history, by
design), Q-029 (rename box pre-select, left open by B-032). Verified
035501: Ctrl+Z/Ctrl+Y with nothing left are silent (no message); undo
after an external change while dirty + Reload from Disk (menu) restores
the edits, redo re-applies the reload; undo after Save As and after a
tree rename of the open file keeps the history and dirty state, Ctrl+S
writes the NEW path; Ctrl+Z in the Save As and rename boxes does nothing
to the box or the document; Ctrl+Backspace/Ctrl+Delete are one step
each; 100k file: 7 edits at the end undone by 10 rapid Ctrl+Z in ~4 s,
clean again, redo ~1 s a step (B-060's known cost), screen in sync.
Was: pass 1 shift 1 done (033501, ~15 min, keyboard + mouse
via Edit ▸ Undo/Redo). (204501, in passing: Ctrl+Y redoes (Q-007, spex 85);
every keystroke is its own undo step, Q-012 with the 100-step cap.)
Verified correct: undo past a save (dirty) and redo back to it (clean);
cut / type-over / Tab-over-selection / auto-indent Enter / find-bar Replace
All / 108 KB paste are one step each and restore text AND selection; redo
cleared by a new edit; Edit menu Undo/Redo by mouse keep the keyboard in
the document; histories are per buffer; undo of an off-screen edit scrolls
back to it; project Replace All into an open buffer (clean or dirty) is one
undo step there and keeps its unsaved edits. Found: B-077 (S4, the project
replace message counts in-memory-only files), B-078 (S3, no keyboard route
between tabs, Q-027), Q-025 (Ctrl+Z / Ctrl+Y in the find bar edit the
DOCUMENT, by design), Q-026 (Tab is always `\t`, no indent detection).
Cap verified by hand: 110 keys, 120 × Ctrl+Z → the first 10 remain (Q-012).
NOT yet (pass 2): undo across a tab switch mid-burst (moot while every keystroke is its own step, Q-012:
code read 20261017-164501), undo after a
fold, undo of a paste into a folded region, undo after the tree DELETES
the open file; there are no line-move commands to test.
Pass 2 code read 20261017-135501: a held Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z undoes / redoes ONE step → **B-224**
(S3, drafted, with held Ctrl+V and Ctrl+D). Folds across undo: `Folding.shift_after_edit/3` (B-179) moves folds
by the line-count change of any publish, undo included; header line edited → fold dropped. Looks right; replay
"undo of a multi-line paste above a fold" by hand once.
Pass 2 MOUSE 20261017-143501 (tree, gutter, Edit menu, prompt buttons by mouse): undo of a 3-line Edit ▸ Paste
above a gutter-clicked fold (hello.ex line 4) → fold moved to 7, Edit ▸ Undo → back on 4, clean, Redo → 7: ok.
Tree ▸ Delete of the DIRTY open file, then Edit ▸ Undo ×4 → buffer `! notes.txt`, clean; tab × still prompts
("deleted on disk… only remaining copy"), Save writes the original bytes back (hash ef3aafa9): ok. Held Ctrl+Z /
Ctrl+Y / Ctrl+V / Ctrl+D → **B-224 FIXED** (spex 189). NOT yet: undo across a tab switch mid-burst by mouse.
Shift 20261018-114501 (MOUSE: tab clicks, Edit ▸ Undo / Redo ×5): typing on tab 1, tab 2, tab 1 by tab clicks; Edit ▸
Undo ×5 undoes only tab 1 per character (`alpha one two` → `alpha on`), Redo ×5 restores it, Ctrl+Z on tab 2 only
touches tab 2, and undoing tab 2 back to empty clears its dirty mark. No bug. C-09 NOT-yets: none left.
- Grouping (does one undo remove a word, a line, a burst?), undo across
  save, undo after paste/cut/replace/replace-all, redo after a new edit, the
  100-step limit, undo restoring the selection and the caret.
- Undo after a project replace into an open buffer.

### C-10 · Find and replace in a buffer (§6a; §11 #9; [T5-S2], [T2-S4])
Status: explored (shifts 043501, 050501, 052501, 055501, 071501, 074501; two-shift cap; 204501 fixed B-034 per Q-010: Ctrl+Alt+Enter = Replace All, spex 86). 20261016-213501: **B-144** (S4, ready patch: a re-created find bar, e.g. any zoom step, shows a long query from its start, caret hidden). 20261016-225501: B-144 spex draft v2 run (red for B-150's reason); **B-150** (S3, FIXED: at 110 % a click in the left of the query box went through, keys typed into the DOCUMENT; the pane's overlay rect was stale after a zoom; spex 139). 20261016-232501: **B-144 FIXED** (spex 140, contrib TextField init); window resize with the bar open → **B-152** (S3, FIXED: the bar stayed at its old place, off a narrowed window, and its overlay rect was stale; spex 141). NOT yet: resize with the REPLACE row open, or while zoomed; the project search pane on resize. 20261017-023501 (pass 2, mouse + keyboard): resize with the replace row open (ok: moves, both fields take clicks), zoomed then resized (ok), a status message mid-replacement (ok: caret kept), the project pane on resize (ok). Found **B-163** (S4, open: a zoom step moves the bar's caret to the field's end; needs a TextField caret event → question first), **B-165** (S3, FIXED: in a narrow window beside a side pane the bar spilled over the pane and took its clicks; spex 151), **B-162** (S4, peripheral: zoom → resize → zoom out leaves a black gap in the top bar). Then an editor ~280 px wide → **B-166** (S4, open: the query hidden under its toggles). 20261016-234501 (code read during the full run): lead **Ctrl+S / Ctrl+G while the bar holds the keyboard** are dropped by SearchBar's catch-all (`search_bar.ex:416`), not yet reproduced (STATE next-up 0); B-074's paste error dies in the same catch-all. 20261017-064501 (regex, MOUSE: toggle, fields, Replace / Replace All buttons; project pane too): **B-178 FIXED** (quillex a999505: empty-preferring patterns `x*?` / `|x` were silently refused in the bar and skipped as stale in project Replace All; two causes, spex 87 scenario). Left: Next never selects a real match sharing a column with an empty one (lazy-pattern quirk, not filed). 20261017-113501 (B-209's NOT-yets; keyboard + MOUSE on the prompt buttons): Go to Line under a reload from disk → **B-212** (S4, FIXED shift 125501, spex 179: stale "1 to 340" hint; Enter clamps fine); its chords are all swallowed (= Q-056's rename-box question). Ctrl+W on the DIRTY buffer under Save As → **B-211** (S2, FIXED: Cancel/Discard on the stacked prompt refocused the DOCUMENT under the modal; spex 177). B-211's Discard half → **B-213** (S3, FIXED: the picker stayed up bound to the closed buffer; spex 177 sc.2). Checked ok by hand: the prompt's SAVE under Save As on an untitled buffer (one picker, writes "dirty", closes the tab, keys live after); Ctrl+Q under Save As does nothing (modal: fine). NOT yet: the finder (Ctrl+P) stacked over Save As (where do keys go?); Ctrl+W under Save As on a CLEAN file buffer (closes with no prompt: picker should close via B-213's cast path, unverified). 20261017-115501 (those NOT-yets; keyboard + MOUSE): Ctrl+W under Save As on a CLEAN file buffer: ok (buffer and picker close, keys live after). Ctrl+P over Save As → **B-214** (S2, FIXED: closing the finder, by Esc or by opening a result, handed the keyboard to the document under the modal; a Save click then also clicked through; spex 178; quillex 5dc0b24). Ctrl+G under Save As opens nothing; Ctrl+O stacks an Open picker (its Esc cancels both); Ctrl+N acts behind: all → **Q-057** (should chords act under Save As at all). By mouse: File ▸ Save As, click/double-click/drag in the name box, Save, double-click into `dir with spaces` and Save: all ok; a click on a FILE only highlights it and a double-click opens it (= Q-017, still open). NOT yet: Save As with the side pane or the project pane open; Save As at 150 % chrome zoom by mouse. 20261017-121501 (code read during full run 96, nothing driven): LEAD for that NOT-yet: `show_file_picker_save/2` blurs only `:buffer_pane`; unlike `keyboard_after_prompt/1` / `grant_keyboard/2` it never blurs the side pane or the find bar. Save mode only `request_input`s (`file_picker.ex:92-97`), SideNav and SearchBar keep theirs (`side_nav.ex:145`, `search_bar.ex:122`), and a focused SideNav acts on Up/Down/Left/Right/Enter (`side_nav.ex:1041-1080`: Enter navigates = opens the row). So: tree clicked (focused), Ctrl+Shift+S (root clause ~:409 acts whatever the owner), then ← → Enter in the name box probably ALSO move/collapse/open in the tree; with the find bar or the project pane focused, typed letters may reach their query too. Worse: Save As never sets `keyboard_owner` (Go to Line sets `:goto_line`, the finder `:file_finder`), so it stays `:side_pane` and the root's `keyboard_owner: :side_pane` clause (~:378) runs Ctrl+S / F / H / G against the DOCUMENT under the modal: Ctrl+S on an untitled buffer → `do_save` → a second Save As picker; Ctrl+G → Go to Line over Save As (B-214 saw none: there the owner was `:buffer`). Replay each (tree, find bar, project pane) × (Ctrl+Shift+S, File ▸ Save As by mouse). Fix direction (after replay): Save As takes the keyboard like the finder (an owner of its own, side pane + find bar blurred); its hide paths already `grant_keyboard(:buffer)`. Blurring alone is NOT enough: a re-render rebuilds the find bar with `focused: keyboard_owner == :search_bar` (renderizer :523) and the document pane with `keyboard_owner == :buffer` (:1513). SECOND LEAD from that: with Save As up the owner is usually `:buffer`, so anything that RE-CREATES the pane under the modal (Ctrl+= / Ctrl+- zoom: the root acts on them under Save As; a resize) may hand the document the keyboard behind the name box (B-211's symptom). Replay: `qa reset; qa type dirty; qa key ctrl+shift+s; qa key ctrl+=; sleep 1; qa type zz; qa buf` (+ `qa resize 1000 700` variant). THIRD: after a successful Save As, `save_buffer_as/2` focuses the document with a bare `put_child(:focus)`, not `grant_keyboard/2`, so a tree that held the keyboard before stays focused beside it (B-092's double focus). Fix for all three DRAFTED (not applied, 1 file): `qa/patches/C-10-save-as-takes-the-keyboard.DRAFT.diff` (owner `:file_picker`, blur tree + find bar on open, `grant_keyboard(:buffer)` after the write and after a failed write). 20261017-125501 (the LEAD replayed; tree opened + row clicked BY MOUSE, the rest keys): REPRODUCED → **B-215** (S2): Down under Save As moved the tree's focus ring, Ctrl+S stacked a 2nd Save As, one Enter saved twice and asked to replace the file just written, then tree + document both focused. The draft applied unchanged; spex 180 (2 scenarios, both shown red). After the fix, by hand: find bar holding the keyboard, Ctrl+Shift+S, `ab` → name box only (query kept `wor`); Ctrl+= under Save As → chrome 110 % behind, `zz` → name box only (pre-fix not replayed). B-212 applied too (drafts, spex 179). Project pane focused (query `spin`), Ctrl+Shift+S, `ab`, Down, Enter → saved `ab`, query kept, no result opened, owner `:buffer` after: ok. 20261017-131501: that Esc ALSO CLOSED the bar → **B-216** FIXED (spex 181); keyboard-after-Esc → **Q-059**. NOT yet (was): the Save As dialog stays 100 % at 110 % chrome zoom (peripheral, not filed); Save As at 150 % zoom by mouse. 20261019-013501 (pass 2 MOUSE-only: every bar control by click, opened from the Edit menu by click): Q-091 replayed (key + mouse, both skip the match at the caret; the → BUTTON too). **B-360** (S2, FIXED 607b59f, spex 266: after Edit ▸ Find / Find & Replace by click, or any menu opened + closed over the open bar, the first click on Aa also clicked the document: keys then typed into it; `{:dropdown_closed}` dropped the bar's overlay rect). **B-361** (S4, FIXED b839dee, unit: undoing Replace All lit the FIRST match, `1/5`, caret on the 4th). Ok by mouse: replace field click + type, Replace, ←, All, Edit ▸ Undo (one step for All), × (keys → document, caret kept), ▸ twice, double-click / drag-select in the query, a counter click; Edit ▸ Find Next with the bar closed does nothing, like F3 (added to Q-062). Hover by `qa move`: →, Aa, Replace, Replace All light up and show their tooltips (Replace All's sits fully inside the window): ok. NOT yet: the .* toggle right after a menu (same path as Aa, fixed by B-360, not separately replayed); right-click in the query. 20261019-015501 (MOUSE): both done, clean: Edit menu opened + Esc, then a click on `.*` lights it and keys stay in the query (`f.o` → 2/3, caret's match kept current); a right-click in the query does nothing (no context menu, as in the document: consistent; caret and focus kept). 20261019-060501 (regression sweep of B-373/374/375's caret rules, keyboard + MOUSE): ok by keys: a Shift+Left (backward) selection, Ctrl+F, Esc, Shift+Left extends it; Ctrl+H from a selected word, Tab, Enter replaces it and goes to the next match; double-clicked word + Ctrl+F + Shift+Enter/Enter step from the selection's edges. By MOUSE the bar's ←/→ after a document click still click the document under them (caret to line 2's end first, ← sticks, Enter then types a newline into the document) = **B-136** (blocked Q-040; re-sighting noted in the entry). Nothing new filed.
20261017-040501 (keyboard; pass 2 on the bar's one-line fields): **B-163 FIXED** (a zoom keeps
each field's caret + selection; spex 140 sc. 2); **B-172** (S3, FIXED: Shift+Home/End dead in
every one-line field; spex 153) and **B-173** (S3, FIXED: Ctrl+arrows moved one char; spex 154),
both INVENTORY [T1-S5]. NOT yet: Ctrl+Home/End in a field; the tree rename box replay of 172/173;
the side-pane re-creation route for B-163's caret (opening the pane takes the keyboard).
Shift 20261019-045501 (code read during the full run, no app): B-373's NOT-checked lead → **B-374** (S3, triage: Replace
of the last match / Replace All with none left / the project pane's replace into an open buffer keep the selection they
rewrote, `x b` after `foo`→`x`; ready patch `qa/patches/B-374_*.diff` + spex draft 271, both NOT run). NOT yet: with the
selection kept because it IS the seeded match, the caret sits at its START, so Shift+Right collapses `hello` to `h`
(pre-existing, S4, moving the caret would change F3/Shift+F3 stepping: not filed).
211501: B-045 + B-137 FIXED (query stops before Aa/.*; toggle click keeps the seeded
selection; spex 87). NOT yet: zoom shot, the gap click, the SearchPane twin layout.
Shift 20261016-203501 (no hands-on: the scheduled full spex run held the app):
B-045 + B-137 fix DRAFTED from code (`qa/patches/B-045-B-137-…DRAFT.diff`, untested;
the SearchPane query field has the same toggles-inside layout: check it too). Code
lead (project pane, C-04): a row / file Replace during the 150 ms debounce (or a
long search) splices the OLD results with the NEW query (`do_replace` uses
`view.query`): regex on + new query invalid → `{:ok, _} = compile` MatchError in
the store; valid → misleading "changed on disk" skips. Not reproduced yet.
Shift 20261016-201501 (mouse: bar buttons, document clicks, pane fields; keyboard:
Ctrl+H, Tab, Enter): Replace (one) vs the caret → B-134 (S2, BLOCKED: fix written
and held in qa/patches, needs B-136); B-136 (S3, blocked Q-040: a click on any bar
button also clicks the document under it when the document has the keyboard;
since B-133, → / ← by mouse step from the row under the button); B-135 (S4,
FIXED: semantic Replace button 21 px off; spex 135). Checked fine: project pane
query + replace fields by double-click and drag-select (typing replaces the
selection); PageUp on line 1 after a wheel scroll (B-126 sibling); File and Edit
menus at 900x600 with the project pane open (fit, drawn over the editor, clear of
the pane: DONE). B-137 (S4, open: a long query runs under the Aa/.* toggles,
caret hidden; same cause as B-045, the query TextField's frame spans the toggles;
the TextField draws its own box, so the fix needs the bar to draw the box).
NOT yet: the status strip under menus at 900x600.
Shift 20261016-194501 (mouse: Help menu/rows, toggles; keyboard: F3/Shift+F3/Ctrl+H):
DONE the Help menu over the bar (draws on top; no click-through, also at 150 % zoom);
zoomed chrome + bar + menu; F3 + highlight on zero-length matches (`^`: thin mark,
stepping wraps). Bugs: B-129 (S3, FIXED: About/Shortcuts closed → keys into the
document; spex 129; tree case → Q-039), B-130 (S4, FIXED: Ctrl+H in the bar did not
select the replacement; spex 130), B-131 (S4, open, peripheral: bar contents don't
scale with chrome zoom), B-132 (S3, FIXED: Shift+F3 dead with the document clicked;
spex 132), B-133 (S3, FIXED: F3 went on from the last match visited, not the
caret: after a click it jumped back up; spex 132 + unit). NOT yet: menus over the
project search pane / status strip (small windows); Replace (one) after a click
still replaces the STORED current match, not the one at the caret (check vs
Sublime); other modal closes from the bar (Ctrl+O cancel, Go to Line) → Q-039;
bar tooltip drawn over a modal scrim (S4, in B-129).
Shift 20261016-175501 (mouse): B-123 re-create lead CLOSED (the re-created
IconMenu re-sends dropdown_opened; no click-through). B-124 (S3, FIXED: a bar
opened by Ctrl+F/H was painted over the File/Edit/View menus; spex 125, paint
order via ScriptInspector). NOT yet: the Help menu over the bar; menus over
the project search pane / status strip; zoomed chrome + bar + menu.
Shift 20261016-172501: B-123 (S3, fixed: a View-menu row over the bar clicked
the bar's field; spex 124). B-035 draft applied + reverted (waits on B-123,
now in): re-applied the same shift, B-035 FIXED (spex 123). Lead: the bar's
overlay flag is not seeded on re-create. Bugs: B-022 (S3, fixed),
B-023 (S1, fixed: regex capture group crashed the buffer), B-024 (S2,
fixed: bar open + document clicked doubled Ctrl+Z / Ctrl+Shift+Z /
Shift+Enter), B-025 (S3, fixed 052501: a status message re-created the bar
at 0/0 with the toggles drawn off), B-027 (S2, fixed 055501: a status
message appearing OR clearing re-created the bar: replacement wiped, next
key overwrote the query), B-028 (S2, fixed 055501: Ctrl+F / Ctrl+H from
the clicked document with the bar open left the keyboard with nobody),
B-029 (S2, fixed 055501: Ctrl+F over a replace bar left a drawn row whose
clicks typed into the document), B-030 (S4, fixed 071501: Ctrl+F inside
the bar now selects the query).
Done 055501: Replace All by mouse (one undo step restores it; no status
message says how many were replaced: minor, not filed; check Sublime).
Zero-length regex (`^`, `a*`), by code (052501): one empty match per
position, Replace inserts at each; no loop. Same as Sublime. Not checked by
hand: the highlight of an empty match, and F3 stepping through them.
Done: regex toggle by mouse; grouped regex in the find bar AND the project
pane (`(ne)edle` → 51); undo/redo/Shift+Enter with the document clicked.
NOT yet: everything in the list below except the regex crash; Ctrl+Y in
the document with NO bar → Q-007 (062501, by code: no binding; confirm by hand);
the chrome-zoom half of B-035 by hand; F3 / highlight on zero-length matches.
Done 074501 by hand: Replace (one) + undo (one step each, matches
recomputed); replace with empty (one and all) + undo; Esc after Replace All
(bar closes, next key goes into the document); ▾ toggle keeps the typed
replacement across close/reopen and comes back with the query selected
(as Sublime's Ctrl+H: not filed; the toggle re-creates the query field,
new TextField pid each time). Found and fixed B-033 (button clicks dropped
the keyboard); filed B-034 (Replace All mouse-only → Q-010) and B-035
(side pane open wipes the replacement: the re-create path, confirmed).
Regex `$1` / `\1` written literally: confirmed → Q-009.
- **Regex crash** ([T5-S2], S1): a regex query with a capture group and no
  matches yet, then an edit that creates a match. Does the buffer process
  crash and come back with the file's original content, losing every edit?
- Case and regex toggles, invalid regex, empty query, no match, wrap,
  matches inside a selection, replace-all then undo, replace with empty.
- Does a status toast appearing or clearing reset the bar (replacement text,
  toggles, focus)? Type continuously while a toast appears.
- Keyboard route and mouse route for every control.

Shift 20261017-002501 (keyboard): Ctrl+S / Ctrl+G typed in the find bar did nothing → **B-155
(S3, FIXED**, spex 144); Ctrl+Shift+S from the bar already worked. The project pane already
passes Ctrl+S / Ctrl+G on (checked by hand, Go to Line takes the keyboard). NOT yet: the same
chords in the tree rename box, the Save As name box and the Go to Line box itself.
Shift 20261017-102501 (code read, full run held :78): in the tree RENAME box every app chord is
dead by construction: SideNav `capture_input([:key, :codepoint])` while renaming, and Scenic captures
are EXCLUSIVE (`scenic/lib/scenic/view_port.ex:2041`: a captured type never reaches the root's
request), so Ctrl+S / Ctrl+W / Ctrl+P / Ctrl+Shift+F / Ctrl+Tab fall to SideNav's catch-all
(`side_nav.ex:1086`). Not filed: replay on :78 first; then a Q (dead is safe; Sublime's global
bindings act from its rename panel) rather than a fix.
Shift 20261017-110501: REPLAYED on :78: Ctrl+S / Ctrl+P / Ctrl+Shift+F / Ctrl+W / Ctrl+N / Ctrl+Tab all dead while
renaming (name untouched, nothing lost) → **B-208** (S4, triage) + **Q-056**. Save As name box: chords act UNDER the
modal → **B-209** (S1, FIXED: Ctrl+N then Save wrote the new empty buffer; spex 176). NOT yet: Go to Line box; Ctrl+W
on a DIRTY buffer under Save As; the finder (Ctrl+P) stacked over Save As.
Shift 20261018-114501 (keyboard; prompt Discard by MOUSE): Ctrl+W on a DIRTY buffer under Save As stacks the close
prompt on the picker: Discard (mouse) closes both, clean; Esc returns to the picker with the keys in the name box;
Save (Enter) → **B-312** (S2, FIXED quillex 3ce733f, spex 233: a 2nd picker was added on top, the typed name ignored,
the file written as `untitled`). Ctrl+W on a CLEAN buffer under Save As closes buffer + picker (fine). Ctrl+P over
Save As: the finder holds the keys, opening notes.txt leaves Save As up for the ORIGINAL buffer, the name box keeps
the keys, Save writes the right buffer (fine; root `keyboard_owner` reads `:buffer` meanwhile: no visible effect).
Ctrl+O over Save As stacks an Open picker (2 `:file_picker`s): Open closes both, nothing lost (fine). Go to Line box:
Ctrl+N/W/S/P/O/H, Ctrl+Shift+F/S all inert, the box still works. Other root modals: under the close prompt, tab ×,
Ctrl+W and menu clicks raise no 2nd prompt. Spex honesty: **B-313** (S4, FIXED 2b20b52: spex 14's Ctrl+H check
passed with the find-only bar). C-10 NOT-yets: none left.
20261019-053501 (keyboard + MOUSE: Shift+Right, dclick, Edit ▸ Find / Replace in Project by click, All by click):
**B-374 FIXED** (239c121, spex 271: a Replace that left no match kept the selection over the rewritten text) and
**B-375 FIXED** (4aa2506, spex 272: Ctrl+F / Edit ▸ Find over a left-to-right selection flipped its caret to the start,
and on `foo bar foo` skipped the selected word for the next one; Replace now leaves the caret after its text). Undo /
redo across a Replace restores / drops the selection: ok. A project-pane result click into a buffer holding a selection
elsewhere: ok (B-373). NOT yet: Replace All's caret (kept, clamped; a keyboard-selected match leaves it at the old end
column: harmless, nothing deleted); the double-click caret convention = Q-030 / Q-054 (user).

### C-11 · Mouse in the editor (§T6; [T6-S1], [T6-S2], [T6-S3])
Status: EXPLORED (shift 20261017-004501: **B-115** FIXED, a drag held still past the edge keeps
scrolling, 50 ms tick in contrib TextField, spex 119 scenario 2; NOT yet: held ABOVE the view, and
past the left/right edge with word wrap off). Shift 20261017-023501 (mouse): held above (ok, 169 →
86 in 1.5 s), past the right edge (ok); in the GUTTER (the left edge with no side pane) it
stopped → **B-164** (S4, FIXED, contrib `past_text_edge?/3`, spex 119 scenario 3). NOT yet: a
drag held at the window's BOTTOM row in a maximised window (pointer can't leave the frame). (pass-2 mouse touch 20261016-151501: one-line fields → B-118 FIXED
(double/triple-click + drag, spex 122); tree rename box → B-119 S2 FIXED (a click opened the
file under it; spex 33); caret-by-click in the rename box and project search fields: DONE shift 20261018-114501 (MOUSE: pane query click mid-text → `abcXdefgh`, past the end appends, double-click selects the whole query; tree right-click ▸ Rename, click mid-name → `notesQ.txt`, no file opened, Esc leaves the disk as it was; all fine). Pass 1: 20261016-035501 mouse, 042501 code reading,
050501 mouse). Shift 20261016-140501 (mouse): B-081 FIXED (a drag past
the bottom or top edge now scrolls the view after the selection's end on
each pointer motion; contrib reducer + spex 119). Its second half, a drag
held STILL past the edge keeps scrolling, is B-115 (S4, open). Shift 050501: B-084 FIXED (tab-edge left-click folded line 1;
contrib + spex 109); B-087 (S3, drag released in the gutter beside blank
line 3 selected to line 4: FIXED, contrib + spex 111; blank lines still
count as `foldable?`); B-086 (spex 41 flake, search pane: FIXED, spex 110); B-081 has a
TOP-edge twin (drag into the tab bar: caret 2 lines above the view).
Verified OK by mouse: click into the document with the find bar open (caret
moves, typing goes to the document); double-click 漢字 selects both; a real
gutter click on line 1 still folds. Left as NOT-yet (pass 2): double-click
an emoji selects nothing (convention: ask before filing), RTL, drag past
the RIGHT edge, middle-click, horizontal scrollbar drag then click,
drag-and-drop of selected text. Earlier pass-1 notes: shift 1 done
(20261016-035501, ~15 min, mouse only). Found: B-081 (S3, drag past the bottom edge: no auto-scroll, the
selection ends on unseen lines, contrib), B-082 (S3, double-click on
non-ASCII letters: FIXED, contrib + spex 108), B-083 (S3, [T6-S1]: a
right-click on the first tab also opened the gutter fold menu, which
ate the next click: FIXED, contrib + spex 109), Q-030 (double-click puts
the caret at the word's START, deliberately: Shift+End / Shift+click
then drop the word), Q-020 note (Left/Right after a double-click).
Verified OK: double-click splits at `$ . / \ *` and selects `5` of
`$5.00`, `app` of `lib/app.ex`; `zero` before a U+200B; click after a
wheel scroll lands exactly ({30,10}); a gutter click on an unfoldable
line does nothing (gutter = fold toggle by design, `text_field.ex:302`);
a picker row half under the list's clip edge takes no double-click.
Shift 20261016-042501 (code reading only, the full run held the app):
B-084's fix + spex staged in `qa/patches/B-084-staged.diff`. New lead: a
drag-select moving LEFT into the gutter over a FOLDABLE line stops
extending (`handle_fold_hover`, `text_field.ex` ≈739-745, returns without
`do_handle_input` when the hovered gutter line is foldable, so the drag's
`:cursor_pos` is dropped); likely fix: skip fold hover while `text_drag`
or `scrollbar_drag` is set. Middle-click: no clause, ignored (fine).
NOT yet (shift 2): [T6-S1] LEFT-click at the tab edge (switches tab, OK
once; fold?) and the same y-less guard for other gutter clicks
(text_field.ex left-click fold toggle: check its y bound); drag past the
TOP and the right edge; double-click emoji (selects nothing today) and
RTL; middle-click; horizontal scrollbar drag then click; click while
the find bar is open; drag-and-drop of selected text (is there any?).
Was: todo (touched in shift 20261015-215501: "below the last line" done,
B-048 fixed, spex 23 tightened; past line end OK. The rest is unexplored.)
20261016-022501: B-069 Shift+click and B-070 triple-click FIXED (spex 104,
105; contrib reducer tests). Still unexplored: double-click on punctuation
and unicode words, drag past the view's edge, click after wheel scroll,
the gutter, [T6-S1] tab-edge clicks.
- Click the left edge of the first tab: does it fold the top line? Right-click
  there: does an invisible menu eat the next click ([T6-S1])?
- Click past line end, below the last line, in the gutter; double-click a
  word (with punctuation, unicode); triple-click a line; drag-select,
  including past the view's edge (auto-scroll?); Shift+click extends; wheel
  scrolling, then clicking accurately after a scroll; scrollbars.
- LEAD (code read 20261017-145501, during full run 101; NOT reproduced, so not filed yet): a click on the
  editor's scrollbar TRACK (above or below the thumb) is a TEXT click. `State.scrollbar_hit_test/2`
  (`contrib text_field/state.ex:1395`, `check_v_scrollbar_hit` ~:1446) answers `:y` / `:x` only on the THUMB;
  anything else on the bar is `nil`, and `reducer.ex:1119` then places the caret (end of the visible line under
  the pointer) and may start a drag-select ([T6-S7]). Expect: the caret stays, the view pages towards the click
  (Sublime / GTK; page vs jump-to-point is a question). Replay: `qa reset; qa bigfile 2000` (or a long fixture),
  open it, `qa shot` to find the bar's x and thumb, `qa click <bar x> <well below the thumb>`, then `qa buffers`
  (cursor moved?) + shot; the same for the horizontal bar on `long_line.txt`. File it (S3: a click lands in the
  wrong place), and raise page-vs-jump as a question if the fix needs it. Spex DRAFT (unrun, number 191 RESERVED):
  `qa/patches/C-11-lead-scrollbar-track-spex-191.DRAFT.exs` (spex 22's frame coordinates; caret stays 1:1).
  → **Replayed shift 20261017-155501 (mouse): REPRODUCED → B-227 (S3) FIXED** (contrib: track click pages one
  viewport, caret/selection untouched; spex 191, 3 scenarios; contrib unit tests). Page vs jump, auto-repeat: Q-064.
- LEAD 2 (code read 20261017-145501, [T6-S6], NOT reproduced): a click INSIDE an open dropdown still runs the
  root's focus routing (`handle_regular_left_press/3`, `qlx_root_scene.ex` ~:777: below the top bar and no modal
  → `grant_keyboard(:buffer)`), whose `:buffer` branch puts `{:set_overlay_open, false}` (~:4049): that wipes the
  dropdown-bounds gate `{:dropdown_opened, _, bounds}` set (~:3418), and IconMenu never re-announces an unchanged
  dropdown (contrib `icon_menu.ex:286`: same menu + bounds → no event). The View menu STAYS open after a toggle,
  so the 2nd toggle click may also land in the document. Replay: `qa reset; sleep 0.5; qa type 'hello world'; qa key
  ctrl+home; qa click 1947 17; qa click 1770 122; sleep 0.5; qa click 1770 122; qa buffers` (cursor still 1:1?),
  shot, Esc. If the caret moved: S3 (a click lands in the wrong place; B-123 fixed the find-bar half of this).
  Also: drag the View menu's text-size slider TWICE (`qa clickables` for it): the 2nd press may start a text
  drag-select in the document under the menu (`qa buffers` selection).
  → **Replayed shift 20261017-153501 (mouse): NOT reproduced.** Two Word Wrap clicks with the menu held open:
  `word_wrap` true then false (both landed), caret 1:1, no selection, no errors. **Slider half replayed shift
  20261017-155501 (mouse): NOT reproduced**: Text Size knob dragged 3× and its track clicked once with the menu held
  open (24→31→27→21→64), document caret 1:1, no selection, no errors. LEAD 2 closed.

- **Pass 2, shift 20261018-120501 (MOUSE-first):** horizontal scrollbar thumb dragged on `long_line.txt`, then a
  click → `{2, 1441}` exactly, caret untouched by the drag (ok; a scrolled glyph shows in the 10-px text padding
  beside the gutter, as in Sublime/VS Code: not filed). Middle-click in the text: ignored, keys still reach the
  document (ok). Drag-and-drop of a selection: none, a press inside a selection starts a new drag-select (a missing
  feature, Sublime moves the text: not filed, no features approved). Gutter click beside BLANK line 3 →
  **B-314** (S3, FIXED contrib 786a30d, spex 234: an invisible fold, Up/Down skipped the line; Ctrl+Alt+[ too).
  Folded block by mouse: click on "… N lines" → end of the header (ok); Shift+click across it, Ctrl+C copies the
  hidden line (ok); drag-select over it, type, Ctrl+Z (ok, the fold is not restored). Held drag at the window's last
  row (y 1199, a maximised window's floor): no autoscroll (pointer still inside the frame); the wheel is the route
  → **B-315** (S3, FIXED contrib 8164c0c, spex 235: the wheel scrolled the view, not the selection). NOT yet:
  Shift+wheel (horizontal) during a drag; a wheel during a WORD (double-click) drag; Q-038 (emoji double-click).
  C-11 pass 2: no NOT-yets left beyond these three.

### C-12 · Tabs and buffers (§4)
Shift 20261019-013501 (pass 2 keyboard-only, a 5-minute start): three Ctrl+N buffers; Ctrl+Tab, Ctrl+Shift+Tab, Ctrl+PgDn/PgUp, Alt+1 all do nothing = **B-078** (blocked on Q-027), re-confirmed; no errors. NOT yet: the rest of the keyboard-only angle (Ctrl+W on each kind of tab, the close prompt by keys only, Ctrl+N/Ctrl+O focus after).
Shift 20261019-015501 (pass 2 KEYBOARD-only, that NOT-yet; mouse only to open the tree and give it focus): CLEAN, no bug.
Ctrl+W on a clean untitled, a dirty untitled (Enter → Save As → name by keys → written + closed; Esc in that Save As →
tab kept, NO leftover close: a later Ctrl+S Save As only saved), a dirty read-only file (Enter → "Save failed: permission
denied", tab kept dirty, file untouched, keys live), a Ctrl+P preview, dirty `unicode.txt` (Enter = Save: bytes exact
but the typed `u`), a unicode Save As name (`résumé ☕ 日本.txt`, exact bytes). Ctrl+W / Ctrl+N / Ctrl+O from the TREE,
the FIND BAR and the PROJECT PANE: one keyboard owner every time (focus probe), the bar re-counts on the new active
tab; Esc on the prompt → the document (= Q-059). Ctrl+W inside the Ctrl+P finder does nothing (modal). Prompt by keys:
Tab / arrows do nothing, Discard has no key = **Q-060** (re-confirmed). Open picker has no type-ahead and Ctrl+Shift+T
reopens nothing → **Q-093**. Keyboard-only angle: DONE. Then hostile timing × disk under the prompt: a dirty file rewritten / deleted /
replaced by a DIRECTORY by another program while its close prompt is up → Save overwrites / writes back / fails with
"that is a folder, not a file" (tab kept dirty): all ok. A mouse drag HELD through Ctrl+W → **B-362** (S4, FIXED, contrib
28b8fe1 + quillex fbd0b34, spex 267: the drag carried on into the next tab and selected text there). Held through Ctrl+P
(open another file): replayed after the fix, ok (no selection, caret {1,1}). NOT yet: a tree open / Ctrl+N mid-drag
(same path); a SCROLLBAR drag held through Ctrl+W between two LONG tabs (cleared by the fix, not replayed).
Shift 20261019-021501 (held drags, MOUSE press/move/release + chords): the SCROLLBAR thumb held through Ctrl+W between two
400-line tabs: clean (the next tab stays at line 1; control: a plain thumb drag scrolls to line 139). Held drags × EDITS that
shorten the text: Ctrl+Z of a 7-line paste → **B-363** (S4, FIXED quillex ad95e4a, spex 268 + unit +2: the buffer kept the
anchor `{10,10}` in a 6-line text; `select_range` now clamps both ends). After the fix also ok: the clean file shortened ON
DISK mid-drag (auto-reload → `{5,1}..{2,5}`); Ctrl+A + Delete mid-drag (no selection: the pointer maps to the caret). Fold
toggled (Ctrl+Alt+[) under a drag anchored in the block: the "… 1 line" row is lit for a selection ending INSIDE the hidden
line (B-205's rule; typing removes what is lit plus that line's head: not filed). A selected line break draws nothing (= Q-089).
Ctrl+X mid-drag (selection cut, mouse moved on): `{3,1}..{1,7}`, valid (Sublime would carry the anchor THROUGH the edit, to
`{2,5}`; a clamp keeps it at the text's end: a fine point, not filed). A held drag through a wrap toggle: UNREACHABLE (shift 20261019-023501, code read): Word Wrap has no key binding (only View ▸ Word Wrap, a click, and the left button is already held); the drag anchor is a SOURCE `{line, col}` (contrib `reducer.ex` ~:1300) and the pointer maps through the current display rows, so a wrap change could not skew it anyway.
Shift 20261017-175501 (pass 2, MOUSE-only, mostly at 900×600; keys only to dirty a buffer): × on a clean tab whose file
was deleted → prompt, Save writes it back and the tree re-shows it (ok); × on the LAST tab, file deleted → prompt, Discard
→ fresh untitled (ok); tab menu Close Other Tabs with a dirty one → per-file prompt, Save writes + closes (ok); 14 tabs
from tree double-clicks, wheel-scrolled bar (ok). Found **B-237** (S3, FIXED: the tree's accent bar stayed on the
previous file after a tab switch or a tree open; spex 198) and **B-238** (S3, FIXED: closing a background tab threw a
scrolled bar back to the active tab; spex 199). Dragging a background tab reorders without activating it → **Q-066**.
Then: Ctrl+W on the active tab with the bar scrolled away → the new active tab is scrolled into view (ok, after
B-238); a tab dragged past the bar's edge drops in the last visible slot, no auto-scroll → Q-066 (b). NOT yet: the tree's vertical
scrollbar + resize handle overlap the rows' right edge at 900×600 (S4 look, unfiled); middle-click (Q-032).
Shift 20261017-200501 (MOUSE, 900×600): that overlap was more than a look: with the tree wheeled down, a drag on the
visible thumb just above/below the ↔ pill resized the sidebar (the pill's hit rect was 52 px tall, bubble 24) →
**B-250** (S3, FIXED, spex 203, quillex 0c78549); the project search pane's results thumb is fine after it too. Left:
a track click UNDER the drawn bubble goes to the pill (by design of the overlap).
Pass 2, shift 20261017-133501 (MOUSE: tree chevrons + double-clicks, tab menu): the twins lead REPRODUCED:
`twins/left|right/same_name.txt` → two identical tabs, no hover tooltip, and the batch prompt says
`"same_name.txt"` for either → **Q-061**. On the way: the tree kept its focus ring after a document click →
**B-220** FIXED (spex 185). NOT yet: long names that differ only at the END (`…_v1.txt` / `…_v2.txt`) in tabs;
Go to Line key repeat (S4, unfiled).
Shift 20261017-135501 (CODE ONLY: full spex run 100 held :78): the END-truncation lead is real by arithmetic
(19 characters fit a 200 px tab; `quarterly_report_v1.txt` / `_v2.txt` both draw `quarterly_report...`) → added
to **Q-058** as option (e), middle ellipsis; replay by hand. Go to Line key repeat → **B-221** (S4, drafted). That
started a KEY-REPEAT SWEEP of every keyboard owner: **B-222** (S3, Open picker arrows), **B-223** (S4, held F3 /
Shift+F3 / Shift+Enter), **B-224** (S3, held Ctrl+Z / Ctrl+Y / Ctrl+V / Ctrl+D in the document). All four have a
fix + spex DRAFTED in `qa/patches/` (dry-run clean, not compiled). Swept and fine: SideNav, IconMenu, SearchPane,
the Ctrl+P finder, every movement / Tab / Backspace / Delete key in the document; ConfirmDialog press-only (right).
NOT yet: the one-line fields' own Ctrl+V / Ctrl+Z on repeat (non-store-backed `process_input`).
Shift 20261017-025501 (pass 2 hostile timing, CODE ONLY: the full spex run held the app):
**B-167** (S1?, triage; ready patch): `close_stale_preview/2` closes the old preview from the
scene's cached Ref, which can lag a keystroke; every other close path fresh-reads. Batch close,
reload-if-clean and Ctrl+W fresh-read (checked). NOT yet, from code: tab labels are the bare
basename (`renderizer.ex` `tab_label/1`), no tooltip, no path anywhere on screen, so
`twins/left|right/same_name.txt` open as two identical tabs and the quit prompt lists the name
twice: reproduce, then a question (Sublime/VS Code add the folder to duplicate names). Long
names truncate at the END (`tab_bar/renderer.ex` `truncate_label/3`): `report_final_v1.txt` and
`…_v2.txt` may look the same. Go to Line ignores key repeat (action 2: held Backspace deletes one
digit; Ctrl+P's popup takes repeats): S4, unfiled.
Spex honesty (read): 52's switches and "activate by index" click the tab
(`Integration.trigger_action/1` → `SemanticHelpers.click_tab_by_label/1`), close via File ▸ Close: honest.
Status: explored (pass 1 cap: 20261016-052501 + 055501). Shift 063501
finished B-092 (FIXED 00a4b49) and its siblings B-094 (S2, FIXED 1299929:
unsaved / quit / tab-context prompts, About, Shortcuts), found and fixed B-093 (S3,
a1ab2ad: Ctrl+F / Ctrl+H / Ctrl+G / Ctrl+S were dead while the tree was focused). Shift 055501 ran
the scheduled full spex suite, so it was code reading + one repro: B-092
(S2, Ctrl+P / Ctrl+G / Ctrl+O popups from a focused tree leave tree AND
document holding the keyboard; B-037's family), Q-033 (Ctrl+O always
starts at the cwd). Code-read, not driven: a dirty preview is promoted by
`surviving_preview/2` on the next buffers publish (a Ctrl+P inside that
window would close it with a stale clean ref: `close_stale_preview` uses
the scene's copy, not `refresh_buf_ref`; tiny window, unfiled); the
Ctrl+P popup and Go to Line ignore Ctrl+V (no clause; check by hand) and
Go to Line ignores Backspace key-repeat (action 2). Bugs: B-088 (S2,
FIXED 529308c, spex 112: Ctrl+P / a search result on an already-open tab
made it the preview, the next one closed it), B-089 (S3, open: symlinked
dir mid-path → 2 buffers; fix needs both sides of the tree path
comparisons), B-090 (S4, FIXED 8b3df2a: `untitled-2` after Close All / last close), B-091 (S3,
FIXED 72be0b2 + contrib 3116076, spex 113: the only tab could not be closed by Ctrl+W / ×).
Questions: Q-031 (Ctrl+S over a file changed on disk is silent), Q-032
(middle-click close, dbl-click empty bar, "Close" in the tab menu).
Done 052501: preview slot by Ctrl+P (keyboard) and result clicks (mouse);
33 tabs opened by the picker's KEYBOARD route (Down/Enter): bar scrolls to
the active tab, wheel scrolls it both axes, tabs clickable after; tab menu
by mouse: Close Tabs to the Right (30 clean tabs, ok), Close All with a
dirty tab (batch prompt, Q-001 slice 2 not done), "to the Right" disabled
on the last tab; × on a non-active tab keeps the active one; drag-reorder
works; closing the active middle tab activates its right neighbour, which
takes the keyboard. Notes: the Open picker always starts at the project
root (Sublime remembers the last folder: Q?); no overflow hint that tabs
are hidden to the left; one Ctrl+Z after typing `ok` undid only `k` (known: Q-012).
NOT yet (shift 2): close/reopen with the tree; a tab whose file is deleted
then the last-tab close; 30+ tabs at 900×600; dirty preview tab + Ctrl+P;
keyboard tab switching (blocked, Q-027).
Pass 2, shift 20261018-122501 (unicode / hostile / scale / rapid input; MOUSE: tree double-clicks, tab clicks, ×, prompt
buttons, wheel; keys: Ctrl+W, Ctrl+N, Ctrl+S): tabs for `☕`, CJK, Hebrew, NFD `résumé café déjà`, `tab⇥name`, leading /
trailing space, a 62-char name: all open, close, save (CJK/Hebrew/emoji tofu = B-001). **B-316** (S4, open: a ZWJ /
skin-tone emoji name is sized by graphemes, drawn by codepoints: the label runs under its ×). Dirty tab whose folder is
renamed away → "Save failed: no such file or directory"; folder chmod 000 → "permission denied", and the close prompt's
Save then keeps the tab open and dirty (no loss). 26 tabs at 900×600: wheel to the start, click, Ctrl+W ok. **B-317** (S1,
FIXED: five Ctrl+W back to back crashed the root scene, spex 236), **B-318** (S4, FIXED: two quick Ctrl+W on a dirty tab
stacked two dialogs, spex 237). Double-click on a clean tab's ×: one tab closes, no error. NOT yet: B-317's leads
(`refresh_buf_ref/1` at :2732/:3517); Sublime closes one tab per Ctrl+W TAP and per held repeat (Quillex drops taps
inside the snapshot lag and ignores key repeat: question?); 30+ tabs by keyboard; the tab menu under a burst.
Pass 2, shift 20261018-125501 (code read during the full run, then MOUSE right-click + keys): B-317's leads read:
the batch prompt's `refresh_buf_ref/1` (:2732, :3517) is safe (the tab menu swallows keys; B-318's guard covers the
batch prompt; the Save As picker's close clears the queue). **B-319** (S1, FIXED, spex 238): Ctrl+W then a right-click
on the same tab in one burst crashed the root building the tab menu (`nil + 1`). Q-080 filed (held Ctrl+W). Tab strip
keeps the selected tab visible (`ensure_selected_visible`). Ctrl+W + Ctrl+S burst → **B-320** (S4, open: "Save failed:
unknown POSIX error: not_found"). NOT yet: 30+ tabs by keyboard on :78.
Pass 2, shift 20261018-132501 (code read during full run half 2, then raw key bursts; no mouse): the root's document
shortcuts after Ctrl+W (`do_dispatch_to_active_buffer` :997 strict match: Ctrl+D, Ctrl+End) did NOT crash in 3 bursts
(not filed); Ctrl+S still = B-320 (fix + spex drafted). NOT yet: Ctrl+W + Ctrl+Shift+S burst (Save As for the closed
buffer, then an existing name: :4934 MatchError?), 30+ tabs by keyboard.
Pass 2, shift 20261018-140501 (raw key bursts; MOUSE: File ▸ Save As + Cancel, prompt buttons): **B-320 FIXED**
(9688c0f, spex 239). Ctrl+W + Ctrl+Shift+S → **B-321** (S1, FIXED aa01360, spex 240: Save As bound to the closed tab,
Save onto `notes.txt` crashed the root). Spex 236 red once → **B-322** (S1, FIXED 01acb00, unit test: `call_buffer`
`:noproc` on a pid the Registry still lists; every B-317-style `:not_found` check shared it). Ctrl+W on a DIRTY tab + a
chord: Ctrl+A/Z/V act on the document behind the prompt (type-ahead, not filed); Ctrl+F → **B-323** (S3, open: the find
bar opens above the prompt's scrim and takes the keyboard). NOT yet: Ctrl+H/G/P/Shift+F bursts after a dirty Ctrl+W on
screen; 30+ tabs by keyboard.
Earlier leads (code reading, shift 20261016-042501):
- B-085 (S1): a RELATIVE symlink resolved against the cwd: FIXED (67abeae).
- A symlinked DIRECTORY mid-path is not resolved (`PathIdentity` reads
  only the last component): `links/nested_link/x` and `nested/x` open as
  two buffers for one file? Then edit both and save: who wins?
- Preview hijack: `open_preview_at` / `open_file_finder_preview`
  (`qlx_root_scene.ex` ≈2209, ≈3703) set `preview_buf_uuid` to whatever
  `FileAPI.open` returns, also an ALREADY-OPEN normal tab: click a project
  search result (or Ctrl+P a file) that is open as a normal tab → it turns
  italic, and the next result click closes it (if clean). Repro, then fix =
  keep the old preview when the buffer was already in `state.buffers`.
- Open the same file twice (from the tree, from Open, via a symlink); the
  preview slot (does it hijack an already-open tab?); switch by keyboard
  and mouse; reorder; 30+ tabs; tab context menu; close all and reopen.
Pass 2, shift 20261018-142501 (raw key bursts; MOUSE: hover/click the last tab's ×, prompt Esc): **B-323 FIXED** (57de94a,
spex 241): Ctrl+W on a dirty tab + Ctrl+F/H/G/P/O/Shift+F in one burst opened the overlay over (Shift+F: instead of) the
prompt; one guard on all six openers. Clean-tab bursts = type-ahead on the tab left (fine). **30+ tabs by keyboard DONE**:
33 tabs by Ctrl+N, the strip follows each; typing into the last → **B-324** (S4, FIXED 52369c0 + contrib 81cc0d4, spex 242:
its × cut in half, drawn as `›`, and the tab unregistered by a 2e-13 float). NOT yet: Ctrl+N behind Ctrl+W (dirty) makes a
tab behind the prompt (left as type-ahead); the same strip at 900×600 with a dirty last tab; Ctrl+Shift+S burst on a DIRTY tab.
Pass 2, shift 20261018-145501 (raw key bursts; MOUSE: tab ×, prompt Save/Discard, Save As name + Save at 900×600): ALL THREE
NOT-yets clean. Ctrl+W (dirty) + Ctrl+Shift+S: prompt alone (B-323's guard holds). Ctrl+W (dirty) + Ctrl+N: the new tab
opens behind the prompt; Save (mouse) writes and closes the RIGHT buffer, keys then go to the new tab; Discard likewise.
A letter in the same burst reaches the tab being closed (race, type-ahead: not filed); on a SETTLED prompt letters and
Ctrl+A/V/Z do nothing. 15 tabs at 900×600, last one dirty: whole, × clickable; × → prompt → Save → Save As → file
written, strip re-aligns. C-12 pass 2 has no NOT-yets left.

### C-13 · Unicode and the text model (§T8; B-001; [T8-S1], [T8-S2])
Status: explored (pass 1: 20261016-070501, 20261016-103501). Pass 2 code read 20261017-042501: B-177 (S3, [T4-S7]: TYPING 👍 then 🏽 / a flag / ZWJ / U+0301 mid-line puts the caret one grapheme too far; doc + one-line fields; draft patch; replay on :78). 20261017-050501: **B-177 FIXED** (replayed with RAW per-codepoint events: `qa type` sends a grapheme as ONE event and cannot see it; the contrib draft missed `insert_char/2`, the path one-line fields type through; spex 157 + `RealKeys.codepoints/1`). Bugs: B-095 (S2, FIXED: wrapped indented line lost its indent,
Shift 20261016-175501: B-125 (S3, open: wrap ON pushes the caret below the
view; Ctrl+End at the end does not scroll; found via spex 04 / B-019).
Shift 20261016-181501: B-125 FIXED (settings reflow keeps a visible caret in
sight); B-126 found + FIXED (a motion key that leaves the caret in place
scrolls to it; spex 126). NOT-yet: wrap toggled with the caret mid-wrapped-row
near the top; font/zoom change with wrap on (same path, unchecked by hand).
clicks one indent left), B-096 (S3, FIXED: click after a mid-line tab
landed up to 3 columns left). Q-034 (invisible zero-width characters).
Done, by mouse + keyboard: word wrap with an 8-space indent (draw, click
on rows 1 and 2, typing); decomposed `é` Backspace (whole cluster: ok);
Right / Shift+Right over 👍 👍🏽 ZWJ family and 🇳🇿 (one step each, caret
and selection drawn right); ZWSP line (steps ok, stop invisible → Q-034);
caret across tabs by keys (ok), clicks after tabs (B-096); `crlf.txt` End
+ type + Enter + Ctrl+S (ok: no `\r` in the buffer, every line saved CRLF,
[T8-S2] closed by B-014); forward Delete over 👍🏽, ZWJ family, 🇳🇿 (one
cluster each) + Ctrl+Z ×3 (restored, clean again); double-click on the
CJK run (whole run), on decomposed `café` (whole word) and on `emoji`;
Ctrl+Right/Left over the CJK line (start of next word, as elsewhere).
Shift 103501 (mouse): find `café` precomposed vs decomposed (no
normalisation, as Sublime; `cafe` matches the decomposed base letters:
codepoint search, as Sublime); a click after the decomposed `é` and after
the emoji run lands right; status-bar column counts graphemes, as the
caret does; decomposed accent drawn beside its `e` (B-098, S4, renderer);
double-click on an emoji selects nothing, on punctuation the neighbouring
word (Q-038).
NOT yet: Ctrl+arrows ON an emoji (between two emoji); tab width ≠ 4 (slider) with clicks and wrap; an indent
wider than the row and char-wrap `"abc  def"` (B-095 entry's lead; code
reading 072501: in `Wrapping.place_word`, when a row breaks right before
a double space, the empty word lands on an empty `current` and vanishes,
so that break eats TWO spaces; check the click/caret map on the next row);
`expand_tabs` counting codepoints, not graphemes (B-096 entry); search /
replace over combining marks; RTL clicks; End on a wrapped row goes to the
end of the SOURCE line (Sublime: end of the visual row; question?). **Shift 20261017-231501 (pass 2, keyboard + MOUSE):**
the double-space break → **B-256 FIXED** (caret + selection hang past the row end; spex 208); End on a wrapped row →
**Q-072**; a click on a hanging space / Down-then-Up from one lands one column short → **B-259** (S4, FIXED same shift). Checked ok
by hand under wrap: Down from the hang clamps to row 2's end, Ctrl+Right/Left from it, clicks past a row's end clamp
to the row, double-click on the hang selects the word left of it (direction = Q-030/Q-054). NOT yet: Backspace /
Delete at the hang; search highlights over hanging spaces; a long run of spaces pinned at the right edge.
- Word wrap on, with indented long lines: indentation on screen, and caret,
  click and selection positions on those lines ([T8-S1]). CRLF files:
  caret and typing next to the `\r` ([T8-S2]).
- `unicode.txt`: move the caret and select across combining characters,
  emoji with skin tones and ZWJ, flags, CJK, RTL; delete them with
  Backspace and Delete. Columns in the status bar vs graphemes.
- Tabs: caret movement across a tab, tab width setting, mixed indentation.
- NOT yet (lead, shift 20261017-092501, code read): a LONE `\r` mid-line (`printf 'one\rtwo\n'`; no fixture
  has one) stays text by design (B-014) and reaches the text primitive raw: how does it draw, does Right
  over it visibly move the caret, does Ctrl+Right treat it as a word break? Sublime draws `<0x0d>`.
- Shift 20261017-220501 (pass 2, keyboard + MOUSE): the lone-CR lead → **B-255** (S2, blocked Q-071): `\r` is measured
  as one column but DRAWN as a line break: the rest of the line overprints the next one; a CR-only (classic Mac) file
  shows N rows under one line number, and a click on a drawn row puts the caret (and the typing) in row 1's word.
  Ctrl+Right treats `one\rtwo` as one word. The wrap double-space lead (from 072501) → **B-256** (S4, open: the map
  skips both spaces right, but the caret BETWEEN them draws at the next row's col 1, a dead Right press; the fix also
  needs the caret x past a row's end). Checked OK: Ctrl+Left/Right, Ctrl+Backspace/Delete, Ctrl+Shift+Right between
  `👍🏽☕🇫🇷` (graphemes whole; the emoji run is one word, stops at word starts as for text); tab width 5 set BY MOUSE
  (View ▸ Tab Stops slider): stops drawn at 5/10, clicks inside a tab land on the nearer edge (lines 1–2), and on a
  WRAPPED row 2 the tab expands from the row start with clicks agreeing. B-254's leftover → **B-257** FIXED (spex 207
  sc.2). NOT yet: a lone CR in the one-line fields (= B-076/Q-023); the find bar hides the end of a match on the top
  rows (it overlays the document's top right).
- Shift 20261017-222501 (code read only, full run 105 held :78): B-256 DRAFTED (`qa/patches/B-256-…DRAFT.diff`);
  the same map also predicts a commoner face: a space typed AT the wrap point draws the caret at col 2 of the row
  (to reproduce first). NOT yet: whether `SemanticProbe.dump(:cursor)` exposes the caret for spex 208's oracle; `:char`
  wrap mode rows that START with spaces (the map skips them as if swallowed; is `:char` reachable?).
- Shift 20261017-234501 (code read only, full run 106 held :78): wrap leftover "search highlights in a hang" →
  **B-260** (S3, DRAFTED: a match the wrap breaks is one rect the whole match wide on its FIRST row, past the row's
  end; its next-row part unlit) and, reading the same painters, **B-261** (S3, DRAFTED: a selection / match band
  over a MID-LINE tab is measured with tab stops from the slice, not the row). Neither reproduced yet: repro steps
  in the entries; drafts + tests in `qa/patches/B-260-*`, `B-261-*` (apply B-260 first). Click / Shift+click / drag
  Shift 20261018-003501: **B-260 FIXED** (repro by mouse-toggled Word Wrap; spex 209); B-261 next (stalled on opening
  unicode.txt: the Open picker has no End → **B-263**).
  onto the hang all go through `State.click_to_cursor/2` (B-259's fix covers them: by reading). NOT yet: Backspace /
  Delete at a hanging caret on :78 (buffer-level, expected fine), a long run of spaces pinned at the right edge:
  by reading, `Wrapping.place_word` swallows EVERY space of a run at a break, and the hang clamps at the content
  width (1912 px at 2000 wide, B-256's replay) while a FULL row is 132 × 14.4 = 1900.8 px: only the first hanging
  space is a distinct caret spot, so with 3+ spaces at a full row's break the 2nd.. Right presses look dead. Repro
  `qa type` 132 a's + 5 spaces + `def`, Left ×N, shots; then ask where such spaces go (Q: carry the excess to row 2?).
  Shift 20261018-010501: **B-261 FIXED** (reproduced by keyboard AND drag; contrib unit test + spex 210, both RED
  first; quillex 3c345eb + contrib 4055b71). On the way: **B-263 FIXED** (Open picker Home/End/PgUp/PgDn; spex 211).

Pass 2, shift 20261018-145501 (keyboard + MOUSE: Tab Stops slider, View ▸ Word Wrap, clicks): Ctrl+Right/Left over
`👍 👍🏽 👨‍👩‍👧 🇳🇿` land on grapheme boundaries only (8,10,12,14,16 and back); Ctrl+Shift+Right copy, Ctrl+Delete /
Ctrl+Backspace over emoji, undo: whole clusters, clean. Tab width 8 (slider by mouse) on `tabs.txt`: drawn stops right,
7 clicks incl. half-tab rounding right. Wrap + tabs → **B-325** (S3, FIXED: a tab-separated line was char-wrapped
mid-word; spex 243). `expand_tabs` counting codepoints: consistent with how a combining mark is DRAWN today (B-098),
left. NOT yet: a token wider than the row ending in a tab (lone-tab row start); the clamp at a row end with tab width
2 or 12; tabs + wrap + search highlight across the hanging tab (B-260's kind).
Pass 2, shift 20261018-151501 (code read during full-run half 1, then keyboard + MOUSE View ▸ Word Wrap): "a token
wider than the row ending in a tab" → **B-326** (S4, FIXED: the oversized word's tab started the next row, `b` drawn a
tab stop in; contrib unit + spex 244, both RED first). By reading, NOT driven: a band (selection or match) over a row's
trailing tab is measured by `width_between/4` and NOT clamped to the wrap width like the caret is
(`width_before_display_col/3`): reproduced by Ctrl+A → **B-327** (S4, FIXED shift 20261018-154501: both painters measure a row's trailing tab as the
caret is; spex 245 keyboard Ctrl+A + MOUSE drag, RED first). Checked by hand after: a regex match `a\t` over the tab
stops at the clamp too; Tab Stops slider clicked to 12 (value not confirmed): band = caret = x 1970; Ctrl+F from a
selection `abc⇥def` seeds the query with the tab, 1/1 (the space twin not matched): ok. NOT yet: Tab Stops 2.

LEAD (shift 20261019-030501, code read) → **REPRODUCED shift 20261019-034501 = B-371 (S2, blocked on Q-094)**, by mouse (picker double-click) and keyboard (Ctrl+Home, Right, Ctrl+Shift+Right + Ctrl+C copies the BOM; Ctrl+F fine). Project pane: Replace All KEEPS the BOM (ok), but the match band slides one cell right past a zero-width char = **B-372** (S3, contrib; U+200B too; FIXED shift 20261019-040501: contrib 4b8b60d / quillex 2c108b9, spex 269 + contrib unit test; the row CLIP still counts a zero-width char as a cell: S4 lead in B-372). Same shift, KEYBOARD (Ctrl+O, Backspace = up, End, Enter; Ctrl+F, Enter, Esc): the IN-DOCUMENT find band on `zero\u200Bwidth\u200Bzqxtok` and `\uFEFFplain zqxtok` is EXACT (TextField counts zero-width as 0 cells: x 10 + 9 and 6 cells × 14.4), match carets {1,12} / {2,8} right, no errors: checked, fine. NOT yet: a Save As of a BOM file, a BOM-only file, the in-document find band on those lines. **Shift 20261019-042501:** the lead "Ctrl+F after Ctrl+Shift+Right left caret {1,2} with sel {1,1}..{1,7}" is NOT unicode: on a plain file every find jump left an old selection behind = **B-373** (S2, FIXED: quillex 0da6fe5, spex 270, keyboard + MOUSE). Still NOT yet: Save As of a BOM file, a BOM-only file; B-372 S4 lead (pane `clip/3`/`fit_match/3` count a zero-width char as a cell). **Shift 20261019-045501 (code read during the full run, no app):** Save As of a BOM file / a BOM-only file: `lib/` has no BOM handling at all (grep `bom|feff` empty), so the BOM is plain text and Save As writes it back as Save does; a BOM-only file is one invisible character on line 1. Both fold into **Q-094** (B-371): not replayed, nothing to file until the user answers. B-372's S4 clip lead re-read: real (`clip/3`, `clip/4`, `clip_left/3`, `fit_match/3` use `String.length`, `cells/1` exists beside them), still unfiled, S4. **Shift 20261019-060501: that lead = B-376 (S4) FIXED** (quillex 4f8a4cc + contrib 19c1e7d, spex 269 sc.2: the pane's clip AND Quillex's `excerpt/2` both counted a zero-width grapheme as a cell). Checked the same shift: wide CJK in a pane row is one cell per (missing-glyph) box, band aligned: fine. Original lead: a **UTF-8 BOM** file is never tried (no fixture has one;
`text_file.ex` has no BOM handling, so `EF BB BF` reaches line 1 as U+FEFF and is written back as is: the round trip should
keep the bytes). Suspect: Ctrl+Home / Home on line 1 puts the caret BEFORE the invisible U+FEFF (Q-034: one caret step,
nothing drawn), so typing there writes text ahead of the BOM: the saved file then starts with the text and carries a stray
U+FEFF mid-line (Sublime keeps the BOM out of the text, as an encoding, and types after it). Also: search for line 1's first
word, Ctrl+Shift+Left/Right at the start, the project pane's line-1 rows. Repro: `python3 -c "open('/tmp/quillex_qa/files/bom.txt',
'wb').write(b'\xef\xbb\xbfhello\n')"`, open it, `qa key ctrl+home; qa type X; qa key ctrl+s; qa disk bom.txt`. A real
bug if `X` lands before `EF BB BF`; whether to hide the BOM is a QUESTION (it changes how files are read and written).
Code says it will: Home = column 1 (`lib/buffers/core/editing.ex:46`), Ctrl+Home = `{1, 1}` (:52), and the BOM IS column 1;
a file opens with the caret at `{1, 1}` too, so typing straight after opening hits it as well.

### C-14 · Hostile filesystem (§5, §6; §11 #15; next-tier list)
Status: explored (pass 1, shifts 20261016-105501, 20261016-112501). Bugs:
(20261018-160501, code read during full-run half 2: the three walkers' `File.dir?` → `File.stat!` gap (tree,
Ctrl+P, text search) → **B-331** (triage, S1 if real): 6 s of folder churn with the tree open (MOUSE) and 1.5 s unit
churns did NOT reproduce it; fix + tests drafted in qa/patches. NOT yet: Ctrl+P held open during churn.)
(20261017-183501, code read during full run 103: STATE's leftover bare reads → **B-242** (S3, draft ready, NOT
reproduced): project Replace All reads/writes result files with bare `File.read`/`File.write` (a file swapped for a
FIFO since the search hangs it; one re-encoded as Latin-1 is spliced and its endings made uniform), and
`IgnoreFile.read_lines/1` would wait on a `.gitignore` FIFO before every search. Replay on :78 next.)
(20261017-033501: B-168 FIXED (Ctrl+P / pane name matches walked `links/parent_link` ×41;
quillex 153d2d3, unit test); B-106 not reproduced (5/5 clean; 0/4 with the guard off). B-168's
break-test found **B-171** (S2, FIXED e165c58, spex 152): on a 30k-file project, type-ahead after
Ctrl+P went into the document. NOT yet: the project pane's name/text search on 30k files (scale),
Ctrl+P's walk still blocks the root scene ~350 ms (frame freeze; async walk = a question).)
(20261016-232501: B-108 FIXED, spex 142: a tree click on a FIFO / dangling link / loop says why.)
B-099 (S1, FIXED: an unreadable dir crash-looped the root scene, app died),
B-100 (S1, FIXED contrib: a 240+ char result path crashed the search pane),
B-101 (S2, FIXED: a symlink to an ancestor was walked 40 levels), B-102 (S4:
deep result row squeezed), B-103 (S1, FIXED: Replace All on a file reached
by two paths cut text out of it), B-104 (S1, FIXED: Replace All on a file
changed on disk since the search spliced stale columns), B-105 (S1, FIXED:
File ▸ Open on a FIFO hung the root scene for good), B-106 (S3 triage:
Ctrl+P right after a tree open showed the previous file), B-107 (S3, FIXED:
dangling links / loops couldn't be deleted or renamed; a rename onto one
replaced it), B-108 (S4: tree click on a FIFO / dangling link is silent).
Done: tree open by mouse with `qa hostile`; expand links/, nested_link/;
project search + Replace All by mouse with the cycle and with an outside
edit (disk route; buffer route safe: the pane re-runs on buffer edits);
File ▸ Open (mouse) / tree / Ctrl+P on a_fifo, binary.bin,
invalid_utf8.txt; tree Delete on dangling.txt, nested_link, parent_link
(only the link goes), Rename on loop_a, rename onto loop_b (refused). Tab
from the project query DOES reach the replacement (lead closed).
Noted, not a bug: project search follows a directory link out of the root
(as Sublime / VS Code do), so Replace All writes through it.
20261017-161501 (pass 2, MOUSE): tree Delete on notes_link.txt / nested_link / parent_link with the
target OPEN (only the links go, buffer untouched); clicks on dangling / loop / a_fifo say why; a symlink's target
turned into a dir → `ext=:deleted`, Save says "illegal operation on a directory". Found **B-233** (S4: a mode-000
folder looks empty, a click says nothing), **B-234** (S3, FIXED contrib 06f48b7, spex 194: Down / Enter under the
tree's right-click menu opened a file behind it; Q-065 = should the menu take ↑↓ Enter), **B-235** (S4, FIXED 697df17, spex 195: drag a
folder onto a link to itself → raw `{:move_failed, …, :einval}` status; nothing moved). Drag ON a symlink: done (that case).
Drag a FILE onto a dir link (mouse): moves into the target (`nested/tabs.txt`), link kept, "Moved 1 entry to
nested_link": ok. NOT yet (pass 2): a file replaced by a
FIFO while open (poll path is guarded by B-105's fix, unreplayed); **LEAD (20261017-164501, code read; B-236
reserved): the WRITE side is unguarded.** Save As onto `a_fifo` (picker → name → Replace) or Ctrl+S after a FIFO took
the open file's path runs `File.write` IN THE ROOT SCENE (`buffer_api.ex` save/save_as) → open(O_WRONLY) waits for a
reader forever (B-105's read twin): expected editor hang (S1). Draft fix + unit tests `qa/patches/B-236-save-onto-fifo.DRAFT.diff`
(`TextFile.write/2` refuses non-regular targets; `save_failed` → "not a regular file"). Reproduce on :78 first.
→ 20261017-173501: REPRODUCED (hang, typed key lost, then a CLEAN tab bound to the FIFO): **B-236 S1 FIXED, quillex
ff8ee48, spex 197.** Replayed after: Save As onto a_fifo (mouse Replace), Ctrl+S on notes.txt swapped for a FIFO, Save As
onto `/dev/null` (mouse, disk root): all refused in words, buffer dirty, next key lands. A file replaced by a FIFO while
open: done (that Ctrl+S replay; the watcher says "Cannot read notes.txt: not a regular file").
→ 20261017-173501: **B-233 S4 FIXED, quillex bc1f8e7, spex 196** (click or Enter on `unreadable_dir` → "Cannot open
unreadable_dir: permission denied"; an empty folder stays silent). Still NOT yet: the row carries no marker until clicked;
the exotic bare `File.read`s above; Save As's Replace prompt for a FIFO/device (refuses after the prompt, not before).
Same class, exotic races (not drafted): `search/project.ex:353` / `:416` re-read a result file with bare `File.read`
before Replace (a FIFO swapped in after the search would wedge the file server), `search/ignore_file.ex:58` reads a
`.gitignore` that could be a FIFO. Save As's "already exists. Replace it?" (`qlx_root_scene.ex:1325`, `File.exists?`)
also asks about a FIFO or `/dev/null` before the save fails: could refuse up front instead. The
pane
never refreshes on an outside change (B-104 lead); B-106 root cause.
Shift 20261018-202501 (code read during full-run half 2): the open routes' failure WORDING. Every route (tree,
Ctrl+O picker, Ctrl+P, project-search rows, the exclude list, `qlx PATH`) ends in `FileAPI.open/1`, whose catch-all
said "Failed to open <full path>: eacces/eloop" → **B-349** (S4, FIXED shift 20261018-210501, quillex 6bfb1ee).
Shift 20261018-210501 (MOUSE): a mode-000 FILE from the tree → "Cannot open notes.txt: permission denied"; a loop
from File ▸ Open → worded "too many levels of symbolic links" while the tree says "its links go round in a loop" →
**B-350** (S4, FIXED, quillex c3beaac). Left: that message names the link's TARGET (`loop_b` for `loop_a`:
`PathIdentity.canonical/1` runs first; not filed). NOT yet: `enametoolong` from `qlx PATH`.
- `qa hostile`, then open the tree: the mode-000 directory, the symlink loop
  and the cycle back to the root. Then project search and Replace All with
  them present (does anything escape the project?).
- File → Open on `a_fifo`. Opening `binary.bin`, `invalid_utf8.txt`.

### C-15 · Scale (§T9; [T9-S4], [T9-S5])
Status: explored (pass 1 done: 20261016-114501, 20261016-122501). Bugs:
B-109 (S2, fixed 8ac20fd: multi-line delete quadratic, spex 116), B-110
(S2 FIXED 125501, 62a0a7b: Replace All 124 s → 1.1 s), B-111 (S2 FIXED
125501, 0b32fbe: Select All + Tab 147 s → 0.12 s), B-112 (S1, fixed: [T9-S4] measured, 20
keys 7.1 s / 16.7 GB peak; spex 117), B-113 (S2 FIXED 125501, contrib:
width memo + draw only the newest snapshot; 60 keys shown 4.2 s after
typing starts, was > 1 min; spex 117). Drafts in `qa/patches/`.
Shift 132501 (bug work): full spex run + B-114 (S3, fixed: contrib
cursor-follow now shows the whole last row; spex 118). Keyboard only, in
the spex (Ctrl+End, letters); no hands-on gestures (the run held the port).
Shift 125501 (bug work, not a charter shift): B-113, B-110, B-111.
Keyboard only (Ctrl+P, Ctrl+End, Ctrl+H, Ctrl+Alt+Enter, Ctrl+A, Tab,
Shift+Tab, Ctrl+Z) plus one click into the text. B-114 filed. Seen
on the way: the caret line at the bottom edge is half cut off after
typing at the end of the big file (not filed yet; check against B-080).
Shift 122501 (2nd and last): keyboard only (Ctrl+P open, Ctrl+End,
typing); measured, fixed B-112, filed B-113. The hands-on list below is
left for pass 2's scale angle (mouse: drag-select, scrollbar, wheel).
Shift 20261016-114501 was code reading while the full spex run held the
port: no hands-on gestures yet. [T9-S5] confirmed in code and fixed
(B-109, spex 116). [T9-S4] confirmed in code, NOT measured: every reduce
publishes the whole BufState WITH undo/redo stacks
(buffer_process.ex:26,128), PaneStore republishes it whole
(pane_store.ex:107-110,145-151), and `:get_state` (every
`Quillex.Buffer.fetch`) replies with it too; nothing outside the buffer
process reads the stacks (grep). Measure: `qa bigfile 100000`, type 60
chars, watch `[pane-latency]` in `qa errors` grow; candidate fix: publish
`%{buf | undo_stack: [], redo_stack: []}`.
Pass 2, shift 20261016-162501 (mouse angle, `qa bigfile 100000`, all by
mouse): wheel OK (30 notches settle in 0.7 s); scrollbar-thumb drag
LAGGED ~4.3 s behind a 0.44 s drag, crawling through each step (B-120, S3,
fixed same shift: < 0.5 s, spex 22); drag-select across 20 lines lands exactly on the press/release
points, settles in ~1.4 s; typing over it and Ctrl+Z are correct (all
100,001 lines back, clean, selection restored). Open by Ctrl+P ~2.5 s.
NOT yet: keyboard bullets below by hand (open time, Ctrl+End, search,
select all, save), `long_line.txt`, `many/` in the tree, project search
over `search/many_matches.txt`; drag-select lag (~1 s, `text_drag` not
coalesced like B-120's thumb drag).
Pass 2, shift 20261018-212501 (those NOT-yets; keyboard by hand + MOUSE: drag-select, Shift+click, thumb drag, find
bar Replace All button, tab click): bigfile by keys, timed with `qa buffers` polls (~0.3 s of each is the poll): Ctrl+P
open 0.46 s, Ctrl+End 0.49, find `dog 99` → 1/1100 (exact) 0.52, Shift+Enter wraps to 1100/1100 0.51, Ctrl+A 0.45,
type over all 0.41, Ctrl+Z 0.51 (clean, selection back), `END` at the end + Ctrl+S 0.76 s (bytes = original + `END`).
Mouse: click top, thumb to the end, Shift+click → `{1,14}`–`{99999,21}` 0.44 s; Ctrl+X 1.1 s (clipboard 5,977,783 bytes,
exact); Ctrl+V at the end 1.4 s (199,999 lines; drawn 1-3 s later); Ctrl+Z 0.54 (clean). Replace All BUTTON over 100,000
`lazy` → one Ctrl+Z restores, clean, disk untouched. Drag-select (60 moves) → **B-351** (S3, FIXED contrib 3174ba9,
spex 22: the selection crawled on 5 s after the release; now final at +0.75 s). Held drag past the top → **B-352** (S4,
open: autoscroll at half speed; NOT the pointer mapping, 3-6 ms: profile first). Hover moves: no backlog (a key after 60
moves lands at once). NOT yet: `long_line.txt` was covered by C-11 pass 2 (thumb, clicks); `many/` (shift 060501) and
project search over many matches (C-04, 194501) were done earlier: C-15's NOT-yet list is now EMPTY bar B-352.
Shift 20261018-214501 (code read during full-run half 1, then `qa eval` timings on the live 100k TextField): B-352's
tick is ~90 ms; the selection render's per-row `Enum.at` (0.8 ms each near line 99,950) explains ~27 ms; the line-list
copy compare is 1.4 ms (not it). Rest unaccounted: next step in B-352. Hostile × open: **B-353** (S4, FIXED aaf1d61:
an open failure through a link named the TARGET; now the link picked; by MOUSE File ▸ Open on :78).
Shift 20261018-225501 (B-352, MOUSE: held drags via `QaDriver.raw`, fold-triangle hover check): spex 119 block RED
23 vs 79 lines; three contrib cuts (held line copy + one-walk row texts; gutter asks only folded/hovered lines whether
they fold; semantic text memoised) → 53 vs 79, WIP checkpoint (e9902b8/e6384ae). Rest = whole content-area rebuild per
selection change (25 ms) + O(n) walks: B-352 entry. C-15 NOT-yet: still only B-352.
Shift 20261018-232501 (B-352 bisect + typing × scale, MOUSE: held drag replay; keys via `QaDriver.type` probes):
B-352 bisected (no single pass: ~6 whole-document walks of 1-5 ms per render), partial fix CHECKPOINTED with spex 119
at ≥ ½ (quillex 9b0c4d8 on top of WIP e9902b8/e6384ae); the rest blocked on **Q-088** (an indexed display cache).
Typing latency at 100k lines: `.txt` 69 ms/key (B-060's known rest). **B-354** (S2, FIXED contrib 8575b68): with the
caret beside a brace every key re-tokenised the whole document (5 keys 7.1 s at 100k lines, 354 ms at 10k) → a lazy
walk to the partner. C-15 NOT-yet: typing at Home of line 100000 of 100,001 costs ~250 ms/key (`.ex` and `.txt` alike)
vs ~30 ms/key on the last line (B-354 lead, by caret line); a held Down (key repeat) in the 100k file.
Shift 20261018-234501 (B-354 lead; keys via `QaDriver.type` token probes + `:erlang.trace`/`call_time`, no mouse
this shift): the caret-LINE dependence does NOT reproduce (20 keys 0.8-1.6 s on line 1, line 100000 and the last line
alike; the old probe's 10 ms `fetch` polls copy the 100k state and load the run). The cost is the TextField's
whole-document work per key (buffer process 46 ms for 5 keys, TextField ~2 s). **B-355** (S4, FIXED contrib): with
nothing folded, `Folding.projection/2` still scanned every line for fold headers on each edit. C-15 NOT-yet: the other
per-key O(n) passes (two display-projection walks, per-line width-memo lookups, an `Enum.join`) = Q-088 territory.
Same shift: held Down/Up in the 100k file keeps up (61 lines, stops at release): DONE. Mouse × folds (C-11 pass 2):
a click on "… N lines" = caret at the header's end; Shift+click across + Ctrl+C copies the hidden line; **B-356** (S4,
FIXED d235783, spex 262: a triple-click on a folded line opened it, selected only the header); **Q-089** (draw the selected newline).
NOT yet: a drag STARTING on a summary row; Shift+click INTO a fold's summary row.
Shift 20261019-003501 (find bar × tabs NOT-yets; tab clicks, Replace / Replace All buttons BY MOUSE, Ctrl+F/H/N/W
and F3 by keys; full-run half 2 started then stopped for a loop regression): **B-358** (S3, FIXED 16230c0, spex 264:
B-357's re-search on a switch MOVED the arriving buffer's caret onto a match, `{1,1}` → `{3,7}`; now `:mark_search`,
caret kept); **B-359** (S3, FIXED f7d93e1, spex 265: the bar closed from tab 2 left tab 1's matches drawn and its F3
live; the buffer left now drops the bar's query). Checked ok: F3/Enter after a switch go on from the kept caret;
Replace / Replace All (mouse) after a switch act on the arriving buffer; Ctrl+N with the bar open → `0/0`, typing in
the new doc counts; three project-result clicks with the bar open (preview slot closing the last) → no error, carets on
the clicked results. NOT yet: a project-result buffer's marks are REPLACED by the find bar's query while the bar is open
(consistent with "the bar searches the document under it"; not filed); F3 from a caret sitting ON a match's start
skips that match (B-133's rule; not filed). Ctrl+Tab in the bar: still S4 at most.
Shift 20261019-005501 (full-run half 2; code read only): both NOT-yets above are product calls → **Q-091** (F3 from a
caret on a match's start; ready patch `qa/patches/Q-091-…DRAFT.diff`, repro in it, NOT yet replayed by hand) and
**Q-092** (a result click with the bar open: the pane's highlights are replaced by the bar's query).
Shift 20261019-000501 (full-run half 1 206/206, then MOUSE × folds + find bar × tabs; drags, Shift+clicks, double-click
and tab clicks by MOUSE, Ctrl+F/Ctrl+W by keys): a drag STARTING on "… 1 line" anchors at the header's end (`{4,42}..{9,3}`,
fold kept); Shift+click ONTO it from line 1 → `{1,7}..{4,42}`; a drag from line 9 up onto it includes the hidden line
(summary lit): consistent, no bug. A double-click on the summary row selects the header's last word (`do`) → **Q-090**
(should a click there unfold, as Sublime/VS Code?). Mouse × folds NOT-yets: none left (B-219 is S4). **B-357** (S3, FIXED,
spex 263): with the find bar open, a tab click or Ctrl+W left the OLD buffer's `n/m` (`1/3` over an empty untitled).
NOT yet: Ctrl+Tab in the find bar (= Tab: moves between its fields; no tab switching exists, B-006's feature note);
F3/Enter and the replace row right after a switch; Ctrl+N with the bar open (B-339 hands the keys to the new doc).
Shift 20261018-221501 (code read during full-run half 2; no app): B-352's "rest" is most likely the 1.4 ms lines
compare REPEATED: each snapshot's fresh copy sits in `state.lines` while the display-cache key keeps the copy it was
built from, so every `display_cache_valid?` / old-vs-new `lines` check in a render walks 100k equal lines (~20-40 a
tick). Patch (contrib, 2 files) + probe2 + spex 119 scenario DRAFTED (B-352 entry); NOT applied, NOT measured. The
same compares run on every caret move in a big file: after the fix, time a held Down in the 100k file (key repeat).
- Multi-line delete in a big file: a freeze, then a root crash on the next
  shortcut ([T9-S5])? Keystroke latency as the undo history grows ([T9-S4]).
- `qa bigfile 100000`: open time, scroll, Ctrl+End, search, select all,
  type at the end, undo, save. `long_line.txt`. `many/` in the tree.
  Project search over many matches (`search/many_matches.txt`).

## Pass 2: angles to run over every core charter

Persistence (survives `qa restart`) · keyboard only · mouse only · menu
route · hostile input · scale and speed · unicode · spex honesty (does each
spex in the area drive the real gesture with real keys, and can it fail?).

Spex honesty, View-menu ticks (shift 20261016-164501, code reading): a
tick leaves the dropdown open and an open IconMenu captures every key.
Every tick in the spex checked: 04 `toggle_word_wrap` (B-019) and 30
Action Feedback (B-121) then send keys into the menu; 10, 42, 88, 114
press Esc; 26, 40_word_wrap, 40_view_guides, 44 tick but send no keys
next (40_view_guides clicks the document on purpose). 37, 39 (shift
20261016-184500, code read): clean, they click/hover only and send no keys
after a tick. File/Edit/Help hold only plain Items (close on click; the one
Select, View ▸ Modifier, is in View): the menu-tick sweep is DONE.
Spex honesty, settings leaks (shift 20261017-025501, full run): spex 40 turns Word Wrap on and
never off, and `AppReset.reset_display!` did not reset it, so every later file ran wrapped (119
sc. 3 failed on it). B-169 FIXED shift 20261017-033501 (`reset_display!` turns wrap off; red
first with `--seed 0` 40 → 119; quillex 6562fa0). NOT yet: the other View toggles a spex can
leave flipped. Clickers: line numbers 04, 124; syntax 42; menu shortcuts + matching brace 37;
current line/column 40_view_guides; tab width 04_tab_handling, 37; fold level 35. Checked: 124 and 42
toggle in pairs, 35 only reads, 37 pairs. LEAK: 40_view_guides turns line + column highlight ON
(:78-80) and never off (its 2nd spex toggles line only): add both to `reset_display!` next. 04
toggles wrap and line numbers in pairs. Sweep DONE.
Spex honesty, shift 20261017-054501 (applying drafts): the view-guides leak FIXED (`reset_display!`
sets both highlights off; quillex cf6d2ef). Oracle of 25 brought up to B-068 + sticky column (B-180,
unit test `test/test_helpers/oracle_test.exs`). 27 is 3/3 green (B-181 stale x, B-186 component-local
bounds + a click on the thumb). Two traps found: (1) `SemanticProbe.ids(...).index` keeps a
collapsed folder's child ids, so it does not mean "drawn" (spex 155's draft was vacuous; use
`ScriptInspector.extract_rendered_text/0`); (2) `screen_bounds` of a component's primitives are
LOCAL: add nothing by hand, use `SemanticProbe.screen_centre/1`. NOT yet: grep other spex for
`@top_bar_h +` / `screen_bounds` arithmetic and `.index` used as "visible" (same two traps).
Spex honesty, shift 20261017-060501 (code read, full run held :78): (a) every literal a spex waits
to see drawn (`drawn?/rendered_text_contains?/on_screen?/text_visible?`, 98 strings) checked against
lib + contrib: only 58's "Setup search domain" is stale (B-183; FIXED shift 064501, quillex e6bdbf1: 58/59/61 green). (b)
`.index` as "drawn": only 138/142/147/150's `shown?/1`, all setup waits after a click (a stale id
would make the NEXT step fail, not pass vacuously): low value, left. (c) `@top_bar_h +` maths: only
31 (root frame height, not bounds): fine. (d) `screen_bounds` read directly in 04_tab_handling, 07,
27, 33, 35, 37, 38, 39, 40, 41, 64, 69, 98, 139-141: NOT yet judged (needs the app: which entries
are component-local). Do (d) with `qa eval SemanticProbe.dump/1` vs `screen_centre/1` per id.
First look: 38 / 69 / 98 click `tab_bar_<uuid>` centres from raw bounds: right only while the tab
bar sits at x 0 (tree closed), if those ids are tab-bar-local; 139-141 already add the bar origin.
Spex honesty (d) DONE, shift 20261018-041501 (code read, full run 108 held :78). Rule found: entries a contrib
widget registers BY HAND are window coordinates (IconMenu, TabBar `tab_bar.ex:378`, SearchPane `search_pane.ex:994`,
SideNav `chevron_`/`item_text_`, all `frame.pin` + local, under a scene name with no transform, so `screen_centre/1`
returns them unchanged); entries Scenic COMPILES from a component's graph are local (SideNav `row_<path>`, picker
`entry_bg_*`, scrollbars, TextField `:cursor`/`{:search_match, i}`/`{:selection_highlight, n}`); root-graph ids
(`:cursor_pos_label`) are window. Judged: 04_tab_handling, 35, 37, 39, 40, 172 (icon menu: window) fine; 38/69/98
(tab bar: hand-registered with `bar_x`, right with the tree open too) fine; 41, 64 (search pane) fine; 07 (icon menu +
root label) fine; 33 projects rows by hand (its `row_center/1` sits on a row boundary: lead in B-279); 139-141 add the
bar origin; 170/171/175/203/207 use `screen_centre/1` + width/height only; 183, 209, 210 compare two entries of ONE
component (both local): fine. **Only 27 is wrong: B-279** (setup clicks local row tops as window y, ~62 px high, and
its span counts collapsed rows: run 107's red). Draft `qa/patches/B-279-spex27-row-tops.DRAFT.diff`.
Not part of (d), seen on the way: 98 and 07 read `:sys.get_state(Quillex.RootScene)`, 40 asserts
`ViewStore.get_state().chrome_zoom`, 27 opens the nav with `ViewStore.open_file_nav()`: behind-the-curtain reads
already in the 290 baseline (zero-warnings effort), not new.
Spex honesty (e) vacuous steps, same shift: every `then_`/`and_` whose body has no assert/refute/flunk/match (a
python scan of `test/spex/quillex/*.exs`, comments dropped). Besides cleanup steps (fine) and helpers that assert
inside: 11 "the menu is closed" (**B-280**, draft), 09 Save As Down/Up both steps (**B-281**, blocked Q-076: the
highlight feeds nothing), 06 find-bar Backspace and 55 wrapped scrolling (**B-282**, need the app for an oracle).
98 is a visual probe (prints, screenshots): left. (f) always-true asserts (`assert true`, `is_binary(rendered)`), same shift: all of 55 (into **B-282**), 02 Delete +
Right arrow (**B-283**), 06's counts + case spex (**B-284**: `text_visible?` is a substring match, "1" is always drawn);
08, 11, 14, 20:167 have a second real assert; 20:217 promises only "does not crash". (g) refuted
literals (29 `refute …("lit")`) vs lib + contrib: every UI string exists; the 13 absent ones are text the spex typed
itself (`HelloWorld`, tokens): clean. NOT yet: asserts a PREVIOUS test can satisfy (B-283's kind) in other spex. Candidates (several `spex` blocks, no
per-test setup, no reset call): 01, 04_tab_handling, 06 (11 tests), 10, 12, 13, 14, 16 (13), 18, 20, 21. 05 is fine (each
given_ Ctrl+A's its own text).
Spex honesty (i) "earlier test/scenario satisfies the assert" DONE, shift 20261019-023501 (code read by two agents during
full-run half 1, key claims re-read by hand): **B-365** (06: bar open/close asserts + 2 buffer-text asserts), **B-366** (10:
`file_nav_visible?` = "mix.exs" substring, a spex-19 tab satisfies it), **B-367** (14: Ctrl+N name, Ctrl+W last buffer),
**B-368** (16: FIXED ee32eff, break-tested), **B-369** (20 drag-cut, 21 reshape), **B-370** (04 tab-width change unconfirmed).
Clean: 12, 13, 18 (each close preceded by a checked open / fresh buffers / exact lines). 01: no gestures, weak asserts ("unt",
"1", "empty" unchecked): left. Weak, no named earlier step: 14:249 ("Open"), 18:109 ("Find" alternative).
Shift 20261019-030501 (during full-run half 2): B-365 written for 06, UNVERIFIED, kept in scratch, 06 put back (STATE Next 0 has the one-run break-test);
B-367 (14) and B-369 (20 only) drafted as whole files in `qa/.runtime/scratch/`; B-366 oracle note; B-370 not drafted.
Shift 20261019-040501: (i) now ALL FIXED, each break-tested, one checkpoint each: B-369's 21 half (070eed1: `wait_for_pane_fit/1`
on the editor pane's SEMANTIC frame + exact lines), B-366 (588f024: navigator open = `get_buffer_frame().x > 0`, waits assert),
B-370 (ad93cb5: drawn `"A B"` / `"Start Middle   End"` after the change; scenarios 2 + 4 CANNOT be told apart by a drawn
line: same stops / leading tabs drawn as an offset: noted in B-370). Oracle worth reusing: `SemanticHelpers.get_buffer_frame/0`
moves with every sidebar (nav 250, project pane 360) and with every reshape.
(h), same shift: ~30 asserts of a 1-3 character `text_visible?` (a SUBSTRING of all rendered text): 02:58 "H" (→ B-283), 04:86/256-258
"X" "A" "B", 05:99 "H" (→ B-286), 05:379-381 "Sta" "Y" "rt", 06:345 "Z", 06:391 "Q", 08:141 "X" (→ B-288: `if cursor_pos do` skips all), 08:380 "!" (smoke by design: fine). 04:86/256-258
→ **B-285** (Tab position/order never checked); 05:379-381 → **B-286** (`StaYrt` as 3 pieces); 06:345/391 → **B-287** (bar "closed" true with it open).
05:464 "OK" fine (typed then asserted); 03:141 `or text_visible?("unt")` a weak fallback on an initial-state check: left.
NOT yet judged: 02:173 "2", 04:186/188 "Age" "30", 04:296 "End", (05:160 "Tes", 05:221 "ABX" → B-286;
06:119/474 "Aa"/"0/0"/"Find" fine while the project pane, which also draws "Aa", is closed by setup).
Spex honesty, shift 20261018-050501 (applying the (d)/(e)/(f)/(h) findings, one checkpoint each, each break-tested):
B-279 27 row tops (60ac428; confirmed on :78, instrumented: clicked dir = opened dir), B-280 11 menu closed (5092af0),
B-283 02 exact lines + own text (31733c7), B-285 04_tab_handling `Test\tX`/`A\tXB`/`StartEnd` (efc574b), B-286 05 exact
lines (59deade: undo IS per char and restores the caret), B-287 06 bar gone + letter in the buffer (3b10e6c), B-288 08 +
04_view_settings crash on nil cursor (fab62ee). New: **B-289** (41 Replace All flaky ALONE 1/4; diagnostic d837637).
Spex honesty, shift 20261018-085501 (code read, full run half 2 held :78): order-satisfiable asserts. 12: all three
scenarios vacuous (**B-299** FIXED 7769b60: "bird" is drawn by the replace field, Esc's `Z` B-287-style, undo accepts the original).
14: Ctrl+D ×3 drawn-substring only, undo passes with Ctrl+D a no-op (**B-300** FIXED 7cb2398); lead: its Ctrl+H check accepts the
find-only bar ("Find"). 16: Save-from-dialog asserts the disk CONTAINS "edited" (exact would be
`"original content — edited"`): lead. 13:179 Esc-closes-bar types `R` and asserts it drawn (B-287's flaw): lead.
01:121/247 `text_visible?("1")` (B-298's kind, peripheral). 10, 18, 21: fine (typed-then-asserted, or real probes).
Spex honesty, shift 20261018-093501: those two leads FIXED: **B-301** 16 Save-from-the-prompt (d3f0244: exact disk
`original content — edited` (checked by hand: no newline added), the typed edit checked, no `get_tab_count() || n`
fallback) and **B-302** 13 Esc-closes-bar (485c1fc: "Aa" drawn then gone, `R` INTO the buffer). Left: 14 Ctrl+H (needs
an oracle for the replace row), 01:121/247 (peripheral).
Pattern used: local `wait_for_lines/2` via `Quillex.Buffer.fetch(Quillex.Buffer.active())` (02, 04_tab_handling, 05).
STILL NOT done: B-282 (55, 06 Backspace: need an oracle on :78), B-284 (06 counts + case spex: replay 06 on :78 first),
B-281 (Q-076); 04_tab_handling's DRAWN tab stops (`:93`, `:373..:477` assert only a letter is drawn); 02:173 "2",
04:186/188, the order-satisfiable candidates 01, 10, 12, 13, 14, 16, 18, 20, 21.
Spex honesty, shift 20261018-053501: B-289 41 alone ×10 more = 10/10 (15/15 since the wait; stays `fixing` till full
run 132). **B-284 FIXED** (1ae7d38: 06 reads the bar's count as ONE text `n/m`; Enter/Shift+Enter assert the exact index;
the "case-sensitive" spex retitled to the real default, 1/3). **B-282 FIXED** (a4b015c 06 Backspace = query `te` + 1/2;
56fa94d 55: Down ×30 NEVER scrolled at 1200 px, now ×80 + offset > 0 + caret DRAWN in view). **B-290** (new, FIXED 2b5ff85):
`trigger_action(:toggle_word_wrap)` left the View menu open, so its next call clicked the DOCUMENT (caret → {2, 250}).
STILL NOT done: B-281 (Q-076); 04_tab_handling's DRAWN tab stops; 02:173 "2", 04:186/188; order-satisfiable candidates
01, 10, 12, 13, 14, 16, 18, 20, 21; other `trigger_action/1` clauses (do any leave a menu open? `:close_active_buffer`
clicks File ▸ Close: closes itself; check the rest).
Spex honesty, shift 20261018-060501: the other `trigger_action/1` clauses checked (code read): `:close_active_buffer`,
`:new_buffer` click plain File Items (they close the menu), `{:activate_buffer, n}` clicks a tab, `{:open_file, _}`
goes through FileOpener: none leaves a menu open. 52's "Navigate to next buffer by index" asserts a change: fine. DONE.
Spex honesty, shift 20261018-082501 (code read during full-run half 1, 205/205): **B-297 FIXED** (04_tab_handling's DRAWN
tab stops: drawn line text mid-line, drawn caret where the tab leads, Tab Stops set to 4 by the slider; break-tested) and
**B-298 FIXED** (02's "2" = the gutter's own text). 04:186/188 done with B-297. Scope-tree toggles in 41/58/64 checked: no
change needed (58/64 own temp roots). Lead: the drawn `:cursor` entry lags a spex-speed Tab + letter. STILL NOT done:
order-satisfiable candidates 01, 10, 12, 13, 14, 16, 18, 21 (20 read: exact, fine).

Persistence × hostile input (shift 20261018-154501): the core keeps no session (by design: `SettingsFile`
moduledoc, "session restore … deliberately not part of 1.0"); what persists is `settings.json` (written only by
File ▸ Save Settings as Default) and `search_excludes`. A hand-edited settings.json → **B-328** (S1, FIXED: wrong-typed
values loaded unchecked; `"word_wrap": "yes"` crashed ViewStore on a toggle, `"tab_width": "four"` the View menu on
open; now dropped, unit tests). `"tab_width": 0` (pre-fix) drew sanely. `search_excludes` with `[abc`, `{x`, `***`,
`[z-a]`, invalid UTF-8, bare `/` and `//`: compile and match without a crash (`**/` and `***` exclude everything:
the user's own pattern, not a bug). Persistence angle: DONE (explored-by-design). NOT yet: a settings.json that is
a directory / mode 000 (read by code: logged and ignored). Save Settings as Default onto a read-only config dir → **B-329** (S1, FIXED: root-scene crash; spex 246, MOUSE). Sibling sweep (strict `{:ok, _} =` on a boundary result): `cli.ex:76` → **B-330** (S1, FIXED: `qlx <binary file>` failed to boot; unit test; peripheral CLI charter, line ~1539: real `bin/qlx` boot NOT driven).

Hostile filesystem × the core, shift 20261018-164501 (MOUSE: tree via View ▸ File Navigator, rows and tabs clicked,
pane × clicked; keys: Ctrl+P, Ctrl+Shift+F, Ctrl+Shift+S): folder churn (mkdir-all/rmdir-all, `qa/.runtime/scratch/
churn2.py`) → **B-331 REPRODUCED + FIXED** (window vanished in 60 s; checkpoint 7a3678e). Open-file churn (delete +
rewrite, `churn_file.py`): dirty buffer kept its edit (ok), clean buffer → **B-332** (S3, blocked Q-081: turns dirty
with stale text). Project folder (the cwd) deleted → **B-333** (S1, FIXED same shift: Save As crashed, window gone; spex 247, 6f11af3).
`Project.replace_all/4`'s `File.read!`/`write!`: not reachable from the UI (pane uses `replace_matches`). Checked ok
after B-333 (folder gone): Ctrl+S on a dirty file in it → "Save failed: no such file or directory", stays dirty;
Ctrl+W + Enter (Save) → same message, tab stays open, text kept; folder restored → `!` cleared, edit kept; Ctrl+P and
project search clean (search finds the open buffer's matches). Rename by MOUSE (right-click ▸ Rename) with 4 s of
folder churn mid-typing: every key kept, Enter renamed (the box opens unselected = Q-029). Root replaced by a FILE:
Save As opens at `/tmp/quillex_qa`, saves; Ctrl+O, Ctrl+P clean. NOT yet: `State.new/1` / ViewStore reset with the
cwd gone (not reachable without another crash).
Shift 20261018-170501 (MOUSE: Edit ▸ Replace in Project, query/replace fields, All + confirm clicked): a file churned
(delete + rewrite with the token in place, `qa/.runtime/scratch/churn_match.py PATH TOKEN SECS`) during Replace All →
"Replaced 4 matches in 2 files; couldn't write c1.txt (no such file or directory)": the others written, no errors,
the churner's last write survives (ok). A read-only result keeps its rows after Replace All ("1 of 2"); after the
churn the re-run said "no matches" while the file has them again: the pane is a disk snapshot by design
(`project_search_store.ex:134`), not filed. `\n` in a replacement (C-04 NOT-yet): literal in both find bar and
project pane, CRLF kept → **Q-082** (Sublime inserts a line break; ready patch). Hostile × core: DONE.

Unicode × hostile NAMES × the core, shift 20261018-172501 (MOUSE: View ▸ File Navigator, row clicks, tabs clicked,
right-click ▸ Rename, Edit ▸ Replace in Project + All + confirm, File ▸ New; keys: Ctrl+S, Ctrl+P, Ctrl+Shift+S).
`odd/` with names holding a newline, a tab, NFD vs NFC `café`, a ZWJ family emoji, Hebrew, a backslash, a leading
space, a leading dash: open by click, edit, Ctrl+S each → right bytes to the right path (NFD/NFC stay distinct);
rename NFD onto the NFC twin → "already exists" (ok); `.`, `..` refused; a dirty open buffer renamed to `ok שלום ☕.txt`
follows the rename and saves there; Ctrl+P `break` opens the newline file; project Replace All over all 8 → every file
right on disk, the open one changed in its tab and saved right. Found **B-336** (S3, FIXED: rename box Enter on an
UNCHANGED ` name` / `name ` renamed it; contrib 9935ef3, spex 250), **B-337** (S4, FIXED 0ac2c42 + contrib 62f6314, spex 252:
leading space not drawn in tree row / rename box), **B-338** (S4, FIXED shift 20261018-175501: newline in a name drawn as a line break in tree, tab, Ctrl+P row and pane
header; tab as a box → Control Pictures `␊` `␉`, spex 253), **B-339** (S3, FIXED: Ctrl+N / File ▸ New from the find bar or project pane left the keys in
the field; quillex 86f86da, spex 251), **Q-083** (rename trims, Save As keeps spaces). Siblings ok: Ctrl+O and Ctrl+P
from a field hand the keyboard to the opened file. NOT yet: an all-spaces rename is silently cancelled (stale status:
part of Q-083); Ctrl+Tab / Ctrl+W from the find bar keep the keys in the bar (Sublime unclear: not filed); NFC query vs
NFD name in Ctrl+P / project search (does `café` find `cafe´`?); `qa files` chokes on newline/tab names (harness).
NOT yet (from B-338): the Ctrl+O picker's entry names and path line → **B-341** (S4, FIXED shift 20261018-190501, spex 254);
the picker and the Ctrl+P popup draw in Roboto, so `␊` is a BOX there → **Q-084** (font). Shift 20261018-190501: the status bar →
**B-342** (S4, FIXED, spex 255: "Reloaded zq⏎b.txt from disk" showed "Reloaded zq", the rest off the window); dialog
names → **B-343** (S4, FIXED, spex 256: close / quit / delete / Save As replace prompts build the text visible; the
ConfirmDialog itself stays raw, callers make names visible). The Save As name box holding such a name → **B-344** (S3,
FIXED shift 20261018-192501, spex 257: one-line TextField keeps the name as one line, `␊`). Shift 20261018-192501
(keyboard + MOUSE: File ▸ Save As, list wheel + click, right-click ▸ Rename, View ▸ File Navigator): a PASTED newline in
every one-line field → **B-345** (S3, FIXED, spex 258: Save As box + find bar + project query drew an overprint, caret
on the hidden line; now one line `␊`); Ctrl+P keeps line 1, Go to Line refuses, rename makes a space → **Q-085** (one
rule?). A kept newline in the find bar matches nothing (per-line search; part of Q-085). Still NOT yet: the Save As
replace prompt replayed by hand (no route: Q-017); a newline TYPED by a codepoint event into a one-line field (none
found; Enter submits). NFC query vs NFD name in Ctrl+P → **B-346** (S3, FIXED, spex 259: names and query compared NFC);
NOT yet: the same in the Ctrl+O picker's type-to-filter (if any) and in project search's FILE-NAME rows; the popup draws
an NFD name `e▯` (Roboto: Q-084). Shift 20261018-195501 (code read during full-run half 1, then keyboard on :78): the
Ctrl+O picker has NO type-to-filter (open mode drops codepoints, contrib `file_picker/reducer.ex:74-138`): nothing to
compose. Project search's name rows → **B-347** (S3, FIXED, spex 260, quillex 43f654b). File CONTENTS stay uncomposed (Sublime, VS Code and
ripgrep match bytes; Q-069 is the content question): not filed. Ctrl+P / Go to Line: no caret, Left/Right/Home/End/
Delete dropped (`qlx_root_scene.ex` ~:139-215, ~:284-320) → **B-348** (S3, FIXED shift 20261018-210501, spex 261: a
pure `QueryEdit` caret, drawn; the field window keeps the caret in view). NOT yet there: Shift+arrows and a click to
place the caret (by design for now → Q-086). Pass 2 by MOUSE after it (shift 20261018-210501): Go to Line's End of
file / Go / First / × and Ctrl+P's result row + a backdrop click all land (no click-through; keys reach the document
after); caret edits feed the live result list. NFC/NFD × search: DONE.

## Peripheral (after pass 2 of the core)

### C-16 · Menubar as a route (§3) — later
Lead (shift 20261016-162501, mouse, pre-existing): with one dropdown
open, clicking ANOTHER icon closes it and opens nothing (Sublime switches
menus); contrib `icon_menu/reducer.ex` `click_rows` ≈:243. S4 when filed.
Labels vs real bindings (Ctrl+Shift+S is advertised but unbound), every
item from every state, keyboard access to the menus.

### C-17 · Layout, resize, zoom and themes (§1; §11 #13) — later
Filed while in the core (not explored): **B-311** (S3, open: the View menu's Zoom + runs away from the pointer).
`qa resize` small, odd and large; chrome zoom extremes (crash suspected
with a narrow window at high zoom); text size; every theme for contrast.
A crash here is an S1 and gets fixed whenever it is found.

### C-18 · Settings and persistence (§8; §11 #14) — later
Corrupt, wrongly typed and unwritable `settings.json` (use `qa fresh`
afterwards); what persists across `qa restart`.
LEAD (code read 20261017-164501, unreproduced): Save Settings as Default still does `{:ok, path} =
Quillex.SettingsFile.save(…)` in the root (`qlx_root_scene.ex` ~3231, the `:save_settings_prompt` handler), and
`SettingsFile.save/1` returns `{:error, reason}` from `mkdir_p` / `File.write`: an unwritable config dir should crash
the root scene (S1 if it can lose buffers; INVENTORY §8 S2). Start C-18 here.

### C-19 · App shell: launch and quit (§1) — later
Quit with dirty buffers by every route; launch on a binary file
(`QLX_TARGET`); window close.

### C-20 · Status messages and help (§1) — later
Messages that overlap, stay forever, or bleed between actions; help
overlay's claims vs real behaviour.
