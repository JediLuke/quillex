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

  test "coincidental matches are given up on" do
    assert Intraline.ranges(
             "    do: %{document | col: max(1, document.col - count)}",
             "    if document.col == 1 and document.line > 1,"
           ) == :whole_line
  end

  test "mostly different, or very long, is the whole line" do
    assert Intraline.ranges("", "x") == :whole_line
    long = String.duplicate("a ", 300)
    assert Intraline.ranges(long, long <> "b") == :whole_line
  end

  test "positions are graphemes, not bytes" do
    assert Intraline.ranges("say héé to the 👩‍👩‍👧 family x", "say héé to the 👩‍👩‍👧 family y") ==
             {[{24, 25}], [{24, 25}]}
  end
end
