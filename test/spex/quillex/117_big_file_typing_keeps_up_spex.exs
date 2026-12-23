defmodule Quillex.BigFileTypingKeepsUpSpex do
  @moduledoc """
  Typing at the end of a big file keeps up as the undo history grows.

  Every keystroke published the buffer's whole state, its undo and redo
  stacks included, and each entry in them is a whole copy of the document.
  Messages and ETS keep no sharing, so one keystroke in a 100,000-line file
  copied the document dozens of times into every listener: 20 keys took
  7 s to land and the VM grew to 16 GB (QA B-112).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @line_count 100_000
  @typed String.duplicate("abcdefghijklmnopqrst", 3)
  # Linear in the document, 60 keys land in a few seconds; copying the
  # history made each key slower than the last, well past this.
  @budget_ms 12_000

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
      Path.join(System.tmp_dir!(), "quillex_big_typing_#{System.unique_integer([:positive])}.txt")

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

  spex "Typing at the end of a big file",
    description: "60 letters typed with real keys at the end of a 100,000-line file",
    tags: [:keyboard, :typing, :scale] do
    scenario "every key lands, and quickly, however deep the undo history" do
      given_ "a 100,000-line file with the caret on its empty last line", context do
        path = open_big_file()
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 120), trunc(fy + 16))
        Process.sleep(500)
        RealKeys.chord(:key_end, [:ctrl])

        assert wait_until(fn -> snapshot(path).cursor == {@line_count + 1, 1} end),
               "setup: caret at #{inspect(snapshot(path).cursor)}"

        Process.sleep(1_000)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "60 letters are typed", context do
        started = System.monotonic_time(:millisecond)
        @typed |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))

        assert wait_until(fn -> List.last(snapshot(context.path).lines) == @typed end, 150),
               "last line is #{inspect(List.last(snapshot(context.path).lines))}"

        elapsed = System.monotonic_time(:millisecond) - started
        {:ok, Map.put(context, :elapsed, elapsed)}
      end

      then_ "they all reached the buffer within the budget, in order", context do
        assert context.elapsed < @budget_ms,
               "60 keys took #{context.elapsed} ms to land (budget #{@budget_ms} ms)"

        snap = snapshot(context.path)
        assert length(snap.lines) == @line_count + 1
        assert snap.cursor == {@line_count + 1, String.length(@typed) + 1}

        {:ok, context}
      end

      then_ "the pane draws the last key within seconds", context do
        # The pane drew every queued snapshot in turn, each one measuring all
        # 100,000 lines: it fell a second further behind with every key, and
        # showed the last of 60 keys over a minute after the buffer had it
        # (QA B-113).
        assert wait_until(
                 fn -> SemanticHelpers.get_cursor_position() == snapshot(context.path).cursor end,
                 50
               ),
               "the pane is behind the buffer: drawn caret #{inspect(SemanticHelpers.get_cursor_position())}"

        {:ok, context}
      end
    end
  end
end
