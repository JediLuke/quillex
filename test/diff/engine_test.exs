defmodule Quillex.Diff.EngineTest do
  use ExUnit.Case, async: true

  alias Quillex.Diff
  alias Quillex.Diff.{Hunk, Options}
  alias Quillex.Diff.Engine.GitNoIndex

  defp shape(hunks),
    do: Enum.map(hunks, &{&1.old_start, &1.old_count, &1.new_start, &1.new_count})

  defp diff(old, new, options \\ []) do
    {:ok, hunks} = GitNoIndex.diff(old, new, struct!(Options, options))
    shape(hunks)
  end

  describe "the engine" do
    test "identical texts have no hunks" do
      assert diff("a\nb\n", "a\nb\n") == []
      assert diff("", "") == []
    end

    test "changed, inserted, deleted" do
      assert diff("a\nb\nc\n", "a\nB\nc\n") == [{2, 1, 2, 1}]
      assert diff("a\nc\n", "a\nb\nc\n") == [{1, 0, 2, 1}]
      assert diff("a\nb\nc\n", "a\nc\n") == [{2, 1, 1, 0}]
      assert diff("", "a\nb\n") == [{0, 0, 1, 2}]
    end

    test "text that is not UTF-8, or holds NUL, is compared like any other" do
      assert diff(<<"caf", 0xE9, "\nx\n">>, <<"caf", 0xE8, "\nx\n">>) == [{1, 1, 1, 1}]
      assert diff("a\0\nb\n", "a\0\nc\n") == [{2, 1, 2, 1}]
    end

    test "line endings never count as a difference" do
      assert diff("a\nb\n", "a\r\nb\r\n") == []
      assert diff("a\nb\n", "a\r\nc\r\n") == [{2, 1, 2, 1}]
    end

    test "each whitespace rule hides more than the one before" do
      at_end = {"a b\n", "a b  \n"}
      amount = {"a b\n", "a   b\n"}
      anywhere = {"a b\n", "ab\n"}

      hidden = fn rule ->
        for {old, new} <- [at_end, amount, anywhere], do: diff(old, new, whitespace: rule) == []
      end

      assert hidden.(:all) == [false, false, false]
      assert hidden.(:eol) == [true, false, false]
      assert hidden.(:amount) == [true, true, false]
      assert hidden.(:ignore) == [true, true, true]
    end

    test "blank lines can be ignored" do
      assert diff("a\nb\n", "a\n\nb\n") == [{1, 0, 2, 1}]
      assert diff("a\nb\n", "a\n\nb\n", ignore_blank_lines: true) == []
    end

    # DIFFING.md 7.1 in miniature: patience holds on to the line that occurs
    # once, Myers to the greater number of lines that repeat.
    test "the method changes which lines are matched" do
      old = "unique\n" <> String.duplicate("end\n", 4)
      new = String.duplicate("end\n", 4) <> "unique\n"

      assert diff(old, new, algorithm: :patience) != diff(old, new, algorithm: :myers)

      for algorithm <- Options.algorithms(),
          do: assert(diff(old, new, algorithm: algorithm) != [])
    end

    test "nothing in a method's name reaches git unchecked" do
      assert_raise FunctionClauseError, fn -> diff("a", "b", algorithm: :"x --output=y") end
    end
  end

  describe "Diff.compute" do
    defp compute(left, right, options \\ []) do
      {:ok, aligned} = Diff.compute(left, right, struct!(Options, options))
      aligned
    end

    test "a file that does not exist on the left is all additions" do
      aligned = compute([""], ["one", "two", ""])
      assert aligned.left.fill == %{1 => 2}
      assert aligned.left.line_bg == %{}
      assert aligned.right.line_bg == %{1 => :added, 2 => :added}
    end

    test "a lost newline at the end of the file is one line fewer, not a changed line" do
      aligned = compute(["a", "b", ""], ["a", "b"])
      assert aligned.left.line_bg == %{3 => :removed}
      assert aligned.right.fill == %{3 => 1}
      assert aligned.right.line_bg == %{}
    end

    test "ignored blank lines still take up their rows on the other side" do
      left = ["a", "b", "c", "d"]
      right = ["a", "", "  ", "b", "c", "D"]

      assert compute(left, right).change_starts == [{2, 2}, {4, 6}]

      aligned = compute(left, right, ignore_blank_lines: true)
      assert aligned.left.fill == %{2 => 2}
      assert aligned.right.line_bg == %{6 => :changed}
      assert aligned.change_starts == [{4, 6}]
    end

    test "which blank hunks are ignored agrees with git" do
      left = ["a", "b", "", "c", "x", "d", "e"]
      right = ["a", "", "b", "c", "", "y", "d", "", "", "e"]
      text = &Enum.map_join(&1, fn line -> line <> "\n" end)

      for whitespace <- Options.whitespace_choices() do
        options = [whitespace: whitespace, ignore_blank_lines: true]

        assert shape(compute(left, right, options).hunks) ==
                 diff(text.(left), text.(right), options)
      end
    end

    test "an engine's error is passed on" do
      defmodule Failing do
        @behaviour Quillex.Diff.Engine
        def diff(_old, _new, _options), do: {:error, :broken}
      end

      assert Diff.compute([""], [""], %Options{}, Failing) == {:error, :broken}
    end

    test "a hunk is a struct with git's own numbers" do
      assert [%Hunk{old_start: 1, old_count: 1, new_start: 1, new_count: 1}] =
               compute(["a"], ["b"]).hunks
    end
  end
end
