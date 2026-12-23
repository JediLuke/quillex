# Brief: investigating diffing and version control for Quillex

*Written 2026-12-23 against `origin/main` at `75b702d`; the work itself starts from
the branch `clean-base` (section 3). This is a brief, not a design. Everything marked
**Measured** was run on this machine that day; everything marked **Lead** is
unverified and is yours to check.*

## 1. The assignment

Investigate how Quillex should do diffing, and the version-control tools that
belong beside it, then build it in phases. Luke would like as much as possible done
overnight, so **do not stop to wait for review**:

1. **Research, kept proportionate.** Read the code and prior art, run the riskiest
   prototypes, and write the section 11 documents. They may be short, but the
   decisions and their reasons must be written down.
2. **Build phase 1** of the order in section 11 on a branch from `clean-base`, in
   small commits, each compiling without warnings and with its tests passing.
3. **Continue to the next phase only when the last one is solid.** One phase that
   works beats three that nearly do.

Where section 10 leaves a question open, choose the safer option, record it and
carry on. Do not push, merge, or run anything that writes to a real repository:
test staging, committing, discarding and bisect only in scratch repositories. End
with an honest account of what works, what does not and what was not tested.

## 2. What Luke asked for

These are requirements. Do not reopen them.

1. **Diffing is a major feature of Quillex, on Quillex's terms.** Not a port of
   Vim's differ. It lives in the menu bar and is usable with the mouse.
2. **It gets its own top-level menu, called Version Control,** because many
   options should be on show: algorithms, whitespace and the rest, changeable
   *while looking at the diff*.
3. **Choose a base and compare against it,** in the manner of the VS Code
   extension Git Tree Compare, which Luke has used and rates highly. It should be
   possible to choose the base branch and compare another branch against it.
4. **The comparison takes over the file tree.** The sidebar shows only the files
   that differ, as a list or as a tree, with an obvious way back to normal.
5. **`git bisect` with our own GUI.**
6. **Integrated tools such as `git blame`,** available in version control mode.
7. **Quillex must not become complicated.** Someone who never opens this mode
   should not notice it exists.
8. **The motivating use is working with coding agents:** reading what an agent
   changed, quickly and with confidence.
9. **Survey other software** and say what we would want to do as well.

VimScenic is inspiration and a possible source of code. It is Luke's own
repository (MIT) and is cloned at `../VimScenic` (`c667444`). Most of it is *not*
wanted here.

**Decided by Luke on 2026-12-23:**

| Question | Decision |
|---|---|
| Name | **Version Control**, for the menu and the mode |
| Editing in a diff | **From the first release.** The working-copy side is a real editor and the diff updates live as you type |
| Writing to the repository | **Yes.** Magit-style staging of separate chunks is wanted, and the destination is "close to the full git client" |
| First layout | **Side by side.** Inline comes later |
| Bisect | **Offer both:** a temporary worktree and the real checkout. Which is the default is for you to recommend; the working assumption is the worktree |
| Other systems | **Design for several,** not only git. Jujutsu is the test case |
| PR #44 | **Its fixes land first,** as the trimmed branch `clean-base` |

Requirement 7 and "close to the full git client" pull against each other. The
answer is containment, not a smaller ambition: everything lives behind the Version
Control mode, and ordinary editing gains no new clutter. Show how the design
keeps that promise.

The destination is not the first release. Section 11 asks you to propose how it is
divided up.

## 3. Read this first: the state of the ground

- **Start from the local branch `clean-base`**, not from `main`. It is
  `origin/main` plus #39, #40, #41 and the fixes and tests from #44. Local `main`
  still holds the old, rewritten history; do not build on it or merge it.
- **It differs from `origin/main` where this feature lives:** 36 files in `lib/`,
  including both root-scene files, the stores and the file tree. Buffers now know
  their `line_ending`, and published snapshots no longer carry undo history.
- **PR #42 (`gutter-fold-menu`) is not in it.** It changes the gutter, where blame
  and change markers would go: right-clicks become an event the root scene handles.
