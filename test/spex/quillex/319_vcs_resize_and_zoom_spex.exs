defmodule Quillex.VcsResizeAndZoomSpex do
  @moduledoc """
  The window, the chrome's zoom, the sidebar's width and the theme change with
  a comparison on show, and with the base picker open.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.ViewStore
  alias Quillex.RootScene.Renderizer
  alias Quillex.TestHelpers.ViewportResizer
  alias ScenicMcp.Probes

  setup_all do
    {:ok, scratch: start!()}
  end

  defp resize({width, height} = size) do
    ViewportResizer.resize(width, height)
    assert wait_until(fn -> root_state().frame.size.box == size end)
    settle()
  end

  # Every part is where the layout has it, on the screen and in the component.
  defp in_place? do
    layout = Renderizer.editor_layout(root_state())

    for id <- [:base_pane, :buffer_pane, :base_header, :working_header] do
      frame = Map.fetch!(layout, id)
      [primitive] = Scenic.Graph.get(root_scene().assigns.graph, id)
      assert {id, primitive.transforms.translate} == {id, frame.pin.point}
      assert {id, child_state(id).frame.size.box} == {id, frame.size.box}
    end

    assert level?()
  end

  spex "A comparison while things change round it" do
    scenario "side by side" do
      given_ "a comparison, at its change", context do
        enter_branches!()
        show!("lib/calc.ex")
        in_place?()

        {:ok,
         Map.merge(context, %{pane: child_pid(:buffer_pane), box: root_state().frame.size.box})}
      end

      then_ "a smaller window, and the first one again", context do
        resize({1_300, 800})
        in_place?()
        resize(context.box)
        in_place?()
        assert child_pid(:buffer_pane) == context.pane
        {:ok, context}
      end

      then_ "a zoomed chrome has higher headers, and the panes begin below them", context do
        before = Renderizer.editor_layout(root_state()).base_header.size.height
        zoom = root_state().chrome_zoom
        ViewStore.set_chrome_zoom(150)
        assert wait_until(fn -> root_state().chrome_zoom != zoom end)
        settle()
        assert Renderizer.editor_layout(root_state()).base_header.size.height > before
        in_place?()
        ViewStore.set_chrome_zoom(zoom)
        assert wait_until(fn -> root_state().chrome_zoom == zoom end)
        settle()
        in_place?()
        {:ok, context}
      end

      then_ "a status message comes and goes", context do
        ViewStore.show_status("Something to say", :info)
        assert wait_until(fn -> root_state().status_message == "Something to say" end)
        settle()
        in_place?()
        {:ok, context}
      end
    end

    scenario "with the picker open" do
      then_ "it stays in the window, and takes a choice after", context do
        box = root_state().frame.size.box
        Probes.click_element("row_pane_header_base")
        assert wait_until(fn -> child_state(:base_picker) != nil end)
        settle()
        resize({1_000, 700})
        frame = child_state(:base_picker).frame
        assert frame.pin.x >= 0 and frame.pin.x + frame.size.width <= 1_000
        assert frame.pin.y + frame.size.height <= 700
        ViewStore.set_theme(:typewriter)
        assert wait_until(fn -> root_state().theme == :typewriter end)
        settle()
        assert child_state(:base_picker) != nil
        refute working().focused
        click_row("suggested_HEAD")
        assert wait_until(fn -> child_state(:base_picker) == nil end)
        resize(box)
        assert Quillex.RadixCache.VcsStore.get_state().comparison.base == "HEAD"
        {:ok, context}
      end
    end
  end
end
