defmodule Quillex.SaveAsOntoAnOpenFileDoesNotAskSpex do
  @moduledoc """
  Save As onto a file that is open in another tab is refused at once, with
  no "Replace it?" prompt first.

  Before, the picker asked "… already exists. Replace it?" and then, Replace
  or not, the save failed with "that file is open in another tab": a
  question whose answer did nothing (QA B-239). The refusal itself is right;
  only the pointless question is gone.

  The picker starts in the working directory and its box takes a bare name,
  so the target is made there by a first Save As and removed afterwards.
  Real key events. Asserted on what the screen shows, the disk and
  `Quillex.Buffer`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  @target "save_as_open_elsewhere_target.txt"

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
      File.rm(Path.join(File.cwd!(), @target))
      AppReset.reset!()
    end)

    :ok
  end

  spex "Save As onto a file open in another tab",
    description: "refused straight away: no Replace? prompt, nothing written",
    tags: [:files, :save_as, :tabs, :regression] do
    scenario "the second tab tries to take the first tab's file" do
      given_ "one tab saved as the target file, a second untitled tab with other text",
             context do
        path = Path.join(File.cwd!(), @target)
        File.rm(path)
        AppReset.reset!()

        Enum.each(~w(f i r s t), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active().lines == ["first"] end)
        save_as_typed_name(@target)

        assert wait_until(fn -> match?({:ok, "first" <> _}, File.read(path)) end),
               "the first Save As did not write #{@target}"

        saved = File.read!(path)
        assert wait_until(fn -> active().ref.path == path and not active().ref.dirty? end)

        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active().ref.path == nil and active().lines == [""] end)
        Enum.each(~w(o t h e r), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active().lines == ["other"] end)
        {:ok, Map.merge(context, %{path: path, saved: saved})}
      end

      when_ "Save As takes the first tab's file name and Enter", context do
        save_as_typed_name(@target)
        {:ok, context}
      end

      then_ "it is refused at once: no Replace? prompt, the file untouched", context do
        assert wait_until(fn -> drawn?("open in another tab") end),
               "no 'open in another tab' refusal on screen (Replace? up: #{drawn?("Replace it?")})"

        refute drawn?("Replace it?"),
               "Save As asked 'Replace it?' about a file it cannot replace (open in another tab)"

        refute drawn?("File name:"), "the Save As picker is still up"
        assert File.read!(context.path) == context.saved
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
