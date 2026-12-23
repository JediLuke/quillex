defmodule Quillex.SaveAsKeepsTheKeyboardSpex do
  @moduledoc """
  A prompt closed on top of the Save As dialog gives the keyboard back to it.

  Ctrl+W on the buffer behind an open Save As stacks the "Unsaved Changes"
  prompt on the dialog. Cancelling that prompt handed the keyboard to the
  DOCUMENT while the Save As dialog was still up (QA B-211): the file name
  the user then typed went into the buffer behind the modal, and Enter both
  added a newline there and pressed the dialog's Save.

  Real key events, a real click on Cancel. Asserted on the disk and through
  `Quillex.Buffer`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  defp target, do: Path.join(File.cwd!(), "b211_save_as_target.txt")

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

    on_exit(fn ->
      File.rm(target())
      AppReset.reset!()
    end)

    :ok
  end

  spex "Save As keeps the keyboard after a prompt stacked on it closes",
    description: "Ctrl+W under Save As, Cancel: the typed name goes into the dialog",
    tags: [:files, :save_as, :focus, :keyboard, :regression] do
    scenario "Ctrl+W while the Save As box is up, Cancel, then a name and Enter" do
      given_ "an untitled buffer holding \"dirty\"", context do
        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active().ref.path == nil and active().lines == [""] end)

        Enum.each(~w(d i r t y), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active().lines == ["dirty"] end)
        {:ok, Map.put(context, :ref, Quillex.Buffer.active_buf())}
      end

      when_ "we press Ctrl+Shift+S, Ctrl+W, click Cancel, then type a new name and press Enter",
            context do
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("File name:") end), "Save As did not open"
        Process.sleep(600)

        RealKeys.letter("w", [:ctrl])

        assert wait_until(fn -> Query.text_visible?("Unsaved Changes") end),
               "Ctrl+W asked nothing"

        Process.sleep(300)
        Probes.click_element("unsaved_prompt_btn_cancel")
        assert wait_until(fn -> not Query.text_visible?("Unsaved Changes") end)
        Process.sleep(300)

        RealKeys.letter("a", [:ctrl])
        Probes.send_text(Path.basename(target()))
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the buffer behind the dialog got none of it", context do
        Process.sleep(300)

        assert snapshot(context.ref).lines == ["dirty"],
               "the name went into the document: #{inspect(snapshot(context.ref).lines)}"

        {:ok, context}
      end

      then_ "the file holds \"dirty\", and that buffer is now the file, saved", context do
        assert wait_until(fn -> File.exists?(target()) end), "nothing was written"
        assert File.read!(target()) in ["dirty", "dirty\n"]
        assert snapshot(context.ref).ref.path == target()
        {:ok, context}
      end
    end

    scenario "Ctrl+W while the Save As box is up, Discard: the dialog closes with its buffer" do
      given_ "an untitled buffer holding \"gone\", with Save As open for it", context do
        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active().ref.path == nil and active().lines == [""] end)

        Enum.each(~w(g o n e), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active().lines == ["gone"] end)

        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("File name:") end), "Save As did not open"
        Process.sleep(600)
        {:ok, Map.put(context, :ref, Quillex.Buffer.active_buf())}
      end

      when_ "we press Ctrl+W and click Discard", context do
        RealKeys.letter("w", [:ctrl])

        assert wait_until(fn -> Query.text_visible?("Unsaved Changes") end),
               "Ctrl+W asked nothing"

        Process.sleep(300)
        Probes.click_element("unsaved_prompt_btn_discard")
        {:ok, context}
      end

      then_ "the buffer is closed and no Save As is left offering to save it", context do
        assert wait_until(fn ->
                 context.ref.uuid not in Enum.map(Quillex.Buffer.list(), & &1.uuid)
               end),
               "Discard did not close the buffer"

        # Its Save could only fail: the buffer it was for is gone (QA B-213).
        assert wait_until(fn -> not Query.text_visible?("File name:") end),
               "the Save As dialog outlived the buffer it was opened for"

        {:ok, context}
      end

      then_ "the next keystroke lands in the buffer now in front", context do
        [before] = active().lines
        RealKeys.letter("x", [])

        assert wait_until(fn -> active().lines == [before <> "x"] end),
               "typing after Discard went nowhere: #{inspect(active().lines)}"

        {:ok, context}
      end
    end
  end
end
