defmodule Quillex.Diff.Intraline do
  @moduledoc """
  What changed inside a line that was edited, as `docs/version-control/
  DIFFING.md` 7.3 specifies: compare words rather than characters, join up
  changes that have only scraps between them, and give up when the result
  would be confetti.
  """

  @type span :: {from :: non_neg_integer(), to_exclusive :: pos_integer()}

  # Identifiers (with Elixir's ? and !), runs of space, single other characters.
  @token ~r/[\p{L}\p{N}_]+[?!]?|\s+|[^\p{L}\p{N}_\s]/u
  @scrap ~r/\A(\s+|[^\p{L}\p{N}_\s]{1,2})\z/u

  @max_length 500
  @max_changed 0.6
  @max_spans 3

  @doc """
  The spans that differ on each side, in graphemes from 0, or `:whole_line`
  when the lines are too long or too different for spans to help.
  """
  @spec ranges(String.t(), String.t()) :: {[span()], [span()]} | :whole_line
  def ranges(line, line), do: {[], []}

  def ranges(old, new) do
    {old_length, new_length} = {String.length(old), String.length(new)}

    if max(old_length, new_length) > @max_length do
      :whole_line
    else
      pieces = tokens(old) |> List.myers_difference(tokens(new)) |> pieces() |> absorb_scraps()
      {changes, _positions} = Enum.reduce(pieces, {[], {0, 0}}, &place/2)
      changes = Enum.reverse(changes)

      if length(changes) > @max_spans or
           changed(changes) > @max_changed * (old_length + new_length),
         do: :whole_line,
         else: {spans(changes, 0), spans(changes, 1)}
    end
  end

  defp tokens(line), do: @token |> Regex.scan(line) |> List.flatten()

  # [{:same, text} | {:changed, old_text, new_text}], alternating.
  defp pieces(edits) do
    edits
    |> Enum.map(fn
      {:eq, tokens} -> {:same, Enum.join(tokens)}
      {:del, tokens} -> {:changed, Enum.join(tokens), ""}
      {:ins, tokens} -> {:changed, "", Enum.join(tokens)}
    end)
    |> join_changes()
  end

  defp absorb_scraps([{:changed, _, _} = before, {:same, text}, {:changed, _, _} = next | rest]) do
    if text =~ @scrap do
      absorb_scraps(join_changes([before, {:changed, text, text}, next | rest]))
    else
      [before, {:same, text} | absorb_scraps([next | rest])]
    end
  end

  defp absorb_scraps([piece | rest]), do: [piece | absorb_scraps(rest)]
  defp absorb_scraps([]), do: []

  defp join_changes([{:changed, old, new}, {:changed, more_old, more_new} | rest]),
    do: join_changes([{:changed, old <> more_old, new <> more_new} | rest])

  defp join_changes([piece | rest]), do: [piece | join_changes(rest)]
  defp join_changes([]), do: []

  # Changes as {old span, new span}; either may be empty.
  defp place({:same, text}, {changes, {old, new}}) do
    length = String.length(text)
    {changes, {old + length, new + length}}
  end

  defp place({:changed, old_text, new_text}, {changes, {old, new}}) do
    {old_end, new_end} = {old + String.length(old_text), new + String.length(new_text)}
    {[{{old, old_end}, {new, new_end}} | changes], {old_end, new_end}}
  end

  defp changed(changes),
    do: Enum.sum_by(changes, fn {{a, b}, {c, d}} -> b - a + d - c end)

  defp spans(changes, side),
    do: for(change <- changes, {from, to} = elem(change, side), to > from, do: {from, to})
end
