# DRAFT for B-348 (shift 20261018-202501). Not applied: goes to lib/gui/query_edit.ex.
# The one-line query of Go to Line and the file finder as a pure value: the text, a caret between
# graphemes, and whether Ctrl+A selected it all (B-334). RootScene keeps owning the keyboard (the
# state struct's comment: a full editable field is more machinery than these boxes deserve); this
# only gives the keys it already receives somewhere to land.
defmodule Quillex.GUI.QueryEdit do
  @moduledoc """
  Editing for the one-line queries RootScene draws itself (Go to Line,
  Search Filename): `{text, caret, all_selected}` in, `{text, caret}` out,
  the caret a grapheme index. A selected query is replaced by typing and
  deleted by Backspace/Delete; Left/Home collapse it to the start,
  Right/End to the end, as a text field does (QA B-348).
  """

  @type field :: {String.t(), non_neg_integer(), boolean()}

  @spec insert(field, String.t()) :: {String.t(), non_neg_integer()}
  def insert({_text, _caret, true}, new), do: {new, String.length(new)}

  def insert({text, caret, false}, new) do
    {before, rest} = String.split_at(text, caret)
    # Measured on the joined text: a combining mark typed after a letter
    # joins its grapheme, so the caret must not run one past it.
    {before <> new <> rest, String.length(before <> new)}
  end

  @spec backspace(field, [atom]) :: {String.t(), non_neg_integer()}
  def backspace({_text, _caret, true}, _mods), do: {"", 0}

  def backspace({text, caret, false}, mods) do
    {before, rest} = String.split_at(text, caret)
    kept = if :ctrl in mods, do: drop_word_back(before), else: String.slice(before, 0..-2//1)
    {kept <> rest, String.length(kept)}
  end

  @spec delete(field, [atom]) :: {String.t(), non_neg_integer()}
  def delete({_text, _caret, true}, _mods), do: {"", 0}

  def delete({text, caret, false}, mods) do
    {before, rest} = String.split_at(text, caret)
    kept = if :ctrl in mods, do: drop_word_forward(rest), else: String.slice(rest, 1..-1//1)
    {before <> kept, caret}
  end

  @spec move(field, :left | :right | :home | :end, [atom]) :: {String.t(), non_neg_integer()}
  def move({text, _caret, true}, dir, _mods) when dir in [:left, :home], do: {text, 0}
  def move({text, _caret, true}, dir, _mods) when dir in [:right, :end], do: {text, String.length(text)}
  def move({text, _caret, false}, :home, _mods), do: {text, 0}
  def move({text, _caret, false}, :end, _mods), do: {text, String.length(text)}

  def move({text, caret, false}, :left, mods) do
    {before, _} = String.split_at(text, caret)
    if :ctrl in mods, do: {text, String.length(drop_word_back(before))}, else: {text, max(caret - 1, 0)}
  end

  def move({text, caret, false}, :right, mods) do
    {_before, rest} = String.split_at(text, caret)

    if :ctrl in mods,
      do: {text, String.length(text) - String.length(drop_word_forward(rest))},
      else: {text, min(caret + 1, String.length(text))}
  end

  # The find bar's word rule (QA B-173): trailing spaces, then back to the
  # previous space; forward, the mirror image.
  defp drop_word_back(text) do
    text
    |> String.graphemes()
    |> Enum.reverse()
    |> Enum.drop_while(&(&1 == " "))
    |> Enum.drop_while(&(&1 != " "))
    |> Enum.reverse()
    |> Enum.join()
  end

  defp drop_word_forward(text) do
    text
    |> String.graphemes()
    |> Enum.drop_while(&(&1 == " "))
    |> Enum.drop_while(&(&1 != " "))
    |> Enum.join()
  end
end

# ── Root-scene wiring: NOW A DIFF, qa/patches/B-348-query-caret.DRAFT.diff (module + unit test + both
#    root files, made against the tree of 20:28 10-18). Apply from the worktree root:
#    `patch -p1 --no-backup-if-mismatch < qa/patches/B-348-query-caret.DRAFT.diff`, then `qa format` THOSE files,
#    `qa compile`, `qa test test/gui/query_edit_test.exs`. Ctrl+A now also puts the caret at the end. The notes
#    below are what the diff does. ──────────────
# 1. State: add `goto_line_caret: 0` and `file_finder_caret: 0` beside the *_input fields; reset to 0
#    wherever *_input is reset ("" at show_*/hide_*: lines ~2196, ~2355, ~2464, ~2500).
# 2. update_goto_line(scene, {typed, caret}) / update_file_finder(scene, {typed, caret}): set both.
#    Callers: typed_into → QueryEdit.insert(field(state, :goto_line), d); backspace → QueryEdit.backspace.
#    Delete the scene's typed_into/2 and backspace/3 (they move into QueryEdit).
#    `field(state, :goto_line)` = {state.goto_line_input, state.goto_line_caret, state.goto_line_all_selected}.
# 3. Key clauses (both boxes, action in [1, 2]): :key_delete → QueryEdit.delete; :key_left/:key_right/
#    :key_home/:key_end → QueryEdit.move(field, dir, mods) — only for mods in [[], [:ctrl]]: Shift+arrows
#    stay dropped (no partial selection model; note it in the bug as the remaining gap).
#    Go to Line: the `_ ->` digit branch stays last. The finder: insert above its `_ -> {:noreply, scene}`.
#    A MOVE must not go through update_file_finder: that re-filters and resets file_finder_selected to 0
#    (the highlighted row would jump on every Left). Moves set only the caret + all_selected false, redraw.
# 4. B-212's reload handler (~:1710) calls update_goto_line(scene, typed): pass {typed, caret} and keep
#    all_selected (today it clears a Ctrl+A selection when the file reloads under the box: fold that in).
# 5. Drawing: replace field_tail(typed, w) with a window that holds the caret: the tail if the caret is
#    inside it, else the graphemes from the caret forward that fit. Caret = rect {1.5, 18} at
#    {23 + width(window graphemes before caret), baseline - 14}, fill palette.pane_fg, id :goto_line_caret
#    / :file_finder_caret; not drawn while all_selected (the band says where typing goes).
# 6. Tests: unit test/gui/query_edit_test.exs (insert mid, combining mark, backspace/delete at both
#    ends, ctrl word rules, moves collapse a selection); spex 261: Ctrl+P, type abc, Left ×2, type X,
#    Home, type Y, Delete → drawn query "YXbc" (aXbc → YaXbc → Delete takes the "a"); Ctrl+G, 12,
#    Left, 3 → "132". RealKeys sequences (not Probes.send_text).

# ── Step 5's drawing helpers, for qlx_root_scene.ex (replace field_tail/2) ───────────────────────
#
#   # The part of a query its field shows (between the 9 px insets): the END,
#   # as a text field scrolled to its caret shows it (QA B-335), unless the
#   # caret sits left of that; then the text from the caret on (QA B-348).
#   # Returns the drawn text and how many of its graphemes precede the caret.
#   defp field_window(typed, caret, max_width) do
#     graphemes = String.graphemes(typed)
#     tail = graphemes |> Enum.reverse() |> fit(max_width) |> Enum.reverse()
#     start = length(graphemes) - length(tail)
#
#     if caret >= start,
#       do: {Enum.join(tail), caret - start},
#       else: {graphemes |> Enum.drop(caret) |> fit(max_width) |> Enum.join(), 0}
#   end
#
#   # The leading graphemes that fit max_width at 14 px Roboto, in order.
#   defp fit(graphemes, max_width) do
#     {:ok, {Scenic.Assets.Static.Font, metrics}} = Scenic.Assets.Static.meta(:roboto)
#
#     graphemes
#     |> Enum.reduce_while({[], 0}, fn g, {kept, used} ->
#       used = used + FontMetrics.width(g, 14, metrics)
#       if used > max_width, do: {:halt, {kept, used}}, else: {:cont, {[g | kept], used}}
#     end)
#     |> elem(0)
#     |> Enum.reverse()
#   end
#
#   # The caret, a thin bar before the caret's grapheme; none while Ctrl+A's
#   # band shows where typing goes (QA B-334).
#   defp field_caret(graph, _id, true = _all_selected, _visible, _before, _baseline, _palette),
#     do: graph
#
#   defp field_caret(graph, id, false, visible, before, {x, y}, palette) do
#     {:ok, {Scenic.Assets.Static.Font, metrics}} = Scenic.Assets.Static.meta(:roboto)
#     prefix = visible |> String.graphemes() |> Enum.take(before) |> Enum.join()
#     cx = FontMetrics.width(prefix, 14, metrics)
#     Scenic.Primitives.rect(graph, {1.5, 18}, id: id, translate: {x + cx, y - 14}, fill: palette.pane_fg)
#   end
#
# In goto_line_graph: {visible, before} = field_window(typed, state.goto_line_caret, width - 46), and after
# the field's text: |> field_caret(:goto_line_caret, state.goto_line_all_selected, visible, before, {23, 72},
# palette). With typed == "" the caret draws at x 23, before the "Line number" placeholder. Same for the
# finder at {23, @file_finder_field_y + 21}.
