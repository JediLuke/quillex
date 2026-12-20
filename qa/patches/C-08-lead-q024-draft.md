### Q-024 — Right-click in the text: a Cut / Copy / Paste menu? (shift 20261016-025501, C-08 mouse route)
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
