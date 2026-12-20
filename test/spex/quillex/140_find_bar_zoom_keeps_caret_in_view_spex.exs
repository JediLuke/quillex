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

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  @query "abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz"

  defp wait_until(fun, attempts \\ 100) do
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

        assert wait_until(fn -> @query in ScriptInspector.extract_rendered_text() end),
               "setup: the query never showed"

        {:ok, context}
      end

      when_ "the chrome is zoomed in, and the query clicked just inside its left edge",
            context do
        before = query_field_left_mid()
        RealKeys.chord(:key_equal, [:ctrl])
        assert wait_until(fn -> query_field_left_mid() != before end), "the zoom never landed"
        Process.sleep(500)

        {left, mid} = query_field_left_mid()
        Probes.click(left + 8, mid)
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

    # QA B-163: the re-created fields started with the caret after their text,
    # so a zoom mid-edit sent the next key to the end of the field.
    scenario "a zoom leaves the replacement's caret where it was" do
      given_ "a replacement with the caret moved back into it", context do
        RealKeys.letter("h", [:ctrl])
        Process.sleep(800)
        Probes.send_text("abc")
        Process.sleep(200)
        RealKeys.key(:key_tab)
        Process.sleep(300)
        Probes.send_text("XYZ")
        Process.sleep(200)
        RealKeys.key(:key_home)
        RealKeys.key(:key_right)
        Probes.send_text("S")

        assert wait_until(fn -> "XSYZ" in ScriptInspector.extract_rendered_text() end),
               "setup: the replacement never read XSYZ"

        {:ok, context}
      end

      when_ "the chrome is zoomed in and a Q is typed", context do
        before = query_field_left_mid()
        RealKeys.chord(:key_equal, [:ctrl])
        assert wait_until(fn -> query_field_left_mid() != before end), "the zoom never landed"
        Process.sleep(500)
        Probes.send_text("Q")
        {:ok, context}
      end

      then_ "the Q went in after the S, not at the end", context do
        assert wait_until(fn ->
                 Enum.any?(ScriptInspector.extract_rendered_text(), &(&1 in ["XSQYZ", "XSYZQ"]))
               end),
               "the typed Q never showed in the replacement"

        rendered = ScriptInspector.extract_rendered_text()

        assert "XSQYZ" in rendered,
               "the zoom moved the replacement's caret to the end: Q landed last " <>
                 "(#{inspect(Enum.filter(rendered, &String.starts_with?(&1, "X")))})"

        RealKeys.chord(:key_0, [:ctrl])
        Process.sleep(500)
        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
