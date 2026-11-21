defmodule Quillex.CtrlYRedoSpex do
  @moduledoc """
  Ctrl+Y redoes in the document, as Ctrl+Shift+Z does.

  The find bar took Ctrl+Y as Redo but the document ignored it (QA Q-007).
  Sublime on Linux and Windows binds both, and so do most Linux editors.
  Keys are sent the way a keyboard sends them; a Ctrl chord has no codepoint,
  so Ctrl+Y must never type a "y" either.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  defp buffer_for(path) do
    Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))
  end

  defp lines(path) do
    {:ok, %{lines: lines}} = Quillex.Buffer.fetch(buffer_for(path))
    lines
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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Ctrl+Y is Redo in the document",
    description: "Undo with Ctrl+Z, redo with Ctrl+Y",
    tags: [:editing, :undo, :keyboard] do
    scenario "Type, Ctrl+Z, Ctrl+Y" do
      given_ "an open file with a letter typed at its end", context do
        path =
          Path.join(
            System.tmp_dir!(),
            "quillex_ctrl_y_spex_#{System.unique_integer([:positive])}.txt"
          )

        File.write!(path, "text")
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

        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 400), trunc(fy + 16))
        Process.sleep(300)
        RealKeys.letter("s", [])
        Process.sleep(300)
        assert lines(path) == ["texts"]

        {:ok, Map.put(context, :path, path)}
      end

      when_ "the user undoes with Ctrl+Z and redoes with Ctrl+Y", context do
        RealKeys.letter("z", [:ctrl])
        assert wait_until(fn -> lines(context.path) == ["text"] end), "Ctrl+Z did not undo"
        RealKeys.letter("y", [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the letter is back, and no 'y' was typed", context do
        assert lines(context.path) == ["texts"]
        {:ok, context}
      end
    end
  end
end
