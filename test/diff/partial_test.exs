defmodule Quillex.Diff.PartialTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Quillex.Diff
  alias Quillex.Diff.{Hunk, Options, Partial}
  alias Quillex.Files.TextFile

  defp hunk({old_start, old_count}, {new_start, new_count}),
    do: %Hunk{
      old_start: old_start,
      old_count: old_count,
      new_start: new_start,
      new_count: new_count
    }

  defp hunks(old, new) do
    {left, _} = TextFile.split(old)
    {right, _} = TextFile.split(new)
    {:ok, aligned} = Diff.compute(left, right, %Options{intraline: false})
    aligned.hunks
  end

  test "one change of several" do
    old = "a\nb\nc\nd\n"
    new = "a\nB\nc\nD\n"
    assert [first, second] = hunks(old, new)
    assert Partial.take(old, new, [first], :old) == {:ok, "a\nB\nc\nd\n"}
    assert Partial.take(new, old, [second], :new) == {:ok, "a\nB\nc\nd\n"}
  end

  test "half of a replaced block keeps its place" do
    old = "1\na\nb\nc\n9\n"
    new = "1\nA\nB\nC\nmore\n9\n"
    # The middle line, both ways about.
    assert Partial.take(old, new, [hunk({3, 1}, {3, 1})], :old) == {:ok, "1\na\nB\nc\n9\n"}

    assert Partial.take(new, old, [hunk({3, 1}, {3, 1})], :new) ==
             {:ok, "1\nA\nb\nC\nmore\n9\n"}

    # What is added and faces nothing.
    assert Partial.take(old, new, [hunk({4, 0}, {5, 1})], :old) ==
             {:ok, "1\na\nb\nc\nmore\n9\n"}
  end

  # The table of GIT_MECHANICS.md, A.3: what the index holds afterwards.
  test "the last line, with a newline and without" do
    for {old, new, picked, result} <- [
          {"a\nb", "a\nb\nc\n", hunk({2, 0}, {3, 1}), "a\nb\nc\n"},
          {"a\nb", "a\nb\nc\n", hunk({2, 1}, {2, 1}), "a\nb\n"},
          {"x\ny", "x\nY\nz", hunk({2, 0}, {2, 1}), "x\ny\nY\n"},
          {"x\ny", "x\nY\nz", hunk({2, 0}, {3, 1}), "x\ny\nz"},
          {"x\ny", "x\nY\nz", hunk({2, 1}, {1, 0}), "x\n"},
          {"x\ny", "x\nY\nz", hunk({2, 1}, {2, 2}), "x\nY\nz"},
          {"a\nb\nc", "a\nB\nc", hunk({2, 1}, {2, 1}), "a\nB\nc"},
          {"a\nb\n", "a\nb\nc", hunk({3, 1}, {3, 1}), "a\nb\nc"},
          {"a\nb\n", "a\nb", hunk({3, 1}, {2, 0}), "a\nb"},
          {"p\nq\nr", "P\nq\nr\ns", hunk({1, 1}, {1, 1}), "P\nq\nr"}
        ] do
      assert {old, new, Partial.take(old, new, [picked], :old)} == {old, new, {:ok, result}}
    end

    # Taken back out of the new side.
    head = "x\nY\nz"
    index = "x\nY\nz\nlast"

    assert Partial.take(index, head, [hunk({3, 1}, {2, 0})], :new) ==
             {:ok, "x\nY\nz\nz\nlast"}

    # In the editor that line is all of the difference, so the newline before it
    # goes too. (The prototype, line by line, was left with "x\nY\nz\n".)
    assert Partial.take(index, head, [hunk({3, 0}, {4, 1})], :new) == {:ok, head}
  end

  test "line endings go with their lines, and one that lacked its own gets the file's" do
    assert Partial.take("a\r\nb\r\n", "a\r\nB\r\nc\r\n", [hunk({2, 1}, {2, 1})], :old) ==
             {:ok, "a\r\nB\r\n"}

    assert Partial.take("a\r\nb", "a\r\nb\r\nc", [hunk({2, 0}, {3, 1})], :old) ==
             {:ok, "a\r\nb\r\nc"}

    # The whole file was converted; one line of it is taken.
    assert Partial.take("a\nb\n", "a\r\nb\r\n", [hunk({1, 1}, {1, 1})], :old) ==
             {:ok, "a\r\nb\n"}
  end

  test "bytes that are no text are kept" do
    assert Partial.take(
             <<0xE9, "\nb\n">>,
             <<0xE9, "\nB", 0xFF, "\n">>,
             [hunk({2, 1}, {2, 1})],
             :old
           ) ==
             {:ok, <<0xE9, "\nB", 0xFF, "\n">>}
  end

  test "a file that is not on the other side" do
    text = "one\ntwo\nthree\n"
    # Some lines of a new file, and then all of them.
    assert Partial.take(nil, text, [hunk({0, 0}, {2, 1})], :old) == {:ok, "two\n"}
    assert Partial.take(nil, text, [hunk({0, 0}, {1, 3})], :old) == :all
    assert Partial.take(nil, text, [hunk({0, 0}, {1, 4})], :old) == :all
    # Taken out of it again, to the very end of the document.
    assert Partial.take(text, nil, [hunk({0, 0}, {2, 3})], :new) == {:ok, "one\n"}
    assert Partial.take(text, nil, [hunk({0, 0}, {1, 3})], :new) == :all
    assert Partial.take("one\ntwo", nil, [hunk({0, 0}, {2, 1})], :new) == {:ok, "one\n"}
  end

  test "nothing taken is nothing done" do
    assert Partial.take("a\n", "b\n", [], :old) == :none
    assert Partial.take("a\n", "a\n", [hunk({1, 1}, {1, 1})], :old) == :none
  end

  defp document do
    gen all(
          lines <- list_of(member_of(["a", "b", "c", "", " a"]), max_length: 12),
          ending <- member_of(["\n", "\r\n"]),
          final? <- boolean()
        ) do
      Enum.join(lines, ending) <> if(final? and lines != [], do: ending, else: "")
    end
  end

  property "all of the changes give the other side, and either side can be the one changed" do
    check all(old <- document(), new <- document(), max_runs: 300) do
      hunks = hunks(old, new)
      {left, _} = TextFile.split(old)
      {right, _} = TextFile.split(new)

      for {base, other, side} <- [{old, new, :old}, {new, old, :new}] do
        case Partial.take(base, other, hunks, side) do
          # The endings alone may differ: that is no change to take.
          :none ->
            assert left == right or base == other

          {:ok, text} ->
            {_, wanted} = TextFile.split(other)
            {lines, _} = TextFile.split(text)
            assert {lines, wanted} == {if(side == :old, do: right, else: left), wanted}
        end
      end
    end
  end

  property "changes taken one at a time come to the same" do
    check all(old <- document(), new <- document(), max_runs: 300) do
      {right, _} = TextFile.split(new)

      # From the bottom up, so that the lines above keep their numbers.
      text =
        old
        |> hunks(new)
        |> Enum.reverse()
        |> Enum.reduce(old, fn hunk, text ->
          case Partial.take(text, new, [hunk], :old) do
            {:ok, text} -> text
            :none -> text
          end
        end)

      assert {^right, _} = TextFile.split(text)
    end
  end
end
