defmodule Quillex.TreeRenameClickSpex do
  @moduledoc """
  A click in the file tree's rename box places the caret, and Shift+click
  selects up to it (QA B-197).

  B-119 stopped a click on the row being renamed from opening the file, by
  swallowing it: the click then did nothing at all, so the name could only be
  edited from the keyboard. Every other one-line field (find, replace, Save
  As) places the caret on a click.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    dir = Path.join(File.cwd!(), "b197")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "first.txt"), "first")
    File.write!(Path.join(dir, "second.txt"), "second")

    on_exit(fn ->
      File.rm_rf!(dir)
      AppReset.reset!()
    end)

    {:ok, dir: dir}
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

  spex "a click in the tree's rename box places the caret",
    tags: [:file_tree, :mouse, :one_line_field, :qa] do
    scenario "a click before the first letter, then Q, renames first.txt Qfirst.txt" do
      given_ "the tree open on b197/, the rename box open on first.txt (caret at the end)",
             context do
        toggle_file_nav()
        assert wait_until(fn -> shown?(context.dir) end), "setup: the tree never showed b197/"
        Probes.click_element("item_text_#{context.dir}")
        file = Path.join(context.dir, "first.txt")
        assert wait_until(fn -> shown?(file) end), "setup: the click did not open b197/"
        Process.sleep(300)
        open_rename(file)
        {:ok, Map.put(context, :file, file)}
      end

      when_ "we click just inside the box's left edge, type Q and press Enter", context do
        {left, y} = label_left(context.file)
        Probes.click(round(left + 3), round(y))
        Process.sleep(300)
        RealKeys.letter("q", [:shift])
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "first.txt is renamed Qfirst.txt, not first.txtQ", context do
        assert renamed?(context.dir, "Qfirst.txt"),
               "no b197/Qfirst.txt: the folder holds #{inspect(File.ls!(context.dir))}"

        assert File.read!(Path.join(context.dir, "Qfirst.txt")) == "first"
        {:ok, context}
      end
    end

    scenario "click before the name, Shift+click past its end, then Q replaces it all" do
      given_ "the rename box open on second.txt", context do
        file = Path.join(context.dir, "second.txt")
        assert wait_until(fn -> shown?(file) end), "setup: second.txt is not in the tree"
        open_rename(file)
        {:ok, Map.put(context, :file, file)}
      end

      when_ "we click at the start, Shift+click in the box past the name, type Q, Enter",
            context do
        {left, y} = label_left(context.file)
        Probes.click(round(left + 3), round(y))
        Process.sleep(300)
        RealKeys.shift_click(round(left + 150), round(y))
        Process.sleep(300)
        RealKeys.letter("q", [:shift])
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "second.txt is renamed Q", context do
        assert renamed?(context.dir, "Q"),
               "no b197/Q: the folder holds #{inspect(File.ls!(context.dir))}"

        assert File.read!(Path.join(context.dir, "Q")) == "second"
        {:ok, context}
      end
    end
  end
end