- **Widget work** belongs on a branch of `scenic-widget-contrib` from `96a34b5`,
  the commit `clean-base` pins. #42 pins a commit from before that repo's history
  was rewritten.
- **`ripgrep` 12.1 on this machine fails three unit tests** in
  `project_search_test.exs`. They pass without it. They are not yours to fix.
- **Known failures are listed in `test/known-red`.** Read it before running spex, so
  that you do not mistake them for your own. Everything else passed on 2026-12-23.
- **The sibling checkouts are not what Quillex builds against.**
  `../scenic-widget-contrib` and `../spex` hold uncommitted work on other
  branches. By default Quillex uses the pinned copies in `deps/`; read those. Do
  not reset the siblings.

Then read `AGENTS.md` (State Architecture), `docs/ARCHITECTURE.md`, and the
`ScenicWidgets.TextField` moduledoc (the store contract). The house rules that
matter most: no silent fallbacks, state goes through stores, source atoms come
only from `RadixCache.Sources`, and never mix `request_input` with `input:` for
one input type. No AI attribution anywhere.

## 4. How Quillex works today, where this feature touches it

There is no version-control code in `lib/` at all. Git appears only as directory
names to hide or skip.

| Area | What exists | What it means here |
|---|---|---|
| **Menu bar** `qlx_root_scene_renderizer.ex` `build_menus/1` | Four icon menus: file, edit, view, help. Rows are typed structs: `Item`, `Toggle`, `Radio`, `Select`, `Slider`, `Stepper`, `Segmented`, `Tree`, `Section`, `Divider` | A fifth menu needs a drawn icon (`IconMenu.Renderer.render_icon`, one clause per icon) and more than the fixed 140px strip (`@icon_menu_width`, also in `qlx_root_scene.ex`) |
| **Submenus** | `Menu.Model.Submenu` is defined, but `Dropdown` never opens it; the only support found is a `›` on its label | Nested submenus are unfinished widget work. A top-level menu with `Select`, `Toggle` and `Stepper` rows needs none |
| **Commands** `utils/commands.ex` | One registry feeds menus, shortcuts and help. `Mod+D`, `Mod+G`, `Mod+P`, `Mod+Shift+F` and `Mod+Shift+H` are among those taken | Every action should be registered here. `Mod+Shift+G` looks free |
| **Sidebar slot** | File navigator and project search share one slot. Search wins through the boolean `show_project_search`; see `side_pane_id/1` in the root scene *and* the renderizer | "Taking over the tree" already has a precedent. A third occupant is the moment to consider one `side_mode` value instead of competing booleans |
| **Tree or list** | `search_results_view: :tree \| :list` is a saved setting | Same idea, same vocabulary, for changed files |
| **SideNav widget** | `Item` has id, title, type, url, action, children, depth, expanded | No room for a status letter, `+12 −3`, a tick box or a colour. Extend it, or write a dedicated pane as search did |
| **File tree** `utils/file_tree.ex` | Reads the disk; hides dotfiles, `deps`, `_build` | A list of changes must show deleted files, which are not on disk, and files such as `.github/…`, which the tree hides |
| **Text pane** | `PaneStore` is one process under a fixed name with `@pane :main` | `ARCHITECTURE.md` says splits are "one more PaneStore". The contract allows it; the code is a singleton following the one active buffer. Side by side needs this generalised |
| **TextField rows** | Folding and wrapping already project source lines onto display rows (`projection`, `source_to_display_cursor`, `display_to_source_line`) | This is where filler rows would go. There are no per-line backgrounds, filler rows, extra gutter columns or intra-line ranges today |
| **Read-only text** | Buffers have `read_only?`, and the buffer process blocks mutations. Separately, a TextField with `editable: false` refuses focus and does not request the keyboard | The working side is fully editable; the base side needs scrolling, selecting and copying. Establish which mechanism allows that; `editable: false` looks wrong |
| **Highlighting** `HighlightStore` | Follows the main pane's document only. Marks syntax by weight, slant and underline, *never colour* | A second pane needs its own highlighting. Colour is therefore free to mean "changed" |
| **Palette** `gui/palette.ex` | Six themes including High Contrast and Typewriter; no diff colours | New tokens for each theme. A diff must still read without colour: `+`/`−`, bars, letters |
| **Background work** | `ProjectSearchStore`: debounce, task, `partial_ref`, stale results dropped, in-flight states published | The closest model for a git store. Copy its shape |
| **Files changing on disk** | `ExternalFileSync` polls open files every 500ms, reloads clean buffers and marks dirty ones. `NavigatorTreeSync` polls the tree | An agent editing files is already noticed. It is also what fires when bisect checks out a commit |
| **Settings** `settings_file.ex` | Only keys named in `@persisted` are saved, and only on request | Decide deliberately which diff options persist |

