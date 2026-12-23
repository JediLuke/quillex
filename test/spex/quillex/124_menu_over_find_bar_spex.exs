defmodule Quillex.MenuOverFindBarSpex do
  @moduledoc """
  A click on an open menu's row is the menu's alone.

  The View menu drops down over the find bar. A click on one of its rows
  also reached the bar, which gave the keyboard to whichever field lay
  under the pointer: tick Line Numbers while typing a query, and the next
  key went into the replacement (QA B-123).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.SemanticHelpers

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "A menu row over the find bar does not click the bar",
    description: "Ticking a View option over the replace row leaves the keyboard in the query",
    tags: [:find_bar, :menus, :mouse, :regression] do
    scenario "View ▸ Line Numbers is ticked while the query has the keyboard" do
      given_ "the replace bar open and a query being typed", context do
        {:ok, buf} = Quillex.Buffer.new(%{name: "menu124.txt", data: ["abc abc abc"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 120), trunc(fy + 16))
        Process.sleep(200)
        Probes.send_keys("h", [:ctrl])
        Process.sleep(900)
        Probes.send_text("b")
        Process.sleep(300)
        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "we tick View ▸ Line Numbers twice, close the menu and type", context do
        Probes.click_element("icon_menu_view")
        Process.sleep(400)
        Probes.click_element("icon_menu_view_line_numbers")
        Process.sleep(400)
        Probes.click_element("icon_menu_view_line_numbers")
        Process.sleep(400)
        Probes.send_keys("escape", [])
        Process.sleep(300)
        Probes.send_text("c")
        Process.sleep(300)
        Probes.send_keys("tab", [])
        Process.sleep(200)
        Probes.send_text("Z")
        Process.sleep(300)
        Probes.send_keys("enter", [:ctrl, :alt])
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the query was bc and the replacement Z: every bc became Z", context do
        {:ok, snap} = Quillex.Buffer.fetch(context.buf)

        assert snap.lines == ["aZ aZ aZ"],
               "the menu click moved the keyboard into the bar's other field: #{inspect(snap.lines)}"

        {:ok, context}
      end
    end
  end
end
