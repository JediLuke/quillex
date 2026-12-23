defmodule Quillex.SaveAsKeepsItsBufferSpex do
  @moduledoc """
  Save As writes the buffer it was opened for, whatever happens behind it.

  Before, the dialog saved whichever buffer was active when Save was pressed
  (QA B-209). Ctrl+N while the Save As box was up opened a new buffer behind
  the modal and made it active, so Save wrote that EMPTY buffer under the
  chosen name, and the buffer with the text stayed untitled and unsaved.

  Keyboard only, real key events. Asserted on the disk and through
  `Quillex.Buffer`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  defp target, do: Path.join(File.cwd!(), "b209_save_as_target.txt")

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

  spex "Save As saves the buffer it was opened for",
    description: "Ctrl+N under the Save As dialog does not change what it writes",
    tags: [:files, :save_as, :data_loss, :keyboard, :regression] do
    scenario "Ctrl+N while the Save As box is up, then a name and Enter" do
      given_ "an untitled buffer holding \"dirty\"", context do
        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active().ref.path == nil and active().lines == [""] end)

        Enum.each(~w(d i r t y), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active().lines == ["dirty"] end)
        {:ok, Map.put(context, :ref, Quillex.Buffer.active_buf())}
      end

      when_ "we press Ctrl+Shift+S, then Ctrl+N, then type a new name and press Enter",
            context do
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("File name:") end), "Save As did not open"
        Process.sleep(600)

        RealKeys.letter("n", [:ctrl])
        Process.sleep(500)

        RealKeys.letter("a", [:ctrl])
        Probes.send_text(Path.basename(target()))
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file holds \"dirty\", and that buffer is now the file, saved", context do
        assert wait_until(fn -> File.exists?(target()) end), "nothing was written"

        assert File.read!(target()) in ["dirty", "dirty\n"],
               "Save As wrote the wrong buffer: #{inspect(File.read!(target()))}"

        saved =
          Enum.find(Quillex.Buffer.list(), fn ref -> snapshot(ref).lines == ["dirty"] end)

        assert saved, "the buffer holding \"dirty\" is gone"
        assert snapshot(saved).ref.path == target()
        {:ok, context}
      end
    end
  end
end
