defmodule Quillex.Reducers.InsertLineEndingsTest do
  use ExUnit.Case, async: true

  alias Quillex.Buffer.Process.Reducer
  alias Quillex.Structs.BufState

  # Pasted text from a CRLF source must not put the line ending's `\r` into
  # the lines (QA B-044): it would be saved as a stray CR, and End would put
  # the caret after it (B-014's symptom again).
  test "inserting CRLF text splits it into plain lines" do
    for data <- [[""], ["ab"]] do
      buf =
        BufState.new(%{data: data}) |> Reducer.process({:insert, "one\r\ntwo\r\n", :at_cursor})

      refute Enum.any?(buf.data, &String.contains?(&1, "\r")),
             "a line holds a \\r: #{inspect(buf.data)}"

      assert length(buf.data) == 3
    end
  end

  test "a lone \\r stays text, as on load" do
    buf = BufState.new(%{data: [""]}) |> Reducer.process({:insert, "a\rb\nc", :at_cursor})
    assert buf.data == ["a\rb", "c"]
  end
end
