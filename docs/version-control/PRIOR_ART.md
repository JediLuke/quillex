# Prior art

*Checked 2026-12-23. Two parts: (1) editors, git clients, diff tools, terminal diff and bisect interfaces; (2) review tools, agent review tools and other version control systems. Each part states its own evidence labels. What we take from all of it is in part 1 section 6, the tables that close part 2, and `DESIGN.md`.*

# Part 1: editors, git clients, diff tools, terminal diff, bisect

*Checked 2026-12-23. None of this software was run; nothing was installed. Every claim comes from the tool's own documentation or source, fetched that day, unless it is labelled otherwise.*

**How to read the evidence labels**

- **[fetched]** The fact was read on 2026-12-23 from the official docs, README, release notes or source at the URL given.
- **[unverified, from memory]** Not confirmed that day. Treat as a lead.
- **[not found]** The pages named were read and do not mention the thing. That is evidence of absence from *those pages*, not proof the feature does not exist.

Each entry gives: what it does best, how it presents a diff, which diff options its interface exposes, one thing to take, one thing to avoid, and the source.

---

## 1. Editor-integrated

### 1.1 Git Tree Compare 1.21.0 (VS Code extension): the primary reference

**Best at:** turning "what differs from a base" into the file tree, and nothing else. It adds no diff view of its own; it opens VS Code's. **[fetched]** (`package.json` reports version 1.21.0, 35 commands, 24 settings.)

**Base selection.** "Change Base…" picks any branch, tag or commit; refs are sorted by `refSortOrder` (`committerdate` default, or `alphabetically`). The base is remembered per repository. `diffMode` is `merge` (default: compare against the merge base, matching a pull request) or `full` (compare directly), switchable from the view title ("Switch to Full Diff" / "Switch to Merge Diff"). Also: "Change Repository…", "Change Worktree…", "Switch to Working Tree", "Compare GitHub Pull Request…". **[fetched]**

**The list.** `viewMode` `tree` (default) or `list`; `sortOrder` `path` (default), `name`, `status`, `recentlyModified`, sorting only in list view; `compactFolders` (default on); `showDiffStats` (`+N −N`, default off); Filter Files / Clear Filter; Search Changes; Collapse All; `autoReveal` of the active file (default on); `iconStyle` `status` or `fileTheme`. **[fetched]**

**Reviewing.** `showCheckboxes` (default off) ticks files or folders as read; "Hide checked files"; `resetCheckboxOnFileChange` (default **off**) unticks a file that changes after being ticked. **[fetched]**

**Scope.** `omitUntrackedFiles`, `omitUnstagedChanges` (both default off), `findRenames` (on) with `renameThreshold` (50, range 0–100), `autoRefresh` (on), and `showCommitsPanel` (off): a panel of the commits between base and HEAD that narrows the comparison to a contiguous subset. **[fetched]**

**Actions.** Open Changes, Open File, Open All Changes (multi-file diff), Open Changed Files, Discard Changes (file or folder), Discard All Changes, Copy Path, optional "Open Changes with Difftool". `openChanges` (default on) decides whether a click opens the diff or the file. **[fetched]**

**Limits stated in the README.** Discard is disabled while a commit subset is selected, because the tree is then comparing two commits. The subset must be contiguous. The subset resets when the base changes or new commits land. Auto refresh misses files outside the workspace folder. **[fetched]**

| | |
|---|---|
| Take | The whole model: one base, merge or full, remembered per repository, with the tree as the result. Take the tick boxes too, but default the reset-on-change to **on**: that is the behaviour wanted when an agent keeps editing |
| Avoid | Options spread across a title bar, an overflow menu, a context menu and a settings page. Its diff options are not reachable from the diff at all, because the diff belongs to the host editor |
| Source | <https://github.com/letmaik/vscode-git-tree-compare> (`README.md`, `package.json` on `master`) |

### 1.2 VS Code's diff editor

**Best at:** a diff that is also a real editor, with a sensible narrow-width fallback. **Presentation:** side by side or inline, overview ruler, gutter with Stage and Revert buttons per change that apply to the selection when lines are selected ("Stage Selected Ranges"). **[fetched]**

**Option set and defaults**, read from `diffEditor.ts` and `editorConfigurationSchema.ts` on `main`: **[fetched]**

| Setting | Default | Note |
|---|---|---|
| `diffEditor.renderSideBySide` | `true` | |
| `diffEditor.useInlineViewWhenSpaceIsLimited` | `true` | The fallback |
| `diffEditor.renderSideBySideInlineBreakpoint` | `900` | Pixels. Below this the editor goes inline. The docs call the resulting mode "Automatic" and offer Inline / Side by Side / Automatic under More Actions > Diff View |
| `diffEditor.ignoreTrimWhitespace` | `true` | Leading and trailing whitespace changes are **hidden by default** |
| `diffEditor.diffAlgorithm` | `advanced-wasm` | Enum: `legacy`, `advanced`, `advanced-external`, `advanced-wasm`. These are VS Code's own algorithms, not git's |
| `diffEditor.hideUnchangedRegions.enabled` | `false` | With `contextLineCount` 3, `minimumLineCount` 3, `revealLineCount` 20 |
| `diffEditor.experimental.showMoves` | `false` | Detected moved code |
| `diffEditor.experimental.useTrueInlineView` | `false` | Word-level changes rendered inline |
| `diffEditor.maxComputationTime` | `5000` | ms; 0 is no timeout |
| `diffEditor.maxFileSize` | `50` | MB; 0 is no limit |
| `diffEditor.renderGutterMenu`, `renderMarginRevertIcon`, `renderIndicators` | `true` | |
| `diffEditor.wordWrap` | `inherit` | `off`, `on`, `inherit` |
| `originalEditable` | `false` | The base side is read-only |

Also **[fetched]**: an accessible diff viewer (F7) that presents changes as a unified patch; quick-diff gutter marks in ordinary editors that open an inline peek; the built-in git has blame and a per-file Timeline. A git bisect command in the built-in Source Control was searched for and **[not found]**; the "bisect" in VS Code's docs is extension bisect, an unrelated tool.

| | |
|---|---|
| Take | The width breakpoint with an explicit three-way choice (inline, side by side, automatic); a time budget and size cap on the diff with a visible notice; stage and revert in the gutter acting on the selection |
| Avoid | A default that silently hides whitespace changes. For reading an agent's work, hidden changes must be announced ("3 whitespace-only changes hidden"). Also avoid options that live only in a settings search |
| Source | <https://github.com/microsoft/vscode/blob/main/src/vs/editor/common/config/diffEditor.ts>, <https://code.visualstudio.com/docs/sourcecontrol/staging-commits> |

### 1.3 Magit, with Ediff

**Best at:** making every git noun on screen something you can act on, and showing a command's options before you run it.

**Status buffer.** One buffer gathers untracked files, unstaged and staged diffs, stashes, unpushed and unpulled commits and recent commits; sections for a merge, rebase, cherry-pick or **bisect** appear only while that operation is running. The contents are a hook (`magit-status-sections-hook`), so the buffer is composed, not fixed. **[fetched]**

**Sections that fold.** Sections nest like outline headings and have a type (`file`, `hunk`, `commit`). `TAB` toggles one; `1`–`4` show the buffer to a given depth (files only, hunks, and so on); `n`/`p` move by section. **[fetched]**

**Act on the thing at point.** `s` stages whatever the cursor is on: a file, a hunk, or, with a region inside a hunk, **only the selected lines**. A region that spans sibling sections acts on all of them. `u` unstages the same way. `k` discards, `v` reverses, `a` applies; these are built on `git apply`, and a prefix argument retries as a three-way merge. **[fetched]**

**Transient menus.** A prefix key opens a menu of switches, valued options and commands, showing current values; values can be set for the buffer, the session or saved (`D g`, `D s`, `D w` in the diff refresh menu). **[fetched]** The exact infix arguments shown by `D` (whitespace, context, algorithm, `--stat`) were not on the page read. **[unverified, from memory]:** they include `-b`, `-w`, `--diff-algorithm=`, `-U`, `-W`, `-M`, `-C`, `--stat`.

**Diff presentation and options.** Unified hunks inside foldable file sections. `+`/`-`/`0` grow, shrink and reset context while looking at the diff. `D t` toggles word-level refinement (`magit-diff-refine-hunk`: `nil`, `t` for the selected hunk only, `all`). `D r` flips `A..B` to `A...B`; `D f` swaps the two sides. Whitespace painting via `magit-diff-paint-whitespace`. **[fetched]**

**Ediff.** `e` (`magit-ediff-dwim`) guesses what to compare; on an uncommitted hunk it runs `magit-ediff-stage`. `E` offers compare (`r`), stage (`s`), show unstaged (`u`), staged (`i`), working tree (`w`), commit (`c`), stash (`z`) and conflict resolution (`m`, `M`). **[fetched]** **[unverified, from memory]:** `magit-ediff-stage` shows HEAD, index and working tree in three windows with the index editable, which is side-by-side staging by editing.

**Bisect.** See section 5.

| | |
|---|---|
| Take | One verb, many nouns: "Stage" means file, hunk or selected lines depending on what is selected. Fold levels as a single control. A menu that shows each option's current value and lets it be kept for this view, this session or always |
| Avoid | Discovery by key memory. Nothing in Magit can be found with a mouse; Quillex's version must put the same verbs on visible buttons and menu items. Also avoid `git apply` retried as a three-way merge without saying so: a stale hunk should be refused |
| Source | <https://docs.magit.vc/magit/Staging-and-Unstaging.html>, `Sections.html`, `Diffing.html`, `Applying.html`, `Ediffing.html`, `Status-Buffer.html` under the same path |

### 1.4 GitLens (VS Code extension)

**Best at:** blame as ambient information. Current-line blame at the end of the line and in the status bar; whole-file blame, "recent changes" and heatmap annotations; hovers with commit details and actions; stepping a file backward and forward through its revisions. A Search & Compare view compares any two refs and pins results. **[fetched]**

**Diff presentation:** VS Code's. No diff options of its own were on the README. **Free and paid:** blame, hovers, revision navigation and side-bar views are free; Commit Graph, Worktrees and Visual History are free only on public repositories. **Bisect:** the README does not mention it. **[fetched / not found]**

