defmodule Quillex.TreeRenameHeldKeysSpex do
  @moduledoc """
  Held keys repeat in the file tree's rename box (QA B-194).

  The box's Backspace, Delete, ←, →, Home and End clauses took only the
  first press (`key_state` 1), so a key repeat (`key_state` 2, as GLFW sends
  it while a key is held) fell through and did nothing: a held Backspace
  cleared one letter. The find bar and the document repeat.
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
    dir = Path.join(File.cwd!(), "b194")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "abcdefgh.txt"), "held")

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

  spex "held keys repeat in the tree's rename box",
    tags: [:file_tree, :keyboard, :mouse, :key_repeat, :qa] do
    scenario "Hold ← for four steps, then Backspace for three" do
      given_ "the tree open on b194/, the rename box open on abcdefgh.txt", context do
        toggle_file_nav()
        assert wait_until(fn -> shown?(context.dir) end), "setup: the tree never showed b194/"
        Probes.click_element("item_text_#{context.dir}")
        file = Path.join(context.dir, "abcdefgh.txt")
        assert wait_until(fn -> shown?(file) end), "setup: the click did not open b194/"
        Process.sleep(300)
        open_rename(file)
        {:ok, context}
      end

      when_ "we press End, hold ← (press + 3 repeats), hold Backspace (press + 2 repeats), Enter",
            context do
        RealKeys.key(:key_end)
        RealKeys.hold(:key_left, 3)
        RealKeys.hold(:key_backspace, 2)
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file is renamed abcde.txt: every repeat moved or deleted", context do
        assert wait_until(fn -> File.exists?(Path.join(context.dir, "abcde.txt")) end),
               "no b194/abcde.txt: the folder holds #{inspect(File.ls!(context.dir))}"

        assert File.read!(Path.join(context.dir, "abcde.txt")) == "held"
        {:ok, context}
      end
    end
  end
end
