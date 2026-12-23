defmodule Quillex.MenuAboveFindBarSpex do
  @moduledoc """
  A menu opened while the find bar is up is drawn above the bar.

  Ctrl+F / Ctrl+H added the bar at the end of the window's drawing, after
  the File/Edit/View menus, so it was painted over them: with the bar open,
  the File menu's New and Open, the Edit menu's Undo and Redo and the View
  menu's File Navigator, Line Numbers and Word Wrap rows were hidden under it
  (QA B-124).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.ScriptInspector
  alias Quillex.TestHelpers.SemanticHelpers

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  defp open_bar_and_menu(key, menu) do
    {:ok, buf} = Quillex.Buffer.new(%{name: "menu125.txt", data: ["abc abc abc"]})
    :ok = Quillex.Buffer.activate(buf)
    Process.sleep(500)
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 120), trunc(fy + 16))
    Process.sleep(200)
    Probes.send_keys(key, [:ctrl])
    Process.sleep(900)
    Probes.send_text("b")
    Process.sleep(300)
    Probes.click_element(menu)
    Process.sleep(500)
    ScriptInspector.extract_rendered_text_in_paint_order()
  end

  defp painted_after?(texts, top, under) do
    Enum.find_index(texts, &(&1 == top)) > Enum.find_index(texts, &(&1 == under))
  end

  spex "Menus are drawn above the find bar",
    description: "A menu dropped over the open find bar is painted after it",
    tags: [:find_bar, :menus, :mouse, :regression] do
    scenario "Ctrl+F, then the View menu" do
      given_ "the find bar opened with Ctrl+F and the View menu opened by click", context do
        {:ok, Map.put(context, :texts, open_bar_and_menu("f", "icon_menu_view"))}
      end

      then_ "the View menu's File Navigator row is painted over the bar", context do
        assert "File Navigator" in context.texts and "Aa" in context.texts

        assert painted_after?(context.texts, "File Navigator", "Aa"),
               "the find bar is drawn over the View menu: #{inspect(context.texts)}"

        # Esc closes the menu, the second closes the bar: the next scenario
        # opens it afresh.
        Probes.send_keys("escape", [])
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end

    scenario "Ctrl+H, then the Edit menu" do
      given_ "the replace bar opened with Ctrl+H and the Edit menu opened by click", context do
        {:ok, Map.put(context, :texts, open_bar_and_menu("h", "icon_menu_edit"))}
      end

      then_ "the Edit menu's Undo row is painted over the bar", context do
        assert "Undo" in context.texts and "Aa" in context.texts

        assert painted_after?(context.texts, "Undo", "Aa"),
               "the find bar is drawn over the Edit menu: #{inspect(context.texts)}"

        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
