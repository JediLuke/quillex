defmodule Quillex.ClosePromptSaveUnderSaveAsSpex do
  @moduledoc """
  Ctrl+W while the Save As box is up, then the close prompt's Save, saves
  under the name the user types.

  Before, the prompt's Save on an untitled buffer opened a SECOND Save As
  picker on top of the first (QA B-312). The name typed into the top one was
  ignored: the file was written as `untitled` and the buffer closed, so the
  user believed it was saved under their name.

  Keyboard only, real key events. Asserted on the disk and through
  `Quillex.Buffer`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  defp target, do: Path.join(File.cwd!(), "b312_close_save_as_target.txt")
  defp default_named, do: Path.join(File.cwd!(), "untitled")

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

  defp snapshot(ref) do
    {:ok, buf} = Quillex.Buffer.fetch(ref)
    buf
  end

  defp active, do: snapshot(Quillex.Buffer.active_buf())

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    File.rm(target())
    File.rm(default_named())

    on_exit(fn ->
      File.rm(target())
      File.rm(default_named())
      AppReset.reset!()
    end)

    :ok
  end

  spex "The close prompt's Save under Save As saves under the typed name",
    description: "Ctrl+W under the Save As dialog, Enter on the prompt, a name, Enter",
    tags: [:files, :save_as, :close, :keyboard, :regression] do
    scenario "Ctrl+W while the Save As box is up, then Save, a name and Enter" do
      given_ "an untitled buffer holding \"kept\"", context do
        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active().ref.path == nil and active().lines == [""] end)

        Enum.each(~w(k e p t), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active().lines == ["kept"] end)
        {:ok, Map.put(context, :ref, Quillex.Buffer.active_buf())}
      end

      when_ "we press Ctrl+Shift+S, Ctrl+W, Enter on the prompt, then type a name and press Enter",
            context do
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("File name:") end), "Save As did not open"
        Process.sleep(600)

        RealKeys.letter("w", [:ctrl])

        assert wait_until(fn -> Query.text_visible?("Unsaved Changes") end),
               "the close prompt did not open"

        Process.sleep(300)
        RealKeys.key(:key_enter)

        assert wait_until(fn -> not Query.text_visible?("Unsaved Changes") end),
               "the close prompt did not close"

        Process.sleep(600)

        RealKeys.letter("a", [:ctrl])
        Probes.send_text(Path.basename(target()))
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the typed name holds \"kept\", nothing is written as untitled, the buffer is closed",
            context do
        assert wait_until(fn -> File.exists?(target()) or File.exists?(default_named()) end),
               "nothing was written"

        refute File.exists?(default_named()),
               "Save wrote the buffer as `untitled`, not under the typed name"

        assert File.read!(target()) in ["kept", "kept\n"]

        assert wait_until(fn -> context.ref not in Quillex.Buffer.list() end),
               "the buffer stayed open"

        {:ok, context}
      end
    end
  end
end
