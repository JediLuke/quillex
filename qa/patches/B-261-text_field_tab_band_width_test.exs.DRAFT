defmodule ScenicWidgets.TextField.TabBandWidthTest do
  # QA B-261: a band (selection or search match) over a mid-line tab is as
  # wide as the tab is drawn: up to the next stop of the ROW.
  use ExUnit.Case, async: true
  alias ScenicWidgets.TextField.{Renderer, State}
  alias Scenic.Graph
  alias Widgex.Frame

  defp state(text, wrap_mode) do
    State.new(%{
      id: :editor,
      frame: Frame.new(%{pin: {0, 0}, size: {500, 300}}),
      initial_text: text,
      wrap_mode: wrap_mode,
      font: %{
        name: :ibm_plex_mono,
        size: 16,
        path: Path.expand("../../assets/fonts/IBMPlexMono-Regular.ttf", __DIR__)
      }
    })
    |> Map.put(:focused, true)
    |> Renderer.prepare_display_cache()
  end

  defp width(graph, id) do
    [%{data: {w, _h}}] = Graph.get(graph, id)
    w
  end

  for mode <- [:none, :word] do
    test "a selection holding only a mid-line tab is the tab's drawn width (#{mode})" do
      st = state("tab\tseparated", unquote(mode)) |> Map.put(:selection, {{1, 4}, {1, 5}})
      tab = State.string_width(st, "tab\t") - State.string_width(st, "tab")

      graph = Renderer.initial_render(Graph.build(), st)
      assert_in_delta width(graph, {:selection_highlight, 1}), tab, 0.01
    end
  end

  test "a search match over a mid-line tab is the tab's drawn width" do
    st =
      state("tab\tseparated", :none)
      |> Map.merge(%{search_matches: [{1, 3, "b\ts"}], search_current_index: 0})

    drawn = State.string_width(st, "tab\ts") - State.string_width(st, "ta")
    graph = Renderer.initial_render(Graph.build(), st)
    assert_in_delta width(graph, {:search_match, 0}), drawn, 0.01
  end
end
