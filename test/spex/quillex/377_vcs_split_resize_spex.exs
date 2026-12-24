defmodule Quillex.VcsSplitResizeSpex do
  @moduledoc """
  The partition between the two sides of a comparison is dragged by a pill like
  the sidebar's, at the same height; a double click puts it back in the middle.

  Real pointer moves and presses, on the pill where it is drawn.
  """
  use SexySpex
  @moduletag timeout: 120_000

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.ViewStore
  alias Quillex.RootScene.Renderizer
  alias Quillex.TestHelpers.{ScratchRepo, SemanticProbe}
  alias ScenicMcp.Probes

  setup_all do
    scratch = start!()

    many = Enum.map_join(1..200, "\n", &"line #{&1}")
    ScratchRepo.write(scratch, "same.txt", String.replace(many, "line 3\n", "line three\n"))

    on_exit(fn -> ViewStore.set_diff_split(500) end)
    {:ok, scratch: scratch}
  end

  defp layout, do: Renderizer.editor_layout(root_state())
  defp left, do: layout().base_pane.size.width
  defp right, do: layout().buffer_pane.size.width

  defp pill(id \\ :split_handle) do
    {:ok, {x, y}} = SemanticProbe.screen_centre(id)
    {round(x), round(y)}
  end

  defp fill do
    [bubble] = Scenic.Graph.get(root_scene().assigns.graph, :split_bubble)
    Scenic.Primitive.get_style(bubble, :fill)
  end

  defp press({x, y}) do
    Probes.send_mouse_move(x, y)
    Probes.mouse_down(x, y)
  end

  defp drag_by(dx) do
    {x, y} = pill()
    press({x, y})
    assert wait_until(fn -> root_state().split_resizing end)
    for step <- 1..5, do: Probes.send_mouse_move(x + div(dx * step, 5), y)
    {x + dx, y}
  end

  defp drop({x, y}) do
    Probes.mouse_up(x, y)
    assert wait_until(fn -> not root_state().split_resizing end)
    settle()
  end

  defp drawn_as_laid_out? do
    base().frame.size.width == left() and working().frame.size.width == right()
  end

  spex "The partition between the two sides" do
    scenario "in Uncommitted, with a box to commit from" do
      given_ "a changed file, side by side", context do
        enter!()
        start_staging!()
        show!("same.txt")
        {:ok, context}
      end

      then_ "there is a pill in the middle, as high as the sidebar's", context do
        {x, y} = pill()
        assert_in_delta x, layout().buffer_pane.pin.x, 1
        {_, sidebar_y} = pill(:file_nav_resize_handle)
        assert_in_delta y, sidebar_y, 1
        {:ok, context}
      end

      then_ "it lights under the pointer, and goes out when that leaves", context do
        idle = fill()
        {x, y} = pill()
        Probes.send_mouse_move(x, y)
        assert wait_until(fn -> fill() != idle end)
        Probes.send_mouse_move(x + 300, y - 200)
        assert wait_until(fn -> fill() == idle end)
        {:ok, context}
      end

      when_ "it is dragged to the right, and is still held", context do
        before = %{left: left(), right: right(), caret: working().cursor, base: base().cursor}
        at = drag_by(200)
        {:ok, Map.merge(context, %{before: before, at: at, pane: child_pid(:buffer_pane)})}
      end

      then_ "both sides follow already, and nothing is in the store yet", context do
        assert wait_until(fn -> abs(left() - context.before.left - 200) <= 2 end)
        assert wait_until(&drawn_as_laid_out?/0)
        assert left() + right() == context.before.left + context.before.right
        assert ViewStore.get_state().diff_split == 500
        {:ok, context}
      end

      when_ "a message appears and goes while it is held", context do
        ViewStore.show_status("something else happened", :info, :split_spex)
        assert wait_until(fn -> root_state().status_message != nil end)
        ViewStore.clear_status_about(:split_spex)
        assert wait_until(fn -> root_state().status_message == nil end)
        {:ok, context}
      end

      then_ "it stays where it was dragged to", context do
        assert abs(left() - context.before.left - 200) <= 2
        {:ok, context}
      end

      when_ "it is let go", context do
        drop(context.at)
        {:ok, context}
      end

      then_ "the place is kept; the panes, the carets and the rows are what they were",
            context do
        assert wait_until(fn -> ViewStore.get_state().diff_split > 500 end)
        assert abs(left() - context.before.left - 200) <= 2
        assert child_pid(:buffer_pane) == context.pane
        assert working().cursor == context.before.caret
        assert base().cursor == context.before.base
        assert level?()
        {:ok, context}
      end

      then_ "the buttons over a change moved with it", context do
        click_section(:stage, 3)
        assert wait_until(fn -> "same.txt" in listed(:staged) end)
        {:ok, context}
      end
    end

    scenario "another file, and the other comparison" do
      when_ "the branches are compared, which has no such box", context do
        share = ViewStore.get_state().diff_split
        Quillex.RadixCache.VcsStore.show(:branches)
        settle()
        show!("lib/calc.ex")
        {:ok, Map.put(context, :share, share)}
      end

      then_ "the partition is where it was, and the pill on it", context do
        assert ViewStore.get_state().diff_split == context.share
        assert left() > right()
        {x, _} = pill()
        assert_in_delta x, layout().buffer_pane.pin.x, 1
        {:ok, context}
      end

      when_ "it is dragged far past the left edge", context do
        drop(drag_by(-3_000))
        {:ok, context}
      end

      then_ "a side is left that can be read and dragged back", context do
        assert left() >= 100
        assert wait_until(&drawn_as_laid_out?/0)
        {:ok, context}
      end

      when_ "the pill is clicked twice", context do
        {x, y} = pill()
        press({x, y})
        Probes.send_mouse_move(x + 2, y)
        Probes.mouse_up(x + 2, y)
        Probes.mouse_down(x, y)
        Probes.mouse_up(x, y)
        {:ok, context}
      end

      then_ "the sides are equal again", context do
        assert wait_until(fn -> ViewStore.get_state().diff_split == 500 end)
        assert wait_until(fn -> abs(left() - right()) <= 1 end)
        assert wait_until(&drawn_as_laid_out?/0)
        refute root_state().split_resizing
        {:ok, context}
      end
    end

    scenario "what lies over the pill" do
      when_ "a dialog is open and a drag goes over where the pill is", context do
        {x, y} = pill()
        Probes.send_keys("o", ["ctrl"])
        # The dialog is there to hear Escape once it answers.
        assert wait_until(fn -> root_state().show_file_picker end)
        assert child_state(:file_picker) != nil
        settle()
        press({x, y})
        Probes.send_mouse_move(x + 150, y)
        Probes.mouse_up(x + 150, y)
        settle()
        {:ok, context}
      end

      then_ "the sides are as they were", context do
        refute root_state().split_resizing
        assert ViewStore.get_state().diff_split == 500
        Probes.send_keys("escape", [])
        assert wait_until(fn -> not root_state().show_file_picker end)
        {:ok, context}
      end
    end

    scenario "the sidebar's own pill, with no box under the list" do
      then_ "it is dragged where it is drawn", context do
        Quillex.RadixCache.VcsStore.show(:uncommitted)
        settle()
        assert child_state(:commit_box) == nil
        width = root_state().file_nav_width

        for by <- [60, -60] do
          {x, y} = pill(:file_nav_resize_handle)
          press({x, y})
          assert wait_until(fn -> root_state().file_nav_resizing end), "the press missed the pill"
          Probes.send_mouse_move(x + by, y)
          Probes.mouse_up(x + by, y)
          assert wait_until(fn -> not root_state().file_nav_resizing end)
          settle()
        end

        assert ViewStore.get_state().file_nav_width == width
        {:ok, context}
      end
    end

    scenario "that pill, over the box to commit from" do
      when_ "it is dragged where it is drawn", context do
        commit_section(true)
        assert child_state(:commit_box) != nil
        {x, y} = pill(:file_nav_resize_handle)
        width = root_state().file_nav_width
        settle()
        context = Map.put(context, :caret, working().cursor)
        press({x, y})
        assert wait_until(fn -> root_state().file_nav_resizing end), "the press missed the pill"
        Probes.send_mouse_move(x + 60, y)
        Probes.mouse_up(x + 60, y)
        {:ok, Map.put(context, :width, width)}
      end

      then_ "the sidebar is wider, and no caret went to where it was pressed", context do
        assert wait_until(fn -> ViewStore.get_state().file_nav_width == context.width + 60 end)
        settle()
        assert working().cursor == context.caret
        leave!()
        {:ok, context}
      end

      then_ "out of the mode there is no partition to drag", context do
        assert Scenic.Graph.get(root_scene().assigns.graph, :split_handle_group) == []
        {:ok, context}
      end
    end
  end
end
