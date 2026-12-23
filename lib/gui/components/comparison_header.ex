defmodule Quillex.GUI.ComparisonHeader do
  @moduledoc """
  The line above one side of a comparison: what the side is, and at its right
  end what is to be said about it ("change 3 of 17").

  It follows the diff and, on the working side, the caret, by itself. So the
  scene that holds the two panes has nothing to do while the user types.
  """
  use Scenic.Component, has_children: false

  alias Quillex.GUI.Comparison
  alias Quillex.RadixCache.{PaneStore, Sources}
  alias Scenic.Graph
  import Scenic.Primitives

  # The font is monospaced: every character is 0.6 of its size.
  @character 0.6

  @impl Scenic.Component
  def validate(%{side: side, frame: %Widgex.Frame{}, theme: %{}} = data)
      when side in [:base, :working],
      do: {:ok, data}

  def validate(data),
    do: {:error, "ComparisonHeader requires :side, :frame and :theme, got #{inspect(data)}"}

  @impl Scenic.Scene
  def init(scene, %{side: side, frame: frame, theme: theme}, _opts) do
    state = %{
      side: side,
      frame: frame,
      theme: theme,
      diff: Scenic.PubSub.get(Sources.diff()),
      line: 1,
      text: ""
    }

    Scenic.PubSub.subscribe(Sources.diff())
    if side == :working, do: Scenic.PubSub.subscribe(PaneStore.source())
    {:ok, draw(scene, state)}
  end

  @impl GenServer
  def handle_info({{Scenic.PubSub, :data}, {:radix_diff, diff, _ts}}, scene),
    do: {:noreply, say(scene, %{scene.assigns.state | diff: diff})}

  def handle_info({{Scenic.PubSub, :data}, {:radix_pane_main, %{cursor: nil}, _ts}}, scene),
    do: {:noreply, scene}

  def handle_info({{Scenic.PubSub, :data}, {:radix_pane_main, buf, _ts}}, scene),
    do: {:noreply, say(scene, %{scene.assigns.state | line: buf.cursor.line})}

  def handle_info({{Scenic.PubSub, :registered}, _}, scene), do: {:noreply, scene}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, scene), do: {:noreply, scene}

  @impl Scenic.Scene
  def handle_put({:update, %{frame: _, theme: _} = changes}, scene) do
    state = Map.merge(scene.assigns.state, changes)
    if state == scene.assigns.state, do: {:noreply, scene}, else: {:noreply, draw(scene, state)}
  end

  # Drawn again only when it says something else: this hears every keystroke.
  defp say(scene, state) do
    if words(state) == words(scene.assigns.state),
      do: assign(scene, state: state),
      else: draw(scene, state)
  end

  defp words(state), do: Comparison.header(state.diff, state.side, state.line)

  defp draw(scene, state) do
    {name, note} = words(state)
    text = Enum.join(Enum.reject([name, note], &(&1 == "")), "  ")
    %{frame: %{size: %{width: width, height: height}}, theme: theme} = state
    columns = trunc((width - 3 * theme.padding) / (theme.font_size * @character))
    # The note is the part that changes; a long name gives way to it.
    name = shortened(name, max(columns - String.length(note) - 1, 8))
    baseline = height / 2 + theme.font_size / 3

    graph =
      Graph.build(font: theme.font, font_size: theme.font_size)
      |> group(
        fn graph ->
          graph
          |> rect({width, height}, fill: theme.background)
          |> line({{0, height - 1}, {width, height - 1}}, stroke: {1, theme.border})
          |> text(name, fill: theme.text, translate: {theme.padding, baseline})
          |> text(note,
            fill: theme.dim_text,
            text_align: :right,
            translate: {width - theme.padding, baseline}
          )
        end,
        scissor: {width, height}
      )

    scene |> assign(state: %{state | text: text}) |> push_graph(graph)
  end

  defp shortened(name, columns) do
    if String.length(name) <= columns,
      do: name,
      else: String.slice(name, 0, columns - 1) <> "…"
  end
end
