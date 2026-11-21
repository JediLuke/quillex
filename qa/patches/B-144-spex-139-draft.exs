defmodule Quillex.FindBarZoomKeepsCaretInViewSpex do
  @moduledoc """
  A find bar re-created by a chrome zoom keeps its caret in view.

  QA B-144: zooming the chrome re-creates the find bar's fields with the caret
  after the query, but a new TextField drew its text from the first column
  whatever its caret. A query longer than the field showed its start, the
  caret hidden past the right edge until a key scrolled it.

  What the field shows is told by a click: just inside its left edge, a click
  lands on the first character drawn there. Unscrolled, that is the query's
  first character, so a typed Q starts the query.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.{Probes, Tools}
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  @query "abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz"

  defp wait_until(fun, attempts \\ 100) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp query_field_bounds do
    {:ok, %{elements: [field]}} =
      Tools.find_clickable_elements(%{"filter" => "search_bar_query_field"})

    field.bounds
  end

  # The rendered string that is the query with a Q typed into it, if any.
  defp query_with_q do
    Enum.find(ScriptInspector.extract_rendered_text(), fn text ->
      String.length(text) == String.length(@query) + 1 and
        String.replace(text, "Q", "", global: false) == @query
    end)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "a zoom keeps the find bar's caret in view",
    description: "type a long query, zoom the chrome, click the query's left edge, type",
    tags: [:find, :zoom, :mouse] do
    scenario "a long query survives a zoom with its end in view" do
      given_ "the find bar holding a query longer than its field", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(800)
        Probes.send_text(@query)

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?(@query) end),
               "setup: the query never showed"

        {:ok, context}
      end

      when_ "the chrome is zoomed in, and the query clicked just inside its left edge",
            context do
        before = query_field_bounds()
        RealKeys.chord(:key_equal, [:ctrl])
        assert wait_until(fn -> query_field_bounds() != before end), "the zoom never landed"
        Process.sleep(500)

        bounds = query_field_bounds()
        Probes.click(bounds["left"] + 8, bounds["top"] + bounds["height"] / 2)
        Process.sleep(400)
        Probes.send_text("Q")
        {:ok, context}
      end

      then_ "the click landed in the query's tail, not on its first character", context do
        assert wait_until(fn -> query_with_q() != nil end), "the typed Q never showed"

        refute String.starts_with?(query_with_q(), "Q"),
               "the re-created field showed the query from its start, its caret out of " <>
                 "sight: the left-edge click put Q first: #{query_with_q()}"

        RealKeys.chord(:key_0, [:ctrl])
        Process.sleep(500)
        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
