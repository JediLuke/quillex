defmodule Quillex.TreeRenameSelectKeysSpex do
  @moduledoc """
  Shift and Ctrl work with ←, →, Home and End in the file tree's rename box
  (QA B-193).

  The box is SideNav's own one-line editor, and its arrow, Home and End
  clauses ignored the modifiers: Shift+Home moved the caret and selected
  nothing, so a new name typed after it was put in front of the old one;
  Ctrl+← stepped one letter, not a word. Every other one-line field (find,
  replace, Save As) has done both since B-172 / B-173.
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
    dir = Path.join(File.cwd!(), "b193")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "first.txt"), "first")
    File.write!(Path.join(dir, "name.txt"), "name")
    File.write!(Path.join(dir, "my old name.txt"), "spaced")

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

  defp renamed?(dir, name), do: wait_until(fn -> File.exists?(Path.join(dir, name)) end)

  spex "the tree's rename box selects with Shift and steps words with Ctrl",
    tags: [:file_tree, :keyboard, :mouse, :one_line_field, :qa] do
    scenario "End, Shift+Home, then Q replaces the whole name" do
      given_ "the tree open on b193/, the rename box open on first.txt", context do
        toggle_file_nav()
        assert wait_until(fn -> shown?(context.dir) end), "setup: the tree never showed b193/"
        Probes.click_element("item_text_#{context.dir}")
        file = Path.join(context.dir, "first.txt")
        assert wait_until(fn -> shown?(file) end), "setup: the click did not open b193/"
        Process.sleep(300)
        open_rename(file)
        {:ok, context}
      end

      when_ "we press End, Shift+Home, type Q and press Enter", context do
        RealKeys.key(:key_end)
        RealKeys.shift(:key_home)
        RealKeys.letter("q", [:shift])
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "first.txt is renamed Q, not Qfirst.txt", context do
        assert renamed?(context.dir, "Q"),
               "no b193/Q: the folder holds #{inspect(File.ls!(context.dir))}"

        assert File.read!(Path.join(context.dir, "Q")) == "first"
        {:ok, context}
      end
    end

    scenario "Shift+← ×4 selects `.txt`" do
      given_ "the rename box open on name.txt (the caret at the end)", context do
        file = Path.join(context.dir, "name.txt")
        assert wait_until(fn -> shown?(file) end), "setup: name.txt is not in the tree"
        open_rename(file)
        {:ok, context}
      end

      when_ "we press Shift+← four times, type .md and press Enter", context do
        for _ <- 1..4, do: RealKeys.shift(:key_left)
        RealKeys.key(:key_dot, ".")
        RealKeys.letter("m", [])
        RealKeys.letter("d", [])
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "name.txt is renamed name.md", context do
        assert renamed?(context.dir, "name.md"),
               "no b193/name.md: the folder holds #{inspect(File.ls!(context.dir))}"

        {:ok, context}
      end
    end

    scenario "Ctrl+← twice, then Ctrl+Shift+→ selects the word `old `" do
      given_ "the rename box open on `my old name.txt`", context do
        file = Path.join(context.dir, "my old name.txt")
        assert wait_until(fn -> shown?(file) end), "setup: `my old name.txt` is not in the tree"
        open_rename(file)
        {:ok, context}
      end

      when_ "we press Ctrl+← twice, Ctrl+Shift+→, type `new ` and press Enter", context do
        RealKeys.chord(:key_left, [:ctrl])
        RealKeys.chord(:key_left, [:ctrl])
        RealKeys.chord(:key_right, [:ctrl, :shift])
        for c <- ~w(n e w), do: RealKeys.letter(c, [])
        RealKeys.key(:key_space, " ")
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file is renamed `my new name.txt`", context do
        assert renamed?(context.dir, "my new name.txt"),
               "no `my new name.txt`: the folder holds #{inspect(File.ls!(context.dir))}"

        assert File.read!(Path.join(context.dir, "my new name.txt")) == "spaced"
        {:ok, context}
      end
    end
  end
end
