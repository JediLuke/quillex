# Quillex Talk — 3+1 Topics

Scratch file for the talk. Same spirit as `new_gripex.txt`: dump thoughts here,
shape later. Nothing here is settled.

## Framing (fill in first — everything else hangs off this)

- **Audience:** TODO — Elixir people? GUI people? Both? This changes topic 2 a lot.
- **Length / format:** TODO — total minutes, and how much is live demo vs slides.
- **One-sentence thesis:** TODO. Candidate: *"A text editor is a good excuse to
  show that Elixir/OTP is a legitimate way to build a desktop GUI — and here is
  the architecture that makes it work."*
- **What do they walk away able to do?** TODO — try Scenic? use the generator?
  steal the store pattern? adopt spex?

The 3+1 shape descends nicely: **what it does → how it's built → how it was
built → where it's going.** Worth saying out loud early so the audience has the
map.

---

## 1. Showcase Quillex features

The "why should I care" opener. A demo, not a feature list read aloud.

### Demo spine (a story, not a tour)

Open a real project and *do a real task* — find something, jump to it, edit it,
save it. Features get shown in passing rather than announced.

- Project open, file navigator, tabs — including preview/provisional tabs; the
  double-click-to-promote gesture is a nice small detail
- Find/replace in buffer; the project-wide search pane (tree vs list results,
  case-sensitive and regex toggles, exclude globs)
- Go to line; word navigation; selection
- Syntax highlighting (Makeup, lexed off-process — sets up topic 2)
- Undo/redo, save, save-as
- **External file sync: edit a file outside the editor and watch it reload
  live.** Demos well, and it sets up the next beat.
- Menubar, themes/palette, chrome zoom + text size
- Deleted-on-disk handling: the file vanishes underneath you, the buffer is
  preserved, the tab is marked — and closing it now *asks* rather than silently
  discarding the last copy. (Just landed on `fix/confirm-close-deleted-file`.)

### Worth pausing on

- TODO: which single feature is the "oh, nice" moment? Pick one and give it
  room. Candidates: live external reload, the project search pane, preview tabs.
- Honest framing: a real editor to use daily, not a toy — and say what it is
  NOT yet (no vim keybindings, no LSP, no splits) before someone asks.

### Demo hazards

- Spex windows scatter across desktops without `tools/window_pinner`; the same
  will bite a live demo on a multi-desktop setup. Rehearse on the actual
  projector/desktop config.
- Have a canned project checked out so search results are interesting and
  deterministic. Nothing worse than searching an empty tree on stage.

---

## 2. Scenic & Quillex architecture + the support libraries

The meat for a technical audience. `ARCHITECTURE.md` is already the map — much
of this section is "turn those diagrams into slides".

### The one big idea: the store line

Frontend owns raw input. Backend only ever sees semantic actions. Every arrow
crossing the line is either an action (forward) or a state snapshot (back).

- Redux-style stores on **Scenic's retained PubSub**. Each store is one
  GenServer owning exactly one retained source, funnelling every mutation
  through a single publish commit point. *The process IS the topic.*
- Store inventory (the table in `ARCHITECTURE.md`): `Buffer.Process` (xN),
  `BufferManager`, `PaneStore`, `ViewStore`, `ProjectSearchStore`,
  `HighlightStore`.
- **The GUI holds no long-lived state.** Components hydrate from ETS at init
  (`get/1` is instant; `subscribe/1` re-delivers the retained value, so nothing
  can be missed), self-update on publishes, and can be killed at any time.
- The keystroke hot path never touches RootScene. Good slide: show what is
  *not* involved.

### The input & focus model (nobody can infer this from the tree)

- Two delivery mechanisms, used deliberately for different input: positional
  (`input: [...]` on primitives, hit-tested, goes to one component) vs
  non-positional (`request_input`, broadcast to every scene that asked).
- **Never mix them for the same type** — you get every event twice.
- Why the editor has *two* focus gates: focus is granted asynchronously, so
  between "an overlay opened" and "the editor learned it lost focus" there is a
  window where the dying pane is still eligible for keystrokes. Not
  theoretical — the first characters of a search query used to be inserted into
  the document. `{:set_overlay_open, true}` is the synchronous second gate.
- Companion bug worth telling: a component with no `handle_update/3` gets
  `init/3` re-run on the same process when its params change, which re-runs
  `request_input` — so every keystroke arrives twice. The SearchPane was built
  with that bug and the symptom was a query field reading `"needleneedle"`.
  Great slide. Great laugh.

### Z-order and the full-rebuild rule

