defmodule Quillex.ReloadRefusesBinarySpex do
  @moduledoc """
  File ▸ Reload from Disk refuses a file that is no longer UTF-8 text.

  Opening a file and the background watcher both refuse bytes that are not
  UTF-8 text ("file is not UTF-8 text", "Cannot read …: :binary_file"). The
  menu's Reload read the file with a plain `File.read`, so when another
  program had turned the file into binary it loaded the raw bytes, marked the
  buffer clean, dropped its unsaved edits, and the editor crashed on the
  first render, taking the window with it (QA B-016).

  The route is the real one: the File menu opened and its item clicked.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.SemanticHelpers

  defp buffer_for(path) do
    Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))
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

  spex "Reload from Disk never loads a binary file",
    description: "The menu's Reload applies the same UTF-8 check as opening a file",
    tags: [:files, :reload, :external_sync] do
    scenario "Another program turns an open file into binary, then the user reloads" do
      given_ "an open text file that another program then fills with binary", context do
        path =
          Path.join(
            System.tmp_dir!(),
            "quillex_reload_binary_spex_#{System.unique_integer([:positive])}.txt"
          )

        File.write!(path, "good text")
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

        File.write!(path, <<"bad ", 0xFF, 0xFE, " bytes", 0, "nul\n">>)
        # The watcher (500 ms) refuses it and leaves the buffer alone.
        Process.sleep(1_200)
        assert {:ok, %{lines: ["good text"]}} = Quillex.Buffer.fetch(buffer_for(path))

        {:ok, Map.put(context, :path, path)}
      end

      when_ "the user picks File ▸ Reload from Disk", context do
        Probes.click_element("icon_menu_file")

        assert wait_until(fn -> String.contains?(Query.rendered_text(), "Reload from Disk") end),
               "the File menu never showed Reload from Disk"

        Probes.click_element("icon_menu_file_reload")
        Process.sleep(1_000)
        {:ok, context}
      end

      then_ "the buffer keeps its text and the editor stays up", context do
        assert {:ok, %{lines: ["good text"]}} = Quillex.Buffer.fetch(buffer_for(context.path)),
               "Reload put the binary file's bytes into the buffer"

        assert Process.alive?(Process.whereis(Quillex.RootScene))

        assert wait_until(fn -> String.contains?(Query.rendered_text(), "good text") end),
               "the editor no longer renders the buffer"

        {:ok, context}
      end
    end
  end
end
