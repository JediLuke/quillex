defmodule Quillex.Diff.Alignment do
  @moduledoc """
  Hunks turned into two columns whose rows are level.

  In a hunk the first `min(old, new)` lines of each side are `:changed` and
  face each other; what one side has over is `:removed` or `:added`, and the
  other side is given that many blank rows. Both sides therefore always have
  the same number of rows, which is what lets them scroll as one.
  """

  alias Quillex.Diff.{Decorations, Hunk}

  @enforce_keys [:hunks, :left, :right, :change_starts, :rows, :change_rows]
  defstruct [
    :hunks,
    :left,
    :right,
    :change_starts,
    :rows,
    :change_rows,
    hidden_changes: MapSet.new()
  ]

  @type t :: %__MODULE__{
          hunks: [Hunk.t()],
          left: Decorations.t(),
          right: Decorations.t(),
          change_starts: [{pos_integer(), pos_integer()}],
          rows: non_neg_integer(),
          change_rows: [{row :: pos_integer(), rows :: pos_integer()}],
          hidden_changes: MapSet.t(non_neg_integer())
        }

  @doc """
  Align a document of `left_count` lines with one of `right_count`.

  `hunks` must be in order and account for every difference in length, or this
  raises. Differences the user asked not to see still have to be levelled, so
  they are passed as `ignored`: they get blank rows and nothing else, and are
  not among the result's `hunks`.

  A hunk of no lines on either side is a place where there is something that
  neither has (`Quillex.Diff.Staged`): it is given a blank row on both.

  `change_starts` has a line that exists on both sides for each hunk, and
  `change_rows` the rows it takes up, of the `rows` there are on either side.
  `hidden_changes` are those, counted from 0, that a fold hides all of
  (`Quillex.Diff.Collapse`): none yet.
  """
  @spec build([Hunk.t()], non_neg_integer(), non_neg_integer(), MapSet.t(Hunk.t())) :: t()
  def build(hunks, left_count, right_count, ignored \\ MapSet.new()) do
    check_lengths!(hunks, left_count, right_count)
    shown = Enum.reject(hunks, &(&1 in ignored))
    left = %Decorations{line_count: left_count}
    right = %Decorations{line_count: right_count}

    {left, right} =
      hunks
      |> Enum.reduce({left, right}, &level/2)
      |> then(&Enum.reduce(shown, &1, fn h, acc -> mark(h, acc) end))

    {rows, levelled} = Enum.map_reduce(hunks, 0, &place/2)

    %__MODULE__{
      hunks: shown,
      rows: left_count + levelled,
      change_rows: for({hunk, place} <- Enum.zip(hunks, rows), hunk not in ignored, do: place),
      left: left,
      right: right,
      change_starts:
        Enum.map(
          shown,
          &{existing(Hunk.first_old(&1), left_count), existing(Hunk.first_new(&1), right_count)}
        )
    }
  end

  @doc """
  As `build/4`, of a document that has no other version: it faces an empty one,
  whose one empty line is level with this one's last.
  """
  @spec with_nothing([Hunk.t()], pos_integer(), MapSet.t(Hunk.t())) :: t()
  def with_nothing(hunks, right_count, ignored) do
    shown = Enum.reject(hunks, &(&1 in ignored))
    {places, blank} = Enum.map_reduce(hunks, 0, &place_alone/2)
    rows = right_count + blank
    empty = %Decorations{line_count: 1}
    right = %Decorations{line_count: right_count}

    right =
      Enum.reduce(hunks, right, fn hunk, acc ->
        Decorations.fill(acc, Hunk.first_new(hunk), blank_rows(hunk))
      end)

    %__MODULE__{
      hunks: shown,
      rows: rows,
      change_rows: for({hunk, place} <- Enum.zip(hunks, places), hunk not in ignored, do: place),
      left: Decorations.fill(empty, 1, rows - 1),
      right:
        Enum.reduce(shown, right, &Decorations.mark(&2, Hunk.first_new(&1), &1.new_count, :added)),
      change_starts: Enum.map(shown, &{1, existing(Hunk.first_new(&1), right_count)})
    }
  end

  defp place_alone(%Hunk{new_count: new} = hunk, blank),
    do: {{Hunk.first_new(hunk) + blank, max(new, 1)}, blank + blank_rows(hunk)}

  defp blank_rows(%Hunk{old_count: 0, new_count: 0}), do: 1
  defp blank_rows(_hunk), do: 0

  defp level(%Hunk{old_count: old, new_count: new} = hunk, {left, right}) do
    both = blank_rows(hunk)

    {
      Decorations.fill(left, Hunk.first_old(hunk) + old, max(new - old, both)),
      Decorations.fill(right, Hunk.first_new(hunk) + new, max(old - new, both))
    }
  end

  @doc """
  Where the changes are in the whole of the file, as `ScenicWidgets.OverviewStrip`
  takes it. The `value` of each is the new side's line to go to.
  """
  @spec overview(t()) :: %{rows: non_neg_integer(), marks: [map()]}
  def overview(%__MODULE__{} = aligned) do
    marks =
      [aligned.hunks, aligned.change_rows, aligned.change_starts]
      |> Enum.zip_with(fn [hunk, {row, rows}, {_old, line}] ->
        %{row: row, rows: rows, kind: Hunk.kind(hunk), value: line}
      end)

    %{rows: aligned.rows, marks: marks}
  end

  # Where a hunk is, below `blank` rows that the left side was given before it.
  defp place(%Hunk{old_count: old, new_count: new} = hunk, blank),
    do:
      {{Hunk.first_old(hunk) + blank, max(max(old, new), 1)},
       blank + max(new - old, blank_rows(hunk))}

  defp mark(%Hunk{old_count: old, new_count: new} = hunk, {left, right}) do
    paired = min(old, new)
    {first_old, first_new} = {Hunk.first_old(hunk), Hunk.first_new(hunk)}

    {
      left
      |> Decorations.mark(first_old, paired, :changed)
      |> Decorations.mark(first_old + paired, old - paired, :removed),
      right
      |> Decorations.mark(first_new, paired, :changed)
      |> Decorations.mark(first_new + paired, new - paired, :added)
    }
  end

  # The lines between hunks are the same on both sides, so there must be as
  # many of them. If there are not, no blank rows could level the panes.
  defp check_lengths!(hunks, left_count, right_count) do
    {left, right} =
      Enum.reduce(hunks, {1, 1}, fn hunk, {left, right} ->
        gap = Hunk.first_old(hunk) - left

        if gap < 0 or gap != Hunk.first_new(hunk) - right,
          do: raise(ArgumentError, "hunk out of step with the ones before it: #{inspect(hunk)}")

        {Hunk.first_old(hunk) + hunk.old_count, Hunk.first_new(hunk) + hunk.new_count}
      end)

    if left_count - left != right_count - right or left > left_count + 1,
      do: raise(ArgumentError, "hunks do not fit #{left_count} and #{right_count} lines")
  end

  # A change after the last line is reached from the last line.
  defp existing(line, count), do: line |> min(count) |> max(1)
end