One constraint to honour: typing never touches `RootScene` (`ARCHITECTURE.md`,
"the keystroke hot path"). A live diff must not break that.

## 5. What VimScenic's differ gives us

Read, in `../VimScenic`: `lib/vim_scenic/core/diff.ex` (83 lines),
`adapters/git.ex` (145), `runtime/diff.ex` (310), `providers/changes.ex` (150),
`gui/pane_view.ex`, plus `test/runtime/diff_test.exs` and
`test/spex/23_differ_spex.exs`.

**Worth taking**
- **The default base.** With no argument it uses the merge-base of HEAD and the
  default branch: what a pull request would show, plus uncommitted work.
- **Comparing the live buffer,** not the file on disk, so the diff follows typing.
- **The alignment shape:** per side, `fill` (blank rows before line N) and
  `line_bg` (line to colour), plus hunk starts. Pure data and easy to test.
- **Read commands run with `GIT_OPTIONAL_LOCKS=0`,** `-z` output and `--relative`.
- **The specs.** Added, deleted, renamed, uneven hunks, no repository, bad ref:
  a ready-made list of behaviours. Fixtures build real repositories.

**Not to copy without thought**
- **The algorithm.** It uses `List.myers_difference`, so there are no algorithm
  or whitespace options, and it is slow at our file sizes (section 6).
- **It recomputes the whole file on every edit,** in the session process.
- **Statuses it flattens.** Type changes and unmerged files become "modified";
  copies become "added".
- **Quiet fallbacks.** When there is no merge-base it uses HEAD and labels it so,
  without saying why. That breaks our no-fallback rule; say it instead.
- **Its layout** assumes a tiling editor with a dock and general splits.

Its README roadmap ("Git") lists what it lacks: gutter signs, changed characters
within a line, inline view, blame, file history, log, status view, conflicts.

## 6. What was measured

| Question | Result | Consequence |
|---|---|---|
| `List.myers_difference` on `qlx_root_scene.ex`, 4,219 against 5,359 lines | 519ms | Too slow to run per keystroke |
| The same, two 3,000-line texts with nothing in common | 3,340ms | A line limit alone does not bound the cost |
| `git diff -U0` on that same file, including starting git | 4ms | Let git compute; parse its hunks |
| `git diff --shortstat`, main against #44 (531 files) | 0.03s with every algorithm | Changing an option can re-run at once |
| Hunks in `qlx_root_scene.ex` | myers 76, histogram 77, patience 98 | The choice is visible to a user, not academic |
| Total added lines, same comparison | myers 95,464; histogram 95,117; patience 94,677; minimal 94,671 | |
| `git blame` on that file | 0.04s; 0.53s with `-w -M -C -C` | Fine in a task. This repo has a short history; test a long one |
| `git diff --no-index - FILE` | Accepts one side on stdin (git 2.43) | A route for unsaved text without temp files |

**Three traps this repository demonstrates today. Use them as test cases.**

1. **Merge mode can mislead badly.** Old local `main` against `origin/main` in
   merge mode shows **410 files, +61,465 −23,810**. Compared directly it is
   **2 files, +4 −4**, because history was rewritten and the merge-base is
   ancient. The UI must always say what is being compared with what.
