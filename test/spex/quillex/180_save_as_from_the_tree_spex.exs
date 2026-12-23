defmodule Quillex.SaveAsFromTheTreeSpex do
  @moduledoc """
  Save As opened while the file tree holds the keyboard takes the keyboard
  from the tree, and gives it to the document when it closes.

  Before, the dialog blurred only the document (QA B-215). The tree stayed
  focused behind the modal: the name box's arrows also moved and expanded
  rows in the tree, and Ctrl+S, still read as "the tree holds the keyboard",
  opened a SECOND Save As on top of the first. One Enter then saved the file
  and the dialog left underneath asked to replace the file just written.
  After a save the tree and the document both held the keyboard.

  Real key events, a mouse click on the tree. Asserted on the disk, through
  `Quillex.Buffer` and on what the screen shows.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  defp target, do: Path.join(File.cwd!(), "b215_tree_target.txt")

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

  defp toggle_file_nav_by_menu do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(600)
    # A tick box leaves the View menu open; Esc closes it.
    Probes.send_keys("escape", [])
    Process.sleep(300)
  end

  # A collapsed directory the tree shows, and one of its entries that nothing
  # on screen shows yet: drawn only while the directory is expanded.
  defp collapsed_dir_and_child do
    cwd = File.cwd!()
    rendered = ScriptInspector.extract_rendered_text()

    cwd
    |> File.ls!()
    |> Enum.filter(&(File.dir?(Path.join(cwd, &1)) and String.length(&1) in 4..14))
    |> Enum.filter(&(&1 in rendered))
    |> Enum.sort()
    |> Enum.find_value(fn dir ->
      cwd
      |> Path.join(dir)
      |> File.ls!()
      |> Enum.reject(&(String.starts_with?(&1, ".") or &1 in rendered))
      |> Enum.sort()
      |> case do
        [child | _] -> {dir, child}
        [] -> nil
      end
    end)
  end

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

  # An untitled buffer holding "dirty", the tree open with a collapsed
  # directory's row clicked (the tree holds the keyboard), and Save As opened
  # by its chord.
  defp save_as_from_the_tree(context) do
    AppReset.reset!()
    File.rm(target())
    Enum.each(~w(d i r t y), &RealKeys.letter(&1, []))
    assert wait_until(fn -> active().lines == ["dirty"] end)

    toggle_file_nav_by_menu()
    assert wait_until(fn -> collapsed_dir_and_child() != nil end), "the navigator did not open"
    {dir, child} = collapsed_dir_and_child()

    # The click expands the directory and hands the tree the keyboard: Left
    # in the tree would collapse it again.
    Probes.click_element("item_text_" <> Path.join(File.cwd!(), dir))
    assert wait_until(fn -> shown?(child) end), "the row click did not expand #{dir}"
    assert active().lines == ["dirty"], "the row click changed the document"

    RealKeys.letter("s", [:ctrl, :shift])
    assert wait_until(fn -> Query.text_visible?("File name:") end), "Save As did not open"
    Process.sleep(600)
    {:ok, Map.merge(context, %{ref: Quillex.Buffer.active_buf(), dir: dir, child: child})}
  end

  spex "Save As opened from the tree holds the keyboard",
    description: "Tree row clicked, Ctrl+Shift+S: keys go to the dialog, then the document",
    tags: [:files, :save_as, :file_nav, :focus, :keyboard, :regression] do
    scenario "Ctrl+S under Save As does not open a second Save As" do
      given_ "Save As opened while the tree holds the keyboard", context do
        save_as_from_the_tree(context)
      end

      when_ "we press Ctrl+S, then type a new name and press Enter", context do
        RealKeys.letter("s", [:ctrl])
        Process.sleep(600)
        dialogs = Enum.count(ScriptInspector.extract_rendered_text(), &(&1 == "File name:"))

        RealKeys.letter("a", [:ctrl])
        Probes.send_text(Path.basename(target()))
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, Map.put(context, :dialogs, dialogs)}
      end

      then_ "one dialog was up, the file holds \"dirty\", nothing is left asking", context do
        assert context.dialogs == 1, "Ctrl+S stacked #{context.dialogs - 1} more Save As"
        assert wait_until(fn -> File.exists?(target()) end), "nothing was written"
        assert File.read!(target()) in ["dirty", "dirty\n"]
        assert snapshot(context.ref).ref.path == target()
        Process.sleep(800)

        refute Query.text_visible?("already exists"),
               "a second Save As, stacked by Ctrl+S, asked to replace the file just written"

        refute Query.text_visible?("File name:"), "a second Save As was left up"
        {:ok, context}
      end
    end

    scenario "Left goes to the name box, and after the save to the document" do
      given_ "Save As opened while the tree holds the keyboard", context do
        save_as_from_the_tree(context)
      end

      when_ "we press Left, type a new name and press Enter", context do
        RealKeys.key(:key_left)
        Process.sleep(400)
        assert Query.text_visible?("File name:")

        assert shown?(context.child),
               "Left in the name box collapsed #{context.dir} in the tree behind the dialog"

        RealKeys.letter("a", [:ctrl])
        Probes.send_text(Path.basename(target()))
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file holds \"dirty\" and Left moves the document's caret only", context do
        assert wait_until(fn -> File.exists?(target()) end), "nothing was written"
        assert File.read!(target()) in ["dirty", "dirty\n"]
        assert wait_until(fn -> not Query.text_visible?("File name:") end)
        refute Query.text_visible?("already exists"), "a second dialog asked to replace it"
        assert snapshot(context.ref).ref.path == target()

        RealKeys.key(:key_end)
        RealKeys.key(:key_left)
        assert wait_until(fn -> active().cursor == {1, 5} end), "Left missed the document"
        Process.sleep(300)

        assert shown?(context.child),
               "Left after the save collapsed #{context.dir}: the tree still held the keyboard"

        {:ok, context}
      end
    end
  end
end