Primitives render in insertion order, and a deleted-then-recreated component
lands at the END of the graph. So when layout changes, delete ALL and recreate
bottom-to-top. Real consequence: status messages once drove a z-order rebuild
that deleted the SideNav process out from under the user. Recreation churn was
the source of most historical test flakiness — parents now message surviving
children (`put_child`, e.g. TabBar's `{:set_tabs, ...}`) instead.

### The support libraries (the "I made these" beat)

- **`scenic_diff`** — declarative rendering: `Graph.build()` fresh each render
  instead of imperative `Graph.modify`, and components survive. Worth being
  clear that it sits *alongside* Scenic's `manage_children` rather than
  replacing the component model.
- **`scenic` fork** — scissor hit-testing fix, and the PubSub cleanup fix. The
  latter is what makes supervisor-restart re-registration reliable, which the
  entire store topology depends on.
- **`scenic-widget-contrib`** — the reusable widget set. The `TextField`
  `:store_backed` contract is the interesting one: it is what makes the editor
  pane reusable outside Quillex. Also ConfirmDialog / ModalShell / TabBar /
  IconMenu.
- **`flx_new`** — the app generator. Scaffolds the whole Fluxus arrangement, so
  the pattern is one `mix` command rather than a 40-file copy-paste.
- **`scenic_mcp`** — drives a live Scenic app from outside. This is what makes
  topic 3 possible at all; worth its own minute.

### Landing the section

The three properties from `ARCHITECTURE.md`: the store line is absolute;
process tree = pub/sub topology; the GUI holds no long-lived state. TODO —
decide whether these open the section as a promise or close it as a payoff.

---

## 3. Spex: how they were built and how they guide the work

Probably the most *transferable* topic — the one people can use on Monday even
if they never touch Scenic.

### What a spex is

An executable specification driving the **real app** through a **real GLFW
window**: `given_` / `when_` / `then_`, with the app genuinely running rather
than a mocked scene. `SexySpex` + `scenic_mcp` (`Probes.send_keys`,
`send_text`, `click_element`; `Query.rendered_text`, `text_visible?`).

Show one end to end. `29_external_file_sync_spex.exs` is a good pick: short,
and it deliberately waits for the *supervised poller* instead of calling the
test hook, so one scenario covers file detection, buffer dispatch, retained
snapshot publication, TextField update AND the transient status bar.

### Why not just unit tests

Both, actually — and the split is the point:

- Pure decision functions are made public (`@doc false`) *specifically* so tests
  can pin them directly. `RootScene.decide_close/2`,
  `BufferManager.close_state/2` — "public so unit tests can pin them directly"
  is literally a comment in the codebase.
- Spex cover what unit tests structurally cannot: focus, z-order, input
  routing, "did the pixel actually change".
- Current numbers: **558 ExUnit** (including 14 StreamData properties) plus
  ~40 numbered spex files.

### The discipline (this is the actual talk content)

- **Every new assertion is verified by breaking the code and watching it fail.**
  A green test you never saw red is not evidence. Show a real before/after.
- Spex are a **heuristic, not a gate** — note pass/fail deltas; don't block
  refactor momentum on a flaky scenario. Saying this out loud is the honest bit,
  and it is what keeps a suite useful instead of resented.
- `AppReset` in `setup_all`: the whole suite shares ONE app instance, so by the
  later files it has accumulated a dozen buffers, an open navigator, a scrolled
  pane and whatever selection the last scenario left. Reset from a *floor*, not
  from wherever the previous file stopped.
- Traps, each worth a slide, all learned the hard way:
  - The runner uses the **pinned** contrib unless `QUILLEX_LOCAL_DEPS=1` — edits
    to your local contrib checkout silently do nothing.
  - The ViewportResizer reshapes the *viewport*, not the OS window, so later
    spex drew the right-aligned menubar off-window.
  - Never rebuild mid-run: it orphans a process holding a fixed port, and then
    nothing starts.
  - The quiet wrapper (`scripts/run_spex_quiet.sh`) exists because raw output is
    multi-thousand lines. Essential for agent workflows, pleasant for humans.

### The agent angle (optional — could be its own talk)

Spex + `scenic_mcp` are what let coding agents work on a GUI app at all: an
agent can drive the window and read back rendered text. TODO — decide whether
this belongs here, in the +1, or gets cut. It may be the most interesting thing
in the whole talk to a 2026 audience, or a total derail.

### Retiring spex is part of the method

`test/old_spex` — 57 files, ~11k lines — was audited and archived to a git tag
rather than deleted, and the audit turned up a real gap nothing else covered
(ghost cursor / remembered column). A good story about tests being a liability
as well as an asset.

---

## +1. Sneak peek: Quillex 2

Deliberately short. Leave them wanting it.

- **What IS Quillex 2?** TODO — the one section only you can write. A rewrite?
  A plugin system? Multi-window / splits? A vim-keybinding frontend (the
  architecture explicitly anticipates this: a frontend keymap translating input
  to actions, with the backend never knowing which dialect produced them)?
  Collaborative editing over distributed Erlang? An LSP client? Something else?
- Things the current architecture is visibly *set up for*, which makes for
  honest foreshadowing: source-atom splits; the frontend/backend keymap
  separation; `runtime_mode: :headless` — a backend with no viewport, which
  hints at remote editing, server-side buffers, agent-driven editing.
- **Do not over-promise.** One or two concrete things beats a roadmap slide.
- Possible ending: the ROADMAP_1.0 → 2.0 arc — what "done" meant for 1.0, and
  why 2.0 is a different question rather than a longer list.

---

## Parking lot / probably cut

- Boundary enforcement (`lib/quillex.ex` exports list) — real and useful, dull
  on a slide.
- Path identity / canonicalisation.
- Performance work (PerfMonitor, virtualised search results, off-process
  lexing) — could be a whole talk; one sentence here at most.
- Distribution / releases (`DISTRIBUTION.md`, `rel/`).

## Assets to make

- [ ] Slide version of the store-line topology diagram (`ARCHITECTURE.md`)
- [ ] Slide version of the keystroke hot path (the "what it never touches" one)
- [ ] Slide version of the input/focus model
- [ ] Screen recording of the demo spine, as a fallback if the live demo dies
- [ ] Screen recording of a spex run — a window driving itself is genuinely fun
      to watch and sells topic 3 in ten seconds
- [ ] The `"needleneedle"` bug slide
- [ ] Links slide: quillex, scenic fork, scenic_diff, scenic-widget-contrib,
      flx_new, scenic_mcp

## Open questions

- Talk title? TODO
- Is topic 2 or topic 3 the centre of gravity? They compete for time; one should
  clearly be the main event and the other should serve it.
- How much Scenic background does the audience need before topic 2 lands? If
  they have never seen it, budget 3-4 minutes of "what Scenic even is".
