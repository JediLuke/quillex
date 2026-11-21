defmodule Quillex.TabMenuOnAClosedTabSpex do
  @moduledoc """
  A tab's right-click menu must not act for a tab that has already closed.
  Ctrl+W then a right-click on the same tab, before the strip has redrawn
  (a busy editor makes that window wide), opened the menu for the closed
  tab. Its Close Tabs to the Right then crashed the editor on the missing
  tab, and its Close Other Tabs closed every remaining tab (QA B-319).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  # The popup's rows (RootScene's @tab_ctx_pad / @tab_ctx_row_height): it is
  # drawn at the press point, which near the top-left of the strip is never
  # clamped.
  @pad 6
  @row_height 28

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
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  # What the tree draws, not what it registers: a collapsed folder's rows
  # stay in the semantic index, so an id lookup would always say "shown".
  defp shown?(path), do: Path.basename(path) in ScriptInspector.extract_rendered_text()

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  defp tab_centre(uuid) do
    %{entry: %{screen_bounds: b}} = SemanticProbe.dump("tab_bar_#{uuid}")
    {b.left + b.width / 2, b.top + b.height / 2}
  end

  # Three clean tabs after the reset's one; the newest is active.
  defp three_more_tabs do
    for _ <- 1..3, do: {:ok, _} = Quillex.Buffer.new(%{})
    assert wait_until(fn -> length(Quillex.Buffer.list()) == 4 end)
    Process.sleep(500)
    %{uuid: uuid} = Quillex.Buffer.active()
    {uuid, tab_centre(uuid)}
  end

  # Ctrl+W and a right-click on the tab it closes, back to back; then the
  # menu row the right-click would have opened.
  defp close_then_menu_row({x, y}, row) do
    RealKeys.taps(:key_w, 1, [:ctrl])
    RealKeys.right_click(x, y)
    Process.sleep(600)
    Probes.click(x + 40, y + @pad + row * @row_height + div(@row_height, 2))
    Process.sleep(1_000)
  end

  spex "The tab menu of a tab that has just closed",
    description: "Ctrl+W, a right-click on the same tab, then a menu row",
    tags: [:tabs, :mouse, :keyboard, :regression] do
    scenario "Close Tabs to the Right does not crash the editor" do
      given_ "four clean tabs, and config/ open in the tree", context do
        {_uuid, centre} = three_more_tabs()

        toggle_file_nav()
        config = Path.join(File.cwd!(), "config")
        assert wait_until(fn -> shown?(config) end), "setup: the tree never showed config/"

        Probes.click_element("item_text_#{config}")
        [first | _] = config |> File.ls!() |> Enum.sort()
        child = Path.join(config, first)
        assert wait_until(fn -> shown?(child) end), "setup: the click did not open config/"
        Process.sleep(500)

        {:ok, Map.merge(context, %{centre: centre, child: child})}
      end

      when_ "Ctrl+W, a right-click on that tab, then Close Tabs to the Right", context do
        close_then_menu_row(context.centre, 1)
        {:ok, context}
      end

      then_ "the editor did not restart: config/ is still open", context do
        assert shown?(context.child),
               "the tree collapsed config/ (#{Path.basename(context.child)} no longer drawn): " <>
                 "the root scene crashed and restarted"

        {:ok, context}
      end
    end

    scenario "Close Other Tabs does not close the tabs that are left" do
      given_ "four clean tabs", context do
        AppReset.reset!()
        {uuid, centre} = three_more_tabs()
        {:ok, Map.merge(context, %{uuid: uuid, centre: centre})}
      end

      when_ "Ctrl+W, a right-click on that tab, then Close Other Tabs", context do
        close_then_menu_row(context.centre, 0)
        {:ok, context}
      end

      then_ "only the Ctrl+W tab closed: the other three are still open", context do
        uuids = Enum.map(Quillex.Buffer.list(), & &1.uuid)

        assert length(uuids) == 3 and context.uuid not in uuids,
               "expected the 3 other tabs open, got #{length(uuids)}: Close Other Tabs " <>
                 "acted for the tab Ctrl+W had already closed"

        {:ok, context}
      end
    end
  end
end
