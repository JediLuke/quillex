defmodule Quillex.DeletedBufferSurvivesANewFileSpex do
  @moduledoc """
  A deleted file's buffer is not replaced by the next file at its path.

  When an open file is deleted on disk, its buffer is kept ("buffer
  preserved"): it is the only copy of that text, and closing it asks first.
  A different file then arriving at the same path (here: another program
  writing it) was reloaded over it like any clean buffer, with its undo
  history wiped, so the preserved text was gone for good, and Ctrl+Z could
  not bring it back (QA B-253). (Save As onto that name is refused: "that
  file is open in another tab".)

  The deletion and the new file are another program's, done on disk; Ctrl+Z
  is a real key. Asserted on the buffers and on the disk.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, FileOpener, RealKeys}

  @name "b253_preserved.txt"

  defp path, do: Path.join(File.cwd!(), @name)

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

  defp listed(uuid), do: Enum.find(Quillex.Buffer.list(), &(&1.uuid == uuid))

  defp lines(uuid) do
    {:ok, buf} = Quillex.Buffer.fetch(listed(uuid))
    buf.lines
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      RealKeys.key(:key_esc)
      AppReset.reset!()
      File.rm(path())
    end)

    :ok
  end

  spex "A deleted file's preserved buffer survives a new file at its path",
    description:
      "delete an open file on disk, another program writes a new file there: the buffer keeps its text",
    tags: [:external_sync, :data_loss, :regression] do
    scenario "an open file is deleted on disk, then a different file appears at its path" do
      given_ "an open file whose file was deleted on disk, its buffer preserved", context do
        File.write!(path(), "only copy\n")
        :ok = FileOpener.open_file(path())

        assert wait_until(fn -> Quillex.Buffer.active_buf().path == path() end),
               "setup: the file did not open"

        uuid = Quillex.Buffer.active_buf().uuid

        File.rm!(path())

        assert wait_until(fn -> listed(uuid).external_change == :deleted end),
               "setup: the deletion was never noticed"

        {:ok, Map.put(context, :uuid, uuid)}
      end

      when_ "another program writes a different file at its path", context do
        File.write!(path(), "someone else\n")
        # Past two of the watcher's 500 ms polls.
        Process.sleep(1_500)
        {:ok, context}
      end

      then_ "the first buffer still holds its text, and closing it would ask", context do
        assert hd(lines(context.uuid)) == "only copy",
               "the preserved buffer was replaced by the new file: #{inspect(lines(context.uuid))}"

        assert Quillex.Buffer.unsaved?(listed(context.uuid)),
               "the preserved buffer would now close without asking"

        assert File.read!(path()) =~ "someone else"
        {:ok, context}
      end

      then_ "Ctrl+Z on it does not throw the text away either", context do
        RealKeys.letter("z", [:ctrl])
        Process.sleep(400)

        assert hd(lines(context.uuid)) == "only copy",
               "Ctrl+Z changed the preserved buffer: #{inspect(lines(context.uuid))}"

        {:ok, context}
      end
    end
  end
end
