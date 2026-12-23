defmodule Quillex.DiffTest do
  # The words that differ inside a changed line, and when nobody looks for them.
  use ExUnit.Case, async: true

  alias Quillex.Diff
  alias Quillex.Diff.Options

  @old ["same", "say hello to you", "gone"]
  @new ["same", "say goodbye to you"]

  test "the words of a changed line, on both sides" do
    {:ok, aligned} = Diff.compute(@old, @new, %Options{})
    assert aligned.left.ranges == %{2 => [{4, 9, :changed}]}
    assert aligned.right.ranges == %{2 => [{4, 11, :changed}]}
    assert aligned.left.line_bg[2] == :changed
  end

  test "a word that was only put in is marked on its own side" do
    {:ok, aligned} = Diff.compute(["a b c"], ["a b x c"], %Options{})
    assert aligned.left.ranges == %{}
    assert %{1 => [{from, to, :changed}]} = aligned.right.ranges
    assert String.slice("a b x c", from, to - from) =~ "x"
  end

  test "not when it is turned off, nor in a hunk nobody reads word by word" do
    {:ok, aligned} = Diff.compute(@old, @new, %Options{intraline: false})
    assert aligned.left.ranges == %{}
    assert aligned.left.line_bg[2] == :changed

    old = for i <- 1..201, do: "line #{i} was here"
    new = for i <- 1..201, do: "line #{i} is here"
    {:ok, aligned} = Diff.compute(old, new, %Options{})
    assert aligned.left.ranges == %{}
    {:ok, aligned} = Diff.compute(tl(old), tl(new), %Options{})
    assert map_size(aligned.left.ranges) == 200
  end
end
