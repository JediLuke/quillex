defmodule Quillex.SaveClearsItsStaleStatusSpex do
  @moduledoc """
  A save takes down a status that the save itself has made untrue.

  A file deleted on disk while it is open puts an orange warning in the
  status bar: "<name> was deleted on disk; buffer preserved", or, from File ▸
  Verify File, "File has been deleted from disk". Saving writes the buffer
  back, so the disk holds the buffer's text again, yet the warning stayed up
  until its eight-second timer ran out (QA B-232).

  Both routes: Ctrl+S on the keyboard, and File ▸ Verify File then File ▸ Save
  by mouse. The warnings come from the real file watcher and the real menu.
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

  defp deleted_warning_up? do
    Query.text_visible?("deleted on disk") or Query.text_visible?("deleted from disk")
  end

  # An open, clean file, then deleted behind the editor's back.
  defp open_then_delete(context) do
    path =
      Path.join(
        System.tmp_dir!(),
        "quillex_save_clears_status_#{System.unique_integer([:positive])}.txt"
      )

    File.write!(path, "kept\n")
    :ok = Quillex.TestHelpers.FileOpener.open_file(path)

    on_exit(fn ->
      case buffer_for(path) do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

      File.rm(path)
    end)

    name = Path.basename(path)

    assert wait_until(fn -> name in SemanticHelpers.get_tab_labels() end),
           "the file never got a tab"

    # The document holds the keyboard, as after any click into the text.
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 400), trunc(fy + 16))
    Process.sleep(300)

    File.rm!(path)

    assert wait_until(fn -> Query.text_visible?("was deleted on disk") end),
           "the watcher never said the file was deleted"

    context |> Map.put(:path, path) |> Map.put(:name, name)
  end

  defp click_file_menu_item(item, label) do
    Probes.click_element("icon_menu_file")

    assert wait_until(fn -> String.contains?(Query.rendered_text(), label) end, 15),
           "the File menu never showed #{label}"

    Probes.click_element("icon_menu_file_#{item}")
  end

  defp assert_written_and_warning_gone(context) do
    # A file being written is there before its text is.
    assert wait_until(fn -> File.read(context.path) == {:ok, "kept\n"} end, 15),
           "the save did not write the text back: #{inspect(File.read(context.path))}"

    # Well inside the warning's own eight seconds.
    assert wait_until(fn -> not deleted_warning_up?() end, 15),
           "the save wrote the file back, but the status still says it was deleted"
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "A save clears a 'deleted from disk' warning about its own file",
    description: "The disk holds the buffer's text again, so the status stops saying otherwise",
    tags: [:files, :external_sync, :save, :status] do
    scenario "Ctrl+S on a buffer whose file was deleted on disk" do
      given_ "an open file that was deleted on disk, with the watcher's warning up", context do
        {:ok, open_then_delete(context)}
      end

      when_ "the user presses Ctrl+S", context do
        RealKeys.letter("s", [:ctrl])
        {:ok, context}
      end

      then_ "the file is back on disk and the warning has gone", context do
        assert_written_and_warning_gone(context)
        {:ok, context}
      end
    end

    scenario "File ▸ Verify File, then File ▸ Save, by mouse" do
      given_ "a deleted file, and Verify File saying so", context do
        context = open_then_delete(context)
        click_file_menu_item("verify", "Verify File")

        assert wait_until(fn -> Query.text_visible?("File has been deleted from disk") end),
               "Verify File did not report the deletion"

        {:ok, context}
      end

      when_ "the user clicks File ▸ Save", context do
        click_file_menu_item("save", "Save As")
        {:ok, context}
      end

      then_ "the file is back on disk and Verify's warning has gone", context do
        assert_written_and_warning_gone(context)
        {:ok, context}
      end
    end
  end
end
