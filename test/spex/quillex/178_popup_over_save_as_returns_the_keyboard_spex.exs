defmodule Quillex.PopupOverSaveAsReturnsTheKeyboardSpex do
  @moduledoc """
  The file finder closed on top of the Save As dialog gives the keyboard
  back to it.

  Ctrl+P (Search Filename) opens its popup on top of an open Save As.
  Closing it with Escape handed the keyboard to the DOCUMENT while the Save
  As dialog was still up, its name box drawn focused (QA B-214, the popup's
  half of B-211): the file name the user then typed went into the buffer
  behind the modal.

  Real key events. Asserted on the disk and through `Quillex.Buffer`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  defp target(tag), do: Path.join(File.cwd!(), "b214_#{tag}_target.txt")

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

  defp shown?(text), do: text in ScriptInspector.extract_rendered_text()

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    File.rm(target("finder"))

    on_exit(fn ->
      File.rm(target("finder"))
      AppReset.reset!()
    end)

    :ok
  end

  # An untitled buffer holding "dirty", with Save As open for it.
  defp save_as_open(context) do
    RealKeys.letter("n", [:ctrl])
    assert wait_until(fn -> active().ref.path == nil and active().lines == [""] end)

    Enum.each(~w(d i r t y), &RealKeys.letter(&1, []))
    assert wait_until(fn -> active().lines == ["dirty"] end)

    RealKeys.letter("s", [:ctrl, :shift])
    assert wait_until(fn -> Query.text_visible?("File name:") end), "Save As did not open"
    Process.sleep(600)
    {:ok, Map.put(context, :ref, Quillex.Buffer.active_buf())}
  end

  # Open a popup with `letter` + Ctrl, close it with Escape, then type a name
  # and press Enter: all of it meant for the Save As dialog.
  defp popup_then_name(context, letter, title, tag) do
    RealKeys.letter(letter, [:ctrl])
    assert wait_until(fn -> shown?(title) end), "Ctrl+#{letter} did not open #{title}"
    Process.sleep(300)

    RealKeys.key(:key_esc)
    assert wait_until(fn -> not shown?(title) end), "Escape did not close #{title}"
    assert Query.text_visible?("File name:"), "Escape closed the Save As dialog too"
    Process.sleep(300)

    RealKeys.letter("a", [:ctrl])
    Probes.send_text(Path.basename(target(tag)))
    Process.sleep(200)
    RealKeys.key(:key_enter)
    {:ok, context}
  end

  defp buffer_untouched_and_saved(context, tag) do
    Process.sleep(300)

    assert snapshot(context.ref).lines == ["dirty"],
           "the name went into the document: #{inspect(snapshot(context.ref).lines)}"

    assert wait_until(fn -> File.exists?(target(tag)) end), "nothing was written"
    assert File.read!(target(tag)) in ["dirty", "dirty\n"]
    assert snapshot(context.ref).ref.path == target(tag)
    {:ok, context}
  end

  spex "Save As keeps the keyboard after the file finder stacked on it closes",
    description: "Ctrl+P under Save As, Escape: the typed name goes into the dialog",
    tags: [:files, :save_as, :focus, :keyboard, :regression] do
    scenario "Search Filename (Ctrl+P) over Save As, Escape, then a name and Enter" do
      given_ "an untitled buffer holding \"dirty\", with Save As open for it", context do
        save_as_open(context)
      end

      when_ "we press Ctrl+P, Escape, then type a new name and press Enter", context do
        popup_then_name(context, "p", "Search files by name", "finder")
      end

      then_ "the buffer got none of it, and the file holds \"dirty\"", context do
        buffer_untouched_and_saved(context, "finder")
      end
    end
  end
end
