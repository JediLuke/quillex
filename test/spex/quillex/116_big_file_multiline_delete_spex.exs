defmodule Quillex.BigFileMultilineDeleteSpex do
  @moduledoc """
  Deleting a selection that spans lines is quick on a big file.

  Removing the selected lines rebuilt the document by appending every line
  outside the selection to the end of a list, one at a time, which costs the
  square of the line count. Near the top of a 100,000-line file one Delete
  froze the buffer for far longer than a call to it may wait, so the next
  shortcut timed out (QA B-109). The same path serves Backspace, cut, and
  typing or pasting over a multi-line selection.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @line_count 100_000
  # A Delete that keeps the document linear takes a fraction of this; the
  # quadratic rebuild took tens of seconds.
  @budget_ms 4_000

  defp line(i), do: "line #{i}: the quick brown fox jumps over the lazy dog #{rem(i * 7, 1000)}"

  defp buffer_for(path) do
    Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))
  end

  defp snapshot(path) do
    {:ok, snapshot} = Quillex.Buffer.fetch(buffer_for(path))
    snapshot
  end

  defp wait_until(fun, attempts \\ 50)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(200)
      wait_until(fun, attempts - 1)
    end
  end

  defp open_big_file do
    path =
      Path.join(System.tmp_dir!(), "quillex_big_delete_#{System.unique_integer([:positive])}.txt")

    File.write!(path, Enum.map(1..@line_count, &(line(&1) <> "\n")))
    :ok = Quillex.TestHelpers.FileOpener.open_file(path)

    on_exit(fn ->
      case buffer_for(path) do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

      File.rm(path)
    end)

    assert wait_until(fn -> Path.basename(path) in SemanticHelpers.get_tab_labels() end),
           "the big file never got a tab"

    Process.sleep(2_000)
    path
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Deleting a multi-line selection near the top of a big file",
    description: "Shift+Down twice from line 1 of a 100,000-line file, then Delete",
    tags: [:keyboard, :editing, :scale] do
    scenario "Delete removes two whole lines at once, and the next shortcut works" do
      given_ "a 100,000-line file with lines 1 and 2 selected", context do
        path = open_big_file()
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 120), trunc(fy + 16))
        Process.sleep(500)
        RealKeys.key(:key_home)
        RealKeys.shift(:key_down)
        RealKeys.shift(:key_down)

        assert wait_until(fn ->
                 case snapshot(path).selection do
                   %{start: a, end: b} -> Enum.sort([a, b]) == [{1, 1}, {3, 1}]
                   nil -> false
                 end
               end),
               "setup: selection is #{inspect(snapshot(path).selection)}"

        Process.sleep(1_000)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "Delete is pressed, then Ctrl+End straight after", context do
        started = System.monotonic_time(:millisecond)
        RealKeys.key(:key_delete)

        assert wait_until(fn -> hd(snapshot(context.path).lines) == line(3) end, 100),
               "line 1 is #{inspect(hd(snapshot(context.path).lines))}"

        elapsed = System.monotonic_time(:millisecond) - started
        RealKeys.chord(:key_end, [:ctrl])
        {:ok, Map.put(context, :elapsed, elapsed)}
      end

      then_ "the two lines went in one quick step and the caret reached the end", context do
        assert context.elapsed < @budget_ms,
               "the Delete took #{context.elapsed} ms (budget #{@budget_ms} ms)"

        snap = snapshot(context.path)
        assert length(snap.lines) == @line_count - 1
        assert Enum.at(snap.lines, 1) == line(4)
        assert Enum.at(snap.lines, -2) == line(@line_count)

        assert wait_until(fn -> snapshot(context.path).cursor == {@line_count - 1, 1} end),
               "Ctrl+End: caret at #{inspect(snapshot(context.path).cursor)}"

        # The pane draws the big file seconds behind the buffer: leave once
        # it has caught up, or the next spex's input queues behind it.
        assert wait_until(
                 fn -> SemanticHelpers.get_cursor_position() == snapshot(context.path).cursor end,
                 300
               ),
               "the pane never caught up: drawn caret #{inspect(SemanticHelpers.get_cursor_position())}"

        {:ok, context}
      end
    end
  end
end