| | |
|---|---|
| Take | Three scales of blame: current line, whole-file column, and a step to "this file before that commit" |
| Avoid | Volume. Its command and view count is the complication requirement 7 forbids, and blame text on every line is clutter outside version-control mode |
| Source | <https://github.com/gitkraken/vscode-gitlens> (`README.md` on `main`) |

### 1.5 JetBrains IDEs (IntelliJ IDEA diff viewer)

**Best at:** the richest option set that is still on the diff's own toolbar. **Presentation:** "Side-by-side" or "Unified"; the right pane (or lower line) is editable for local files; chevrons apply a change across, Ctrl-click appends instead; "Collapse Unchanged Fragments"; "Synchronize Scrolling"; "Align Changes in Side-by-Side Diff" pads with blank space so lines correspond. **[fetched]**

**Options on the toolbar.** Ignore: "None" (default), "Trim whitespaces", "Ignore whitespaces", "Ignore whitespaces and empty lines", "Ignore imports and formatting". Highlighting: "Words", "Lines", "Split changes", "Characters", "None". **[fetched]**

**Blame ("Annotate").** Options "Ignore Whitespaces" (`-w`), "Detect Movements Within File" (`-M`), "Detect Movements Across Files" (`-C`), and "Annotate Previous Revision". "Show History for Selection" gives line history. **[fetched]** **Bisect:** not mentioned on either help page **[not found]**; a JetBrains support thread points to request IDEA-82718, which would not load. See section 5.

| | |
|---|---|
| Take | Two dropdowns on the diff toolbar, one for *what to ignore* and one for *how finely to highlight*, with plain labels. "Annotate Previous Revision" as a first-class step |
| Avoid | The changelist layer on top of git's index, which gives users two staging concepts **[unverified, from memory]** |
| Source | <https://www.jetbrains.com/help/idea/differences-viewer.html>, <https://www.jetbrains.com/help/idea/investigate-changes.html> |

### 1.6 Zed

**Best at:** the project diff as one editable multibuffer: every change is an editable excerpt, so several files can be edited from the review itself. Hunks and files are staged from it. **Presentation:** `diff_view_style` is `split` (default) or `unified`, applying to project diff, file history and stash diffs; `word_diff_enabled`; hunks can be expanded inline in an ordinary buffer. Inline blame for the current line with an optional delay. The Git panel has a tree view option. **Not found** on the page: comparing against an arbitrary branch, and bisect. **[fetched]**

| | |
|---|---|
| Take | Review and editing as the same surface. It supports the decision that the working-copy side is a real editor from the first release |
| Avoid | A project diff fixed to HEAD. Without a selectable base it cannot answer "what did this branch change" |
| Source | <https://zed.dev/docs/git> |

### 1.7 vim-fugitive

**Best at:** staging by editing. `:Gdiffsplit` puts the index beside the working tree in vimdiff, and `do`/`dp` move hunks between them: writing the index buffer stages. The summary window stages the file or hunk under the cursor (`s`, `u`, `-`), toggles an inline diff (`=`), and discards with `X`, **echoing a command that undoes the discard**. The maps work in visual mode on partial hunks. `:Git blame` opens a scroll-bound split; `-` re-blames at that commit, `<CR>` jumps to the patch that added the line. **[fetched]**

**Options:** whatever Vim's `diffopt` holds; none of its own. **Bisect:** the help file does not mention it **[not found]**. **[unverified, from memory]:** `:Git bisect …` runs through the generic `:Git` passthrough with no interface.

| | |
|---|---|
| Take | Every discard reports how to undo it. Re-blame "at this commit" on one key |
| Avoid | Diff settings that are global editor state. `diffopt` changes every diff window at once and is invisible while reading |
| Source | <https://github.com/tpope/vim-fugitive/blob/master/doc/fugitive.txt> |

### 1.8 gitsigns.nvim

**Best at:** the smallest footprint: gutter signs in ordinary buffers, with hunk actions on demand. `stage_hunk` / `reset_hunk` take a line range for partial hunks; `preview_hunk_inline`; `nav_hunk`; `blame_line` and whole-buffer `blame`; optional end-of-line blame. `change_base <rev>` re-points the gutter signs at any revision, and `diffthis <rev>` diffs against it; `toggle_word_diff`. **[fetched]** **[unverified, from memory]:** a `diff_opts` table selects algorithm, internal versus external diff, indent heuristic and `linematch`.

| | |
|---|---|
| Take | "Change base" applies to the gutter marks as well as the diff view, so one choice of base drives both |
| Avoid | Signs in every buffer by default. Under requirement 7 the gutter stays clean outside the mode |
| Source | <https://github.com/lewis6991/gitsigns.nvim> (`README.md` on `main`) |

### 1.9 diffview.nvim

**Best at:** the closest existing thing to Luke's requirement 4: one tab, a file panel of only the changed files, and a diff beside it. `:DiffviewOpen` takes any rev or range (`origin/main...HEAD`), `--cached`, `-uno` to hide untracked files, and paths. The panel's `listing_style` is `list` or `tree` (toggle `i`), with `flatten_dirs` (toggle `f`). Layouts: `diff2_horizontal` (default), `diff2_vertical`, `diff1_plain`, three- and four-way for merges, cycled in place. Index buffers are editable and writing one stages. `s`/`-` stage a file, `S` all, `U` unstage all; `X` restores a file and echoes the undo command. `:DiffviewFileHistory` with a visual range traces line history. Also supports Mercurial. **[fetched]**

| | |
|---|---|
| Take | List or tree as one toggle on the panel; layout cycled without leaving; one adapter interface already serving git and Mercurial |
| Avoid | The base entered as a typed rev expression. That is exactly what "Change Base…" with a recent-first ref list replaces |
| Source | <https://github.com/sindrets/diffview.nvim> (`README.md` on `main`) |

---

## 2. Git clients

### 2.1 Sublime Merge

**Best at:** speed, and context you drag. A diff starts condensed; **dragging the top or bottom edge of a hunk adds or removes context lines**, double-click adds a few, and a toggle on the hunk header switches to the whole file. Stages files, hunks and selected lines ("Stage lines"), including on untracked files (build 2063). A command palette holds everything. Three-column merge tool. **[fetched]**

**Options:** a `diff_algorithm` preference matching git's `diff.algorithm` by default (build 2091), respected by search and blame (build 2096); ignore whitespace (build 1084, limited to space and tab in 1092, preferences entry in 2020); word wrap (1092). **[fetched]** A forum post says `diff_style` takes `auto`, `inline`, `side-by-side` and that auto switches on width; that is a community source, not the docs. **Bisect:** the word does not appear in the changelog. **[not found]**

| | |
|---|---|
| Take | Context grown per hunk by direct manipulation, and blame that honours the chosen diff algorithm |
| Avoid | Options held in a JSON preferences file where nobody looking at a diff will find them |
| Source | <https://www.sublimemerge.com/docs/diff_context>, <https://www.sublimemerge.com/download> |

### 2.2 Fork

**Best at:** a complete mouse-driven client that includes a bisect mode (section 5). Side-by-side diff since 1.0.50 (2017), in Local Changes since 2.21 (2022). Partial staging since its first release; "subchunk staging in Entire File mode" (2.19). Ignore whitespace and "show entire file" on the revision diff; context size on a single dropdown (2.32). Blame with a timeline, navigation to commits and back/forward buttons. **[fetched]**

One release note is worth copying outright: **"Propose to disable 'ignore whitespaces' if chunk stage fails"** (2.42). A hunk computed with whitespace ignored is not a patch git will accept. **[fetched]**

| | |
|---|---|
| Take | Staging is computed from an unfiltered diff; if a display option makes a hunk unstageable, say so and offer the fix |
| Avoid | Blame and history in separate windows, which leave the editor |
| Source | <https://fork.dev/releasenotes> |

### 2.3 Tower

**Best at:** undo. The feature list offers stage, and **discard**, down to single lines, a Blame view, File History, a reflog view and "Undo everything" on Cmd+Z. "Diff controls" highlight changed words, hide whitespace changes and set a theme. **[fetched]** **Bisect:** absent from the feature list and from the Tower 18 release notes read **[not found]**; Tower's own bisect article describes the command line.

| | |
|---|---|
| Take | Undo as a promise covering discards and history edits, not a per-command afterthought |
| Avoid | Nothing specific confirmed from documentation |
| Source | <https://www.git-tower.com/features/all-features>, <https://www.git-tower.com/release-notes> |

### 2.4 GitKraken Desktop

**Best at:** the commit graph as the home screen. **Presentation:** three diff modes on visible toggles: **Hunk**, **Inline** (whole file), **Split**; word diffing, a mini-map, arrows between change sets, a Word Wrap toggle. History and Blame are buttons on the diff. The diff is not edited in place; "Edit in Working Directory" opens an editor. No whitespace or algorithm option on the page. **[fetched]** **Bisect:** an open request, "Implement git bisect", on its feedback board, with comments as late as 2024 (seen in search results; the page itself returned 403).

| | |
|---|---|
| Take | Three named layouts as a segmented control on the diff itself |
| Avoid | A diff you cannot type in, with editing behind a separate button |
| Source | <https://help.gitkraken.com/gitkraken-desktop/diff/>, <https://feedback.gitkraken.com/suggestions/187161/implement-git-bisect> |

### 2.5 GitHub Desktop

**Best at:** a small, legible subset. Click line numbers to include or exclude lines from the commit. A gear on the diff holds exactly two things: **Unified or Split**, and **Hide Whitespace Changes**. Arrows expand context; "Expand Whole File". Discarding added lines is offered from the gutter, but **single-line discard is disabled in a group that both adds and removes lines**. Discarded changes go to the system Trash and can be recovered from there. **[fetched]** Bisect was not looked for in its docs; no claim is made.

| | |
|---|---|
| Take | Discard that goes somewhere recoverable, and the honesty of disabling an action where it cannot be done safely |
| Avoid | Stopping there: no algorithm choice, no base other than the branch's own history |
| Source | <https://docs.github.com/en/desktop/making-changes-in-a-branch/committing-and-reviewing-changes-to-your-project-in-github-desktop> |

### 2.6 gitk

