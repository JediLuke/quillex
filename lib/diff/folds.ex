defmodule Quillex.Diff.Folds do
  @moduledoc """
  Blocks of code folded in a comparison, on both sides at once.

  What is a block is what it is in a document by itself
  (`ScenicWidgets.TextField.Folding`). Folding one hides the rows of its lines, and
  so also what faces them, or the two sides would not be level any more. Where the
  headers of a block on either side face each other the longer of the two decides.

  A fold is kept by its header: `{:left, line}`, or `{:right, line}` for one that
  faces nothing. The left side is not edited, so most need not be moved.
  """

  import Quillex.Diff.Rows

  alias Quillex.Diff.Alignment
  alias ScenicWidgets.TextField.Folding

  @type t :: MapSet.t({:left | :right, pos_integer()})
  @type texts :: {left :: [String.t()], right :: [String.t()]}

  @typedoc "Rows hidden under the header above them, and the changes among them."
  @type run :: %{
          from: pos_integer(),
          to: pos_integer(),
          indent: String.t(),
          changes: non_neg_integer()
        }

  @doc "Fold the block that `line` of a side is the header of, or unfold it."
  @spec toggle(Alignment.t(), t(), texts(), :left | :right, pos_integer()) :: t()
  def toggle(%Alignment{} = aligned, folds, texts, side, line) do
    header = header(aligned, side, line)

    cond do
      MapSet.member?(folds, header) -> MapSet.delete(folds, header)
      runs(aligned, MapSet.new([header]), texts) == [] -> folds
      true -> MapSet.put(folds, header)
    end
  end

  @doc "The blocks of this depth, of either side."
  @spec to_level(Alignment.t(), texts(), 1..5) :: t()
  def to_level(%Alignment{} = aligned, {left, right}, level) do
    {left_rows, right_rows} = indexes(aligned)

    of_right =
      for line <- Folding.fold_to_level(right, level),
          into: MapSet.new(),
          do: header(left_rows, right_rows, :right, line)

    for line <- Folding.fold_to_level(left, level), into: of_right, do: {:left, line}
  end

  @doc "The rows that are hidden, in order. No two have a row in common."
  @spec runs(Alignment.t(), t(), texts()) :: [run()]
  def runs(%Alignment{} = aligned, folds, {left, right}) do
    if MapSet.size(folds) == 0 do
      []
    else
      {left_rows, right_rows} = indexes(aligned)
      headers = for {side, line} <- folds, do: row_of(pick(side, left_rows, right_rows), line)

      (bodies(left, left_rows, headers) ++ bodies(right, right_rows, headers))
      |> Enum.sort()
      |> Enum.reduce([], &merge/2)
      |> Enum.reverse()
      |> Enum.map(fn {from, to, indent} ->
        %{
          from: from,
          to: to,
          indent: indent <> "  ",
          changes:
            Enum.count(aligned.change_rows, fn {row, n} -> row <= to and row + n > from end)
        }
      end)
    end
  end

  @doc """
  The folds without those that hide `line` of a side: the `:run` it is in, whose own
  folded blocks stay so, or all there are `:around` it. `:shown` if none does.
  """
  @spec open(Alignment.t(), t(), texts(), :left | :right, pos_integer(), :run | :around) ::
          {:ok, t()} | :shown
  def open(%Alignment{} = aligned, folds, texts, side, line, how) do
    {left_rows, right_rows} = indexes(aligned)
    row = row_of(pick(side, left_rows, right_rows), line)

    case Enum.find(runs(aligned, folds, texts), &(row >= &1.from and row <= &1.to)) do
      nil ->
        :shown

      %{from: from} ->
        opened =
          MapSet.reject(folds, fn {side, line} ->
            row_of(pick(side, left_rows, right_rows), line) == from - 1
          end)

        with :around <- how,
             {:ok, opened} <- open(aligned, opened, texts, side, line, :around),
             do: {:ok, opened},
             else: (_shown_or_run -> {:ok, opened})
    end
  end

  @doc """
  Where a caret on a hidden line goes: the end of the header, or of the last line
  before it on that side. nil if the line is shown, or there is no such line.
  """
  @spec way_out(Alignment.t(), [run()], texts(), :left | :right, pos_integer()) ::
          {pos_integer(), pos_integer()} | nil
  def way_out(%Alignment{} = aligned, runs, {left, right}, side, line) do
    {left_rows, right_rows} = indexes(aligned)
    index = pick(side, left_rows, right_rows)
    row = row_of(index, line)

    with %{from: from} <- Enum.find(runs, &(row >= &1.from and row <= &1.to)),
         {_first, last} <- lines_in(index, {1, from - 1}) do
      {last, String.length(Enum.at(pick(side, left, right), last - 1)) + 1}
    end
  end

  @doc "The folds after an edit of the right side."
  @spec shift(t(), [String.t()], [String.t()]) :: t()
  def shift(folds, before, now) do
    lines = for {:right, line} <- folds, into: MapSet.new(), do: line

    # Most often there are none, and the documents need not be read.
    if MapSet.size(lines) == 0,
      do: folds,
      else:
        for(
          line <- Folding.shift_after_edit(lines, before, now),
          into: of_left(folds),
          do: {:right, line}
        )
  end

  @doc "The folds that are left when another document is on the right."
  @spec of_left(t()) :: t()
  def of_left(folds), do: MapSet.filter(folds, &match?({:left, _line}, &1))

  defp header(aligned, side, line) do
    {left_rows, right_rows} = indexes(aligned)
    header(left_rows, right_rows, side, line)
  end

  defp header(_left_rows, _right_rows, :left, line), do: {:left, line}

  defp header(left_rows, right_rows, :right, line) do
    row = row_of(right_rows, line)

    case lines_in(left_rows, {row, row}) do
      {left, left} -> {:left, left}
      nil -> {:right, line}
    end
  end

  # What a side hides under headers on these rows, as `{from, to, indent}`: the
  # outermost blocks alone, for those hide the others.
  defp bodies(lines, index, rows) do
    headers =
      for row <- rows, {line, line} <- [lines_in(index, {row, row})], into: MapSet.new(), do: line

    for {line, text, count} when count > 0 <- Folding.projection(lines, headers),
        do: {row_of(index, line) + 1, row_of(index, line + count), indent(text)}
  end

  defp indent(text), do: hd(Regex.run(~r/^[\t ]*/, text))

  # In order of their first rows, the last one first. A header under another block
  # is hidden, and what is under it goes with that.
  defp merge({from, to, _indent}, [{first, last, indent} | runs]) when from - 1 <= last,
    do: [{first, max(to, last), indent} | runs]

  defp merge(run, runs), do: [run | runs]

  defp indexes(aligned), do: {index(aligned.left), index(aligned.right)}

  defp pick(:left, left, _right), do: left
  defp pick(:right, _left, right), do: right
end
