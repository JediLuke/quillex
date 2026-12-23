defmodule Quillex.ReloadIsOneUndoStepSpex do
  @moduledoc """
  File ▸ Reload from Disk on a dirty buffer is one undo step.

  Reload replaced the text without recording it in the history, so the
  unsaved edits were gone, and Ctrl+Z went back to the state before the LAST
  keystroke: the newest edit was lost for good (QA B-017). As in Sublime's
  Revert File there is no prompt, but one Ctrl+Z now puts the unsaved text
  back exactly, and the status line says so.

  The route is the real one: keys typed the way a keyboard sends them, the
  File menu opened and its item clicked.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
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

  spex "Reload from Disk can be undone in one step",
    description: "Ctrl+Z after a reload restores the unsaved text exactly",
    tags: [:files, :reload, :undo] do
    scenario "Unsaved edits, File ▸ Reload from Disk, then Ctrl+Z" do
      given_ "an open file with two unsaved words typed at its start", context do
        path =
          Path.join(
            System.tmp_dir!(),
            "quillex_reload_undo_spex_#{System.unique_integer([:positive])}.txt"
          )

        File.write!(path, "def tabbed():\n")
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
        RealKeys.chord(:key_home, [:ctrl])
        Enum.each(~w(u n), &RealKeys.letter(&1, []))
        RealKeys.key(:key_space, " ")
        Process.sleep(300)

        assert lines(path) == ["un def tabbed():", ""]
        assert buffer_for(path).dirty?

        {:ok, Map.put(context, :path, path)}
      end

      when_ "the user picks File ▸ Reload from Disk", context do
        Probes.click_element("icon_menu_file")

        assert wait_until(fn -> String.contains?(Query.rendered_text(), "Reload from Disk") end),
               "the File menu never showed Reload from Disk"

        Probes.click_element("icon_menu_file_reload")

        assert wait_until(fn -> lines(context.path) == ["def tabbed():", ""] end),
               "Reload never put the disk text back: #{inspect(lines(context.path))}"

        refute buffer_for(context.path).dirty?

        assert wait_until(fn -> Query.text_visible?("Ctrl+Z restores") end),
               "the status line does not say Ctrl+Z restores the edits"

        {:ok, context}
      end

      and_ "presses Ctrl+Z once", context do
        RealKeys.letter("z", [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "every unsaved character is back, and the buffer is dirty again", context do
        assert lines(context.path) == ["un def tabbed():", ""]
        assert buffer_for(context.path).dirty?
        assert File.read!(context.path) == "def tabbed():\n"
        {:ok, context}
      end
    end
  end
end
