defmodule Quillex.TreeRenameCopyCutSpex do
  @moduledoc """
  Ctrl+C and Ctrl+X work in the file tree's rename box (QA B-160).

  The box took Ctrl+A and Ctrl+V, but Ctrl+C and Ctrl+X did nothing: the
  selected name was neither copied nor cut.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

  @clipboard "/tmp/quillex_test_clipboard"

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
    dir = Path.join(File.cwd!(), "b160")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "name.txt"), "contents")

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

  defp open_rename(path) do
    {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{path}")
    ScenicMcp.Tools.handle_mouse_click(%{"x" => x, "y" => y, "button" => "right"})
    Process.sleep(400)
    {:ok, {rx, ry}} = SemanticProbe.screen_centre({:context_action, :rename})
    Probes.click(rx, ry)
    Process.sleep(400)
  end

  spex "the tree's rename box copies and cuts its selection",
    tags: [:file_tree, :clipboard, :mouse, :qa] do
    scenario "Ctrl+A, Ctrl+X, type `x`, Ctrl+V, Enter" do
      given_ "the rename box open on b160/name.txt, the clipboard holding `BEFORE`", context do
        toggle_file_nav()
        assert wait_until(fn -> shown?(context.dir) end), "setup: the tree never showed b160/"
        Probes.click_element("item_text_#{context.dir}")
        file = Path.join(context.dir, "name.txt")
        assert wait_until(fn -> shown?(file) end), "setup: the click did not open b160/"
        Process.sleep(300)
        File.write!(@clipboard, "BEFORE")
        open_rename(file)
        {:ok, context}
      end

      when_ "we select all and press Ctrl+C", context do
        RealKeys.letter("a", [:ctrl])
        RealKeys.letter("c", [:ctrl])
        Process.sleep(300)
        {:ok, context}
      end

      then_ "the clipboard holds the name", context do
        assert File.read!(@clipboard) == "name.txt", "Ctrl+C copied nothing"
        {:ok, context}
      end

      when_ "we cut it, type `x`, paste it back and press Enter", context do
        File.write!(@clipboard, "BEFORE")
        RealKeys.letter("x", [:ctrl])
        Process.sleep(300)
        RealKeys.letter("x", [])
        RealKeys.letter("v", [:ctrl])
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file is renamed `xname.txt`: the cut took the name out", context do
        renamed = Path.join(context.dir, "xname.txt")

        assert wait_until(fn -> File.exists?(renamed) end),
               "no xname.txt: b160/ holds #{inspect(File.ls!(context.dir))}"

        assert File.read!(renamed) == "contents"
        {:ok, context}
      end
    end
  end
end
