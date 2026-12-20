defmodule Quillex.BigFileShortcutsKeepOrderSpex do
  @moduledoc """
  On a big file, text typed just before Ctrl+Home (or Ctrl+Shift+End) lands
  where it was typed.

  Typed characters reach the buffer through the editor pane, and on a
  100,000-line file they queue there for a moment. The root scene ran
  Ctrl+Home, Ctrl+End, Page Up/Down and Ctrl+D with a direct call to the
  buffer that overtook them: the queued text then went in at the top of the
  file, out of sight (QA B-059). Ctrl+Shift+End also measured the end of
  the document before the queued text arrived, so the selection stopped
  short of it.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @line_count 100_000
  @line_1 "line 1: the quick brown fox jumps over the lazy dog 7"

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

  defp type_letters(word) do
    word |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))
  end

  defp open_big_file do
    path =
      Path.join(System.tmp_dir!(), "quillex_big_order_#{System.unique_integer([:positive])}.txt")

    body =
      Enum.map(1..@line_count, fn i ->
        "line #{i}: the quick brown fox jumps over the lazy dog #{rem(i * 7, 1000)}\n"
      end)

    File.write!(path, body)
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

  defp click_into_buffer do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 70), trunc(fy + 16))
    Process.sleep(500)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Shortcuts on a big file wait for the text typed before them",
    description: "Ctrl+Home and Ctrl+Shift+End right after typing in a 100,000-line file",
    tags: [:keyboard, :editing, :scale] do
    scenario "Text typed at the end, then Ctrl+Home at once" do
      given_ "a 100,000-line file with the caret on its last (empty) line", context do
        path = open_big_file()
        click_into_buffer()
        RealKeys.chord(:key_end, [:ctrl])

        assert wait_until(fn -> snapshot(path).cursor == {@line_count + 1, 1} end),
               "setup: Ctrl+End left the caret at #{inspect(snapshot(path).cursor)}"

        Process.sleep(1_000)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "'quillex' is typed and Ctrl+Home pressed straight after", context do
        type_letters("quillex")
        RealKeys.chord(:key_home, [:ctrl])
        {:ok, context}
      end

      then_ "the text is on the last line, line 1 is untouched, the caret is at the top",
            context do
        assert wait_until(fn -> List.last(snapshot(context.path).lines) == "quillex" end),
               "the last line is #{inspect(List.last(snapshot(context.path).lines))}; " <>
                 "line 1 is #{inspect(hd(snapshot(context.path).lines))}"

        assert wait_until(fn -> snapshot(context.path).cursor == {1, 1} end),
               "Ctrl+Home: caret at #{inspect(snapshot(context.path).cursor)}"

        assert hd(snapshot(context.path).lines) == @line_1
        {:ok, context}
      end
    end

    scenario "Text typed, Home, then Ctrl+Shift+End at once" do
      given_ "the caret back on the last line, which reads 'quillex'", context do
        %{path: path} =
          Enum.find(Quillex.Buffer.list(), &(&1.path && &1.path =~ "quillex_big_order_"))

        context = Map.put(context, :path, path)
        RealKeys.chord(:key_end, [:ctrl])

        assert wait_until(fn ->
                 snapshot(context.path).cursor == {@line_count + 1, String.length("quillex") + 1}
               end),
               "setup: Ctrl+End left the caret at #{inspect(snapshot(context.path).cursor)}"

        Process.sleep(1_000)
        {:ok, context}
      end

      when_ "'abc' is typed, then Home, then Ctrl+Shift+End straight after", context do
        type_letters("abc")
        RealKeys.key(:key_home)
        RealKeys.chord(:key_end, [:ctrl, :shift])
        {:ok, context}
      end

      then_ "the whole last line is selected, the new text included", context do
        last = @line_count + 1
        full = {last, String.length("quillexabc") + 1}

        assert wait_until(fn ->
                 case snapshot(context.path).selection do
                   %{start: a, end: b} -> Enum.sort([a, b]) == [{last, 1}, full]
                   nil -> false
                 end
               end),
               "selection #{inspect(snapshot(context.path).selection)}, " <>
                 "last line #{inspect(List.last(snapshot(context.path).lines))}"

        RealKeys.key(:key_esc)

        # The document pane draws the 100k-line file seconds behind the
        # buffer. Leave only once it has caught up (the drawn caret is the
        # buffer's), or the next spex's clicks and keys queue behind it.
        assert wait_until(
                 fn ->
                   snap = snapshot(context.path)
                   snap.selection == nil and SemanticHelpers.get_cursor_position() == snap.cursor
                 end,
                 300
               ),
               "the pane never caught up: drawn caret #{inspect(SemanticHelpers.get_cursor_position())}"

        {:ok, context}
      end
    end
  end
end
