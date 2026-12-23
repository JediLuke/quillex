defmodule Quillex.TreeRingLeavesWithTheKeyboardSpex do
  @moduledoc """
  The file tree draws its focus ring only while it holds the keyboard.

  After a click on a tree row and then a click in the document, the arrow
  keys moved the document's caret, but the tree kept drawing its ring on the
  clicked row, as if it still had the keyboard (QA B-220).

  Real clicks and key events. Asserted on what the screen shows.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index
  defp ringed, do: ScriptInspector.extract_focus_ringed_texts()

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
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "The tree's focus ring leaves with the keyboard",
    description: "click a tree row, then the document: no ring; click the row again: ring back",
    tags: [:file_tree, :focus, :mouse, :regression] do
    scenario "click config/, click the document, click config/ again" do
      given_ "the file tree open with the config folder clicked", context do
        toggle_file_nav()
        config = Path.join(File.cwd!(), "config")
        assert wait_until(fn -> shown?(config) end), "setup: the tree never showed config/"
        Probes.click_element("item_text_#{config}")
        assert wait_until(fn -> "config" in ringed() end), "setup: the clicked row has no ring"
        {:ok, Map.put(context, :config, config)}
      end

      when_ "the document is clicked", context do
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{context.config}")
        Probes.send_mouse_move(x + 700, y + 300)
        Probes.click(x + 700, y + 300)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the tree draws no focus ring", context do
        assert wait_until(fn -> "config" not in ringed() end),
               "the tree still rings config/ after the document took the keyboard: ringed " <>
                 inspect(ringed())

        {:ok, context}
      end

      then_ "a click back on the row brings the ring back", context do
        Probes.click_element("item_text_#{context.config}")
        assert wait_until(fn -> "config" in ringed() end), "the ring did not come back"
        {:ok, context}
      end
    end
  end
end
