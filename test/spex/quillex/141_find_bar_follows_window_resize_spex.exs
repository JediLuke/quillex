defmodule Quillex.FindBarFollowsWindowResizeSpex do
  @moduledoc """
  An open find bar stays pinned to the editor's top right when the window is
  resized, and takes the clicks on its query box there.

  QA B-152: a resize kept the bar where it was. Made narrower, the bar was
  drawn outside the window, still holding the keyboard; and the document
  dropped clicks at the bar's old place, taking the ones on the bar.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe, ViewportResizer}

  @narrow 1_000

  defp wait_until(fun, attempts \\ 100) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp bar_left do
    %{entry: %{screen_bounds: bar}} = SemanticProbe.dump("search_bar")
    bar.left
  end

  # The bar publishes its screen origin; the query field only its offset in
  # the bar, so the field's left edge is the two added.
  defp query_field_left_mid do
    %{entry: %{screen_bounds: bar}} = SemanticProbe.dump("search_bar")
    %{entry: %{screen_bounds: field}} = SemanticProbe.dump("search_bar_query_field")
    {bar.left + field.left, bar.top + 19}
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    {original_w, original_h} = ViewportResizer.viewport_size()

    on_exit(fn ->
      ViewportResizer.resize(original_w, original_h)
      Process.sleep(400)
    end)

    {:ok, original: {original_w, original_h}}
  end

  spex "the find bar follows a window resize",
    description: "open the find bar, make the window narrower, click the bar's query, type",
    tags: [:find, :resize, :mouse] do
    scenario "Ctrl+F, type, narrow the window, click the query box, type Q" do
      given_ "the find bar holding a query", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(800)
        Probes.send_text("zqxw")

        assert wait_until(fn -> "zqxw" in ScriptInspector.extract_rendered_text() end),
               "setup: the query never showed"

        {:ok, Map.put(context, :left_before, bar_left())}
      end

      when_ "the window is made narrower", context do
        {w, h} = context.original
        ViewportResizer.resize(@narrow, h)
        Process.sleep(800)
        {:ok, Map.put(context, :shrunk_by, w - @narrow)}
      end

      then_ "the bar moved left with the window's right edge", context do
        expected = context.left_before - context.shrunk_by

        assert wait_until(fn -> bar_left() == expected end, 30),
               "the bar stayed at x=#{bar_left()} in a #{@narrow}-wide window " <>
                 "(pinned top right it belongs at x=#{expected})"

        {:ok, context}
      end

      when_ "the query box is clicked just inside its left edge, and Q typed", context do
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

        {w, h} = context.original
        ViewportResizer.resize(w, h)
        Process.sleep(500)
        RealKeys.key(:key_esc)
        Process.sleep(300)

        assert landed?,
               "the click on the moved bar's query box did not reach the query: #{inspect(shown)}"

        AppReset.reset!()
        {:ok, context}
      end
    end
  end
end
