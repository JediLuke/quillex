defmodule Quillex.Diff.Pick do
  @moduledoc """
  Which changes a line, or a selection of lines, on one side means. Pure.
  """

  alias Quillex.Diff.Hunk

  @type side :: :left | :right

  @doc """
  The change that `line` of a side is in, or nil.

  Lines that are only on the other side are nowhere on this one: their change
  is at the line after them, where going to it puts the caret, or the one
  before. `line_count` is this side's.
  """
  @spec at([Hunk.t()], side(), pos_integer(), pos_integer()) :: Hunk.t() | nil
  def at(hunks, side, line, line_count) do
    Enum.find(hunks, fn hunk ->
      {first, count} = lines(hunk, side)
      line >= first and line < first + count
    end) ||
      Enum.find(hunks, &(gap?(&1, side) and min(elem(lines(&1, side), 0), line_count) == line)) ||
      Enum.find(hunks, &(gap?(&1, side) and elem(lines(&1, side), 0) - 1 == line))
  end

  @doc """
  The parts of the changes that lines `from` to `to` of a side take in.

  Where lines were replaced, those that face each other go together. A change
  that is all on this side selected is taken whole, whatever it faces, and so
  is one that has no line here and lies inside the selection.
  """
  @spec within([Hunk.t()], side(), pos_integer(), pos_integer()) :: [Hunk.t()]
  def within(hunks, side, from, to), do: Enum.flat_map(hunks, &part(&1, side, from, to))

  defp part(hunk, side, from, to) do
    {first, count} = lines(hunk, side)
    last = first + count - 1

    cond do
      count == 0 -> if from < first and to >= first, do: [hunk], else: []
      to < first or from > last -> []
      from <= first and to >= last -> [hunk]
      true -> [piece(hunk, side, max(from, first) - first, min(to, last) - first)]
    end
  end

  # Lines `from` to `to` of the change, counted from 0, and what faces them.
  defp piece(hunk, side, from, to) do
    {first, _count} = lines(hunk, side)
    {other, other_count} = lines(hunk, opposite(side))
    facing = max(min(to, other_count - 1) - from + 1, 0)
    start = if facing == 0, do: other + min(from, other_count) - 1, else: other + from

    make(side, {first + from, to - from + 1}, {start, facing})
  end

  defp make(:right, {new, new_count}, {old, old_count}),
    do: %Hunk{old_start: old, old_count: old_count, new_start: new, new_count: new_count}

  defp make(:left, old, new), do: make(:right, new, old)

  defp lines(hunk, :right), do: {Hunk.first_new(hunk), hunk.new_count}
  defp lines(hunk, :left), do: {Hunk.first_old(hunk), hunk.old_count}

  defp opposite(:left), do: :right
  defp opposite(:right), do: :left

  defp gap?(hunk, side), do: elem(lines(hunk, side), 1) == 0
end
