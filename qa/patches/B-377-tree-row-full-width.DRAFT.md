# B-377 (shift 20261019-062501): APPLIED (contrib ccad5cd). Tree rows ended `offset_x` short of the pane after a sideways scroll

Lead from a code read during full-run half 1. Contrib `lib/components/side_nav/renderizer.ex` ~:331:

    row_width = state.frame.size.width

The row band (`item_bg_…`) and its click rect (`{:row_click, id}`) are drawn inside the scroll group, which is
translated by `{-offset_x, -offset_y}`. So once the tree scrolls sideways the row spans screen x
`-offset_x .. frame.w - offset_x`: the right `offset_x` px of every row has no band and takes no click; at
`offset_x >= frame.w` (a deep folder) no row can be clicked at all.

Fix:

    # A row spans the whole width the tree scrolls over ... (QA B-377).
    row_width = max(state.frame.size.width, state.scroll.content_width)

Spex: `test/spex/quillex/273_tree_rows_full_width_after_sideways_scroll_spex.exs` (a long name, wheel sideways
right, click the short row 30 px left of the pane's right edge → that file opens).

Sibling (same root, NOT this fix): `rename_box_width/2` (~:624) = `frame.w - text_x - 6` in content coords, so the
rename box ends `offset_x` px short of the pane's edge, and is 20 px wide for a row deeper than ~12 levels.
