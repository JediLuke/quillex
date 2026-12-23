defmodule Quillex.Diff.Revert do
  @moduledoc "The edit that puts the left side's lines back for one change. Pure."

  alias Quillex.Diff.Hunk

  @type action ::
          {:replace_lines, first :: pos_integer(), was :: [String.t()], lines :: [String.t()],
           line_count :: pos_integer()}

  @doc """
  What a buffer that holds `right` is to do to undo the change `line` is in.

  Removed lines are nowhere on the right: their change is at the line after them,
  where going to it puts the caret, or the one before. The action says what it
  expects to find, so that a buffer whose text has changed meanwhile can tell.
  """
  @spec action([Hunk.t()], [String.t()], [String.t()], pos_integer()) ::
          {:ok, action()} | :no_change
  def action(hunks, left, right, line) do
    line_count = length(right)

    found =
      Enum.find(hunks, &covers?(&1, line)) ||
        Enum.find(hunks, &(removed?(&1) and min(Hunk.first_new(&1), line_count) == line)) ||
        Enum.find(hunks, &(removed?(&1) and &1.new_start == line))

    case found do
      nil ->
        :no_change

      hunk ->
        first = Hunk.first_new(hunk)
        was = Enum.slice(right, first - 1, hunk.new_count)
        lines = Enum.slice(left, Hunk.first_old(hunk) - 1, hunk.old_count)
        {:ok, {:replace_lines, first, was, lines, line_count}}
    end
  end

  defp covers?(%Hunk{new_start: start, new_count: count}, line),
    do: line >= start and line < start + count

  defp removed?(%Hunk{new_count: count}), do: count == 0
end