2. **Stacked branches need the right base.** #44 is 531 files against
   `origin/main` and 514 against its parent `spex-seam-exports`. "The default
   branch" is not always the answer.
3. **Very large diffs are normal** in agent-driven work. The list must cope with
   hundreds of files and be easy to narrow.

**Bisect, tried in a scratch repository.** `git bisect run` found the bad commit;
state is kept in `BISECT_*` files under the git directory, and `git bisect log`
and `replay` round-trip a session. `--no-checkout` leaves the working tree alone
and records the candidate in `BISECT_HEAD`.

## 7. Diffing: what to understand in depth

Explain each in plain language as well as technically: the options need labels
and tooltips that someone who has never read the git manual can use.

**7.1 Line algorithms.** Myers, minimal, patience, histogram, and anchored diff.
For each: how it works, cost, where it shines, where it embarrasses itself.
Show each on real Elixir from this repo (moved functions, repeated `end`, blank
lines). Recommend a default. Leads: histogram extends patience, but a
[git developer's analysis](https://lore.kernel.org/git/Y+b2l4Le2gTxGwO8@coredump.intra.peff.net/)
shows cases where patience gives the shorter diff, and
[another](https://lore.kernel.org/git/CABPp-BFnCzWH6Aai0ZYv1fR7GMfXqiAE3n8q1Gcrhh-Zv_wTjA@mail.gmail.com/)
notes that both anchor eagerly on blank lines. An
[empirical study](https://arxiv.org/abs/1902.02467v4) prefers histogram for code.

**7.2 Every option worth offering.** Start from `git help diff` and sort each
into *in the menu*, *in advanced settings*, or *not offered*, with a reason:
- whitespace: `-w`, `-b`, `--ignore-space-at-eol`, `--ignore-cr-at-eol`,
  `--ignore-blank-lines`; also `-I<regex>`
- context lines, `--inter-hunk-context`, `--function-context`
- the indent heuristic
- renames and copies: `-M`, `-C`, thresholds, limits
- moved lines: `--color-moved` and its modes. It appears to exist only as
  coloured output, so establish whether we would parse that or detect moves
- word and character detail: `--word-diff`, `--word-diff-regex`
- submodules, binary files, mode changes

**7.3 Detail inside a changed line.** How to pair old and new lines when a hunk is
uneven, then how to mark words or characters without confetti. Compare git's
word diff, VS Code, delta and GitHub.

**7.4 Structural diff.** Difftastic compares syntax trees. Could Elixir's own
parser give us something modest and valuable, such as "this function moved" or
"only formatting changed"? Assess it; it is not assumed for the first release.

**7.5 Layouts.** Side by side, inline (unified), and changes marked in the normal
editor. For each: what the widget needs, how editing works, narrow windows, long
lines, word wrap, folding unchanged regions, scroll sync, an overview strip.

**Side by side ships first, with the working copy editable and the diff live.**
Give it the depth: the cursor and undo when filler rows appear or vanish while
typing, when to recompute, what happens to scroll position, and which pane owns
find, folding and shortcuts. Editing makes sense only when one side *is* the
working copy; say what the panes do when both sides are commits, and what happens
when one side is the index. Design the alignment data so that inline can reuse it.

**7.6 What can be compared.** Map the pairs, and how the UI names them:
- working tree, index, HEAD, any commit, tag, branch, stash or worktree
- merge-base ("what this branch changed") against direct ("how they differ")
- **branch against branch with neither checked out.** Luke asked for this and
  VimScenic cannot do it: its right side is always the working tree
- unsaved buffer against disk. File → Verify File already asks this question
- two arbitrary files, or clipboard against selection
- one commit; a range of commits; two versions of a rebased branch (`range-diff`)

**7.7 Who computes it.** Compare: git per file; git once for everything; Elixir
in-process; a NIF or port. Quillex is deliberately NIF-free in its file watching.
A likely shape is git for hunks and Elixir for intra-line detail, but unsaved
buffers, very large files and typing speed must all be answered with numbers.

**7.8 Awkward inputs.** Every one needs a stated behaviour: no repository; no
commits; detached HEAD; shallow clone; unrelated histories; merge in progress;
unmerged files; submodules; symlinks; mode-only changes; binary; not UTF-8;
CRLF and `autocrlf`; no newline at end of file; LFS and `textconv`; paths with
spaces, newlines or leading dashes; project root below or above the repository
root; a file edited by an agent while being compared; a history rewritten under
us; generated files and lockfiles.

## 8. The version-control tools around it

**8.1 Changed files in the sidebar.** The primary reference is
[Git Tree Compare](https://www.github.com/letmaik/vscode-git-tree-compare)
1.21.0. Its `package.json` was read; these are its real settings and commands:
- base: `diffMode` **merge** (default) or **full**, switchable from the view;
  "Change Base…" with refs sorted by most recent commit; change repository or
  worktree; switch back to the working tree; compare a GitHub pull request
- list: tree or list; sort by name, path, status or recently modified; compact
  single-child folders; `+N −N` counts; filter files; search within changes;
  collapse all; reveal the active file
- reviewing: **tick boxes** for files already read, hide ticked files, and
  *untick automatically when the file changes again*
- scope: omit untracked files; omit unstaged changes; rename detection and
  threshold; a commits panel that narrows the comparison to some commits
- actions: open changes, open file, discard one file or all

Run it and note what is good beyond the list. The auto-resetting tick boxes look
especially valuable when an agent keeps editing.

**8.2 Blame.** Whole-file column, current line only, or on hover? Go from a line
to its commit, and from there to blame *before* that commit. Ignore whitespace,
follow moves, `.git-blame-ignore-revs`. Unsaved lines (`--contents`). Use
`--porcelain` or `--incremental`. Who does blame credit when an agent wrote it?

**8.3 Bisect.** The least-served feature in other tools and possibly our most
distinctive. Design the whole journey: choose good and bad; see the range and
roughly how many steps remain; test; mark good, bad or skip; undo a wrong answer;
run a command automatically; land on the culprit with its diff open; leave safely.

**In the real checkout, this moves the user's files.** Resolve:
- which location is the default, and how the choice is explained in one sentence
- unsaved buffers and uncommitted changes before starting
- files vanishing or changing under open buffers at each step
- resuming a session after Quillex or the machine stops, and one started in a
  terminal
- in a temporary `git worktree` the user's files never move. That is much safer,
  but costs a full build per worktree: measure it with Quillex itself
- running arbitrary commands: consent, output, cancelling, exit code 125 (skip)

**8.4 Staging and committing, in the manner of Magit.** This is now core scope.
Study Magit itself closely: its status buffer, sections that fold, acting on
whatever is under the cursor, and transient menus that show a command's options.
Then work out how that becomes discoverable with a mouse and menus.
- Stage, unstage and discard by file, hunk and *selected lines*. Work out the
  exact mechanism: building a partial patch and `git apply --cached`, including
  `--reverse`, `--recount` and files with no newline at the end
- Three states of a file exist at once: HEAD, index and working copy, plus an
  unsaved buffer. Which pair is on show, and what does "stage this hunk" mean when
  the buffer is unsaved?
- Splitting a hunk; staging while an agent is editing the same file; a stale hunk
  must be refused, never applied approximately
- Discarding loses work. Design confirmation *and* a way to get it back
- Commit: message editing, amend, hooks and their output, signing, a missing
  identity. Quillex adds no attribution to messages

**8.5 The rest of a git client.** Map the whole territory, then place each item in
a phase or on the *not doing* list with a reason: branches (create, switch,
delete), fetch, pull, push, stash, the log, commit viewer, file history, line
history (`git log -L`), pickaxe search (`-S`, `-G`), conflict resolution, merge,
rebase, cherry-pick, revert, tags, worktrees, reflog as an undo for mistakes.
For each: how often it is needed, how it can go wrong, and what recovery exists.
Anything that rewrites history or touches a remote needs its own safety design.

**8.6 Reviewing agents' work.** Treat this as its own chapter:
- "what changed since I last looked", not only since the base. Consider
  snapshots; the QA loop kept some under `refs/qa/*`
- several agents in several worktrees
- a diff that stays readable while it is still being written
- separating the change from the noise: formatting, generated files, moved code,
  tests against `lib/`
- accept or reject per hunk; comments handed back to the agent
- signals such as deleted tests, new dependencies, unusually large files

## 9. Prior art to study

For each: what it does best, its diff presentation, its option set, one thing to
take and one to avoid. Use the software where possible; otherwise official docs.

| Group | Look at | For |
|---|---|---|
| Editor-integrated | **Magit** with Ediff (named by Luke), Git Tree Compare, VS Code's diff editor, GitLens, JetBrains, Zed, vim-fugitive, gitsigns, diffview.nvim | How a mode fits an editor without taking it over |
| Git clients | Sublime Merge, Fork, Tower, GitKraken, GitHub Desktop, gitk, lazygit, tig, GitUI | Commit browsing, hunk actions, blame |
| Dedicated diff tools | Beyond Compare, Kaleidoscope, Meld, KDiff3, WinMerge, P4Merge | Alignment, overview, options in the interface |
| Terminal diff | delta, difftastic, diff-so-fancy, `git diff` | Intra-line detail, structural diff |
| Review tools | GitHub, GitLab, Gerrit, Reviewable, Graphite | Reviewed state, "changes since last review", stacks |
| Agent review | [Hunk](https://github.com/modem-dev/hunk), [mdiff](https://lib.rs/crates/mutiny-diff), [stagewise](https://docs.stagewise.io/core-concepts/diff-review.md), [PostHog Code](https://posthog.com/docs/posthog-code/code-review), Cursor, and what coding CLIs show | Section 8.6. Young and changing: check current versions |
| Other systems | Jujutsu, Mercurial, Fossil, Sapling | The shared interface: what is truly common, and what is not |

**Bisect interfaces** need their own search. A quick one confirmed little beyond
[an open request for it in Sourcetree](https://jira.atlassian.com/browse/SRCTREE-5090)
and a terminal tool, [grut](https://jongio.github.io/grut/docs/git-bisect/).
Check each client's own documentation before claiming that it lacks it.

## 10. Architecture and safety questions to settle

**A starting hypothesis, to be attacked:** a `Quillex.VCS` behaviour with a `Quillex.VCS.Git`
implementation, the only code that runs git; a `VcsStore` publishing the mode, base, options and changed
files on a new source; the sidebar slot gaining a "changes" occupant; pure
modules for parsing hunks and aligning rows; and TextField learning generic *row
decorations* (background, filler, gutter text, intra-line ranges) while knowing
nothing of git.

- Is a diff one pane with decorations, two TextFields, or a new widget? What does
  each do to focus, scrolling, search, folding and undo?
- Is a base version a buffer? It must not clutter the tabs or be savable.
- What happens to open files, sidebar state and scroll on entering and leaving?
- How does it refresh: polling, on save, on focus? What does an idle repo cost?
- How are writes serialised, so two actions never race for the index lock, and how
  does the UI recover when an agent holds that lock?
- Which widget changes belong in `scenic-widget-contrib`, and in what order?

**Designing for several systems**

Only git is built at first, but the interface is designed now and tested on paper
against Jujutsu, then sanity-checked against Mercurial. The danger is an interface
that is git with the names changed. Work through at least:
- Jujutsu has no index: the working copy is itself a commit. What does "stage a
  chunk" mean there, and can the UI express both without lying about either?
- Jujutsu has stable change ids, bookmarks rather than a current branch, and
  conflicts that can be committed
- Its commands normally snapshot the working copy, so even a read can write.
  Find how to avoid that
- Jujutsu and git often share one directory. Which one does Quillex use?
- Offer capabilities (`:staging`, `:bisect`, `:stash`…) that menus can consult,
  rather than pretending that every system does everything
- Which layers need no knowledge of the system at all? Hunks, alignment and
  layouts should not

**Running git safely**
- Argument lists only, never a shell. Separate refs from paths (`--`,
  `--end-of-options`), and treat paths literally.
- Read NUL-separated output. Keep stderr separate and force the C locale before
  parsing any message.
- `GIT_OPTIONAL_LOCKS=0` for reads, so they never block an agent's git command, and
  `GIT_TERMINAL_PROMPT=0` for anything that touches the network.
- A repository can configure programs for git to run: external diff, `textconv`,
  `fsmonitor`, hooks. Decide which to disable for a project that is not trusted.
- The user's own config changes output. Decide what to override and what to
  respect, `diff.algorithm` included.
- State a minimum git version. This machine has 2.43.

**Still open.** Bring a recommendation with each:
1. Which location is bisect's default?
2. How much of the git client is in the first release?
3. Which destructive actions are offered, and what recovery does each have?
4. Does Quillex talk to remotes (fetch, pull, push), and from which phase?
5. How does entering and leaving the mode look and feel?

## 11. What to deliver

Put these in `docs/version-control/` on the feature branch, before building:

1. **`DIFFING.md`**: the explainer for section 7, with real examples from this
   repo, and a table of every option: git flag, plain label, tooltip, default,
   where it appears.
2. **`PRIOR_ART.md`**: section 9, with sources and the date each was checked.
3. **`DESIGN.md`**: the recommended design: modes and transitions, the full menu,
   sidebar states, side by side at narrow and wide sizes, staging and committing,
   blame, the bisect journey, shortcuts, empty and error states. Include mock-ups in ASCII or with the
   `whiteboard` MCP server.
4. **`ARCHITECTURE.md`**: the multi-system interface, stores, sources, data shapes, processes, widget
   changes, performance budgets, and git's exact commands with sample output.
   Include rejected alternatives.
5. **`PLAN.md`**: small phases that each ship something usable, with dependencies,
   tests and risks, and an explicit *not doing* list.
6. **A one-page summary** with the open questions, for Luke to read first.

**Prototype before recommending,** because these are the riskiest guesses:
- filler rows and line backgrounds in TextField, with wrapping and folding on
- a second pane beside the first, scrolling together
- a live diff while typing in a 5,000-line file: report time per keystroke
- staging part of a hunk in a scratch repository, including the awkward cases
- a list of 500+ changed files in the sidebar
- a bisect step in a worktree: how long until Quillex can run its tests?

**It is done when** every requirement in section 2 is answered or challenged with
evidence, every awkward input in 7.8 has a stated behaviour, performance claims
have numbers, facts about other software have sources, guesses are labelled, and
an engineer could start phase 1 without asking what was meant.

**A suggested order, to confirm or overturn:**
1. Choose a base; changed files take over the sidebar as list or tree; side by
   side with the working copy editable and the diff live; intra-line detail;
   algorithm and whitespace options in the menu; next and previous change; a clear
   way out.
2. Stage, unstage and discard by hunk; commit.
3. Review tick boxes and blame.
4. Bisect.
5. The wider client: log and history, branches, stash, remotes, conflicts.

Phase 1 is large, because live side-by-side editing needs new widget machinery.
Find the smallest useful slice of it.

## 12. Starting commands

```sh
git switch clean-base
git diff --shortstat main...origin/main                 # trap 1, while local main is stale
git diff --shortstat main origin/main
git diff --diff-algorithm=patience fa356b7 origin/local-work-2026-12 -- lib/gui/scenes/root/qlx_root_scene.ex
git blame -w -M -C -C --porcelain origin/main -- lib/gui/scenes/root/qlx_root_scene.ex
scripts/run_spex_quiet.sh test/spex/quillex/41_project_search_spex.exs  # never `mix spex` directly
```

`scenic-mcp` can screenshot and drive the running app, but it failed to connect
when this was written. It needs the app running and `../scenic_mcp_experimental`
built.