**Best at:** being everywhere git is, with diff options on the main window. Its source defines, in the diff pane header: a checkbox "Ignore space change", a "Lines of context" spinbox, radio buttons "Diff" / "Old version" / "New version", and a dropdown "Line diff" / "Markup words" / "Color words". **[fetched]** (first 100,000 characters of the `gitk` script.) It is what `git bisect visualize` opens in a graphical session. **[fetched]** No bisect controls were seen in the part of the source read; the rest was not read.

| | |
|---|---|
| Take | "Old version / New version" as a way to read one side alone, and options that sit beside the diff and apply at once |
| Avoid | A read-only viewer with no path from seeing to acting |
| Source | <https://github.com/j6t/gitk/blob/master/gitk>, <https://git-scm.com/docs/gitk> |

### 2.7 lazygit

**Best at:** putting advanced git (bisect, custom patches, undo) behind one key each with on-screen prompts. Staging view: `a` toggles hunk and line selection, `v` selects a range, space stages, `d` discards. Diffing mode (`W`) compares against any ref. `z`/`Z` undo and redo via the reflog, covering commits and branches but **not working-tree changes**. **[fetched]**

**Options changeable while looking at the diff:** `ctrl+w` toggles whitespace (`git.ignoreWhitespaceInDiffView`, default `false`); `{` `}` change context (`git.diffContextSize`, 3); `(` `)` change the rename similarity threshold (`git.renameSimilarityThreshold`, 50). `gui.splitDiff` `auto` splits only when a file has both staged and unstaged changes. `git.diffRenderers` pipes through delta or difftastic. **[fetched]**

| | |
|---|---|
| Take | Live adjustment of context, whitespace and rename threshold with the diff re-rendering in place. Stating plainly what undo does not cover |
| Avoid | Single-key bindings whose meaning changes per panel |
| Source | <https://github.com/jesseduffield/lazygit> (`README.md`, `docs/Config.md`, `docs/keybindings/Keybindings_en.md`) |

### 2.8 tig

