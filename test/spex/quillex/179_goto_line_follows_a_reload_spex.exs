defmodule Quillex.GotoLineFollowsAReloadSpex do
  @moduledoc """
  Go to Line's "Choose a line from 1 to N" follows the document under it.

  The box computed N when it was drawn and again only on a keystroke, so a
  file that another program rewrote while the box was open (the clean buffer
  reloads from disk) left it offering lines 1 to 40 of a 5-line document
  (QA B-212).

  Real key events; the external change is a plain write to the file, picked
  up by the app's own poller. Asserted on what is drawn and through
  `Quillex.Buffer`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, FileOpener, RealKeys, ScriptInspector}

  defp wait_until(fun, attempts \\ 50)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  defp buffer_for(path), do: Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))

  defp snapshot(path) do
    {:ok, buf} = Quillex.Buffer.fetch(buffer_for(path))
    buf
  end

  defp shown?(text), do: text in ScriptInspector.extract_rendered_text()

  defp hint(n), do: "Choose a line from 1 to #{n}"

  # No final newline, so N lines on disk are N lines in the buffer.
  defp write_lines(path, n), do: File.write!(path, Enum.map_join(1..n, "\n", &"row #{&1}"))

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    path =
      Path.join(
        System.tmp_dir!(),
        "quillex_b212_goto_#{System.unique_integer([:positive])}.txt"
      )

    write_lines(path, 40)
    :ok = FileOpener.open_file(path)

    on_exit(fn ->
      case buffer_for(path) do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

      File.rm(path)
      AppReset.reset!()
    end)

    true = wait_until(fn -> buffer_for(path) != nil and length(snapshot(path).lines) == 40 end)
    Process.sleep(400)
    {:ok, path: path}
  end

  spex "Go to Line follows a reload from disk",
    description: "the box's line count is the document's, not the one it was opened on",
    tags: [:goto_line, :external_sync, :keyboard, :qa] do
    scenario "The file shrinks on disk while Go to Line is open" do
      given_ "Go to Line is open over the 40-line file with 12 typed", context do
        RealKeys.letter("g", [:ctrl])
        assert wait_until(fn -> shown?(hint(40)) end), "Ctrl+G did not open Go to Line"
        RealKeys.key(:key_1, "1")
        RealKeys.key(:key_2, "2")
        assert wait_until(fn -> shown?("12") end), "the digits did not reach the box"
        {:ok, context}
      end

      when_ "another program rewrites the file with 5 lines", context do
        write_lines(context.path, 5)

        assert wait_until(fn -> length(snapshot(context.path).lines) == 5 end),
               "the clean buffer never reloaded from disk"

        {:ok, context}
      end

      then_ "the box offers lines 1 to 5 and keeps what was typed", context do
        assert wait_until(fn -> shown?(hint(5)) end),
               "Go to Line still says #{inspect(Enum.filter(ScriptInspector.extract_rendered_text(), &String.starts_with?(&1, "Choose a line")))} for a 5-line document"

        refute shown?(hint(40))
        assert shown?("12")
        {:ok, context}
      end

      and_ "Enter still jumps, clamped to the new last line", context do
        RealKeys.key(:key_enter)
        assert wait_until(fn -> not shown?(hint(5)) end), "Enter did not close the box"
        assert wait_until(fn -> snapshot(context.path).cursor == {5, 1} end)
        {:ok, context}
      end
    end

    scenario "A reload after the box was closed leaves it closed" do
      given_ "Go to Line was opened and dismissed with Escape", context do
        RealKeys.letter("g", [:ctrl])
        assert wait_until(fn -> shown?(hint(5)) end), "Ctrl+G did not open Go to Line"
        RealKeys.key(:key_esc)
        assert wait_until(fn -> not shown?(hint(5)) end), "Escape did not close the box"
        {:ok, context}
      end

      when_ "the file changes on disk again", context do
        write_lines(context.path, 3)
        assert wait_until(fn -> length(snapshot(context.path).lines) == 3 end)
        Process.sleep(300)
        {:ok, context}
      end

      then_ "no box comes back, and the next Ctrl+G counts 3 lines", context do
        refute Enum.any?(
                 ScriptInspector.extract_rendered_text(),
                 &String.starts_with?(&1, "Choose a line")
               ),
               "the closed Go to Line box was drawn again by the reload"

        RealKeys.letter("g", [:ctrl])
        assert wait_until(fn -> shown?(hint(3)) end)
        RealKeys.key(:key_esc)
        assert wait_until(fn -> not shown?(hint(3)) end)
        {:ok, context}
      end
    end
  end
end
