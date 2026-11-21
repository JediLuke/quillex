defmodule Quillex.TreeMenuHoldsTheKeyboardSpex do
  @moduledoc """
  Keys pressed while the file tree's right-click menu is open do not act on
  the rows behind it.

  Right-clicking README.md opened its Rename / Delete menu; Down then moved
  the tree's ring to the next row under the menu and Enter opened that file,
  with the menu still up for README.md (QA B-234).

  Real right-click and real keys. Asserted on the open buffers.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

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

  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  defp open_paths, do: Enum.map(Quillex.Buffer.list(), & &1.path)

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "The tree's right-click menu holds the keyboard",
    description: "right-click README.md, then Down and Enter: no file opens behind the menu",
    tags: [:file_tree, :context_menu, :keyboard, :mouse, :regression] do
    scenario "Down and Enter with the menu open" do
      given_ "the file tree open and README.md's menu up", context do
        toggle_file_nav()
        readme = Path.join(File.cwd!(), "README.md")
        assert wait_until(fn -> shown?(readme) end), "setup: the tree never showed README.md"
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{readme}")
        RealKeys.right_click(x, y)
        Process.sleep(500)
        {:ok, Map.put(context, :before, open_paths())}
      end

      when_ "Down then Enter are pressed", context do
        RealKeys.key(:key_down)
        Process.sleep(200)
        RealKeys.key(:key_enter)
        Process.sleep(800)
        {:ok, context}
      end

      then_ "no file opened", context do
        assert open_paths() == context.before,
               "a key under the tree's menu opened a file: #{inspect(open_paths() -- context.before)}"

        {:ok, context}
      end
    end
  end
end
