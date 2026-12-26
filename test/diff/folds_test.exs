defmodule Quillex.Diff.FoldsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Quillex.Diff
  alias Quillex.Diff.{Alignment, Collapse, Folds, Hunk}
  alias Quillex.Diff.Options

  @old [
    "defmodule A do",
    "  def one do",
    "    1",
    "  end",
    "",
    "  def gone do",
    "    :gone",
    "  end",
    "",
    "  def two do",
    "    2",
    "  end",
    "end"
  ]

  # `one` is longer, `gone` has gone, and there is another at the end.
  @new [
    "defmodule A do",
    "  def one do",
    "    1",
    "    more",
    "    and_more",
    "  end",
    "",
    "  def two do",
    "    2",
    "  end",
    "",
    "  def new do",
    "    if true do",
    "      :new",
    "    end",
    "  end",
    "end"
  ]

  @texts {@old, @new}

  defp aligned do
    hunks = [
      %Hunk{old_start: 3, old_count: 0, new_start: 4, new_count: 2},
      %Hunk{old_start: 6, old_count: 4, new_start: 7, new_count: 0},
      %Hunk{old_start: 12, old_count: 0, new_start: 11, new_count: 6}
    ]

    Alignment.build(hunks, length(@old), length(@new))
  end

  defp folded(folds, opened \\ :everything),
    do: Collapse.apply(aligned(), opened, Folds.runs(aligned(), folds, @texts))

  defp toggle(folds \\ MapSet.new(), side, line),
    do: Folds.toggle(aligned(), folds, @texts, side, line)

  defp hidden(side), do: Map.new(side.collapsed, fn {at, run} -> {at, run.count} end)

  defp rows(side) do
    side.line_count + Enum.sum(Map.values(side.fill)) -
      Enum.sum(for {_line, run} <- side.collapsed, do: run.count - 1)
  end

  test "a block is folded on both sides, from either, by the longer of the two" do
    for {side, line} <- [left: 2, right: 2] do
      folds = toggle(side, line)
      assert folds == MapSet.new(left: 2)
      drawn = folded(folds)
      assert hidden(drawn.left) == %{3 => 1}
      assert hidden(drawn.right) == %{3 => 3}
      assert drawn.left.folded == %{2 => true}
      assert drawn.right.folded == %{2 => true}
      assert drawn.right.collapsed[3].label == "    … 3 lines, 1 change"
      assert drawn.left.collapsed[3].label == "    … 1 line, 1 change"
      assert rows(drawn.left) == rows(drawn.right)
      assert rows(drawn.left) == drawn.rows
      assert toggle(folds, side, line) == MapSet.new()
    end
  end

  test "a block that one side does not have leaves a blank row on the other" do
    folds = toggle(:right, 12)
    assert folds == MapSet.new(right: 12)
    drawn = folded(folds)
    assert hidden(drawn.right) == %{13 => 3}
    assert hidden(drawn.left) == %{}
    assert rows(drawn.left) == rows(drawn.right)
    assert rows(drawn.left) == rows(aligned().left) - 2
    assert drawn.left.folded == %{}

    drawn = folded(toggle(:left, 6))
    assert hidden(drawn.left) == %{7 => 1}
    assert rows(drawn.left) == rows(drawn.right)
  end

  test "a line that begins no block folds nothing" do
    assert toggle(:right, 3) == MapSet.new()
    assert toggle(:left, 13) == MapSet.new()
  end

  test "a level is that of both sides, and a change in a fold is not to be acted on" do
    folds = Folds.to_level(aligned(), @texts, 2)
    assert folds == MapSet.new(left: 2, left: 6, left: 10, right: 12)
    drawn = folded(folds)
    assert hidden(drawn.right) == %{3 => 3, 9 => 1, 13 => 3}
    assert rows(drawn.left) == rows(drawn.right)
    # All of the first is hidden; the others are in sight in part.
    assert drawn.hidden_changes == MapSet.new([0])

    all = folded(Folds.to_level(aligned(), @texts, 1))
    assert hidden(all.right) == %{2 => 15}
    assert hidden(all.left) == %{2 => 11}
    assert all.rows == 3
    assert MapSet.size(all.hidden_changes) == length(aligned().change_rows)
    assert Enum.all?(all.change_rows, &(&1 == {2, 1}))
  end

  test "opening: the one that is clicked, or all that hide a line" do
    folds = MapSet.new(left: 1, right: 12, left: 2)
    folds = toggle(folds, :right, 13)
    aligned = aligned()
    assert {:ok, opened} = Folds.open(aligned, folds, @texts, :right, 14, :run)
    assert opened == MapSet.new(right: 12, right: 13, left: 2)
    assert {:ok, opened} = Folds.open(aligned, folds, @texts, :right, 14, :around)
    assert opened == MapSet.new(left: 2)
    assert Folds.open(aligned, opened, @texts, :right, 14, :around) == :shown
    assert Folds.open(aligned, folds, @texts, :right, 1, :around) == :shown
  end

  test "a caret inside goes to the end of the header, or before it where there is none" do
    runs = Folds.runs(aligned(), toggle(:right, 12), @texts)
    assert Folds.way_out(aligned(), runs, @texts, :right, 14) == {12, 13}
    assert Folds.way_out(aligned(), runs, @texts, :right, 12) == nil
  end

  test "folds follow the right side's edits; the left side is not edited" do
    folds = MapSet.new(left: 2, right: 12)
    now = ["# first" | @new]
    assert Folds.shift(folds, @new, now) == MapSet.new(left: 2, right: 13)
    assert Folds.of_left(folds) == MapSet.new(left: 2)
  end

  test "a folded header is shown among collapsed lines" do
    old = Enum.map(1..20, &"line #{&1}") ++ ["head", "  a", "  b", "tail"] ++ ["x"]
    new = List.replace_at(old, -1, "y")
    {:ok, aligned} = Diff.compute(old, new, %Options{})
    folds = Folds.toggle(aligned, MapSet.new(), {old, new}, :right, 21)
    drawn = Collapse.apply(aligned, [], Folds.runs(aligned, folds, {old, new}))
    assert hidden(drawn.right) == %{1 => 20, 22 => 2}
    assert drawn.right.folded == %{21 => true}
    assert drawn.rows == 5
  end

  defp code do
    list_of(
      tuple({integer(0..3), member_of(["a", "b", "c", ""])}),
      min_length: 1,
      max_length: 30
    )
    |> map(&Enum.map(&1, fn {depth, word} -> String.duplicate("  ", depth) <> word end))
  end

  property "both sides have as many rows, whatever is folded, and headers are in sight" do
    check all(
            old <- code(),
            new <- code(),
            picks <- list_of({member_of([:left, :right]), integer(1..30)}, max_length: 6),
            opened <- member_of([:everything, []])
          ) do
      {:ok, %Alignment{} = aligned} = Diff.compute(old, new, %Options{})
      texts = {old, new}

      folds =
        for {side, line} <- picks,
            line <= length(if(side == :left, do: old, else: new)),
            reduce: MapSet.new(),
            do: (acc -> Folds.toggle(aligned, acc, texts, side, line))

      drawn = Collapse.apply(aligned, opened, Folds.runs(aligned, folds, texts))
      assert rows(drawn.left) == rows(drawn.right)
      assert rows(drawn.left) == drawn.rows
      for {row, rows} <- drawn.change_rows, do: assert(rows > 0 and row + rows - 1 <= drawn.rows)

      for side <- [drawn.left, drawn.right],
          {header, true} <- side.folded,
          {first, %{count: count}} <- side.collapsed,
          do: refute(header in first..(first + count - 1))
    end
  end
end
