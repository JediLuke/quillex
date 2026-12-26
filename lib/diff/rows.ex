defmodule Quillex.Diff.Rows do
  @moduledoc """
  Rows and lines of one side of a comparison, which blank rows put out of step.

  A side's lines are in stretches that no blank row interrupts. The index is a tuple
  of `{first_line, its_row, last_line}` in order, to be searched by halving.
  """

  alias Quillex.Diff.Decorations

  @type t :: tuple()

  @doc "The index of one side."
  @spec index(Decorations.t()) :: t()
  def index(%Decorations{fill: fill, line_count: line_count}) do
    {stretches, _blank} =
      fill
      |> Map.put_new(1, 0)
      |> Enum.sort()
      |> Enum.map_reduce(0, fn {line, rows}, blank ->
        {{line, line + blank + rows}, blank + rows}
      end)

    ends = Enum.map(tl(stretches), fn {line, _row} -> line - 1 end) ++ [line_count]

    stretches
    |> Enum.zip_with(ends, fn {line, row}, last -> {line, row, last} end)
    |> List.to_tuple()
  end

  @doc "The row of a line."
  @spec row_of(t(), pos_integer()) :: pos_integer()
  def row_of(index, line) do
    {first, row, _last} = stretch(index, 0, line)
    row + line - first
  end

  @doc "The first and last of the lines on these rows, or nil when all are blank."
  @spec lines_in(t(), {pos_integer(), pos_integer()}) :: {pos_integer(), pos_integer()} | nil
  def lines_in(index, {from, to}) do
    first =
      case stretch(index, 1, from) do
        nil -> 1
        {line, row, last} -> min(line + from - row, last + 1)
      end

    last =
      case stretch(index, 1, to) do
        nil -> 0
        {line, row, last} -> min(line + to - row, last)
      end

    if first <= last, do: {first, last}
  end

  # The last stretch whose line (0) or row (1) is not after `at`.
  defp stretch(index, field, at), do: stretch(index, field, at, 0, tuple_size(index) - 1, nil)

  defp stretch(_index, _field, _at, low, high, found) when low > high, do: found

  defp stretch(index, field, at, low, high, found) do
    middle = div(low + high, 2)
    candidate = elem(index, middle)

    if elem(candidate, field) <= at,
      do: stretch(index, field, at, middle + 1, high, candidate),
      else: stretch(index, field, at, low, middle - 1, found)
  end
end
