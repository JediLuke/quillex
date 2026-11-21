# The Quillex QA loop

A cron job starts a headless Claude Code session (a *shift*) about every ten
minutes. Each shift reads where the last one stopped and exercises the editor
like a human QA tester. It records what it finds and fixes it, each fix with
a spex that drives the real gesture. Shifts never overlap. The editor they
drive runs in a sandbox that cannot see your home directory, your files or
your clipboard.

Ported from TodoMe's loop (`~/workbench/flx/dateme_todome_dumpme/qa`,
described in that repo's `WAYS_OF_AI_WORKING.md`). What's different is listed
at the end.

| File | What it is |
|------|------------|
| `PROMPT.md` | The contract every shift follows: safety rules, protocol, testing craft, fix workflow |
| `STATE.md` | The baton: what's in progress and what's next. Rewritten each shift |
| `CHARTERS.md` | The coverage map: every area of the editor and how far it has been explored |
| `INVENTORY.md` | Every control, key, rule and code-level suspicion, with file:line references (built by reading the code) |
| `BUGS.md` | The findings ledger, with an index at the top |
| `INBOX.md` | **Your** bug reports and requests. Add a `## U-nnn` section; the next shift files it ahead of all other planned work |
| `QUESTIONS.md` | Decisions waiting on **you**. Answer with a line starting `ANSWER:` |
| `LOG.md` | One entry per shift, append-only |
| `patches/` | Diffs for the pinned repos (scenic, the driver, spex, scenic_mcp), which the loop may not edit |
| `bin/qa` | The driver and the sandbox (`bash qa/bin/qa help`) |
| `bin/cron.sh` | The cron entrypoint |
| `lib/` | QaDriver (runs inside the app), the X screen grabber, the fixture seeder |
| `.runtime/` | Ignored by git: pids, app log, screenshots, shift output, test and spex logs, unpacked Xvfb/xclip |

## Where it lives

Everything is under `workbench/flx/quillex-qa/`, away from your checkouts:

```
quillex-qa/
  quillex/                 worktree of quillex, branch qa/loop (from origin/main 4231a48)
  scenic-widget-contrib/   worktree of contrib, branch qa/loop (from bc4dc33, main's pin)
  scenic/ scenic_driver_local/ spex/ scenic_mcp_experimental/
                           detached worktrees at the SHAs main pins; read-only to the loop
```

The loop builds with `QUILLEX_LOCAL_DEPS=1`, so it runs against its own
contrib worktree (edits there take effect) and the pinned siblings. Switching
branches in your own checkouts never changes what the loop builds.

One change from `origin/main` is part of the setup, not the loop's work:
`config/test.exs` reads `SCENIC_MCP_TEST_PORT`, as your main checkout's
uncommitted version does, so the QA instance can use port 9977.

## Running it

```sh
crontab -e
# add:
5-59/10 * * * * bash /home/jedi/Telamon/telamon-home-backup/workbench/flx/quillex-qa/quillex/qa/bin/cron.sh
```

Optional settings go on the cron line, before the command:

- `QA_SHIFT_MINUTES=40`: the working budget per shift. It is hard-killed
  ten minutes after that.
- `QA_MODEL=…`: the model to use.

Controlling it (from `quillex-qa/quillex`):

- **Pause:** `echo "working on X myself" > qa/PAUSE`. Do this whenever you
  edit these worktrees yourself, because shifts edit the same trees.
- **Resume:** `rm qa/PAUSE`.
- **Watch:** `tail -f qa/.runtime/cron.log`. Each shift's closing summary is
  in `qa/.runtime/shifts/`. Full transcripts are in Claude Code's session
  history, named `qa-quillex-<shift id>`.
- **After failures** (usage limits, expired auth), the loop backs off by 20
  minutes per consecutive failure, up to 3 hours, then retries by itself.
- **Overlap:** a tick that finds a shift running logs `skip: a shift is
  still running`. Past the hold limit (about 53 minutes) it logs `STUCK: …`
  with the processes holding the lock instead. Kill those by PID.

Both loops can run at once: TodoMe uses display `:77` and starts on the
tens; this one uses `:78` and port 9977 and starts on the fives. They share
your Claude usage, so two loops spend it about twice as fast.

## Reviewing what it changed, and turning it into PRs

