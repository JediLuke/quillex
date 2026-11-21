defmodule Quillex.HelpDialogReturnsToFindBarSpex do
  @moduledoc """
  Closing a Help dialog gives the keyboard back to the find bar.

  Help ▸ About (or Keyboard Shortcuts) opened while a query was being typed
  closed with the keyboard handed to the document, so the next keys were
  typed into the file instead of the query (QA B-129).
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

  spex "A Help dialog over the find bar hands the keyboard back to it",
    description: "After About or Keyboard Shortcuts closes, typing goes on into the query",
    tags: [:find_bar, :dialogs, :mouse, :regression] do
    scenario "Help ▸ About is opened and dismissed while the query has the keyboard" do
      then_ "the keys after it finish the query: every bc became Z", context do
        assert type_query_around_help_row("icon_menu_help_about") == ["aZ aZ aZ"]
        {:ok, context}
      end
    end

    scenario "Help ▸ Keyboard Shortcuts is opened and dismissed while the query has the keyboard" do
      then_ "the keys after it finish the query: every bc became Z", context do
        assert type_query_around_help_row("icon_menu_help_shortcuts") == ["aZ aZ aZ"]
        {:ok, context}
      end
    end
  end

  # Opens the replace bar over "abc abc abc", types "b", opens the given
  # Help row by mouse, presses Esc, then types "c", Tab, "Z" and
  # Ctrl+Alt+Enter (Replace All). Returns the buffer's lines.
  defp type_query_around_help_row(row) do
    {:ok, buf} = Quillex.Buffer.new(%{name: "help129.txt", data: ["abc abc abc"]})
    :ok = Quillex.Buffer.activate(buf)
    Process.sleep(500)
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 120), trunc(fy + 16))
    Process.sleep(200)
    Probes.send_keys("h", [:ctrl])
    Process.sleep(900)
    Probes.send_text("b")
    Process.sleep(300)

    Probes.click_element("icon_menu_help")
    Process.sleep(400)
    Probes.click_element(row)
    Process.sleep(700)
    Probes.send_keys("escape", [])
    Process.sleep(500)

    Probes.send_text("c")
    Process.sleep(300)
    Probes.send_keys("tab", [])
    Process.sleep(200)
    Probes.send_text("Z")
    Process.sleep(300)
    Probes.send_keys("enter", [:ctrl, :alt])
    Process.sleep(600)

    {:ok, snap} = Quillex.Buffer.fetch(buf)
    Probes.send_keys("escape", [])
    Process.sleep(300)
    snap.lines
  end
end
