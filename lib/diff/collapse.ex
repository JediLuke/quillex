defmodule Quillex.Diff.Collapse do
  @moduledoc """
  The unchanged parts of an alignment, each reduced to one row.

  A run of more than eight unchanged rows is hidden but for three beside each
  change. The same rows are hidden on both sides, so the two stay level. Lines
  that differ in a way the user asked not to see count as unchanged, and then a
  run may be more lines on one side than on the other.

  What the user has opened is given as `{from, to}` ranges of LEFT lines: those
  keep their numbers while the right side is edited.
  """

  alias Quillex.Diff.{Alignment, Decorations}

  @context 3
  @shown_whole 8
  # As few as a run of nine between two changes hides.
  @worth_a_row 3

  @type opened :: {pos_integer(), pos_integer()}

  @doc "The alignment with what may be hidden collapsed, on both sides."
  @spec apply(Alignment.t(), [opened()]) :: Alignment.t()
  def apply(%Alignment{} = aligned, opened) do
    {left, right} = {index(aligned.left), index(aligned.right)}

    case hidden(aligned, opened, left, right) do
      [] ->
        aligned

      hidden ->
        %{
          aligned
          | left: collapse(aligned.left, left, hidden),
            right: collapse(aligned.right, right, hidden),
            rows: drawn_row(aligned.rows, hidden),
            change_rows:
              for({row, rows} <- aligned.change_rows, do: {drawn_row(row, hidden), rows})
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

    case Enum.find(hidden(aligned, opened, left, right), &within?(row, &1)) do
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

  defp hidden(%Alignment{change_rows: []}, _opened, _left, _right), do: []

  defp hidden(aligned, opened, left, right) do
    opened = for {from, to} <- opened, do: {row_of(left, from), row_of(left, to)}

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
    do: row - Enum.sum(for {from, to} <- hidden, to <= row, do: to - from)

  # ── One side ──

  defp collapse(%Decorations{} = side, index, hidden) do
    collapsed =
      Map.new(hidden, fn run ->
        {first, last} = lines_in(index, run)
        count = last - first + 1
        {first, %{count: count, label: label(count)}}
      end)

    %{side | collapsed: collapsed, fill: fill(side.fill, index, hidden)}
  end

  defp label(1), do: "… 1 unchanged line"
  defp label(count), do: "… #{count} unchanged lines"

  # Blank rows among the hidden ones are hidden with them.
  defp fill(fill, index, hidden) do
    for {line, rows} <- fill,
        last = row_of(index, line) - 1,
        rows = rows - overlap({last - rows + 1, last}, hidden),
        rows > 0,
        into: %{},
        do: {line, rows}
  end

  defp overlap({from, to}, hidden) do
    Enum.sum(for {first, last} <- hidden, do: max(min(to, last) - max(from, first) + 1, 0))
  end

  # ── Rows and lines ──
  #
  # A side's lines in stretches that no blank row interrupts, as a tuple of
  # `{first_line, its_row, last_line}` in order, to be searched by halving.

  defp index(%Decorations{fill: fill, line_count: line_count}) do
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

  defp row_of(index, line) do
    {first, row, _last} = stretch(index, 0, line)
    row + line - first
  end

  # The first and last of the lines on these rows, or nil when all are blank.
  defp lines_in(index, {from, to}) do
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
