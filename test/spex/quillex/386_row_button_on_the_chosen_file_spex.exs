defmodule Quillex.RowButtonOnTheChosenFileSpex do
  @moduledoc """
  The row of the file that is shown is lit. Its buttons light up under the pointer
  in another colour than that, as those of the other rows do.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.GUI.Palette
  alias Quillex.RadixCache.ViewStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes
  alias ScenicWidgets.RowPane.State

  setup_all do
    scratch = start!(:list)
    ScratchRepo.write(scratch, "README.md", "# Changed\n")
    ScratchRepo.write(scratch, "docs/page_10.md", "changed\n")
    enter!()
    {:ok, scratch: scratch}
  end

  defp graph, do: :sys.get_state(child_pid(:changes_pane)).assigns.graph

  defp rgba({r, g, b}), do: {:color, {:color_rgba, {r, g, b, 255}}}

  # What the boxes are filled with that are drawn as big as a row's button.
  defp button_fills(button) do
    for %{module: Scenic.Primitive.RoundedRectangle, data: {w, h, _}} = p <-
          Map.values(graph().primitives),
        {w, h} == {button.w, button.h},
        p.transforms[:translate] == {button.x, button.y},
        do: p.styles.fill
  end

  defp layout(id) do
    pane = child_state(:changes_pane)
    State.row_layout(pane, Map.fetch!(pane.index, id))
  end

  defp point_at(id, button) do
    pane = child_state(:changes_pane)
    {px, py} = pane.frame.pin.point

    top =
      State.header_height(pane) + Map.fetch!(pane.index, id) * State.row_height(pane) -
        pane.scroll.offset_y

    Probes.send_mouse_move(px + button.x + button.w / 2, py + top + button.y + button.h / 2)
  end

  defp picture(name) do
    if folder = System.get_env("VCS_PICTURES") do
      Process.sleep(400)
      {_, 0} = System.cmd("xwd", ["-root", "-silent", "-out", "#{folder}/386_#{name}.xwd"])
    end
  end

  spex "A button of the chosen file lights up under the pointer" do
    scenario "in every theme" do
      then_ "it is lit in a colour that is not the row's, as on any other row", context do
        show!("README.md")
        settle()
        chosen = {:unstaged, "README.md"}
        assert child_state(:changes_pane).selected_id == chosen

        for theme <- Palette.ids() do
          ViewStore.set_theme(theme)
          assert wait_until(fn -> root_state().theme == theme end)
          settle()
          palette = Palette.get(theme)
          lit = rgba(palette.accent)
          assert lit != rgba(palette.pane_active_bg)

          for id <- [chosen, {:unstaged, "docs/page_10.md"}], button <- layout(id).actions do
            refute lit in button_fills(button)
            point_at(id, button)
            assert wait_until(fn -> lit in button_fills(button) end), inspect({theme, id})
            if id == chosen, do: picture("#{theme}_#{button.id}")
            Probes.send_mouse_move(1200, 700)
            assert wait_until(fn -> lit not in button_fills(button) end)
          end
        end

        ViewStore.set_theme(Palette.default())
        leave!()
        {:ok, context}
      end
    end
  end
end
