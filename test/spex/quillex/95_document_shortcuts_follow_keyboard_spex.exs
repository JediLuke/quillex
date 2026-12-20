defmodule Quillex.DocumentShortcutsFollowKeyboardSpex do
  @moduledoc """
  Ctrl+Home, Ctrl+End, Page Up/Down and Ctrl+D act on the document when,
  and only when, the document holds the keyboard.

  The root scene runs these shortcuts itself, and decided whether to by
  what was ON SCREEN rather than who held the keyboard. With the find bar
  open but the document clicked, they did nothing (Ctrl+End and Ctrl+Home
  fell through to the editor's own End/Home: the end of the CURRENT line)
  (QA B-055). With the project search pane typing, they reached through it
  and edited the document behind it: Ctrl+D deleted a line (QA B-056).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @rows Enum.map(1..40, &"row #{&1}")

  defp buffer_for(path) do
    Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))
  end

  defp snapshot(path) do
    {:ok, snapshot} = Quillex.Buffer.fetch(buffer_for(path))
    snapshot
  end

  defp wait_until(fun, attempts \\ 30)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  defp open_rows_file do
    path =
      Path.join(
        System.tmp_dir!(),
        "quillex_doc_shortcuts_spex_#{System.unique_integer([:positive])}.txt"
      )

    File.write!(path, Enum.join(@rows, "\n") <> "\n")
    :ok = Quillex.TestHelpers.FileOpener.open_file(path)

    on_exit(fn ->
      case buffer_for(path) do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

      File.rm(path)
    end)

    assert wait_until(fn -> Path.basename(path) in SemanticHelpers.get_tab_labels() end),
           "the file never got a tab"

    Process.sleep(300)
    path
  end

  # Line 1 of the document, a little way in.
  defp click_into_buffer do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 70), trunc(fy + 16))
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Document shortcuts follow the keyboard, not what is on screen",
    description: "Ctrl+Home/End, Page Up/Down and Ctrl+D with the find bar or project pane open",
    tags: [:keyboard, :search, :find, :project_search] do
    scenario "Find bar open, the document clicked: the shortcuts move and edit the document" do
      given_ "a 40-line file, a search for 'row', then the document clicked", context do
        path = open_rows_file()
        RealKeys.letter("f", [:ctrl])
        Process.sleep(500)
        Probes.send_text("row")
        Process.sleep(500)
        click_into_buffer()
        assert {1, _} = snapshot(path).cursor, "setup: #{inspect(snapshot(path).cursor)}"
        {:ok, Map.put(context, :path, path)}
      end

      when_ "Ctrl+End is pressed", context do
        RealKeys.chord(:key_end, [:ctrl])
        {:ok, context}
      end

      then_ "the caret is at the end of the document", context do
        assert wait_until(fn -> snapshot(context.path).cursor == {41, 1} end),
               "Ctrl+End: caret at #{inspect(snapshot(context.path).cursor)}"

        {:ok, context}
      end

      when_ "Ctrl+Home, then Page Down, are pressed", context do
        RealKeys.chord(:key_home, [:ctrl])

        assert wait_until(fn -> snapshot(context.path).cursor == {1, 1} end),
               "Ctrl+Home: caret at #{inspect(snapshot(context.path).cursor)}"

        RealKeys.key(:key_pagedown)
        {:ok, context}
      end

      then_ "the caret went down a page", context do
        assert wait_until(fn -> elem(snapshot(context.path).cursor, 0) > 1 end),
               "Page Down: caret at #{inspect(snapshot(context.path).cursor)}"

        {:ok, context}
      end

      when_ "Ctrl+D is pressed", context do
        RealKeys.letter("d", [:ctrl])
        {:ok, context}
      end

      then_ "one line is deleted", context do
        assert wait_until(fn -> length(snapshot(context.path).lines) == 40 end),
               "Ctrl+D: #{length(snapshot(context.path).lines)} lines, not 40"

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end

    scenario "Project search pane typing: the shortcuts leave the document alone" do
      given_ "a 40-line file with the caret at its start, then 'row' typed into project search",
             context do
        AppReset.reset!()
        path = open_rows_file()
        click_into_buffer()
        RealKeys.chord(:key_home, [:ctrl])
        assert wait_until(fn -> snapshot(path).cursor == {1, 1} end)
        RealKeys.letter("f", [:ctrl, :shift])
        Process.sleep(600)
        Probes.send_text("row")
        Process.sleep(500)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "Ctrl+D, Page Down and Ctrl+End are pressed", context do
        RealKeys.letter("d", [:ctrl])
        Process.sleep(200)
        RealKeys.key(:key_pagedown)
        Process.sleep(200)
        RealKeys.chord(:key_end, [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the document is untouched and its caret has not moved", context do
        snap = snapshot(context.path)
        assert snap.lines == @rows ++ [""], "the document changed: #{length(snap.lines)} lines"
        assert snap.cursor == {1, 1}, "the document's caret moved to #{inspect(snap.cursor)}"
        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
