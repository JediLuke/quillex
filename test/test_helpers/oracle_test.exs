defmodule Quillex.TestHelpers.OracleTest do
  # QA B-180: spex 25 compares the editor against this oracle. When the
  # oracle's caret rules fall behind the editor's, spex 25 fails at random
  # (its keystrokes come from a seed) and gets written off as flaky, which is
  # where a real regression would hide. These pin the oracle to the rules the
  # editor has had since B-068 and the sticky column.
  use ExUnit.Case, async: true

  alias Quillex.TestHelpers.Oracle

  defp doc(actions), do: Oracle.apply_actions(Oracle.new_document(), actions)

  test "Left at column 1 goes to the end of the line above; Right at a line's end comes back" do
    two_lines = [
      {:insert, "abcdef", :at_cursor},
      {:newline, :at_cursor},
      {:insert, "x", :at_cursor}
    ]

    crossed = doc(two_lines ++ [{:move_cursor, :line_start}, {:move_cursor, :left, 1}])
    assert Oracle.cursor(crossed) == {1, 7}

    assert crossed |> Oracle.apply_actions([{:move_cursor, :right, 1}]) |> Oracle.cursor() ==
             {2, 1}

    # The divergence spex 25 reported (seed 163329): Home, Left, Up, then
    # typing lands at the end of line 1, not at its start.
    typed = Oracle.apply_actions(crossed, [{:move_cursor, :up, 1}, {:insert, "gg", :at_cursor}])
    assert Oracle.text(typed) == "abcdefgg\nx"
  end

  test "Up and Down keep the column the caret wants across a shorter line" do
    # `abcd` / `` / `abcdef`, caret at the end of the last line.
    three = [
      {:insert, "abcd", :at_cursor},
      {:newline, :at_cursor},
      {:newline, :at_cursor},
      {:insert, "abcdef", :at_cursor}
    ]

    up_up = doc(three ++ [{:move_cursor, :up, 1}, {:move_cursor, :up, 1}])
    assert Oracle.cursor(up_up) == {1, 5}

    back = Oracle.apply_actions(up_up, [{:move_cursor, :down, 1}, {:move_cursor, :down, 1}])
    assert Oracle.cursor(back) == {3, 7}

    # Any other movement sets a new wanted column.
    moved = Oracle.apply_actions(up_up, [{:move_cursor, :left, 1}])

    assert moved
           |> Oracle.apply_actions(List.duplicate({:move_cursor, :down, 1}, 2))
           |> Oracle.cursor() ==
             {3, 4}
  end
end
