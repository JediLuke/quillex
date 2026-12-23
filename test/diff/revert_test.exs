defmodule Quillex.Diff.RevertTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Quillex.Buffer.Process.Reducer
  alias Quillex.Diff
  alias Quillex.Diff.{Hunk, Revert}
  alias Quillex.Structs.BufState
  alias Quillex.Structs.BufState.Cursor

  defp hunks(left, right) do
    {:ok, aligned} = Diff.compute(left, right, %Diff.Options{})
    aligned.hunks
  end

  defp buf(lines),
    do: %BufState{data: lines, clean_data: lines, cursor: Cursor.new(1, 1), undo_max_size: 100}

  defp revert(left, right, line) do
    case Revert.action(hunks(left, right), left, right, line) do
      {:ok, action} -> Reducer.process(buf(right), action).data
      :no_change -> :no_change
    end
  end

  test "the change is the one the line is in" do
    left = ~w(a b c d e f)
    right = ~w(a B B2 c d E f)
    assert revert(left, right, 2) == ~w(a b c d E f)
    assert revert(left, right, 3) == ~w(a b c d E f)
    assert revert(left, right, 6) == ~w(a B B2 c d e f)
    for line <- [1, 4, 5, 7], do: assert(revert(left, right, line) == :no_change)
  end

  test "removed lines are put back from the line after them, or the one before" do
    left = ~w(a b c d e)
    assert revert(left, ~w(a d e), 2) == left
    assert revert(left, ~w(a d e), 1) == left
    assert revert(left, ~w(a d e), 3) == :no_change
    assert revert(left, ~w(c d e), 1) == left
    assert revert(left, ~w(a b c), 3) == left
  end

  test "a line that is itself changed is that change, whatever was removed beside it" do
    hunks = [
      %Hunk{old_start: 2, old_count: 1, new_start: 1, new_count: 0},
      %Hunk{old_start: 4, old_count: 1, new_start: 3, new_count: 1}
    ]

    assert {:ok, {:replace_lines, 3, ["D"], ["d"], 3}} =
             Revert.action(hunks, ~w(a b c d), ~w(a c D), 3)

    assert {:ok, {:replace_lines, 2, [], ["b"], 3}} =
             Revert.action(hunks, ~w(a b c d), ~w(a c D), 2)
  end

  test "it is one step, which undo takes back, with the caret at what was put back" do
    left = ~w(a b c)
    right = ~w(a X Y c)
    {:ok, action} = Revert.action(hunks(left, right), left, right, 3)
    edited = Reducer.process(buf(right), action)
    assert edited.data == left
    assert {edited.cursor.line, edited.cursor.col} == {2, 1}
    assert edited.selection == nil
    assert Reducer.process(edited, :undo).data == right
  end

  test "a text that has changed since it was compared is left alone" do
    action = {:replace_lines, 2, ["X"], ["b"], 3}

    for lines <- [~w(a Z c), ~w(a X c d), ~w(a)], buf = buf(lines) do
      assert Reducer.process(buf, action) == buf
    end
  end

  property "every change reverted, from the last to the first, is the base" do
    lines = list_of(member_of(~w(a b c d)), min_length: 1, max_length: 12)

    check all(left <- lines, right <- lines) do
      hunks = hunks(left, right)

      reverted =
        hunks
        |> Enum.reverse()
        |> Enum.reduce(right, fn hunk, text ->
          # Those before it are where they were: only what follows has moved.
          line = min(Hunk.first_new(hunk), length(text))
          {:ok, action} = Revert.action([hunk], left, text, line)
          Reducer.process(buf(text), action).data
        end)

      assert reverted == left
    end
  end
end
