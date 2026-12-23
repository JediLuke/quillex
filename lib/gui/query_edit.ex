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

  def move({text, _caret, true}, dir, _mods) when dir in [:right, :end],
    do: {text, String.length(text)}

  def move({text, _caret, false}, :home, _mods), do: {text, 0}
  def move({text, _caret, false}, :end, _mods), do: {text, String.length(text)}

  def move({text, caret, false}, :left, mods) do
    {before, _} = String.split_at(text, caret)

    if :ctrl in mods,
      do: {text, String.length(drop_word_back(before))},
      else: {text, max(caret - 1, 0)}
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
