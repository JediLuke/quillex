defmodule Quillex.SaveAsOntoAFolderDoesNotAskSpex do
  @moduledoc """
  Save As onto a folder's name is refused at once, with no "Replace it?"
  prompt first.

  Before, typing `.` or a folder's name and pressing Enter asked "… already
  exists. Replace it? Replacing it overwrites the file in …" about the
  folder, and Replace then failed (QA B-240). Nothing was ever written; the
  prompt just offered to overwrite something that is not a file.

  The picker starts in the working directory and its box takes a bare name,
  so the folder is made there and removed afterwards. Real key events.
  Asserted on what the screen shows, the disk and `Quillex.Buffer`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  @target "save_as_folder_target"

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

  defp active do
    {:ok, buf} = Quillex.Buffer.fetch(Quillex.Buffer.active_buf())
    buf
  end

  defp drawn?(fragment),
    do: Enum.any?(ScriptInspector.extract_rendered_text(), &String.contains?(&1, fragment))

  defp save_as_typed_name(name) do
    RealKeys.letter("s", [:ctrl, :shift])
    assert wait_until(fn -> drawn?("File name:") end), "Ctrl+Shift+S did not open Save As"
    Process.sleep(400)
    Probes.send_keys("a", [:ctrl])
    Process.sleep(50)
    Probes.send_keys("backspace", [])
    Process.sleep(50)
    Probes.send_text(name)
    Process.sleep(200)
    RealKeys.key(:key_enter)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      File.rm_rf(Path.join(File.cwd!(), @target))
      AppReset.reset!()
    end)

    :ok
  end

  spex "Save As onto a folder's name",
    description: "refused straight away: no Replace? prompt, the folder untouched",
    tags: [:files, :save_as, :regression] do
    scenario "an untitled buffer is saved as a folder's name" do
      given_ "a folder in the picker's directory and an untitled buffer with text", context do
        path = Path.join(File.cwd!(), @target)
        File.rm_rf(path)
        File.mkdir_p!(Path.join(path, "inner"))
        AppReset.reset!()

        # reset! empties the buffer it keeps but not its path: after 200 that
        # buffer is still 200's saved file. Start from a buffer of our own.
        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active().ref.path == nil and active().lines == [""] end)
        Enum.each(~w(o t h e r), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active().lines == ["other"] end)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "Save As takes the folder's name and Enter", context do
        save_as_typed_name(@target)
        {:ok, context}
      end

      then_ "it is refused at once: no Replace? prompt, the folder as it was", context do
        assert wait_until(fn -> drawn?("Save failed") end),
               "no 'Save failed' on screen (Replace? up: #{drawn?("Replace it?")})"

        refute drawn?("Replace it?"),
               "Save As asked 'Replace it?' about a folder"

        # In words, not the C library's "illegal operation on a directory" (QA B-244).
        assert drawn?("Save failed: that is a folder, not a file")

        refute drawn?("File name:"), "the Save As picker is still up"
        assert File.dir?(Path.join(context.path, "inner"))
        assert active().ref.path == nil
        assert active().lines == ["other"]
        assert active().ref.dirty?

        # The keyboard is back in the document.
        RealKeys.letter("x", [])
        assert wait_until(fn -> active().lines == ["otherx"] end)
        {:ok, context}
      end
    end
  end
end
