defmodule Quillex.CloseLightsUpSpex do
  @moduledoc """
  The close of a dialog lights up under the pointer, in the colour of a menu's row:
  of the dialogs to choose a commit in, of Go to Line and of Search Files by Name.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.GUI.Palette
  alias ScenicMcp.Probes

  setup_all do
    {:ok, scratch: start!()}
  end

  defp accent, do: Palette.get(root_state().theme).accent

  # Whether a box as big as a close is filled with the accent, around a point.
  defp lit?(graph, {x, y}, {dx, dy} \\ {0, 0}) do
    {r, g, b} = accent()
    colour = {:color, {:color_rgba, {r, g, b, 255}}}

    Enum.any?(Map.values(graph.primitives), fn
      %{module: Scenic.Primitive.RoundedRectangle, data: {w, h, _}} = p when w < 40 and h < 40 ->
        {left, top} = p.transforms[:translate] || {0, 0}

        p.styles.fill == colour and
          x - dx >= left and x - dx <= left + w and y - dy >= top and y - dy <= top + h

      _other ->
        false
    end)
  end

  defp child_graph(id), do: :sys.get_state(child_pid(id)).assigns.graph

  defp on_and_off(graph, {x, y} = at, offset) do
    refute lit?(graph.(), at, offset)
    Probes.send_mouse_move(x, y)
    assert wait_until(fn -> lit?(graph.(), at, offset) end)

    if folder = System.get_env("VCS_PICTURES") do
      Process.sleep(400)
      {_, 0} = System.cmd("xwd", ["-root", "-silent", "-out", "#{folder}/381_#{round(x)}.xwd"])
    end

    Probes.send_mouse_move(x - 120, y)
    assert wait_until(fn -> not lit?(graph.(), at, offset) end)
  end

  spex "A close lights up under the pointer" do
    scenario "the dialog to choose what to compare with" do
      then_ "its close is lit, and is not any more when the pointer has gone", context do
        enter_branches!()
        click_name("row_pane_header_base")
        await_picker!(:base)
        pane = child_state(:base_picker)
        close = Enum.find(ScenicWidgets.RowPane.State.header_widgets(pane), &(&1.id == :close))
        {px, py} = pane.frame.pin.point
        at = {px + close.x + close.w / 2, py + close.y + close.h / 2}
        on_and_off(fn -> child_graph(:base_picker) end, at, {px, py})
        Probes.send_keys("escape", [])
        assert wait_until(fn -> child_state(:base_picker) == nil end)
        leave!()
        {:ok, context}
      end
    end

    scenario "the prompts the window draws itself" do
      then_ "Go to Line and Search Files by Name do so too", context do
        for {key, mods, open, group} <- [
              {"g", ["ctrl"], :show_goto_line, :goto_line_prompt},
              {"p", ["ctrl"], :show_file_finder, :file_finder_prompt}
            ] do
          Probes.send_keys(key, mods)
          assert wait_until(fn -> Map.fetch!(root_state(), open) end)
          settle()
          graph = fn -> root_scene().assigns.graph end
          [%{transforms: %{translate: {left, top}}}] = Scenic.Graph.get(graph.(), group)

          width =
            graph.().primitives
            |> Map.values()
            |> Enum.find(
              &(&1.id == if(key == "g", do: :goto_line_close, else: :file_finder_close))
            )
            |> then(fn p -> elem(p.transforms.translate, 0) end)

          on_and_off(graph, {left + width + 12, top + 20}, {left, top})
          Probes.send_keys("escape", [])
          assert wait_until(fn -> not Map.fetch!(root_state(), open) end)
          settle()
        end

        {:ok, context}
      end
    end
  end
end
