defmodule Quillex.Diff.AlignmentTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Quillex.Diff.{Alignment, Decorations, Hunk}

  defp hunk(old_start, old_count, new_start, new_count),
    do: %Hunk{
      old_start: old_start,
      old_count: old_count,
      new_start: new_start,
      new_count: new_count
    }

  test "no hunks, no decorations" do
    aligned = Alignment.build([], 3, 3)
    assert aligned.left == %Decorations{line_count: 3}
    assert aligned.right == %Decorations{line_count: 3}
    assert aligned.change_starts == []
  end

  test "a replacement of equal length needs no filler" do
    aligned = Alignment.build([hunk(2, 2, 2, 2)], 4, 4)
    assert aligned.left.line_bg == %{2 => :changed, 3 => :changed}
    assert aligned.left.marks == %{2 => "~", 3 => "~"}
    assert aligned.right == aligned.left
    assert aligned.left.fill == %{}
    assert aligned.change_starts == [{2, 2}]
  end

  test "extra old lines are removed, and faced by filler after the changed ones" do
    aligned = Alignment.build([hunk(2, 3, 2, 1)], 5, 3)
    assert aligned.left.line_bg == %{2 => :changed, 3 => :removed, 4 => :removed}
    assert aligned.left.marks == %{2 => "~", 3 => "−", 4 => "−"}
    assert aligned.left.fill == %{}
    assert aligned.right.line_bg == %{2 => :changed}
    assert aligned.right.fill == %{3 => 2}
  end

  test "extra new lines are added, and faced by filler" do
    aligned = Alignment.build([hunk(2, 1, 2, 3)], 3, 5)
    assert aligned.left.fill == %{3 => 2}
    assert aligned.right.line_bg == %{2 => :changed, 3 => :added, 4 => :added}
    assert aligned.right.marks == %{2 => "~", 3 => "+", 4 => "+"}
  end

  test "a pure insertion puts filler before the line that follows it" do
    aligned = Alignment.build([hunk(2, 0, 3, 2)], 4, 6)
    assert aligned.left.fill == %{3 => 2}
    assert aligned.left.line_bg == %{}
    assert aligned.right.line_bg == %{3 => :added, 4 => :added}
    assert aligned.change_starts == [{3, 3}]
  end

  test "at the very top, and after the last line" do
    top = Alignment.build([hunk(0, 0, 1, 1)], 2, 3)
    assert top.left.fill == %{1 => 1}

    bottom = Alignment.build([hunk(2, 2, 1, 0)], 3, 1)
    assert bottom.right.fill == %{2 => 2}
    assert bottom.right.line_count == 1
    # There is no line 2 on the right to go to.
    assert bottom.change_starts == [{2, 1}]
  end

  test "an ignored hunk is levelled but neither marked nor counted" do
    ignored = hunk(1, 0, 2, 1)
    aligned = Alignment.build([ignored, hunk(3, 1, 4, 1)], 3, 4, MapSet.new([ignored]))

    assert aligned.left.fill == %{2 => 1}
    assert aligned.right.line_bg == %{4 => :changed}
    assert aligned.change_starts == [{3, 4}]
    assert length(aligned.hunks) == 1
  end

  test "the overview has each change where it is drawn, by its kind" do
    aligned = Alignment.build([hunk(2, 1, 2, 1), hunk(3, 0, 4, 2), hunk(5, 2, 6, 0)], 8, 8)

    assert Alignment.overview(aligned) == %{
             rows: 10,
             marks: [
               %{row: 2, rows: 1, kind: :changed, value: 2},
               %{row: 4, rows: 2, kind: :added, value: 4},
               %{row: 7, rows: 2, kind: :removed, value: 7}
             ]
           }
  end

  test "hunks that do not account for the lengths are refused" do
    assert_raise ArgumentError, fn -> Alignment.build([], 3, 4) end
    assert_raise ArgumentError, fn -> Alignment.build([hunk(2, 1, 3, 1)], 5, 5) end
    assert_raise ArgumentError, fn -> Alignment.build([hunk(9, 1, 9, 1)], 5, 5) end
  end

  property "both sides have the same rows, and unchanged lines face each other" do
    check all(
            segments <- list_of({integer(0..5), integer(0..6), integer(0..6)}, max_length: 25),
            tail <- integer(0..5)
          ) do
      segments = Enum.reject(segments, fn {_gap, old, new} -> old + new == 0 end)
      {hunks, same, {left, right}} = document(segments, tail)
      aligned = Alignment.build(hunks, left, right)

      assert rows(aligned.left) == rows(aligned.right)

      for {old_line, new_line} <- same do
        assert row_of(aligned.left, old_line) == row_of(aligned.right, new_line)
        refute Map.has_key?(aligned.left.line_bg, old_line)
        refute Map.has_key?(aligned.right.line_bg, new_line)
      end

      changed = Enum.sum_by(segments, fn {_, old, _} -> old end)
      assert map_size(aligned.left.line_bg) == changed
    end
  end

  # {unchanged lines before it, old lines, new lines} per hunk, in git's numbering.
  defp document(segments, tail) do
    {hunks, same, {old, new}} =
      Enum.reduce(segments, {[], [], {0, 0}}, fn {gap, m, n}, {hunks, same, {old, new}} ->
        same = pairs(old, new, gap) ++ same
        {old, new} = {old + gap, new + gap}
        hunk = hunk(if(m == 0, do: old, else: old + 1), m, if(n == 0, do: new, else: new + 1), n)
        {[hunk | hunks], same, {old + m, new + n}}
      end)

    {Enum.reverse(hunks), pairs(old, new, tail) ++ same, {old + tail, new + tail}}
  end

  defp pairs(old, new, count), do: for(i <- 1..count//1, do: {old + i, new + i})

  defp rows(side), do: side.line_count + Enum.sum(Map.values(side.fill))

  defp row_of(side, line) do
    line + Enum.sum(for {before, count} <- side.fill, before <= line, do: count)
  end
end
