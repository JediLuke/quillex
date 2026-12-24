defmodule Quillex.Diff.IntralineTest do
  use ExUnit.Case, async: true

  alias Quillex.Diff.Intraline

  # The line with its spans in brackets, so a failure can be read.
  defp marked(line, spans) do
    line
    |> String.graphemes()
    |> Enum.with_index()
    |> Enum.map_join(fn {grapheme, at} ->
      open = if Enum.any?(spans, &(elem(&1, 0) == at)), do: "[", else: ""
      close = if Enum.any?(spans, &(elem(&1, 1) == at + 1)), do: "]", else: ""
      open <> grapheme <> close
    end)
  end

  defp both(old, new) do
    {old_spans, new_spans} = Intraline.ranges(old, new)
    {marked(old, old_spans), marked(new, new_spans)}
  end

  test "the same line has no spans" do
    assert Intraline.ranges("a b", "a b") == {[], []}
  end

  test "an addition at the end marks one side only" do
    assert both(
             ~S(  defstruct lines: [""], line: 1, col: 1),
             ~S(  defstruct lines: [""], line: 1, col: 1, goal: nil)
           ) ==
             {~S(  defstruct lines: [""], line: 1, col: 1),
              ~S(  defstruct lines: [""], line: 1, col: 1[, goal: nil])}
  end

  test "two edits in a line are two spans" do
    assert both(
             "    %{document | line: line, col: min(document.col, line_length(document, line) + 1)}",
             "    %{document | line: line, col: min(goal, line_length(document, line) + 1), goal: goal}"
           ) ==
             {"    %{document | line: line, col: min([document.col], line_length(document, line) + 1)}",
              "    %{document | line: line, col: min([goal], line_length(document, line) + 1)[, goal: goal]}"}
  end

  test "whole words are marked, never part of one" do
    assert both(
             "  {:ok, thing} = lookup(user_name, valid?)",
             "  {:ok, thing} = lookup(user_id, valid!)"
           ) ==
             {"  {:ok, thing} = lookup([user_name], [valid?])",
              "  {:ok, thing} = lookup([user_id], [valid!])"}
  end

  test "changes with only a scrap between them are one" do
    assert both("a long enough line one two", "a long enough line three four") ==
             {"a long enough line [one two]", "a long enough line [three four]"}
  end

  test "every difference is marked, however much of the line it is" do
    assert both(
             "    result = old_call(a)",
             "    result = Some.Other.Module.with_a_long_name(first, second, third)"
           ) ==
             {"    result = [old_call(a])",
              "    result = [Some.Other.Module.with_a_long_name(first, second, third])"}
  end

  test "and however many of them there are" do
    assert both(
             "  move(from_x, keep_a, from_y, keep_b, from_z, keep_c, from_w, keep_d)",
             "  move(to_x, keep_a, to_y, keep_b, to_z, keep_c, to_w, keep_d)"
           ) ==
             {"  move([from_x], keep_a, [from_y], keep_b, [from_z], keep_c, [from_w], keep_d)",
              "  move([to_x], keep_a, [to_y], keep_b, [to_z], keep_c, [to_w], keep_d)"}
  end

  test "lines without a word in common, or very long ones, are changed as a whole" do
    assert Intraline.ranges("", "x") == :whole_line
    assert Intraline.ranges("  alpha(beta)", "  gamma = delta(epsilon)") == :whole_line
    long = String.duplicate("a ", 300)
    assert Intraline.ranges(long, long <> "b") == :whole_line
  end

  test "positions are graphemes, not bytes" do
    assert Intraline.ranges("say héé to the 👩‍👩‍👧 family x", "say héé to the 👩‍👩‍👧 family y") ==
             {[{24, 25}], [{24, 25}]}
  end
end
