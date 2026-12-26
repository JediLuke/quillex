defmodule Quillex.Diff.Collapse do
  @moduledoc """
  The unchanged parts of an alignment, each reduced to one row.

  A run of more than eight unchanged rows is hidden but for three beside each
  change. The same rows are hidden on both sides, so the two stay level. Lines
  that differ in a way the user asked not to see count as unchanged, and then a
  run may be more lines on one side than on the other.

  Blocks that the user has folded (`Quillex.Diff.Folds`) are hidden in the same way,
  changes and all, and what is beside a folded header stays: it has to be seen.

  What the user has opened is given as `{from, to}` ranges of LEFT lines: those
  keep their numbers while the right side is edited.
  """

  alias Quillex.Diff.{Alignment, Decorations, Folds}
  import Quillex.Diff.Rows

  @context 3
  @shown_whole 8
  # As few as a run of nine between two changes hides.
  @worth_a_row 3

  @type opened :: {pos_integer(), pos_integer()}

  @doc """
  The alignment with what may be hidden collapsed, on both sides. `opened` is
  `:everything` where no unchanged line is to be hidden, but only what is folded.
  """
  @spec apply(Alignment.t(), [opened()] | :everything, [Folds.run()]) :: Alignment.t()
  def apply(%Alignment{} = aligned, opened, folds \\ []) do
    {left, right} = {index(aligned.left), index(aligned.right)}
    folded = for %{from: from, to: to} <- folds, do: {from, to}
    unchanged = aligned |> hidden(opened, left, right, folded) |> Enum.map(&{&1, :unchanged})

    case Enum.sort(unchanged ++ Enum.zip(folded, folds)) do
      [] ->
        aligned

      runs ->
        hidden = Enum.map(runs, &elem(&1, 0))

        %{
          aligned
          | left: aligned.left |> collapse(left, runs) |> folded(left, folds),
            right: aligned.right |> collapse(right, runs) |> folded(right, folds),
            rows: drawn_row(aligned.rows, hidden),
            change_rows: for({row, rows} <- aligned.change_rows, do: drawn(row, rows, hidden)),
            hidden_changes: hidden_changes(aligned.change_rows, folded)
        }
    end
  end

  @doc """
  What to add to `opened` to show `line` of one side: the whole `:run` it is
  hidden in, or the line and those `:around` it. `:shown` if it is not hidden.
  """
  @spec open(Alignment.t(), [opened()], :left | :right, pos_integer(), :run | :around) ::
          {:ok, opened()} | :shown
  def open(%Alignment{} = aligned, opened, side, line, how) do
    {left, right} = {index(aligned.left), index(aligned.right)}
    row = row_of(if(side == :left, do: left, else: right), line)

    case Enum.find(hidden(aligned, opened, left, right, []), &within?(row, &1)) do
      nil -> :shown
      run -> {:ok, opening(left, run, row, how)}
    end
  end

  defp within?(row, {from, to}), do: row >= from and row <= to

  defp opening(left, run, _row, :run), do: lines_in(left, run)

  # Lines that face nothing on the left have no number there to be opened by.
  defp opening(left, {from, to} = run, row, :around) do
    case lines_in(left, {max(from, row - @context), min(to, row + @context)}) do
      nil -> lines_in(left, run)
      lines -> lines
    end
  end

  # ── Which rows ──

  defp hidden(_aligned, :everything, _left, _right, _folded), do: []
  defp hidden(%Alignment{change_rows: []}, _opened, _left, _right, _folded), do: []

  defp hidden(aligned, opened, left, right, folded) do
    opened =
      for({from, to} <- opened, do: {row_of(left, from), row_of(left, to)}) ++
        for {from, to} <- folded, do: {from - 1, to}

    aligned.change_rows
    |> unchanged(aligned.rows)
    |> Enum.filter(fn {from, to} -> to - from + 1 > @shown_whole end)
    |> Enum.map(&without_context(&1, aligned.rows))
    |> Enum.flat_map(fn run -> Enum.reduce(opened, [run], &cut/2) end)
    |> Enum.filter(fn {from, to} = run ->
      to - from + 1 >= @worth_a_row and lines_in(left, run) != nil and
        lines_in(right, run) != nil
    end)
  end

  defp unchanged(change_rows, rows) do
    {runs, next} =
      Enum.map_reduce(change_rows, 1, fn {row, rows}, next -> {{next, row - 1}, row + rows} end)

    runs ++ [{next, rows}]
  end

  # There is no change to give context to at the ends of the file.
  defp without_context({from, to}, rows) do
    {if(from == 1, do: from, else: from + @context), if(to == rows, do: to, else: to - @context)}
  end

  defp cut({from, to}, runs) do
    Enum.flat_map(runs, fn {first, last} ->
      if to < first or from > last,
        do: [{first, last}],
        else: Enum.filter([{first, from - 1}, {to + 1, last}], fn {a, b} -> a <= b end)
    end)
  end

  defp drawn_row(row, hidden),
    do: row - Enum.sum(for {from, to} <- hidden, from <= row, do: min(to, row) - from)

  # A change that is partly under a fold ends on the row that says so.
  defp drawn(row, rows, hidden) do
    first = drawn_row(row, hidden)
    {first, drawn_row(row + rows - 1, hidden) - first + 1}
  end

  defp hidden_changes(change_rows, folded) do
    for {{row, rows}, at} <- Enum.with_index(change_rows),
        Enum.any?(folded, fn {from, to} -> row >= from and row + rows - 1 <= to end),
        into: MapSet.new(),
        do: at
  end

  # ── One side ──

  defp collapse(%Decorations{} = side, index, runs) do
    collapsed =
      for {run, why} <- runs, {first, last} <- [lines_in(index, run)], into: %{} do
        count = last - first + 1
        {first, %{count: count, label: label(count, why)}}
      end

    %{side | collapsed: collapsed, fill: fill(side.fill, index, Enum.map(runs, &elem(&1, 0)))}
  end

  defp label(count, :unchanged), do: "… #{lines(count, "unchanged line")}"
  defp label(count, %{indent: indent, changes: 0}), do: "#{indent}… #{lines(count, "line")}"

  defp label(count, %{indent: indent, changes: changes}),
    do: "#{indent}… #{lines(count, "line")}, #{lines(changes, "change")}"

  defp lines(1, what), do: "1 #{what}"
  defp lines(count, what), do: "#{count} #{what}s"

  defp folded(%Decorations{} = side, index, folds) do
    headers =
      for %{from: from} <- folds,
          {line, line} <- [lines_in(index, {from - 1, from - 1})],
          do: line

    %{side | folded: Map.new(headers, &{&1, true})}
  end

  # Blank rows among the hidden ones are hidden with them. Where a side has nothing
  # but blank ones, one is left to face the row that stands for the other's.
  defp fill(fill, index, hidden) do
    for {line, rows} <- fill,
        last = row_of(index, line) - 1,
        span = {last - rows + 1, last},
        rows = rows - overlap(span, hidden) + Enum.count(hidden, &inside?(&1, span)),
        rows > 0,
        into: %{},
        do: {line, rows}
  end

  defp inside?({from, to}, {first, last}), do: from >= first and to <= last

  defp overlap({from, to}, hidden) do
    Enum.sum(for {first, last} <- hidden, do: max(min(to, last) - max(from, first) + 1, 0))
  end
end
