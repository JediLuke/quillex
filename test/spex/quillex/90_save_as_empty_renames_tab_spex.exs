defmodule Quillex.SaveAsEmptyRenamesTabSpex do
  @moduledoc """
  Save As on a clean, empty untitled buffer renames its tab at once.

  Before, the tab bar was only rebuilt when the buffers, the active one, a
  dirty flag, an external change or the preview tab changed: never a name.
  Save As of a buffer with text flips it from dirty to clean, so its tab
  followed; an empty untitled buffer is clean before and after, so its tab
  kept saying "untitled" until the next keystroke (QA B-042).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @name "empty_save_probe.txt"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    fresh_untitled_buffer!()

    on_exit(fn ->
      AppReset.reset!()
      File.rm(Path.join(File.cwd!(), @name))
    end)

    :ok
  end

  defp wait_until(fun, attempts \\ 20)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  # AppReset.reset!/0 keeps the first buffer and empties it, which leaves it
  # DIRTY if an earlier spex typed into it (it ran after 82 in the shift 24
  # full run: `refute buf.ref.dirty?`). This spex needs a clean, empty
  # untitled buffer, so make a fresh one and discard every other. If an old
  # buffer still held "untitled", the fresh one is "untitled-2": go again.
  defp fresh_untitled_buffer! do
    {:ok, fresh} = Quillex.Buffer.new()

    for ref <- Quillex.Buffer.list(),
        ref.uuid != fresh.uuid,
        do: :ok = Quillex.Buffer.close(ref, :discard)

    if fresh.name != "untitled", do: fresh_untitled_buffer!()
    Process.sleep(300)
  end

  defp only_buffer do
    [ref] = Quillex.Buffer.list()
    {:ok, buf} = Quillex.Buffer.fetch(ref)
    buf
  end

  spex "Save As renames the tab of an empty buffer",
    description: "Ctrl+Shift+S on a clean, empty untitled buffer: the tab takes the new name",
    tags: [:files, :save_as, :tabs, :regression] do
    scenario "A clean, empty untitled buffer is saved under a new name" do
      given_ "one clean, empty untitled buffer", context do
        buf = only_buffer()
        assert buf.lines == [""]
        refute buf.ref.dirty?
        assert wait_until(fn -> SemanticHelpers.get_tab_labels() == ["untitled"] end)
        {:ok, context}
      end

      when_ "we Save As with Ctrl+Shift+S, a new name and Enter", context do
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("Cancel") end), "Save As did not open"
        # The picker is up before its filename field has the keyboard.
        Process.sleep(600)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(@name)
        Process.sleep(200)
        Probes.send_keys("enter", [])
        {:ok, context}
      end

      then_ "the file is written and the tab reads the new name", context do
        path = Path.join(File.cwd!(), @name)
        assert wait_until(fn -> File.exists?(path) end), "Save As wrote nothing"
        assert wait_until(fn -> only_buffer().ref.name == @name end)

        assert wait_until(fn -> SemanticHelpers.get_tab_labels() == [@name] end),
               "the tab still reads #{inspect(SemanticHelpers.get_tab_labels())}"

        {:ok, context}
      end
    end
  end
end
