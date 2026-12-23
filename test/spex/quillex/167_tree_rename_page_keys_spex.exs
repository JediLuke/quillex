defmodule Quillex.TreeRenamePageKeysSpex do
  @moduledoc """
  While the file tree's rename box is open, ↑ / ↓ / PgUp / PgDn leave the
  tree's selection alone (QA B-196).

  The box owned ← / → but not these, so they reached the tree: PgDn moved
  the selection a page down and scrolled the box out of view while it still
  held the keyboard. Escape then left the selection on a row the user never
  chose, and Enter opened that file.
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
    dir = Path.join(File.cwd!(), "b196")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    for i <- 1..40,
        do: File.write!(Path.join(dir, "f#{String.pad_leading("#{i}", 2, "0")}.txt"), "#{i}")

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

  defp open_paths(dir),
    do: for(%{path: p} <- Quillex.Buffer.list(), is_binary(p), Path.dirname(p) == dir, do: p)

  spex "↑ / ↓ / PgUp / PgDn don't move the tree's selection while the rename box is open",
    tags: [:file_tree, :keyboard, :mouse, :qa] do
    scenario "Rename f01.txt, PgDn, ↓, Esc, then Enter opens f01.txt" do
      given_ "the tree open on b196/, the rename box open on f01.txt", context do
        toggle_file_nav()
        assert wait_until(fn -> shown?(context.dir) end), "setup: the tree never showed b196/"
        Probes.click_element("item_text_#{context.dir}")
        file = Path.join(context.dir, "f01.txt")
        assert wait_until(fn -> shown?(file) end), "setup: the click did not open b196/"
        Process.sleep(300)
        open_rename(file)
        {:ok, Map.put(context, :file, file)}
      end

      when_ "we press PgDn and ↓, then Esc, then Enter", context do
        RealKeys.key(:key_pagedown)
        RealKeys.key(:key_down)
        Process.sleep(200)
        RealKeys.key(:key_esc)
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "f01.txt opens: the selection never left the row being renamed", context do
        assert wait_until(fn -> open_paths(context.dir) != [] end),
               "Enter opened nothing from b196/"

        assert open_paths(context.dir) == [context.file],
               "Enter opened #{inspect(open_paths(context.dir))}, not f01.txt"

        assert File.exists?(context.file), "f01.txt was renamed"
        {:ok, context}
      end
    end
  end
end
