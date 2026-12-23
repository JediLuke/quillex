defmodule Quillex.SaveThenTypeSpex do
  @moduledoc """
  Quillex's own save is never reported as somebody else's edit.

  The file watcher remembers what was on disk and polls every 500 ms. Saving
  with Ctrl+S and carrying on typing before the next poll left the watcher
  comparing a dirty buffer with a file it had not seen yet, so it decided
  another program had changed the file: the tab grew a `!`, the status bar
  turned orange with "changed on disk; unsaved edits preserved" (QA B-015).

  The keys are sent the way a keyboard sends them, back to back, and the
  scenario then waits for the real poller instead of calling its test hook.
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

  spex "Typing straight after Ctrl+S is not an external change",
    description: "The watcher recognises the file Quillex itself just wrote",
    tags: [:files, :external_sync, :save] do
    scenario "Ctrl+S, then a letter before the watcher's next poll" do
      given_ "an open file with the caret at the end of its text", context do
        path =
          Path.join(
            System.tmp_dir!(),
            "quillex_save_then_type_spex_#{System.unique_integer([:positive])}.txt"
          )

        File.write!(path, "saved")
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

        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 400), trunc(fy + 16))
        Process.sleep(300)
        RealKeys.letter("a", [])
        Process.sleep(300)

        assert {:ok, %{lines: ["saveda"]}} = Quillex.Buffer.fetch(buffer_for(path))

        {:ok, context |> Map.put(:path, path) |> Map.put(:name, name)}
      end

      when_ "the user saves and types the next letter at once", context do
        RealKeys.letter("s", [:ctrl])
        RealKeys.letter("b", [])
        # Several polls of the 500 ms watcher.
        Process.sleep(1_800)
        {:ok, context}
      end

      then_ "the save landed, the letter is unsaved, and nothing claims a conflict",
            context do
        assert File.read!(context.path) == "saveda"

        ref = buffer_for(context.path)
        assert {:ok, %{lines: ["savedab"]}} = Quillex.Buffer.fetch(ref)
        assert ref.dirty?, "the unsaved letter must keep the buffer dirty"

        assert ref.external_change == nil,
               "Quillex's own save was flagged as an external change: " <>
                 inspect(ref.external_change)

        refute "! #{context.name}" in SemanticHelpers.get_tab_labels(),
               "the tab shows the external-change marker"

        refute ScenicMcp.Query.text_visible?("changed on disk"),
               "a 'changed on disk' warning is showing for Quillex's own save"

        {:ok, context}
      end
    end
  end
end
