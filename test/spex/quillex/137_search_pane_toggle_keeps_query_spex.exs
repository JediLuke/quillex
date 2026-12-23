defmodule Quillex.SearchPaneToggleKeepsQuerySpex do
  @moduledoc """
  A click on the project search pane's Aa / .* toggles leaves the query alone.

  QA B-143: the query's TextField spanned the toggles drawn inside its box, so
  a toggle click was also a click in the text. It dropped the query's
  selection and put the caret under the toggle: what was typed next went into
  the query instead of replacing it (into the MIDDLE of a long one, out of
  sight). The find bar had the same fault (QA B-045, spex 87).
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

  spex "a toggle click keeps the pane's selected query selected",
    description: "select the query, click Aa, type: the typing replaces the query",
    tags: [:project_search, :mouse] do
    scenario "seed a query, select it, click Aa, type a new one" do
      given_ "the search pane open on a query that is all selected", context do
        # Run-time tokens: the project is the whole sandboxed cwd, this file
        # included, so a literal would find itself.
        seed = "seed#{System.unique_integer([:positive])}"
        typed = "typed#{System.unique_integer([:positive])}"

        Probes.send_keys("f", [:ctrl, :shift])
        Process.sleep(800)
        Probes.click_element("search_pane_field_query")
        Process.sleep(300)
        Probes.send_text(seed)

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?(seed) end),
               "setup: the query never showed #{seed}"

        Probes.send_keys("a", [:ctrl])
        Process.sleep(300)
        {:ok, Map.merge(context, %{seed: seed, typed: typed})}
      end

      when_ "Aa is clicked and a new query typed", context do
        Probes.click_element("search_pane_toggle_case_sensitive")
        Process.sleep(800)
        Probes.send_text(context.typed)
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the new query replaced the selected one", context do
        assert wait_until(fn -> ScriptInspector.rendered_text_contains?(context.typed) end),
               "the typed query never showed"

        refute ScriptInspector.rendered_text_contains?(context.seed),
               "the toggle click dropped the selection: the query is " <>
                 inspect(ScriptInspector.extract_rendered_text())

        # Put the option back as the next spex expects it.
        Probes.click_element("search_pane_toggle_case_sensitive")
        Process.sleep(300)
        Probes.click_element("search_pane_clear")
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
