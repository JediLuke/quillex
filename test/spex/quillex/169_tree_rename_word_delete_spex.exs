defmodule Quillex.TreeRenameWordDeleteSpex do
  @moduledoc """
  Ctrl+Backspace and Ctrl+Delete delete a word in the file tree's rename box
  (QA B-195), as in the find bar, the replace field and Save As.

  The box's Backspace and Delete clauses ignored the modifiers, so both
  deleted one character.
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
    dir = Path.join(File.cwd!(), "b195")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "alpha beta gamma.txt"), "words")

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

  spex "Ctrl+Backspace / Ctrl+Delete delete a word in the tree's rename box",
    tags: [:file_tree, :keyboard, :mouse, :one_line_field, :qa] do
    scenario "End, Ctrl+Backspace, Home, Ctrl+Delete, End, type z.md, Enter" do
      given_ "the tree open on b195/, the rename box open on `alpha beta gamma.txt`", context do
        toggle_file_nav()
        assert wait_until(fn -> shown?(context.dir) end), "setup: the tree never showed b195/"
        Probes.click_element("item_text_#{context.dir}")
        file = Path.join(context.dir, "alpha beta gamma.txt")
        assert wait_until(fn -> shown?(file) end), "setup: the click did not open b195/"
        Process.sleep(300)
        open_rename(file)
        {:ok, context}
      end

      when_ "we delete the last word, then the first, and type z.md", context do
        RealKeys.key(:key_end)
        RealKeys.chord(:key_backspace, [:ctrl])
        RealKeys.key(:key_home)
        RealKeys.chord(:key_delete, [:ctrl])
        RealKeys.key(:key_end)
        RealKeys.letter("z", [])
        RealKeys.key(:key_dot, ".")
        RealKeys.letter("m", [])
        RealKeys.letter("d", [])
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file is renamed `beta z.md`", context do
        assert wait_until(fn -> File.exists?(Path.join(context.dir, "beta z.md")) end),
               "no `b195/beta z.md`: the folder holds #{inspect(File.ls!(context.dir))}"

        assert File.read!(Path.join(context.dir, "beta z.md")) == "words"
        {:ok, context}
      end
    end
  end
end
