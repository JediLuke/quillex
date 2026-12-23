defmodule Quillex.Buffer.Utils do
  # A line break is a word boundary, and one that can be crossed: Ctrl+Left
  # at column 1 goes to the end of the line above, Ctrl+Right at a line's end
  # to the start of the line below. Both used to stop dead there (QA B-175).
  def prev_word_coords(%{cursor: %{line: l, col: 1}} = buf_state) when l > 1 do
    {l - 1, String.length(Enum.at(buf_state.data, l - 2)) + 1}
  end

  def prev_word_coords(%{cursor: c} = buf_state) do
    line = Enum.at(buf_state.data, c.line - 1)
    new_col = find_prev_word_start(line, c.col)
    {c.line, new_col}
  end

  def next_word_coords(%{cursor: c} = buf_state) do
    line = Enum.at(buf_state.data, c.line - 1, "")

    if c.col > String.length(line) and c.line < length(buf_state.data),
      do: {c.line + 1, 1},
      else: {c.line, find_next_word_start(line, c.col)}
  end

  defp find_next_word_start(line, col) do
    graphemes = String.graphemes(line)
    max_col = length(graphemes)
    col = min(col, max_col + 1)

    # Skip over the current word (non-blanks), then skip over blanks
    col = skip_while_right(col, graphemes, &(not blank?(&1)))
    skip_while_right(col, graphemes, &blank?/1)
  end

  defp skip_while_right(col, graphemes, condition) do
    if col <= length(graphemes) and condition.(Enum.at(graphemes, col - 1)) do
      skip_while_right(col + 1, graphemes, condition)
    else
      col
    end
  end

  defp find_prev_word_start(line, col) do
    graphemes = String.graphemes(line)
    max_col = length(graphemes)
    # Clip to valid range: up to max_col + 1, the end of the line. Clipping to
    # max_col put the caret ON a one-character last word, which was then
    # skipped (Ctrl+Backspace at the end of `a b` took the whole line; QA
    # B-062). max/1 guards against col 0 (columns are 1-based).
    col = max(1, min(col, max_col + 1))

    # Skip left over blanks, then skip left over the word
    col = skip_while_left(col, graphemes, &blank?/1)
    skip_while_left(col, graphemes, &(not blank?(&1)))
  end

  # A tab separates words as a space does: with only " ", `foo<TAB>bar` was
  # one word and Ctrl+Backspace at its end emptied the line (QA B-066).
  defp blank?(ch), do: ch in [" ", "\t"]

  defp skip_while_left(col, graphemes, condition) do
    if col > 1 and condition.(Enum.at(graphemes, col - 2)) do
      skip_while_left(col - 1, graphemes, condition)
    else
      col
    end
  end
end
