defmodule Quillex.SearchPaneKeepsKeyboardSpex do
  @moduledoc """
  A click on the project search pane's own chrome keeps the keyboard in it.

  QA B-140: after a click on the pane's › (Next) button, or on its empty
  background, the next keys went nowhere: not into the query, not into the
  document. The query field blurs itself on any click outside it, and the
  pane, which still held the keyboard, never gave it back. The find bar keeps
  the keyboard after its buttons (QA B-033); the pane now does the same.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.ScriptInspector

  defp wait_until(fun, attempts \\ 100) do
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
    :ok
  end

  spex "the search pane keeps the keyboard after a click on its own chrome",
    description: "typing goes on into the query after › or a click on the empty pane",
    tags: [:project_search, :keyboard, :mouse] do
    scenario "type, click ›, type again; click the empty pane, type again" do
      given_ "the search pane open with results for 'needle'", context do
        Probes.send_keys("f", [:ctrl, :shift])
        Process.sleep(800)
        Probes.click_element("search_pane_field_query")
        Process.sleep(300)
        # An earlier spex may have left its own query here (it survives a
        # reset): select it so the typing replaces it.
        Probes.send_keys("a", [:ctrl])
        Process.sleep(300)
        Probes.send_text("needle")

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?(" of ") end),
               "setup: no result counter: #{inspect(ScriptInspector.extract_rendered_text())}"

        {:ok, context}
      end

      when_ "› is clicked and Q typed", context do
        Probes.click_element("search_pane_next")
        Process.sleep(800)
        Probes.send_text("Q")
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the Q went into the query", context do
        assert ScriptInspector.rendered_text_contains?("needleQ"),
               "after a click on ›, the typed Q did not reach the query"

        {:ok, context}
      end

      when_ "the empty pane (no results now) is clicked and Z typed", context do
        Process.sleep(800)
        Probes.click_element("search_pane_background")
        Process.sleep(500)
        Probes.send_text("Z")
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the Z went into the query too", context do
        assert ScriptInspector.rendered_text_contains?("needleQZ"),
               "after a click on the empty pane, the typed Z did not reach the query"

        Probes.click_element("search_pane_clear")
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
