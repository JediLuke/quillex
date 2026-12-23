defmodule Quillex.ZoomedFindBarTakesItsClicksSpex do
  @moduledoc """
  After a chrome zoom, a click anywhere in the find bar's query box goes to
  the query.

  QA B-150: the editor pane drops the clicks that land on the find bar by the
  bar's rectangle, and was told that rectangle only when the bar opened. A
  zoom moves the bar's left edge out, so a click just inside the query box
  landed in the document: the next key was typed there, unseen.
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

  # The bar publishes its screen origin; the query field only its offset in
  # the bar (zero-sized), so the field's left edge is the two added.
  defp query_field_left_mid do
    %{entry: %{screen_bounds: bar}} = SemanticProbe.dump("search_bar")
    %{entry: %{screen_bounds: field}} = SemanticProbe.dump("search_bar_query_field")
    {bar.left + field.left, bar.top + 19}
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "a zoomed find bar takes the clicks on its query box",
    description: "type a query, zoom the chrome, click just inside the query box, type",
    tags: [:find, :zoom, :mouse, :keyboard] do
    scenario "Ctrl+F, type, Ctrl+=, click the box's left edge, type Q" do
      given_ "the find bar holding a query", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(800)
        Probes.send_text("zqxw")

        assert wait_until(fn -> "zqxw" in ScriptInspector.extract_rendered_text() end),
               "setup: the query never showed"

        {:ok, context}
      end

      when_ "the chrome is zoomed in, and the query box clicked just inside its left edge",
            context do
        before = query_field_left_mid()
        RealKeys.chord(:key_equal, [:ctrl])
        assert wait_until(fn -> query_field_left_mid() != before end), "the zoom never landed"
        Process.sleep(800)

        {left, mid} = query_field_left_mid()
        Probes.click(left + 8, mid)
        Process.sleep(400)
        Probes.send_text("Q")
        Process.sleep(400)
        {:ok, context}
      end

      then_ "Q went into the query, not the document", context do
        landed? = wait_until(fn -> "Qzqxw" in ScriptInspector.extract_rendered_text() end)
        shown = ScriptInspector.extract_rendered_text()

        RealKeys.chord(:key_0, [:ctrl])
        Process.sleep(500)
        RealKeys.key(:key_esc)
        Process.sleep(300)

        assert landed?,
               "the click on the zoomed bar's query box did not reach the query: #{inspect(shown)}"

        AppReset.reset!()
        {:ok, context}
      end
    end
  end
end
