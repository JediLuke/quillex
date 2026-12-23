defmodule Quillex.SaveOntoAFifoSpex do
  @moduledoc """
  Save As onto a FIFO says it cannot, instead of hanging the editor.

  QA B-236 (lead, shift 20261017-164501): every save is a `File.write`, run in
  the root scene. Opening a FIFO to write waits for a reader that never
  comes, so Save As onto one froze the editor, holding the node's file
  server: no other file could be opened or saved. B-105 guarded the read
  side only. Since B-240 the picker no longer asks "Replace it?" about a
  name that is not a regular file: Enter goes straight to the refusal.

  The FIFO is made in the picker's folder (the working directory) and
  removed afterwards. A run that hangs is released by a raw reader (no file
  server), so the rest of the suite is not wedged behind it.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  @fifo "b236_a_fifo"
  @message "Save failed: not a regular file"

  defp fifo, do: Path.join(File.cwd!(), @fifo)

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

  # The app's save is stuck opening the FIFO to write: open its read end
  # without the file server, drain it, and the write finishes. The path is
  # taken before the save: File.cwd!/0 also waits on the stuck file server.
  defp release_stuck_writer(path) do
    {:ok, reader} = :file.open(String.to_charlist(path), [:read, :raw, :binary])
    _ = :file.read(reader, 65_536)
    :ok = :file.close(reader)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    File.rm(fifo())
    {_, 0} = System.cmd("mkfifo", [fifo()])

    on_exit(fn ->
      File.rm(fifo())
      AppReset.reset!()
    end)

    :ok
  end

  spex "Save As onto a FIFO fails in words, and the editor keeps working",
    description: "Ctrl+Shift+S, the FIFO's name, Enter, Replace",
    tags: [:files, :save_as, :hostile, :regression] do
    scenario "an untitled buffer saved as b236_a_fifo" do
      given_ "an untitled buffer holding \"secret\"", context do
        RealKeys.letter("n", [:ctrl])

        assert wait_until(fn ->
                 buf = snapshot(Quillex.Buffer.active_buf())
                 buf.ref.path == nil and buf.lines == [""]
               end)

        Enum.each(~w(s e c r e t), &RealKeys.letter(&1, []))
        assert wait_until(fn -> snapshot(Quillex.Buffer.active_buf()).lines == ["secret"] end)
        {:ok, Map.merge(context, %{ref: Quillex.Buffer.active_buf(), fifo: fifo()})}
      end

      when_ "we press Ctrl+Shift+S, type the FIFO's name and press Enter", context do
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("File name:") end), "Save As did not open"
        Process.sleep(600)

        RealKeys.letter("a", [:ctrl])
        Probes.send_text(@fifo)
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the status line says why, and the buffer keeps its edits unsaved", context do
        said? = wait_until(fn -> Query.text_visible?(@message) end, 50)
        unless said?, do: release_stuck_writer(context.fifo)

        buf = snapshot(context.ref)

        assert said?, "Save As onto a FIFO said nothing within 5 s (the editor hung on the write)"

        refute Query.text_visible?("#{@fifo} already exists. Replace it?"),
               "Save As asked 'Replace it?' about a FIFO (B-240)"

        assert buf.lines == ["secret"]
        assert buf.ref.dirty?, "the buffer was marked saved"
        assert buf.ref.path == nil, "the buffer was bound to the FIFO: #{inspect(buf.ref.path)}"
        {:ok, context}
      end

      then_ "the next keystroke still lands in the buffer", context do
        RealKeys.letter("x", [])

        assert wait_until(fn -> snapshot(context.ref).lines == ["secretx"] end),
               "typing after the failed save went nowhere: #{inspect(snapshot(context.ref).lines)}"

        {:ok, context}
      end
    end
  end
end