**Best at:** a view per git noun (main, diff, log, tree, blob, blame, refs, status, stage, stash, grep) with consistent navigation. Stage view: `u` stages a chunk, `1` a **single line**, `\` splits a chunk (tig 2.0). Blame view: `,` re-blames at the parent commit. `W` toggles ignoring whitespace, `[` `]` change context; word-diff is a toggleable option since 2.5.5. **[fetched]** One release note records the mechanism lesson: single-line staging was fixed "by rewriting the diff chunk containing the line instead of using `--unidiff-zero`" (2.0). **Bisect:** not in the manual or `NEWS` **[not found]**.

| | |
|---|---|
| Take | Stage one line by rewriting its hunk, never by a zero-context patch. Blame's "parent" step |
| Avoid | Options passed as an environment variable (`TIG_DIFF_OPTS`) |
| Source | <https://github.com/jonas/tig/blob/master/doc/manual.adoc>, `NEWS.adoc` in the same repository |

### 2.9 GitUI

**Best at:** responsiveness through an asynchronous git API. Stages, unstages, reverts and resets files, hunks and lines; stash, branches, log search, commit hooks. Stated gaps: no git-lfs, no sparse repositories, interactive rebase and branch graph still on the roadmap. Blame is not in the README's feature list; **bisect is not mentioned**. **[fetched / not found]**

| | |
|---|---|
| Take | Never block the interface on git; every call is asynchronous |
| Avoid | Nothing specific confirmed from documentation |
| Source | <https://github.com/gitui-org/gitui> (`README.md` on `master`) |

---

## 3. Dedicated diff tools

### 3.1 Beyond Compare

**Best at:** separating *important* from *unimportant* differences by rule, and alignment the user can correct. The feature table lists: several alignment styles, suppressing alignment of differences, **manually aligning or breaking alignment**; rules that mark comments, whitespace, strings, regular expressions, case and line-ending style as unimportant; inline editing with dynamic recomparison; a thumbnail overview. Ignoring replaced text and renamed identifiers, and merge, are Pro only. **[fetched]** The v5 help offers Patience Diff alignment and a "Never align differences" checkbox (seen in search results for the alignment help page). **[unverified, from memory]:** unimportant differences are drawn in a muted colour and can be toggled out of view rather than deleted from the comparison.

| | |
|---|---|
| Take | Show ignored differences in a quieter colour instead of removing them; let the user fix a wrong alignment by hand |
| Avoid | A rules editor. It is the most powerful option set in this survey and also the hardest to learn |
| Source | <https://www.scootersoftware.com/kb/feature_compare>, <https://www.scootersoftware.com/v5help/sessiontextalignment.html> |

### 3.2 Kaleidoscope

**Best at:** readability. Three text layouts on a toolbar switcher: **Blocks**, **Fluid** (removes the empty filler so changes read as flowing text) and **Unified** (candidates on the left, result on the right, for merging). Change stepper in the bottom toolbar. "Ignore Whitespace" is a per-document toggle on the bottom toolbar with a global default. Settings include showing invisible characters only in changed areas, and "Normalize JSON" before comparing. No algorithm, case or line-ending setting. Git changesets and file history have their own windows. **[fetched]**

| | |
|---|---|
| Take | Invisible characters shown only where something changed. A normalising pre-pass for structured files, clearly labelled as altering what is compared |
| Avoid | Too few options for our purpose: one whitespace switch and no algorithm |
| Source | <https://kaleidoscope.app/help/docs/text-comparison-views>, <https://kaleidoscope.app/help/docs/text-compare-settings> |

### 3.3 Meld

**Best at:** the plainest live editable side-by-side diff. Both panes are edited directly; a central bar draws the correspondence between changed regions, with an arrow at each change: click to **replace**, Shift to **delete**, Ctrl to **insert above or below**. Scrolling over the bar steps between changes. Text filters are regular expressions whose matches are ignored but still shown; "ignore changes which insert or delete blank lines"; synchronization points. The docs are frank: filters cannot change the number of lines, and "it's easy to get text filtering wrong". **[fetched]** **[unverified, from memory]:** the diff re-computes as you type and Meld handles three-way comparison.

| | |
|---|---|
| Take | The link band between panes with one arrow per change. It is the mouse equivalent of Magit's "stage the thing at point" |
| Avoid | Regex filters that change what counts as a difference without changing what is drawn |
| Source | <https://meldmerge.org/help/file-changes.html>, <https://meldmerge.org/help/text-filters.html> |

### 3.4 KDiff3

The KDE documentation URLs tried returned 404, so everything here is **[unverified, from memory]**. Best at three-way merge with an output pane and a per-conflict choice of A, B or C. Options include ignoring numbers, C/C++ comments and case, a preprocessor command run before comparison, manual alignment of lines, and an overview column. Take: an overview strip beside the scrollbar. Avoid: a preprocessor that rewrites the text being compared with no sign of it in the view. Source to check: <https://kdiff3.sourceforge.net/>.

### 3.5 WinMerge

**Best at:** a complete option list where every option states its effect on merging. Location pane with both files as bars, the visible area and **lines connecting moved blocks**; a diff pane for the current difference; in-line highlighting at character level (default) or word level. **[fetched]**

Compare options and defaults: whitespace Compare (default) / Ignore change / Ignore all; ignore blank lines, case, carriage-return differences, numbers, comment differences, codepage (all off); **diff algorithm default, minimal, patience, histogram, none**; indent heuristic (on); "Completely unhighlight ignored differences" (off); "Align similar lines" (off); moved block detection (off); automatic rescan (off; when on, one second after typing stops). The manual warns that ignored differences **cannot be merged and are excluded from the count**, and advises resetting ignore options before merging. **[fetched]**

| | |
|---|---|
| Take | Git's own algorithm names in a visible list. The rule that an ignored difference is not actionable, stated in the interface |
| Avoid | Rescan off by default with a one-second debounce. Quillex has committed to a live diff |
| Source | <https://manual.winmerge.org/en/Compare_files.html>, <https://manual.winmerge.org/en/Configuration.html> |

### 3.6 P4Merge

The P4V diff page tried returned 404. From search results for Perforce's P4Merge manual: whitespace and line-ending handling is one control, **File > Comparison Method**, set per session with a default in Preferences, and inline differences are a toolbar toggle ("Inline Diffs"). **[unverified, from memory]:** the method is a four-step ladder from "recognise all differences" to "ignore all whitespace", and panes are joined by coloured bands. Take: whitespace handling as one ordered choice instead of four checkboxes. Avoid: nothing confirmed. Source: <https://www.perforce.com/manuals/p4merge/Content/P4Merge/diff-merge.text_diff.html>.

---

## 4. Terminal diff

### 4.1 `git diff`

The reference for every option Quillex will name. **[fetched]**

| Area | Flags |
|---|---|
| Algorithm | `--diff-algorithm=` `myers` (default), `minimal`, `patience`, `histogram`; `--anchored=<text>`; `--indent-heuristic` (on by default) |
| Whitespace | `-w`, `-b`, `--ignore-space-at-eol`, `--ignore-cr-at-eol`, `--ignore-blank-lines`, `-I<regex>` |
| Within a line | `--word-diff=` `color`, `plain`, `porcelain`, `none`; `--word-diff-regex=` (`.` gives character level) |
| Moved code | `--color-moved=` `no`, `plain`, `blocks`, `zebra` (the mode when the flag is given bare), `dimmed-zebra`; `--color-moved-ws=` including `allow-indentation-change` |
| Renames | `-M[<n>]` (50% default), `-C`, `--find-copies-harder`, `-B` |
| Context | `-U<n>` (3), `-W` whole function, `--inter-hunk-context=<n>` |
| Base | `A...B` and `--merge-base` both diff from the merge base |

Take: `--word-diff=porcelain` and the plain patch are machine-readable; build on them. Avoid: presenting `-w`, `-b` and the three `--ignore-*` flags as five unexplained switches. Source: <https://git-scm.com/docs/git-diff>.

### 4.2 delta

**Best at:** within-line emphasis on top of an ordinary git patch, with syntax highlighting. Options and defaults: `--side-by-side` (off), `--line-numbers` (off), `--navigate` (off), `--word-diff-regex` (`\w+`), **`--max-line-distance` (0.6): the threshold for pairing a removed and an added line as the same line**, `--max-line-length` (3000, then truncated), `--wrap-max-lines` (2), `--tabs` (8), `--keep-plus-minus-markers` (off). It honours git's `--color-moved`, restyles merge conflicts and formats `git blame`. **[fetched]**

| | |
|---|---|
| Take | A similarity threshold decides whether two lines are shown as "changed" or as "removed and added". Expose it or at least fix and document it |
| Avoid | Truncating long lines. In an editor the line must stay whole |
| Source | <https://dandavison.github.io/delta/full---help-output.html> |

### 4.3 difftastic

**Best at:** structural diff. It parses both sides with tree-sitter and compares syntax trees, so a formatter's re-wrapping or an added wrapper does not show as a change. It reports real line numbers instead of hunk headers. **[fetched]**

Its manual lists its own weak points: sliders among repeated nodes, spurious matches on shared delimiters, small edits inside large strings, reflowed comments; blank-line-only changes are **hidden**; ordering is always significant; **on a parse error it falls back to a line diff** (`DFT_PARSE_ERROR_LIMIT`). **[fetched]** **[unverified, from memory]:** it has side-by-side and inline display modes, byte and graph-size limits that also trigger the fallback, and produces no patch, so nothing it shows can be staged.

| | |
|---|---|
| Take | "Formatting only" as a category the reader can collapse. For agent review this is the single most useful noise filter |
| Avoid | A display that cannot be turned back into a patch. Staging must come from the line diff; structure can only decorate it |
| Source | <https://difftastic.wilfred.me.uk/>, <https://difftastic.wilfred.me.uk/tricky_cases.html> |

### 4.4 diff-so-fancy

**Best at:** cosmetic clean-up of git's output: readable file headers, no leading `+`/`-`, marked empty lines, rulers. Options (all default on): `markEmptyLines`, `changeHunkIndicators`, `stripLeadingSymbols`, `useUnicodeRuler`; `rulerWidth` defaults to the screen. It supports patch mode through `interactive.diffFilter`. **[fetched]** **[unverified, from memory]:** within-line emphasis comes from git's bundled `diff-highlight`.

Take: empty-line changes need their own mark, or they are invisible. Avoid: stripping the symbols and relying on colour alone. Source: <https://github.com/so-fancy/diff-so-fancy>.

---

## 5. Bisect interfaces

Each row was checked against the tool's own documentation on 2026-12-23.

| Tool | Bisect interface? | What the docs say | Evidence |
|---|---|---|---|
| **SmartGit** | **Yes, full** | Branch > Bisect > Start. Bad commits are red dots and good ones green in the log. Right-click "Mark as Good"; "Try Commit" checks one out to test. A banner holds "Mark HEAD as Bad", "Mark HEAD as Good" and "Abort". A "Bisect Finished" dialog shows the culprit's id, author and message with Copy ID, Leave Bisect, Continue Bisect. Leaving restores the starting branch | **[fetched]** <https://docs.smartgit.dev/Latest/Manual/GUI/Bisect.html> |
| **Fork** | **Yes, full** | Repository > Bisect enters "bisect mode" (Mac 1.0.90, Feb 2020; Windows 1.48, May 2020). Progress is drawn in the commit timeline. Later: skip (2.50), good and bad commits coloured (2.56), clickable refs in a bisect status bar and focus on the next commit after each answer (2.64), button order and skip labels (2.67, May 2026) | **[fetched]** <https://fork.dev/releasenotes>, <https://git-fork.com/blog/posts/forkwin-1.48> |
| **Magit** | **Yes** | `B` transient: `B B` start (uses a region spanning two commits if there is one), `B s` run a command automatically, then `B b` bad, `B g` good, `B k` skip, `B m` mark with custom terms, `B r` reset. The status buffer gains a bisect section; `magit-bisect-show-graph` controls a graph of the commits left | **[fetched]** <https://docs.magit.vc/magit/Bisecting.html> |
| **lazygit** | **Yes** | `b` in the commits view opens bisect options: "mark a commit as good/bad in order to begin a git bisect". No bisect configuration keys | **[fetched]** <https://github.com/jesseduffield/lazygit> |
| **grut** | **Yes** | `Ctrl+b`, asks for bad then good. The status bar shows the current step, an estimated total (log₂ of the range), commits remaining and a progress bar. `g`, `b`, `r` reset. The result screen shows the culprit; Enter opens its diff. No skip or automatic run on the page | **[fetched]** <https://jongio.github.io/grut/docs/git-bisect/> |
| **git itself** | Hand-off only | `git bisect visualize` opens gitk in a graphical session, otherwise `git log`. `bisect log` and `bisect replay` are the documented way to undo a wrong answer. `bisect run`: exit 0 good, 1–127 bad, **125 skip**, anything else aborts. `--first-parent`, `--no-checkout` (`BISECT_HEAD`), custom terms | **[fetched]** <https://git-scm.com/docs/git-bisect> |
| **gitk** | Viewer only | Opened by `bisect visualize` to show remaining suspects. No bisect controls in the part of its source read | **[fetched]**, partial |
| **tig** | Not found | Nothing in the manual or `NEWS`. A git commit message says `git bisect visualize tig` is accepted (search result only) | **[not found]** |
| **vim-fugitive** | Not found | Help file has no bisect entry | **[not found]** |
| **JetBrains** | Not found | Neither help page mentions it. A support thread cites request IDEA-82718 and a staff remark that it is "a rather rare operation"; the tracker would not load. A third-party plugin "Git Bisect Run" is named in a 2021 article | **[not found]**, secondary sources |
| **Sublime Merge** | Not found | "bisect" does not occur in the changelog | **[not found]** <https://www.sublimemerge.com/download> |
| **Tower** | Not found | Absent from the feature list and the release notes read. Tower's bisect article teaches the command line | **[not found]** |
| **GitKraken** | Requested | "Implement git bisect" is on its feedback board with comments into 2024, one asking to *see* which commits were tested and the output of `bisect run`. Page returned 403; status not confirmed | search result |
| **Sourcetree** | Requested | SRCTREE-5090 "Support git bisect": created 12 Oct 2017, 4 votes, status Closed with resolution Unresolved. An older request, SRCTREE-1125, also appeared in search | **[fetched]** <https://jira.atlassian.com/browse/SRCTREE-5090> |
| **GitLens, Zed, GitUI** | Not found | Not mentioned in the README or docs page read for each | **[not found]** |
| **VS Code built-in, GitHub Desktop** | Not checked properly | A search found nothing for VS Code; GitHub Desktop was not searched | no claim |

**What this shows.** The brief's lead ("little beyond a Sourcetree request and grut") was too pessimistic. SmartGit and Fork ship complete, mouse-driven bisect modes, and Magit and lazygit have keyboard ones. What none of the documented interfaces has:

- **a safe location.** All of them bisect in the real checkout. None documents a worktree option
- **undo of one answer.** Git's own answer is `bisect log`, edit, `reset`, `replay`. No interface read wraps that
- **automatic run with visible output and cancel**, in a GUI. Magit has `B s`; SmartGit and Fork do not document one. The GitKraken request asks for exactly this
- **steps remaining**, outside grut
- **the culprit's diff opening by itself.** grut needs Enter; SmartGit shows a dialog with the id

Those five are where a Quillex bisect can be better than what exists, not merely present.

---

## 6. What we would want to do as well

1. **One base, merge or full, remembered per repository** (Git Tree Compare). "Change Base…" lists refs most-recent first; merge-base is the default because it matches what a pull request shows.
2. **The changed files replace the file tree**, as list or tree on one toggle, with compact folders, `+N −N` counts, a filter, and an obvious "back to files" (Git Tree Compare, diffview.nvim).
3. **Review ticks that untick themselves when the file changes again**, on by default (Git Tree Compare has it, off by default).
4. **Options on the diff, not in settings.** Two controls in plain words, *what to ignore* and *how finely to highlight* (JetBrains), plus algorithm by git's own names (WinMerge, Sublime Merge) and context adjusted in place (lazygit, Magit, Sublime Merge's drag). Each re-renders the diff at once.
5. **Never hide a change silently.** If whitespace or formatting is being ignored, say how many changes are hidden, or draw them muted (Beyond Compare) rather than follow VS Code's `ignoreTrimWhitespace: true`.
6. **Ignored differences are not actionable.** Hunks for staging come from the unfiltered diff; when a display option blocks staging, say so and offer to switch it off (Fork 2.42, WinMerge's manual).
7. **Side by side with a real editor on the working-copy side**, live as you type (Meld, Beyond Compare, JetBrains, Zed), with a width breakpoint that falls back to inline and an explicit inline / side by side / automatic choice (VS Code, 900 px).
8. **A link band between the panes with one control per change** (Meld), and stage / revert buttons in the gutter that act on the selection when there is one (VS Code).
9. **One verb for file, hunk and selected lines** (Magit, fugitive, tig, lazygit). Build a single line's patch by rewriting its hunk, never with zero context (tig 2.0).
10. **Every discard is recoverable and says how** (fugitive echoes the undo command; GitHub Desktop uses the Trash; Tower promises undo). Disable the action where it cannot be done safely (GitHub Desktop's mixed groups).
11. **Blame at three scales**: current line, whole-file column, and "blame before this commit" as one step (GitLens, JetBrains, fugitive `-`, tig `,`), with ignore-whitespace and follow-moves as visible switches (JetBrains) and honouring the chosen diff algorithm (Sublime Merge).
12. **A menu that shows each option's current value** and lets it apply to this view, this session or always (Magit's transient), drawn as an ordinary mouse menu.
13. **A bisect mode with a banner**: good, bad, skip and abort always visible, marked commits coloured in the list (SmartGit, Fork), steps remaining and a progress bar (grut), and the culprit's diff opened on arrival.
14. **Bisect where the others stop**: a worktree by default so the user's files do not move, undo of the last answer (wrapping `bisect log` and `replay`), and an automatic run with live output, cancel and exit code 125 understood.
15. **Stay out of the way.** No gutter signs, blame text or panels outside the mode (the opposite of GitLens and gitsigns defaults); a time budget and a size cap on the diff with a visible notice (VS Code: 5,000 ms, 50 MB); git never blocks the interface (GitUI).

---

# Part 2: review tools, agent review tools, other version control systems

**Checked: 2026-12-23.** Everything here comes from official documentation or
release pages fetched on that date, unless marked *unverified, from memory*.
Nothing was installed or run: no `jj`, no `hg`. Every jj and hg command below is
therefore read from documentation, not executed, and should be re-proved against
a real binary before any code depends on it.

Versions seen: Jujutsu **0.48.0** (3 Dec 2026), Mercurial **7.2.x**, Hunk
**0.26.0** (14 Dec 2026), mdiff **0.1.22** (25 Mar 2026). The jj documentation
has moved: `jj-vcs.github.io/jj` now redirects to **`docs.jj-vcs.dev`**.

---

## P2. Review tools

These are web tools built for a human reviewing another human's pushed work. What
they have worked out, over many years, is the bookkeeping of *partial, repeated*
review: exactly the problem of reading an agent that keeps editing.

| Tool | Best at | Diff presentation | Reviewed state and how it resets | "Since last review" |
|---|---|---|---|---|
| **GitHub** | Being the default; low ceremony | Unified or split, file tree, hide whitespace (remembered per PR), filter by file type | "Viewed" tick per file collapses it and feeds a progress count. "If the file changes after you view the file, it will be unmarked as viewed", with a *Changed since last view* badge | Weak. A commit selector exists; a "show commits since last review" entry was listed as disabled in the Dec 2025 preview of the new Files changed page. Current state unverified |
| **GitLab** | Diff *versions* | Inline or side by side, tree or list file browser, one file at a time, hide whitespace | "Viewed" tick; the file stays hidden "until it changes again" (reset on content change or by unticking) | A new version per **push** (not per commit); any two versions can be compared |
| **Gerrit** | Patch sets as the unit of review | Side by side or unified; whitespace: none / trailing / leading+trailing / all; context lines | "Reviewed" tick per file per patch set; optional auto-mark when the file is viewed | Pick patch set A (left) and B (right); Base is the default left. When the two patch sets have different bases, **rebase-only edits are detected and coloured differently** |
| **Reviewable** | The most complete model of review state | Per-file left and right *bounds* dragged across a matrix of files × revisions (⊥, r1, r2…) | Marks are stored **per file, per revision, per reviewer**. A mark counts when given at or after the right bound | "Show Diffs to Review" sets every file's bounds to the next range *you* have not reviewed, and runs on load by default |
| **Graphite** | Stacked pull requests | GitHub-like, with a stack navigator | (Viewed ticks: unverified) | PR versions v1, v2… per `gt submit`; a banner "hide reviewed changes" switches to *last version you reviewed → latest* |

**Common ground among all five**

1. Reviewed state is **per file**, never per repository, and it is tied to a
   version of that file's content. When the content changes, the tick goes.
2. The good ones keep the *old* reviewed version, so that the reset is not just
   "look again" but "look at only what moved". GitHub drops the tick and shows the
   whole file diff again; Reviewable, Gerrit, GitLab and Graphite can show old
   reviewed → new.
3. Generated and vendored files are pushed out of the way by default. GitLab
   collapses them (`gitlab-generated` in `.gitattributes`); Reviewable hides
   generated files and auto-groups *renamed only*, *vendored* and *reverted*.
4. A rebase is noise. Gerrit colours it; Reviewable collapses base changes and
   flags a revision as "base changes only". Graphite's and GitLab's documents do
   not say how they treat it.

**Take and avoid**

| Tool | Take | Avoid | Source |
|---|---|---|---|
| GitHub | The tick that unticks itself, plus a visible progress count ("7 of 23 viewed") | Losing what was reviewed: after the reset the reader gets the whole diff again | [docs.github.com](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/reviewing-changes-in-pull-requests/reviewing-proposed-changes-in-a-pull-request), [blog](https://github.blog/news-insights/product-news/mark-files-as-viewed/), [changelog 2025-12-11](https://github.blog/changelog/2025-12-11-review-commit-by-commit-improved-filtering-and-more-in-the-pull-request-files-changed-public-preview/) |
| GitLab | Collapsing generated files by a declared rule; "one file at a time" as an option | Versions tied to pushes: locally there is no push, so the unit must be something else | [changes](https://docs.gitlab.com/user/project/merge_requests/changes/), [versions](https://docs.gitlab.com/user/project/merge_requests/versions/) |
| Gerrit | Telling the reader which hunks differ *only because the base moved* | The A/B patch-set selector as the primary control: powerful, and opaque to a newcomer | [user-review-ui](https://gerrit-review.googlesource.com/Documentation/user-review-ui.html) |
| Reviewable | One button that means "show me what I have not seen", computed per file | The file matrix. It is the right data model and too much interface | [docs.reviewable.io/files](https://docs.reviewable.io/files.html) |
| Graphite | The banner: offered only when a reviewed thing has changed, one click, reversible | Depending on a submit step to cut versions | [pull-request-versions](https://graphite.com/docs/pull-request-versions), [review-pull-requests](https://graphite.com/docs/review-pull-requests) |

**What this means for Quillex.** Store, per file, the *content identity that was
on screen when the tick was set* (a hash of the working-copy content, and the
base it was compared against). That one record gives GitHub's auto-untick for
free, and also Reviewable's "since I last looked" diff, because the reviewed
content can be kept and used as the left side. Section 8.6 of the brief asks for
exactly this; Git Tree Compare has only the first half.

**Stacks.** Graphite and Gerrit (the relation chain: ancestors and descendants of
a change) treat a stack as a list of small diffs, each against its parent.
Jujutsu makes the same shape native. For Quillex this is "choose a base" applied
repeatedly, and needs nothing beyond a base picker that offers *the parent
change* as well as *the trunk*. It is not first-release work.

---

## P2. Agent review tools

All of these are young. Version numbers and behaviour will have changed by the
time this is read.

### Hunk 0.26.0 (modem-dev/hunk, MIT, TypeScript, about 10k stars)

A "review-first terminal diff viewer for agentic coders".

- **Presentation:** one scrolling stream of every changed file with a sidebar;
  split, unified, or automatic by width (`auto_split_min_width`); syntax
  highlighting; mouse and keyboard, including mouse-selectable menus. No
  structural diff.
- **Agent link:** inline agent annotations beside the code, hidden until `a` is
  pressed. The agent talks to a *live Hunk session* through an installable skill
  (`hunk-review`; `hunk skill show` for agents without a skill system). Notes
  became one card per thread with a Notes tab in recent releases. `hunk diff
  --web` serves the same review as a local page with mouse line-range notes.
- **Live:** `hunk diff --watch` reloads as the working tree changes.
- **Several systems:** git by default; **Jujutsu and Sapling are auto-detected**,
  `hunk diff [revset]` passes native revsets through, `vcs = "git" | "jj" | "sl"`
  overrides. `hunk status` lists sibling git worktrees. Extensions can add a VCS
  backend or transform a changeset (the example given is filtering lockfiles).
- **Absent, as far as the README shows:** viewed ticks, "since I last looked",
  accept or reject per hunk.
- **Take:** annotations that are *off by default and one key away*; and the proof
  that one viewer over git, jj and sl is practical if revsets are passed through
  untranslated.
- **Avoid:** a session daemon and a skill protocol as the price of agent
  comments. Too much machinery for a first release.
- Source: <https://github.com/modem-dev/hunk>, <https://github.com/modem-dev/hunk/releases>

### mdiff 0.1.22 (crate `mutiny-diff`, MIT, Rust)

"A terminal UI for reviewing git diffs and providing feedback to coding agents."

- **Presentation:** split or unified (`Tab`); tree-sitter highlighting; hide
  whitespace-only changes (`w`); jump by hunk; fuzzy file filter; search across
  all diff content; **change the comparison ref at runtime (`t`)**.
- **Comments back to the agent:** select lines, add a comment; annotations
  **persist per comparison target** across sessions. Annotations plus their diff
  context are "rendered into a structured prompt", which can be previewed (`p`),
  copied (`y`), or sent to a configured agent command (`Ctrl+A`, a template with
  `{rendered_prompt}`).
- **Worktrees:** a worktree browser (`--wt`, `Ctrl+W`) that detects which agent is
  active in each (Claude Code, Codex, OpenCode, Gemini are listed). `f` "freezes"
  a worktree by staging everything and committing.
- **Writes:** whole files only: stage, unstage, restore, commit. No hunk staging.
- **Absent:** live refresh (manual `R`), viewed state, "since last review".
- **Take:** *the comment's destination is a prompt on the clipboard.* No protocol,
  no daemon, works with every agent that exists or will exist. This is the right
  first step for "comments handed back to the agent".
- **Avoid:** "freeze" as a one-key commit of everything. A snapshot should not
  enter the user's branch history.
- Source: <https://lib.rs/crates/mutiny-diff>

### stagewise diff review

An agent in a browser toolbar; the review covers the agent's own edits.

- **Model:** edits are "written to disk immediately" and a diff is recorded at
  the same moment. "Every edit is a discrete unit tracked at the tool-call
  level", with states written → reviewing → accepted or rejected → undone →
  redone.
- **Presentation:** a compact summary in the chat (files, `+`/`−`), expanding to a
  Diff Review page: scrollable file list, side by side, controls per hunk and
  per file.
- **Accept / reject:** per hunk, and all hunks in a file. Reject reverts ("the
  file reverts to its previous state"); "accepted hunks disappear from pending
  review". Undo rolls back everything from one agent action.
- **Not stated:** what happens to a pending hunk when the agent or the user edits
  the file again, and any relation to git.
- **Take:** *accept* is not a write to the repository. It means "I have read this;
  stop showing it". That is the same thing as a viewed tick at hunk grain, and it
  needs no index.
- **Avoid:** tracking at the tool-call level. Only the agent's own host can do
  that; an editor beside an arbitrary CLI agent sees files change and nothing
  more.
- Source: <https://docs.stagewise.io/core-concepts/diff-review.md>

### PostHog Code (code review)

The two documentation URLs (`/docs/posthog-code/code-review` and
`/docs/posthog-desktop/code-review`) served an unrelated "Self-driving" page when
fetched, so what follows is from search-result extracts of those pages only:
**partly unverified**.

- Every task has a built-in diff panel for the agent's changes "before they're
  committed or merged": read the edits, leave inline feedback with a plus button
  on a line, manage what is staged, follow up on PR comments.
- **Batch mode:** comments are held and sent to the agent together when the
  review is submitted, so the agent takes them in one follow-up.
- With a linked PR, GitHub review comments appear inline and replies go back to
  GitHub.
- Worktrees (beta) give each agent an isolated checkout; `.worktreeinclude`
  copies ignored files into a new worktree and `.worktreelink` symlinks them.
- **Take:** batching. Comments sent one at a time make the agent start work on the
  first while the reader is still writing the third.
- **Avoid:** nothing established from the material available.
- Source: <https://posthog.com/docs/posthog-code/code-review>, <https://posthog.com/docs/posthog-code/worktrees>

### Cursor

The documentation is in motion (`cursor.com/docs/agent/review` redirected
elsewhere on the day), so this mixes the official page with forum threads and is
**partly unverified**.

- **Editor window:** inline diffs in the file; a floating review bar to accept or
  reject the current file and step to the next file with pending changes; finer
  control by rejecting unwanted lines and then accepting the rest. A *Review
  changes* button shows the full diff after a response.
- **Agents window (newer):** file-level diffs with stage, unstage and revert in a
  dedicated diff tab; no per-change accept. Cursor staff on the forum: "For
  per-change review, use the Editor Window." Several forum threads in 2026 ask
  for the older per-change review back, and report changes being auto-accepted.
- **Live:** "The diff view shows changes as they happen."
- **Checkpoints:** a snapshot of the workspace before the agent edits, restorable
  from the chat.
- **Agent Review / Find Issues:** a second agent reads the diff "line by line and
  flags potential problems"; for all local changes it compares against the main
  branch. Bugbot does the same on pull requests.
- **Worktrees:** `-w` / `--worktree` in the CLI; checkouts under
  `~/.cursor/worktrees/<repo>/<name>`.
- **Take:** the review bar's *next file with pending changes*. One control that
  walks the unreviewed set is worth more than a good file list.
- **Avoid:** the lesson of the forum threads. Users who had per-hunk review and
  lost it to file-level review are loud about it. Do not ship coarse and call it
  review; and never mark anything accepted that the user did not act on.
- Source: <https://cursor.com/docs/agent/review>, <https://cursor.com/docs/cli/using>, [forum 160526](https://forum.cursor.com/t/when-using-agents-window-should-approve-undo-diffs-be-visible-and-actionable-in-the-files-tab-and-other-questions/160526), [forum 160856](https://forum.cursor.com/t/bring-back-per-change-apply-inline-diff-review-you-re-throwing-away-your-best-ux-advantage/160856)

### What the coding CLIs show

| CLI | What the user sees of a change | Recovery | Source |
|---|---|---|---|
| **Claude Code** | A diff per proposed edit at the approval prompt; edits listed in the transcript (*unverified, from memory*; the checkpointing page does not describe diff display) | Checkpoints: one per prompt, the 100 most recent, kept about 30 days. `/rewind` restores code, conversation, or both. **Files changed only by shell commands are not tracked; most subagent edits are not restored**; restoring can discard edits made by the user or another session to a tracked file. "Not a replacement for version control" | <https://code.claude.com/docs/en/checkpointing> |
| **Codex CLI** | `/diff` in the session; `codex review` runs "a non-interactive review of uncommitted changes, a base branch diff, a commit, or custom review instructions" (the `/diff` description itself is *unverified, from memory*; the page was truncated) | Unverified | <https://developers.openai.com/codex/cli/slash-commands> (redirects) |
| **aider** | `/diff` shows "changes since your last message" | **A git commit per edit**; dirty files are committed first so the user's work and aider's stay separate; `/undo` discards the last one. Adds "(aider)" to author and committer names | <https://aider.chat/docs/git.html> |

Three things follow for Quillex:

1. **No CLI offers a place to read the whole change well.** Each shows one edit as
   it happens, in a scrolling transcript. That is the gap the brief's requirement
   8 describes, and it is still open.
2. **An agent's own undo is partial and private.** Claude Code's checkpoints miss
   shell edits and subagents and live outside the repository. Quillex cannot rely
   on any agent's history for "what changed since I last looked"; it must take
   its own snapshots.
3. **aider is the exception that shows the alternative:** if every agent turn is a
   commit, "since I last looked" is just a base. Blame then credits "(aider)",
   which answers the brief's question in 8.2 for that tool only. Jujutsu gives
   the same property to every tool (below).

### The six questions from section 8.6, across the field

| Question | Who answers it | How |
|---|---|---|
| What changed since I last looked | Reviewable, Graphite, Gerrit, GitLab (web); aider `/diff`. **None of the local agent viewers** | Keep the reviewed version; diff it against the current one |
| Accept or reject per hunk | stagewise; Cursor's editor window | Accept = stop showing; reject = revert that hunk on disk |
| Comments back to the agent | mdiff (rendered prompt), Hunk (live session and skill), PostHog Code (batched) | The prompt on a clipboard is the only one that needs no integration |
| Several worktrees | mdiff (browser, detects the agent), Hunk (`status`), Cursor, PostHog Code | List `git worktree list`; show which has changes |
| Readable while being written | Hunk `--watch`, Cursor | Reload on change. Nobody documents how scroll position or half-written files are handled: an open design problem |
| Change against noise | GitLab, Reviewable (generated, vendored, renamed-only, reverted); Gerrit (rebase edits); Hunk (extension to filter lockfiles); mdiff (whitespace) | Group, collapse by default, never hide silently |

---

## P2. Other version control systems

### Jujutsu (jj 0.48.0)

Sources are the official documentation at `docs.jj-vcs.dev/latest/`:
[working-copy](https://docs.jj-vcs.dev/latest/working-copy/),
[git-comparison](https://docs.jj-vcs.dev/latest/git-comparison/),
[git-command-table](https://docs.jj-vcs.dev/latest/git-command-table/),
[git-compatibility](https://docs.jj-vcs.dev/latest/git-compatibility/),
[cli-reference](https://docs.jj-vcs.dev/latest/cli-reference/),
[operation-log](https://docs.jj-vcs.dev/latest/operation-log/),
[conflicts](https://docs.jj-vcs.dev/latest/conflicts/),
[revsets](https://docs.jj-vcs.dev/latest/revsets/),
[templates](https://docs.jj-vcs.dev/latest/templates/),
[config](https://docs.jj-vcs.dev/latest/config/),
[FAQ](https://docs.jj-vcs.dev/latest/FAQ/),
[glossary](https://docs.jj-vcs.dev/latest/glossary/),
[releases](https://github.com/jj-vcs/jj/releases).

**No index; the working copy is a commit.** "There's no index (staging area)."
"The working copy is automatically committed." The working-copy commit is written
`@`; its parent is `@-`. New files are tracked implicitly (`snapshot.auto-track`
narrows this; new files over `snapshot.max-new-file-size`, default 1 MiB, are not
snapshotted). `jj diff` with no arguments is therefore *parent → working copy*,
the equivalent of `git diff HEAD`.

**What replaces staging.** The index is "very similar to an intermediate commit",
so jj uses real commits:

| Git habit | jj | What it does |
|---|---|---|
| `git add -p; git commit` | `jj split` (interactive by default with no paths), or `jj commit -i` | Opens a diff editor; the selected part stays in the commit, the rest goes to a new child. `--parallel` makes siblings |
| `git add -p; git commit --amend` | `jj squash -i` (or `jj squash <paths>`) | Moves the selected part of `@` into its parent. `--from` / `--into` choose any pair |
| `git restore <paths>` | `jj restore <paths>` | Makes paths in `--into` match `--from`; defaults restore `@` from its parent. `-i` selects parts |
| `git stash` | `jj new @-` | No stash exists. The old working-copy commit simply remains as a sibling; `jj edit` returns to it |

Selection of *parts* goes through a diff editor (`ui.diff-editor`, default the
built-in terminal one; `--tool <name>` picks another). So "stage this hunk" from
a GUI means either driving `--tool` with a program Quillex supplies, or
constructing the wanted content and using path-level commands. The exact contract
of a `--tool` program (it is given before and after directories and edits the
after side) is *unverified, from memory*, and is the first thing to prove with a
real binary.

**The honest mapping for the interface.** In jj there are not three states (HEAD,
index, working copy) but two (parent, working-copy commit), and *the chosen part
moves to another commit*. A UI that says "Stage hunk" on jj is lying; one that
says **"Move hunk to…"** with a destination (*the index* on git; *the parent
change* or *a new change* on jj) is true of both. Mercurial fits the same words:
*the next commit*.

**Change ids and commit ids.** "A change is a commit as it evolves over time." A
*change id* is stable across rewrites; a *commit id* names one immutable
snapshot. Change ids print in the letters `z`–`k` and commit ids in hex, so the
two rarely collide; `change_id(prefix)` and `commit_id(prefix)` force one
reading. A bare symbol resolves as tag, then bookmark, then id. A change with
more than one visible commit is *divergent*, the bare id is then an error, and
`<change id>/<offset>` addresses one of them. Anything Quillex stores about "this
change" (reviewed ticks, comments) should be keyed by change id on jj and commit
id on git, behind one opaque `revision_id`.

**Bookmarks, not a current branch.** "A bookmark is a named pointer to a commit."
There is no checked-out branch, and bookmarks do not advance when a commit is
made on top. In a git-backed repository jj "usually leaves Git in a detached HEAD
state". So *current branch* is not a common concept; "where am I" is `@` and its
description. For the default base jj supplies `trunk()`: "the head commit for the
default bookmark of the default remote".

**Conflicts are committed.** "Jujutsu can record conflicted states in commits";
"No commands fail because of merge conflicts"; a conflicting rebase "will
succeed" with the conflict recorded. Resolution is "check out the conflicted
commit, resolve conflicts, and amend", at any later time. Files in the working
copy get markers; the default style is jj's own (`%%%%%%%` introduces a diff to
apply to the `+++++++` snapshot), with `ui.conflict-marker-style = "git"`
available for two-sided conflicts only. `conflicts()` is a revset;
`commit.conflict()` a template method; `jj resolve --list` lists files.
Consequence: on jj there is no "repository is mid-merge" state for a UI to model,
but any revision can be conflicted, and a diff side may contain marker text.

**Every command snapshots; how to read without writing.** "Most `jj` commands you
run will commit the working-copy changes if they have changed." A snapshot
creates a commit and an operation. The documented escapes:

- `--ignore-working-copy`: "Don't snapshot the working copy, and don't update
  it." The reader sees "a possibly stale working-copy commit". The FAQ's own
  example for a background watcher is `jj --ignore-working-copy log`.
- `--at-operation` / `--at-op <id>`: load the repository as of an operation; it
  **implies `--ignore-working-copy`**. `--at-op=@` is the current operation
  without merging divergent operations. The reference suggests
  `--at-op=@ --ignore-working-copy` to inspect without mutation.
- `jj util snapshot` takes a snapshot on purpose.
- `fsmonitor.backend = "watchman"` with
  `fsmonitor.watchman.register-snapshot-trigger` snapshots on file changes.

The cost of reading this way is real: with `--ignore-working-copy`, `@` is as of
the *last* snapshot, so edits made since are **not in `jj diff`**. Quillex
therefore reads the base side from jj (`jj file show -r <rev>`) and the
working-copy side **from disk or its own buffer**, and computes the diff itself.
That is already the plan for git (an unsaved buffer is not in git either), so the
two systems converge on the same shape: *the VCS supplies revisions; the editor
supplies the present.*

**Colocated repositories.** `.jj/` and `.git/` side by side, sharing one working
copy. This is the **default** for `jj git init` and `jj git clone`
(`--no-colocate` or `git.colocate = false` to avoid; `jj git colocation
status|enable|disable` to convert). "Jujutsu imports from and exports to the Git
repo automatically on every `jj` command."

- Git commands may be mixed in, but the documentation advises read-only git and
  writing through jj. HEAD is usually detached.
- jj **ignores git's staging area**. Staging with git in a colocated repository
  produces state jj does not see; committing with git appears to jj as an
  "import git refs" operation (undoable with `jj undo`).
- Interleaving writing commands "increases the chance of confusing branch
  conflicts" and divergent change ids.
- Git tools "have trouble with revisions containing conflicted files", which jj
  stores in a form git cannot read as a merge.
- jj does not understand an unfinished `git rebase` or git's own conflict state.
- Not supported by jj: hooks, `.gitattributes`, LFS, submodules (kept, not
  shown), `git worktree` (use `jj workspace`), annotated tag creation.
- **0.48.0:** "In colocated workspaces, `--ignore-working-copy` and `--at-op` now
  stop changes from being exported to Git HEAD and refs." Before 0.48 a read with
  those flags could still write git refs. Whether such a read still *imports*
  from git, and so writes an operation, is unverified. **State jj ≥ 0.48 as the
  minimum.**

*Which should Quillex use?* When `.jj/` is present, **jj is the system of
record**, and Quillex should be the jj backend for it: offer no staging, no git
commit, no git bisect in the real checkout. Reading through git in a colocated
repository is safe and is a legitimate fallback until a jj backend exists
(content at a revision, diffs, blame all work), provided `GIT_OPTIONAL_LOCKS=0`
is set and the mode says plainly "Jujutsu repository: read-only through git".
Detection order is therefore `.jj` before `.git`.

**`jj diff`.** `-r <revsets>` (changes *in* those revisions), `--from` / `--to`
(between two), filesets as positional arguments. Formats: `-s/--summary` (status
letter and path), `--stat`, `--types`, `--name-only`, `--git`, `--color-words`
(**the default**, word-level, not parseable), `--tool`, `--context N`,
`-w/--ignore-all-space`, `-b/--ignore-space-change`, and `-T`. A tool must always
pass a format. `jj interdiff --from A --to B` compares two versions *of a patch*,
ignoring differences caused by different parents: the built-in answer to
Gerrit's rebase noise.

**Revsets.** `@`, `x-` (parents), `x+` (children), `::x` (ancestors), `x::`
(descendants), `x..y`, `x::y`, `|`, `&`, `~`; `trunk()`, `fork_point(x)` (=
`heads(::x_1 & … & ::x_N)`, the merge base), `mutable()`, `immutable()` (trunk,
tags and untracked remote bookmarks by default: jj refuses to rewrite these),
`bookmarks()`, `conflicts()`, `files()`, `diff_lines(regex:…)` (pickaxe),
`at_operation(op, x)`. Revsets are a language, not a ref name: the interface
should carry a base as *an opaque string the backend understands*, as Hunk does,
never as "branch name".

**Operation log: recovery for everything.** "Jujutsu records each operation that
modifies the repo." Each operation holds a view of all bookmarks, tags, heads
and every workspace's working-copy commit. `jj undo` steps back one operation
(repeatable; `jj redo` reverses), `jj op revert <op>` inverts one, `jj op restore
<op>` returns the whole repository to that point. This covers discard, abandon,
rebase and bad squashes alike, and it includes working-copy content as of each
snapshot. Concurrent commands never corrupt the store; they produce divergent
operations that are merged later. **And for section 8.6:** `at_operation(<op>,
@)` is the working-copy commit *as it was at an earlier operation*, so "what
changed since I last looked" is `jj diff --from 'at_operation(<op I noted>, @)'
--to @`, with snapshots the system already takes. `jj evolog` shows one change's
history in the same way.

**Bisect exists, but only automated.** `jj bisect run --range <revsets> [--find-good]
[--trust-endpoints] <command>`: 0 good, 125 skip, 127 abort, other bad; the
target is `$JJ_BISECT_TARGET`. There is **no manual good/bad/skip** subcommand,
and "each revision being checked will be directly edited (will become the current
working copy)": it moves the user's files. A Quillex bisect GUI on jj would run
the search itself (revsets give the candidates; a second `jj workspace` gives a
safe place), which is the same engine the temporary-worktree design needs on
git. Bisect state in Quillex should therefore belong to Quillex, not to
`.git/BISECT_*`.

**Blame.** `jj file annotate <path> [-r rev] [-T template]`. Template methods on
each line: `commit()`, `content()`, `line_number()`, `original_line_number()`,
`first_line_in_hunk()`, `hunk_index()` (new in 0.48). No option for unsaved
content, whitespace or ignore-revs appears in the reference.

**Machine-readable output.** No porcelain mode; templates instead. `-T` is taken
by `log`, `show`, `diff`, `op log`, `file show`, `file annotate` and others.
`json(value)` serialises a value; `String.escape_json()` exists; `-G/--no-graph`
removes the graph. The documented example of a machine-readable listing is
`jj log -G -T 'commit_id ++ " " ++ change_id ++ "\n"'`. Diff templates expose
`TreeDiffEntry.path()`, `.status()` (`modified|added|removed|copied|renamed`),
`.status_char()`, `.source()`, `.target()`. To pin output: `JJ_CONFIG` to replace
the user's configuration, `--no-pager`, `--color=never`, `--config name=value`.
(0.48 warns that `json` output can be broken by `ui.log-word-wrap`.) jj is
pre-1.0 and renames things often: bookmarks were branches, `jj debug snapshot`
became `jj util snapshot`, `Timestamp.format()` changed syntax in 0.47. A backend
must check `jj version`.

**Take:** the operation log as the model for Quillex's own undo of destructive
actions, and `at_operation` as the cleanest "since I last looked" anywhere.
**Avoid:** assuming a read is free. Without the flags, opening the Version
Control mode would create commits in the user's repository.

### Mercurial (7.2.x)

Sources: [commit](https://www.mercurial-scm.org/help/commands/commit),
[diff](https://www.mercurial-scm.org/help/commands/diff),
[bisect](https://www.mercurial-scm.org/help/commands/bisect),
[annotate](https://www.mercurial-scm.org/help/commands/annotate),
[phases](https://www.mercurial-scm.org/help/topics/phases),
[templating](https://www.mercurial-scm.org/help/topics/templating),
[scripting](https://www.mercurial-scm.org/help/topics/scripting).

- **No index.** Partial commits are `hg commit -i/--interactive`; `--amend`
  rewrites the working directory's parent. The working directory is *not* a
  commit (unlike jj): there are two states, parent and working directory. Files
  must be added explicitly (`hg add`, or `commit -A`).
- **Shelve** (`hg shelve` / `hg unshelve`) is the stash (*unverified, from
  memory*: core command, interactive with `-i`).
- **Phases:** public < draft < secret; a changeset moves to public "when it is
  pushed to another repository"; phases "should only be changed towards the
  public phase". Public changesets are the immutable ones, the same idea as jj's
  `immutable()`. Git has no equivalent, only convention.
- **Bookmarks and named branches.** A named branch is recorded *in each
  changeset* permanently; a bookmark is a movable pointer, the nearer analogue of
  a git branch, and the active bookmark advances on commit (*unverified, from
  memory*). So "branch" means three different things across three systems.
- **Bisect:** `hg bisect -g/-b/-s`, `-r` reset, `-e` extend, `-c CMD` (0 good,
  125 skip, 127 abort, other bad), and **`-U/--noupdate`**, which keeps the
  working directory still; `bisect(current)` then names the revision to test. A
  complete manual *and* automated bisect, with a no-checkout mode built in.
- **Annotate:** `hg annotate -r REV -u -n -c -d -l -w -b --skip REV -T TEMPLATE`.
- **Diff:** `hg diff --from A --to B` (`-r` is deprecated), `-c REV` for one
  changeset, `-g/--git` for git's extended format (the default is plain unified,
  which cannot represent renames or modes), `--stat`, `-w -b -B`, `-U N`.
- **Output for tools:** set `HGPLAIN` ("highly recommended for machines"), and
  `HGRCPATH` for known configuration. Templates with the `json` filter work on
  log-like commands; "the `json` and `xml` styles are considered experimental".
  A command server exists for clients that issue many commands.
- **Undo:** none general. `hg rollback` is deprecated; `hg unamend` and
  `hg uncommit` cover two cases; stripped changesets are kept as bundles under
  `.hg/strip-backup` (*all unverified, from memory*).
- **Take:** `--noupdate` bisect as evidence that bisect need not move files.
  **Avoid:** treating "branch" as one concept.

### Sapling and Fossil, briefly

**Sapling** ([differences from git](https://sapling-scm.com/docs/introduction/differences-git/),
[git support modes](https://sapling-scm.com/docs/git/git_support_modes/)). "In
Sapling, there is no staging area"; partial commits by `commit -i` / `amend -i`.
Local bookmarks are optional and usually unused: commits are found through the
*smartlog*. `sl undo` (with `-i` to preview), `uncommit`, `unamend`, `hide` /
`unhide`; amending mid-stack restacks the rest. Two storage modes: **`.git`
mode**, where "you can run `git` commands" but "mixing `sl` and `git` commands
might not work in all cases" (`sl` may leave HEAD detached; `sl add` may not
show in `git status`), and **`.sl` mode**, where git commands do not work at
all. *Take:* the same finding as colocated jj, a second time: a `.git` directory
does not mean git is the system the user is driving.

**Fossil** ([fossil-v-git](https://fossil-scm.org/home/doc/trunk/www/fossil-v-git.wiki),
read from the GitHub mirror because the site refuses automated fetches). The
repository is one SQLite file outside the checkout, opened into any number of
working directories. No staging area. Autosync is on by default: a commit goes
to the parent repository at once. No rebase or history rewriting; amend adds a
correction record. A merge lands in the working directory and is committed
separately. `fossil diff --from/--to`, `cat -r`, `bisect`, `annotate`, `stash`,
`undo` exist (*unverified, from memory*). *Take:* **commit can be a network
operation.** An interface that assumes "commit is local, push is remote" is
wrong here; if remotes need a consent step, the capability to ask about is
`:commit_is_local`.

---

## P2. Operation table: git, jj, hg

"Concept" says whether the idea truly exists in that system, not merely whether a
command can be found. jj and hg commands are from documentation and were not
run.

| Operation | git | jj | hg |
|---|---|---|---|
| **Changed files between two revisions** | `git diff --name-status -z A B` — yes | `jj diff --from A --to B --summary` (or `-T` with `status_char()`/`path()`) — yes | `hg status --rev A --rev B` (`-0`, `-T json` *unverified*) — yes |
| …between a revision and the working copy | `git diff --name-status -z A` plus untracked from `git status` — yes, in two parts | `jj diff --from A --to @` — yes, **but only as of the last snapshot** unless the command is allowed to snapshot | `hg status --rev A` — yes |
| **File content at a revision** | `git cat-file blob A:path` / `git show A:path` — yes | `jj file show -r A path` — yes | `hg cat -r A path` (*unverified*) — yes |
| **Default base** | No concept. Guess: `origin/HEAD`, else `main`/`master` | `trunk()` — **yes, built in** | No concept. Convention: `default` branch, or nearest public ancestor |
| **Merge base** | `git merge-base A B` — yes | `fork_point(A \| B)` revset — yes | `ancestor(A, B)` revset (*unverified*) — yes |
| **Diff hunks** | `git diff A B -- path` — yes | `jj diff --from A --to B --git path` — yes; default format is not parseable | `hg diff --from A --to B --git path` — yes |
| **Partial commit** | Index: `git apply --cached` then `git commit` — yes, as a third state | `jj split` / `jj commit -i` / `jj squash -i` through a diff-editor tool — yes, **as moving content between commits**; no third state | `hg commit -i` — yes, interactive only; no third state, no scriptable hunk selection known |
| **Discard working changes** | `git restore path` / `git checkout -- path` — yes; **unrecoverable** | `jj restore path` — yes; recoverable with `jj undo` if snapshotted | `hg revert path` — yes; leaves `.orig` backups (*unverified*) |
| **Blame** | `git blame --porcelain` (`--contents` for unsaved, `-w`, `-M/-C`, ignore-revs) — yes | `jj file annotate -T …` — yes; no unsaved-content or ignore-revs option seen | `hg annotate -T …` (`-w -b --skip`) — yes |
| **Bisect** | `git bisect start/good/bad/skip/run/reset` — yes, manual and automated; state in `.git` | `jj bisect run` only — **automated only**, edits the working copy; no manual marks, no stored session | `hg bisect -g/-b/-s/-c/-r`, `-U` no-update — yes, manual and automated |
| **Stash** | `git stash` — yes | **No.** `jj new @-` leaves the work as an ordinary sibling commit | `hg shelve` — yes |
| **Undo** | Reflog — partial: per ref, commits only, nothing for the index or uncommitted work | `jj undo` / `jj op restore` — **yes, universal** | No general undo; `unamend`, `uncommit`, backup bundles |
| Where am I | Current branch, or detached HEAD | `@` (a commit with a change id); bookmarks do not follow | Working directory parent, active bookmark, named branch |
| Second checkout | `git worktree add` | `jj workspace add` (`git worktree` unsupported) | `hg share` (*unverified*) |
| Conflicts | A repository state (mid-merge, mid-rebase) with index stages | A property of a commit; no command stops | A working-directory state with `hg resolve` |

## P2. What is truly common, and what is not

**Common to all three (the interface can require these):**

1. A repository root can be found from a path, and one system identified for it.
2. A revision can be named by an opaque string and resolved to a stable id.
3. The content of a file at a revision can be read as bytes.
4. The set of paths that differ between two revisions, with a status per path
   (added, modified, removed, renamed), can be listed.
5. A common ancestor of two revisions can be computed.
6. There is a notion of "the revision the working copy is based on".
7. Line-by-line attribution of a file at a revision exists.
8. Part of the working-copy change can be recorded while the rest is left.
9. Working-copy changes to a path can be thrown away.
10. A git-format unified diff can be produced (`--git` in jj and hg), although
    Quillex should not need it: with (3) and (4) it diffs content itself, which
    keeps algorithm, whitespace and intra-line options under its own control and
    identical on every system.

**Not common (the interface must not assume these):**

1. **An index.** Only git has a third state. (8) is common; *staging* is not.
2. **A current branch.** Git has one or a detached HEAD; jj has none; hg has
   two different things under that name.
3. **A free read.** In jj a plain read writes. Reads need a declared mode.
4. **The working copy as something the VCS can describe right now.** jj describes
   the last snapshot; git and hg read the disk; none sees an unsaved buffer.
5. **A default base.** jj has `trunk()`; git and hg need a heuristic and a
   setting.
6. **A stash.** Absent in jj by design.
7. **Recovery.** Universal in jj, partial in git, sparse in hg. "Discard" is safe
   in one system and final in another; Quillex's own safety copy is needed for
   two of the three.
8. **Bisect as a stored, steppable session.** Git and hg have it; jj has only an
   automated run.
9. **Conflict as a repository state.** In jj it is a property of a revision.
10. **Stable identity across rewrites.** jj change ids (and Sapling's mutation
    history); git has nothing.
11. **Immutability known to the system.** hg phases and jj `immutable()`; git has
    only convention.
12. **Commit is local.** False under Fossil's autosync.
13. **Ref names as the vocabulary for "base".** jj and hg take revset
    expressions; a base picker must accept free text that the backend validates.

## P2. Proposed capability atoms

Menus consult these; a backend returns the set it supports, and may return it per
repository (a colocated jj repository read through git is a different set from a
plain git one).

| Atom | Meaning | git | jj | hg |
|---|---|---|---|---|
| `:staging` | A third state between base and working copy that can be shown and edited | yes | no | no |
| `:partial_commit` | Record part of the working change (hunks or lines) | yes (via index) | yes (`split`, `squash -i`, needs a tool program) | interactive only: treat as **no** until a scriptable route is proved |
| `:move_changes` | Move part of a change into another existing revision | no (only fixup and rebase) | yes (`squash --from/--into`) | no |
| `:stash` | Put working changes aside by name | yes | no | yes (`shelve`) |
| `:blame` | Line attribution at a revision | yes | yes | yes |
| `:blame_unsaved` | Attribution of buffer content not on disk | yes (`--contents`) | no | no |
| `:blame_ignore_revs` | Skip listed revisions in attribution | yes | no | yes (`--skip`, experimental) |
| `:bisect` | A steppable session with manual marks | yes | no (Quillex-driven search possible) | yes |
| `:bisect_run` | Automated bisect by command exit code | yes | yes | yes |
| `:bisect_no_checkout` | Bisect without moving the user's files | by worktree | by workspace | yes (`-U`) |
| `:undo_log` | Any repository operation can be undone | no | yes | no |
| `:reflog` | Earlier positions of refs can be found | yes | subsumed by `:undo_log` | no |
| `:committed_conflicts` | A revision may itself be conflicted; no stopped state | no | yes | no |
| `:conflict_state` | The repository can be mid-merge or mid-rebase | yes | no | yes |
| `:stable_change_id` | An id that survives amend and rebase | no | yes | no |
| `:current_branch` | A named branch is checked out and advances on commit | yes | no | yes (active bookmark) |
| `:default_base` | The system can name the trunk itself | no (heuristic) | yes (`trunk()`) | no |
| `:immutable_revisions` | The system knows which revisions must not be rewritten | no | yes | yes (public phase) |
| `:revset_language` | A base may be an expression, not only a name | limited (`A~2`, `A...B`) | yes | yes |
| `:worktrees` | A second checkout of the same repository | yes | yes (workspaces) | yes (share, unverified) |
| `:reads_may_write` | A read must be given a flag to stay read-only | no (set `GIT_OPTIONAL_LOCKS=0`) | **yes** | no |
| `:working_copy_is_revision` | The working copy has an id and a description | no | yes | no |
| `:untracked_files` | New files are outside the system until added | yes | no (auto-tracked) | yes |
| `:operation_snapshots` | The system keeps earlier working-copy states that can be diffed against | no | yes (`at_operation`) | no |
| `:hooks` | Commit can run repository-configured programs | yes | no | yes |
| `:commit_is_local` | Committing never touches a network | yes | yes | yes (Fossil: no) |

**Three consequences for the `Quillex.VCS` behaviour.**

1. The required callbacks are the ten common items and nothing else. Every other
   function is optional and guarded by an atom; a menu item whose atom is absent
   is not drawn, not greyed.
2. The behaviour never returns the present state of a file. "Working copy" is
   always supplied by Quillex (buffer, else disk). This removes jj's snapshot
   problem and git's unsaved-buffer problem with one rule.
3. The verb in the interface is **"move this change to…"**, with destinations
   supplied by the backend: *index* (git), *parent change* / *new change* (jj),
   *next commit* (hg). "Stage" is then git's label for one destination, shown
   only where `:staging` is present.
