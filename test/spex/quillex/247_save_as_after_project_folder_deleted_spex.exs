defmodule Quillex.SaveAsAfterProjectFolderDeletedSpex do
  @moduledoc """
  The folder the editor runs in is deleted under it (a removed git worktree,
  a deleted temp project): Save As still opens and rescues the unsaved text.

  The pickers asked the OS for the working directory with `File.cwd!()`,
  which raises once that folder is gone: Ctrl+Shift+S crashed the root scene,
  every restart crashed again, and the window went with every unsaved buffer
  (QA B-333). Real keys, as a person rescuing their work would press them.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys}

  defp wait_until(fun, attempts \\ 60)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(50)
      wait_until(fun, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    # The editor's working directory becomes a folder that is then removed.
    original = File.cwd!()
    doomed = Path.join(System.tmp_dir!(), "qlx_spex_doomed_#{System.os_time(:microsecond)}")
    File.mkdir_p!(doomed)
    File.cd!(doomed)
    File.rmdir!(doomed)
    name = "rescued#{System.os_time(:microsecond)}"

    on_exit(fn ->
      File.cd!(original)
      File.rm(Path.join(original, name))
      AppReset.reset!()
    end)

    {:ok, original: original, name: name}
  end

  spex "Save As after the project folder was deleted",
    description: "the picker opens and the unsaved text reaches the disk",
    tags: [:save_as, :hostile, :keyboard] do
    scenario "Ctrl+Shift+S, a new name, Enter" do
      given_ "unsaved text in a new buffer, and no working directory", context do
        RealKeys.letter("n", [:ctrl])
        Process.sleep(300)
        Enum.each(~w(r e s c u e), &RealKeys.letter(&1, []))
        assert {:error, :enoent} = File.cwd()
        {:ok, context}
      end

      when_ "the user presses Ctrl+Shift+S", context do
        RealKeys.letter("s", [:ctrl, :shift])
        {:ok, context}
      end

      then_ "Save As opens, and saving writes the text", context do
        assert wait_until(fn -> Query.text_visible?("File name:") end),
               "Save As did not open (the root scene crashed?)"

        RealKeys.letter("a", [:ctrl])
        Probes.send_text(context.name)
        Process.sleep(200)
        RealKeys.key(:key_enter)

        path = Path.join(context.original, context.name)

        assert wait_until(fn -> File.exists?(path) end),
               "nothing was written to #{path}"

        assert File.read!(path) == "rescue"
        refute Query.text_visible?("File name:"), "Save As is still up"
        {:ok, context}
      end
    end
  end
end
