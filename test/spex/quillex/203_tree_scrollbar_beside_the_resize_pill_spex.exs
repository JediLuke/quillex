defmodule Quillex.TreeScrollbarBesideTheResizePillSpex do
  @moduledoc """
  The file tree's scrollbar thumb scrolls the tree, even where it passes
  the sidebar's resize pill.

  The pill (the ↔ bubble on the divider, 24 px) sits on the tree's
  scrollbar column at 90 % of the pane's height. Its hit area was an
  invisible 32×52 rect, 14 px taller than the bubble above and below, so a
  press on the visible thumb just above the bubble grabbed the pill: the
  drag resized the sidebar and the tree did not scroll (QA B-250).

  Real wheel, press and drag. Asserted on the thumb's place on screen and
  the document's left edge.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticHelpers, SemanticProbe}

  @thumb {:scrollbar_y_thumb, :default}

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  # A click on a folder's row expands it.
  defp expand(name) do
    {:ok, {x, y}} = SemanticProbe.screen_centre({:row_click, Path.join(File.cwd!(), name)})
    Probes.send_mouse_move(x, y)
    Probes.click(x, y)
    Process.sleep(600)
  end

  defp thumb do
    case SemanticProbe.screen_centre(@thumb) do
      {:ok, {x, y}} -> {x, y, SemanticProbe.dump(@thumb).entry.screen_bounds.height}
      _ -> nil
    end
  end

  # Wheel the tree down until the thumb reaches the pill's height.
  defp wheel_thumb_to(y, at, attempts \\ 200)
  defp wheel_thumb_to(_y, _at, 0), do: thumb()

  defp wheel_thumb_to(y, {ax, ay} = at, attempts) do
    case thumb() do
      {_x, ty, _h} = t when ty >= y ->
        t

      _ ->
        Probes.send_scroll(0, -1, ax, ay)
        Process.sleep(40)
        wheel_thumb_to(y, at, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      Probes.send_mouse_move(1000, 600)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "The tree's scrollbar thumb scrolls beside the resize pill",
    description:
      "a drag on the thumb just above the pill scrolls the tree, the sidebar keeps its width",
    tags: [:file_tree, :scrollbar, :mouse, :regression] do
    scenario "the thumb is dragged up from just above the pill" do
      given_ "a long open tree, wheeled until its thumb passes the resize pill", context do
        toggle_file_nav()
        expand("lib")
        expand("test")
        {:ok, {hx, hy}} = SemanticProbe.screen_centre(:file_nav_resize_handle)
        {tx, ty, th} = wheel_thumb_to(hy - 20, {hx - 120, 300})
        press_y = hy - 20

        unless ty - th / 2 < press_y and press_y < ty + th / 2 do
          flunk(
            "setup: the thumb (centre #{ty}, height #{th}) never covered y #{press_y}: vacuous"
          )
        end

        {:ok,
         Map.merge(context, %{
           press: {tx, press_y},
           thumb_y: ty,
           doc_x: SemanticHelpers.get_buffer_frame().x
         })}
      end

      when_ "the visible thumb, 20 px above the pill's centre, is dragged 200 px up", context do
        {x, y} = context.press
        RealKeys.drag(x, y, x - 30, y - 200, 12)
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the tree scrolled up and the sidebar kept its width", context do
        doc_x = SemanticHelpers.get_buffer_frame().x

        assert doc_x == context.doc_x,
               "the drag on the thumb resized the sidebar: document left edge #{context.doc_x} → #{doc_x}"

        {_x, ty, _h} = thumb()

        assert ty < context.thumb_y - 100,
               "the drag on the thumb did not scroll the tree (thumb centre #{context.thumb_y} → #{ty})"

        {:ok, context}
      end
    end
  end
end
