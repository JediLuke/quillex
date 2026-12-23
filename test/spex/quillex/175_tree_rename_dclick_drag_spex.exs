defmodule Quillex.TreeRenameDoubleClickDragSpex do
  @moduledoc """
  In the file tree's rename box a double-click selects the word under the
  pointer and a drag selects from the press to the pointer (QA B-203).

  B-197 made a press place the caret and Shift+click select, but the press
  was all the box heard: a second press only placed the caret again, and a
  drag moved nothing, so typing went into the middle of the old name. The
  find bar and the Save As name box (B-118, spex 122) do both. The word is
  the one-line TextField's double-click word, a run of `\\w`: in `one.txt`
  it is `one`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    dir = Path.join(File.cwd!(), "b203")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "one.txt"), "one")
    File.write!(Path.join(dir, "two.txt"), "two")

    on_exit(fn ->
      File.rm_rf!(dir)
      AppReset.reset!()
    end)

    {:ok, dir: dir}
  end

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  # By mouse, as a user does it: right-click the row, then Rename.
  defp open_rename(path) do
    {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{path}")
    ScenicMcp.Tools.handle_mouse_click(%{"x" => x, "y" => y, "button" => "right"})
    Process.sleep(400)
    {:ok, {rx, ry}} = SemanticProbe.screen_centre({:context_action, :rename})
    Probes.click(rx, ry)
    Process.sleep(400)
  end

  # The row's label area: its left edge is where the rename box begins (the
  # name itself is drawn 5 px further in), and it runs to the row's end.
  defp label_left(path) do
    {:ok, {cx, cy}} = SemanticProbe.screen_centre("item_text_#{path}")
    %{entry: %{screen_bounds: %{width: w}}} = SemanticProbe.dump("item_text_#{path}")
    {cx - w / 2, cy}
  end

  defp renamed?(dir, name), do: wait_until(fn -> File.exists?(Path.join(dir, name)) end)

  spex "a double-click or a drag in the tree's rename box selects",
    tags: [:file_tree, :mouse, :one_line_field, :qa] do
    scenario "a double-click on the stem, then Q, renames one.txt Q.txt" do
      given_ "the tree open on b203/, the rename box open on one.txt (caret at the end)",
             context do
        toggle_file_nav()
        assert wait_until(fn -> shown?(context.dir) end), "setup: the tree never showed b203/"
        Probes.click_element("item_text_#{context.dir}")
        file = Path.join(context.dir, "one.txt")
        assert wait_until(fn -> shown?(file) end), "setup: the click did not open b203/"
        Process.sleep(300)
        open_rename(file)
        {:ok, Map.put(context, :file, file)}
      end

      when_ "we double-click on the o of one, type Q and press Enter", context do
        {left, y} = label_left(context.file)
        Probes.click(round(left + 9), round(y))
        Probes.click(round(left + 9), round(y))
        Process.sleep(300)
        RealKeys.letter("q", [:shift])
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "one.txt is renamed Q.txt (the stem replaced, the extension kept)", context do
        assert renamed?(context.dir, "Q.txt"),
               "no b203/Q.txt: the folder holds #{inspect(File.ls!(context.dir))}"

        assert File.read!(Path.join(context.dir, "Q.txt")) == "one"
        {:ok, context}
      end
    end

    scenario "a drag from before the name to past its end, then W, renames two.txt W" do
      given_ "the rename box open on two.txt", context do
        file = Path.join(context.dir, "two.txt")
        assert wait_until(fn -> shown?(file) end), "setup: two.txt is not in the tree"
        open_rename(file)
        {:ok, Map.put(context, :file, file)}
      end

      when_ "we press at the box's left edge, drag right past the name, release, type W",
            context do
        {left, y} = label_left(context.file)
        {x0, x1, row} = {round(left + 3), round(left + 150), round(y)}
        Probes.mouse_down(x0, row)
        Process.sleep(100)
        for step <- 1..6, do: Probes.send_mouse_move(x0 + div((x1 - x0) * step, 6), row)
        Process.sleep(100)
        Probes.mouse_up(x1, row)
        Process.sleep(300)
        RealKeys.letter("w", [:shift])
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "two.txt is renamed W, not Wtwo.txt", context do
        assert renamed?(context.dir, "W"),
               "no b203/W: the folder holds #{inspect(File.ls!(context.dir))}"

        assert File.read!(Path.join(context.dir, "W")) == "two"
        {:ok, context}
      end
    end
  end
end
