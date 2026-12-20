defmodule Quillex.Buffer.Process.BlockIndentTest do
  # Tab and Shift+Tab over a selection spanning lines indent and unindent
  # every selected line, the selection kept (QA B-063). Tab used to replace
  # the lines with one tab; Shift+Tab unindented the caret's line only.
  use ExUnit.Case, async: true
  alias Quillex.Structs.BufState
  alias Quillex.Structs.BufState.Cursor
  alias Quillex.Buffer.Process.Reducer

  defp buf(data, from, {l, c} = to) do
    %BufState{data: data, cursor: Cursor.new(l, c), selection: %{start: from, end: to}}
  end

  test "indent: every covered line gains a tab; a last line touched at column 1 is left" do
    result = Reducer.process(buf(["one", "two", "three"], {1, 1}, {3, 1}), {:indent, :selection})

    assert result.data == ["\tone", "\ttwo", "three"]
    assert result.selection == %{start: {1, 1}, end: {3, 1}}
    assert {result.cursor.line, result.cursor.col} == {3, 1}
  end

  test "indent: mid-line ends move with their text; empty lines stay empty" do
    result = Reducer.process(buf(["one", "", "three"], {3, 3}, {1, 2}), {:indent, :selection})

    assert result.data == ["\tone", "", "\tthree"]
    assert result.selection == %{start: {3, 4}, end: {1, 3}}
    assert {result.cursor.line, result.cursor.col} == {1, 3}
  end

  test "unindent: every covered line loses a tab or up to tab_width spaces" do
    result =
      Reducer.process(buf(["    one", "\ttwo", "  three"], {1, 6}, {3, 8}), {:unindent, 4})

    assert result.data == ["one", "two", "three"]
    assert result.selection == %{start: {1, 2}, end: {3, 6}}
    assert {result.cursor.line, result.cursor.col} == {3, 6}
  end

  test "indent and unindent a whole big document in one quick pass" do
    # An Enum.at and a List.replace_at per covered line was quadratic:
    # Select All + Tab froze a 100,000-line buffer for 147 s (QA B-111).
    lines = for i <- 1..50_000, do: "line #{i}"
    all = buf(lines, {1, 1}, {50_000, 11})

    {indent_us, indented} = :timer.tc(fn -> Reducer.process(all, {:indent, :selection}) end)
    {unindent_us, unindented} = :timer.tc(fn -> Reducer.process(indented, {:unindent, 4}) end)

    assert div(indent_us, 1000) < 2_000, "Tab took #{div(indent_us, 1000)} ms"
    assert div(unindent_us, 1000) < 2_000, "Shift+Tab took #{div(unindent_us, 1000)} ms"
    assert hd(indented.data) == "\tline 1"
    assert List.last(indented.data) == "\tline 50000"
    assert unindented.data == lines
  end

  test "nothing to indent or unindent: the buffer is unchanged, no undo step" do
    plain = buf(["one", "two"], {1, 1}, {2, 4})
    assert Reducer.process(plain, {:unindent, 4}) == plain

    empty = buf(["", ""], {1, 1}, {2, 1})
    assert Reducer.process(empty, {:indent, :selection}) == empty
  end

  test "one undo step brings the lines back" do
    indented = Reducer.process(buf(["one", "two"], {1, 1}, {2, 4}), {:indent, :selection})
    assert indented.data == ["\tone", "\ttwo"]
    assert Reducer.process(indented, :undo).data == ["one", "two"]
  end
end