Shifts never commit, branch or stage anything. `qa checkpoint` snapshots both
worktrees into `refs/qa/latest` of their own repo (quillex and contrib) as a
chain of commits, without touching an index or a branch. `refs/qa/baseline`
is the state at the end of setup. **Each bug fix gets a checkpoint of its
own**, so one checkpoint is one PR-sized change.

```sh
git -C quillex-qa/quillex log --oneline refs/qa/latest      # one entry per fix or shift
git -C quillex-qa/quillex show <checkpoint>                 # one fix
bash qa/bin/qa changes                                      # baseline → working tree, both repos
```

To ship one fix: in any of your quillex worktrees (checkpoints live in the
shared repo, so every worktree can see them), branch from `main` and apply
that checkpoint's diff without the `qa/` files:

```sh
git diff <checkpoint>^ <checkpoint> -- . ':!qa' | git apply
```

If the bug entry says `where: contrib`, do the same in a contrib worktree
with the contrib checkpoint of the same label, push contrib, and re-pin
Quillex to it, as usual.

**Keeping up with main.** `qa/loop` starts at `origin/main` 4231a48 and does
not move by itself. To bring it forward, pause the loop, then in
`quillex-qa/quillex` stash, merge or rebase onto `origin/main`, and pop.
Conflicts in the loop's uncommitted work are resolved by hand then. Do the
same for contrib if main's pin moved.

## Isolation, and why each piece exists

- **The sandbox.** Everything that runs Quillex code (the app, the unit
  tests, the spex, compiles) runs under `bwrap`. In there:
  - `/home/jedi` is an empty, read-only tmpfs: your files, `~/.config/quillex`
    and every other checkout don't exist. Only the toolchain (`~/.asdf`,
    `~/.mix`, `~/.hex`) and `quillex-qa/` are bound back in, read-only.
  - Writable: `/tmp/quillex_qa` (the fixture tree, the QA home and config),
    this worktree's `_build`, `tmp/` and `qa/.runtime`, and a private `/tmp`.
  - For spex and unit tests only, the worktree also gets a throwaway writable
    overlay: some spex save files into the cwd, and their writes vanish when
    the run ends, rather than littering the tree the way they do in a normal
    checkout. `test/spex/screenshots` is bound through for real, so failure
    screenshots survive.
  - `/run/user/1000` (Wayland, D-Bus) is empty, and the environment is
    cleared, so there's no `WAYLAND_DISPLAY`, D-Bus or SSH agent.
  - `--unshare-pid` and `--die-with-parent`: when the sandbox goes, nothing
    it started survives it.

  `qa up` asks the running app to prove all this (14 checks) and kills it
  if any fails. During setup the app was also told to delete and overwrite
  canary files outside the sandbox through Quillex's own delete and save-as
  code. Every attempt failed with `:erofs` or found nothing to delete.
- **What the sandbox doesn't cover: the shift itself.** Claude runs outside
  it, with `--dangerously-skip-permissions`, like TodoMe's. What keeps it off
  your files is `PROMPT.md`'s safety rules. Running the shift under bwrap as
  well is possible later.
- **Your running editor.** The loop never builds or runs from your checkout,
  never touches port 9997, and never kills by name. Shifts start with
  `--strict-mcp-config` and no MCP servers. The repo's `.mcp.json` would
  otherwise give them scenic-mcp, which drives the editor on 9997: yours.
- **Display and clipboard.** A private Xvfb on `:78`, unpacked from Ubuntu's
  package into `.runtime/tools` with no sudo. The QA app copies and pastes
  through `xclip` on that display. That's the real Linux clipboard path,
  unlike the spex's file clipboard, and it never reaches yours.
- **RPC.** The QA node listens on 127.0.0.1 only, with a random cookie in
  `.runtime/cookie`. epmd is always started from the host, never from inside
  the sandbox, so stopping the sandbox can't take TodoMe's node registration
  down with it.

## Different from TodoMe's loop

- The data at risk is any file on disk, not one memex directory, so
  isolation is a mount namespace rather than a config path plus an
  open-files check.
- The loop may edit contrib, in its own worktree (your call, 2026-10-15).
  The other forks are pinned and read-only.
- Each fix is checkpointed alone, so it can become one small PR.
- `qa buffers` / `qa buf` / `qa files` / `qa disk` replace `todos` / `view`:
  an editor's truth is the buffer and the bytes on disk.
- Mouse clicks and drags carry modifiers (Shift+click), and there's a triple
  click.
- Scripts are run with `bash …`, so nothing needs the executable bit.
