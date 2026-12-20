defmodule Quillex.NoopEditStaysCleanSpex do
  @moduledoc """
  A delete key that removes nothing is not an edit, nor is pasting an empty
  clipboard (QA B-071).

  Backspace at the very start of a document, Delete at its very end and
  Ctrl+D on an empty buffer change no text. They used to mark the buffer
  unsaved anyway (a star on the tab, and Ctrl+W asking to save a file
  nobody changed), and to throw away the redo history (QA B-067).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  defp snapshot(ref) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot
  end

  defp dirty?(ref), do: Enum.find(Quillex.Buffer.list(), &(&1.uuid == ref.uuid)).dirty?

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

  defp open_lines(lines) do
    {:ok, ref} = Quillex.Buffer.new(%{name: "noop-edit.txt", data: lines})
    :ok = Quillex.Buffer.activate(ref)
    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    Process.sleep(500)
    refute dirty?(ref), "setup: the new buffer is already unsaved"
    ref
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Delete keys that remove nothing leave the buffer alone",
    description: "Backspace at the start, Delete at the end, Ctrl+D on nothing",
    tags: [:editing, :dirty_state, :keyboard] do
    scenario "Backspace at the start and Delete at the end of a clean buffer" do
      given_ "a clean two-line buffer", context do
        {:ok, Map.put(context, :ref, open_lines(["one", "two"]))}
      end

      when_ "Ctrl+Home, Backspace, then Ctrl+End, Delete", context do
        RealKeys.chord(:key_home, [:ctrl])
        RealKeys.key(:key_backspace)
        RealKeys.chord(:key_end, [:ctrl])
        RealKeys.key(:key_delete)

        assert wait_until(fn -> snapshot(context.ref).cursor == {2, 4} end),
               "the caret never reached the end: #{inspect(snapshot(context.ref).cursor)}"

        {:ok, context}
      end

      then_ "the text is the same and the buffer is still saved", context do
        assert snapshot(context.ref).lines == ["one", "two"]
        refute dirty?(context.ref), "a Backspace/Delete that removed nothing marked it unsaved"
        {:ok, context}
      end
    end

    scenario "Ctrl+D on an empty clean buffer" do
      given_ "a clean empty buffer", context do
        {:ok, Map.put(context, :ref, open_lines([""]))}
      end

      when_ "Ctrl+D", context do
        RealKeys.letter("d", [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "it is still empty and still saved", context do
        assert snapshot(context.ref).lines == [""]
        refute dirty?(context.ref), "Ctrl+D on an empty buffer marked it unsaved"
        {:ok, context}
      end
    end

    scenario "Backspace at the start keeps what Redo would bring back" do
      given_ "'x' typed at the end of 'one', then undone", context do
        ref = open_lines(["one"])
        RealKeys.chord(:key_end, [:ctrl])
        RealKeys.letter("x", [])
        assert wait_until(fn -> snapshot(ref).lines == ["onex"] end), "the x never arrived"
        RealKeys.letter("z", [:ctrl])
        assert wait_until(fn -> snapshot(ref).lines == ["one"] end), "Ctrl+Z did not undo"
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Ctrl+Home, Backspace, then Ctrl+Shift+Z", context do
        RealKeys.chord(:key_home, [:ctrl])
        RealKeys.key(:key_backspace)
        Process.sleep(200)
        RealKeys.letter("z", [:ctrl, :shift])
        {:ok, context}
      end

      then_ "redo brings the x back", context do
        assert wait_until(fn -> snapshot(context.ref).lines == ["onex"] end),
               "redo did nothing: #{inspect(snapshot(context.ref).lines)}"

        {:ok, context}
      end
    end

    # Pasting nothing is not an edit either: it used to insert "", marking
    # the buffer unsaved and saying "Pasted ''" (QA B-071).
    scenario "Ctrl+V with an empty clipboard" do
      given_ "a clean buffer and an empty clipboard", context do
        ref = open_lines(["one", "two"])
        # The test environment's clipboard is this file (config/test.exs).
        File.write!("/tmp/quillex_test_clipboard", "")
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Ctrl+End, Ctrl+V", context do
        RealKeys.chord(:key_end, [:ctrl])

        assert wait_until(fn -> snapshot(context.ref).cursor == {2, 4} end),
               "the caret never reached the end: #{inspect(snapshot(context.ref).cursor)}"

        RealKeys.letter("v", [:ctrl])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the text is the same and the buffer is still saved", context do
        assert snapshot(context.ref).lines == ["one", "two"]
        refute dirty?(context.ref), "pasting an empty clipboard marked it unsaved"
        {:ok, context}
      end
    end

    # Bytes that are not UTF-8 on the clipboard (binary data, a Latin-1
    # STRING target) went into the buffer and crashed the document pane
    # (QA B-073). A clipboard that is not text is refused, as opening a file
    # that is not text is.
    scenario "Ctrl+V with bytes on the clipboard that are not UTF-8" do
      given_ "a clean buffer and a clipboard holding invalid UTF-8", context do
        ref = open_lines(["one", "two"])
        # The test environment's clipboard is this file (config/test.exs).
        File.write!("/tmp/quillex_test_clipboard", <<"caf", 0xE9, " ", 0xFF, 0xFE>>)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Ctrl+End, Ctrl+V", context do
        RealKeys.chord(:key_end, [:ctrl])

        assert wait_until(fn -> snapshot(context.ref).cursor == {2, 4} end),
               "the caret never reached the end: #{inspect(snapshot(context.ref).cursor)}"

        RealKeys.letter("v", [:ctrl])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "nothing is inserted and the buffer is still saved", context do
        assert snapshot(context.ref).lines == ["one", "two"]
        refute dirty?(context.ref), "a refused paste marked the buffer unsaved"
        {:ok, context}
      end
    end
  end
end
