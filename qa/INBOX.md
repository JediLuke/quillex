# QA inbox: reports and requests from the user

The user writes here; shifts read it at the start of every shift. Add a
report as a new `## U-nnn` section, in your own words. Nothing else is
needed.

A shift that takes an item adds a `→` line under it: the bug it was filed
as, the shift id, and later the outcome. A shift never edits or deletes the
user's own text. An item with no `→` line has not been picked up yet.

---

## U-001 — Tests must not reach behind the boundary (2026-10-15, given to the interactive session)
Boundary violations are a priority: the point of the boundary is that tests
don't reach behind the curtain. The loop added one: spex 33 line ~755
(`BufferManager.get_state().active_buf`, shift 080501's B-036 scenario).
Rewrite it through `Quillex.Buffer` or what the screen shows. `qa compile`
now fails (exit 3) on any violation main doesn't already have, so this is a
broken build (priority 1). Main has 290 (each one used to be counted twice,
hence "580"/"582"); the STATE baseline should say boundary 290 / other 2.
Don't fix the existing 290 in the loop: they are main's, and will be
handled on main in their own PRs.
→ applied, shift 20261015-195501: done. Spex 33 B-036 scenario now reads the active path via `Quillex.Buffer.fetch(root_state().active_buf)`; `qa compile` 290 (main 290) / other 2; spex 33 green; STATE baseline updated. Checkpoint: quillex 0368e7e.
