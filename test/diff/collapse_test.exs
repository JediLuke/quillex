defmodule Quillex.Diff.CollapseTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Quillex.Diff.{Alignment, Collapse, Hunk}

  defp hunk(old_start, old_count, new_start, new_count),
    do: %Hunk{
      old_start: old_start,
      old_count: old_count,
      new_start: new_start,
      new_count: new_count
    }

  defp counts(side), do: Map.new(side.collapsed, fn {line, run} -> {line, run.count} end)

  defp counts_of(aligned, opened \\ []) do
    collapsed = Collapse.apply(aligned, opened)
    {counts(collapsed.left), counts(collapsed.right)}
  end

  test "three lines are left around a change, and none at the ends of the file" do
    aligned = Alignment.build([hunk(50, 1, 50, 1)], 100, 100)
    assert counts_of(aligned) == {%{1 => 46, 54 => 47}, %{1 => 46, 54 => 47}}
    assert Collapse.apply(aligned, []).left.collapsed[1].label == "… 46 unchanged lines"
  end

  test "eight unchanged lines are shown, and nine are not" do
    assert counts_of(Alignment.build([hunk(9, 1, 9, 1)], 9, 9)) == {%{}, %{}}
    assert counts_of(Alignment.build([hunk(10, 1, 10, 1)], 10, 10)) == {%{1 => 6}, %{1 => 6}}

    between = fn gap ->
      Alignment.build([hunk(1, 1, 1, 1), hunk(gap + 2, 1, gap + 2, 1)], gap + 2, gap + 2)
    end

    assert counts_of(between.(8)) == {%{}, %{}}
    assert counts_of(between.(9)) == {%{5 => 3}, %{5 => 3}}
  end

  test "with nothing changed there is nothing to hide around" do
    assert counts_of(Alignment.build([], 100, 100)) == {%{}, %{}}
  end

  test "lines after an insertion are numbered as each side numbers them" do
    aligned = Alignment.build([hunk(10, 0, 11, 5)], 40, 45)
    assert counts_of(aligned) == {%{1 => 7, 14 => 27}, %{1 => 7, 19 => 27}}
    # The blank rows that face the insertion are not touched.
    assert Collapse.apply(aligned, []).left.fill == %{11 => 5}
  end

  test "a change nobody asked to see is hidden with the lines around it" do
    ignored = hunk(20, 0, 21, 2)

    aligned =
      Alignment.build([ignored, hunk(50, 1, 52, 1)], 60, 62, MapSet.new([ignored]))

    collapsed = Collapse.apply(aligned, [])
    assert counts(collapsed.left) == %{1 => 46, 54 => 7}
    assert counts(collapsed.right) == %{1 => 48, 56 => 7}
    assert collapsed.left.fill == %{}
    assert rows(collapsed.left) == rows(collapsed.right)
  end

  test "what was opened stays open, and the lines next to it are still hidden" do
    aligned = Alignment.build([hunk(50, 1, 50, 1)], 100, 100)
    assert {:ok, {1, 46} = whole} = Collapse.open(aligned, [], :right, 20, :run)
    assert counts_of(aligned, [whole]) == {%{54 => 47}, %{54 => 47}}

    assert {:ok, {17, 23} = around} = Collapse.open(aligned, [], :left, 20, :around)
    assert counts_of(aligned, [around]) |> elem(0) == %{1 => 16, 24 => 23, 54 => 47}
    # Too few to be worth a row.
    assert {:ok, {1, 5} = near} = Collapse.open(aligned, [], :left, 2, :around)
    assert counts_of(aligned, [{1, 44}, near]) |> elem(0) == %{54 => 47}
    assert Collapse.open(aligned, [around], :left, 20, :around) == :shown
    assert Collapse.open(aligned, [], :left, 50, :run) == :shown
  end

  test "where the changes are drawn is counted in the rows that are left" do
    aligned = Alignment.build([hunk(50, 1, 50, 1), hunk(100, 0, 101, 4)], 150, 154)
    assert aligned.rows == 154
    assert aligned.change_rows == [{50, 1}, {101, 4}]
    collapsed = Collapse.apply(aligned, [])
    # 46, 44 and 47 lines became a row each.
    assert collapsed.rows == 154 - 46 - 44 - 47 + 3
    assert collapsed.change_rows == [{5, 1}, {13, 4}]
  end

  defp rows(side) do
    side.line_count + Enum.sum(Map.values(side.fill)) -
      Enum.sum(for {_line, run} <- side.collapsed, do: run.count - 1)
  end

  # {unchanged lines before it, old, new, ignored?}
  defp shapes do
    list_of(
      {integer(0..30), integer(0..6), integer(0..6), boolean()}
      |> filter(fn {_, old, new, _} -> old + new > 0 end),
      max_length: 8
    )
  end

  property "both sides have as many rows, whatever is hidden and opened" do
    check all(
            shapes <- shapes(),
            tail <- integer(0..30),
            opened <- list_of({integer(1..100), integer(0..10)}, max_length: 3)
          ) do
      {hunks, {old, new}} =
        Enum.map_reduce(shapes, {1, 1}, fn {gap, old, new, ignored?}, {left, right} ->
          {left, right} = {left + gap, right + gap}

          {{hunk(
              if(old == 0, do: left - 1, else: left),
              old,
              if(new == 0, do: right - 1, else: right),
              new
            ), ignored?}, {left + old, right + new}}
        end)

      ignored = for {hunk, true} <- hunks, into: MapSet.new(), do: hunk
      {left, right} = {old - 1 + tail, new - 1 + tail}
      aligned = Alignment.build(Enum.map(hunks, &elem(&1, 0)), left, right, ignored)
      opened = for {from, count} <- opened, do: {from, from + count}
      collapsed = Collapse.apply(aligned, opened)

      assert rows(collapsed.left) == rows(collapsed.right)
      assert rows(collapsed.left) == collapsed.rows
      assert aligned.rows == rows(aligned.left)

      for {side, _} <- [{collapsed.left, :left}, {collapsed.right, :right}],
          {first, %{count: count}} <- side.collapsed,
          line <- first..(first + count - 1) do
        assert line <= side.line_count
        refute is_map_key(side.line_bg, line)
      end

      for {from, to} <- opened, line <- from..to do
        refute Enum.any?(collapsed.left.collapsed, fn {first, %{count: count}} ->
                 line in first..(first + count - 1)
               end)
      end
    end
  end
end
