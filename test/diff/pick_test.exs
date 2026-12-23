defmodule Quillex.Diff.PickTest do
  use ExUnit.Case, async: true

  alias Quillex.Diff.{Hunk, Pick}

  defp hunk({a, b}, {c, d}), do: %Hunk{old_start: a, old_count: b, new_start: c, new_count: d}

  # Lines 2-3 became 2-5; line 8 is gone; one was added at the end.
  setup do
    {:ok, hunks: [hunk({2, 2}, {2, 4}), hunk({8, 1}, {9, 0}), hunk({9, 0}, {11, 1})]}
  end

  test "the change a line is in, on either side", %{hunks: [first, second, third] = hunks} do
    assert Pick.at(hunks, :right, 1, 11) == nil
    assert Pick.at(hunks, :right, 5, 11) == first
    assert Pick.at(hunks, :right, 6, 11) == nil
    assert Pick.at(hunks, :right, 10, 11) == second
    assert Pick.at(hunks, :right, 9, 11) == second
    assert Pick.at(hunks, :right, 11, 11) == third
    assert Pick.at(hunks, :left, 3, 9) == first
    assert Pick.at(hunks, :left, 8, 9) == second
    # The end of the left is where the added line would be.
    assert Pick.at(hunks, :left, 9, 9) == third
  end

  test "lines of the right side", %{hunks: [first, second, third] = hunks} do
    assert Pick.within(hunks, :right, 1, 11) == [first, second, third]
    assert Pick.within(hunks, :right, 6, 9) == []
    assert Pick.within(hunks, :right, 9, 10) == [second]
    assert Pick.within(hunks, :right, 3, 3) == [hunk({3, 1}, {3, 1})]
    assert Pick.within(hunks, :right, 3, 5) == [hunk({3, 1}, {3, 3})]
    # Lines that face nothing: added after the ones that do.
    assert Pick.within(hunks, :right, 4, 4) == [hunk({3, 0}, {4, 1})]
  end

  test "lines of the left side", %{hunks: [first, second, _third] = hunks} do
    assert Pick.within(hunks, :left, 2, 3) == [first]
    assert Pick.within(hunks, :left, 3, 3) == [hunk({3, 1}, {3, 1})]
    assert Pick.within(hunks, :left, 7, 8) == [second]
    longer = [hunk({2, 3}, {2, 1})]
    assert Pick.within(longer, :left, 3, 3) == [hunk({3, 1}, {2, 0})]
    assert Pick.within(longer, :left, 4, 4) == [hunk({4, 1}, {2, 0})]
  end
end
