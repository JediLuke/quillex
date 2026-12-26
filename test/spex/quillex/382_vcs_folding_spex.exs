defmodule Quillex.VcsFoldingSpex do
  @moduledoc """
  Code is folded in a comparison as it is without one: with the triangle beside a
  line's number, the keys and the menu. A block is folded on both sides at once, with
  what faces it, so the two stay level and scroll as one.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, VcsStore}
  alias Quillex.TestHelpers.{RealKeys, ScratchRepo}
  alias ScenicMcp.Probes

  # Blocks of four lines: `block 1` is on lines 1 to 4, `block 2` on 5 to 8. Of the
  # second one line is another, the fifth is longer by three, and one is new after
  # the eighth.
  setup_all do
    scratch = start!()
    block = &["def block_#{&1} do", "  one = #{&1}", "  two = #{&1}", "end"]
    old = Enum.flat_map(1..60, block)

    now =
      Enum.flat_map(1..60, fn
        2 -> ["def block_2 do", "  one = 22", "  two = 2", "end"]
        5 -> ["def block_5 do", "  one = 5", "  x", "  y", "  z", "  two = 5", "end"]
        8 -> block.(8) ++ ["def fresh do", "  :fresh", "end"]
        n -> block.(n)
      end)

    ScratchRepo.commit_files(
      scratch,
      %{"code.ex" => Enum.join(old, "\n"), "gone.ex" => Enum.join(old, "\n")},
      "Code"
    )

    ScratchRepo.write(scratch, "code.ex", Enum.join(now, "\n"))
    ScratchRepo.delete(scratch, "gone.ex")
    {:ok, scratch: scratch}
  end

  defp hidden(pane), do: Map.new(pane.decorations.collapsed, fn {at, run} -> {at, run.count} end)
  defp folded(pane), do: pane.decorations.folded |> Map.keys() |> Enum.sort()

  # Beside the number of a line, where its triangle is.
  defp gutter(id, line) do
    pane = child_state(id)
    {x, y} = pane.frame.pin.point
    {x + 7, y + 4 + (display_row(pane, line) - 0.5) * pane.font.size - pane.scroll.offset_y}
  end

  defp click_gutter(id, line) do
    {x, y} = gutter(id, line)
    Probes.click(x, y)
    settle()
  end

  defp triangle(id, line),
    do: Scenic.Graph.get(:sys.get_state(child_pid(id)).assigns.graph, {:fold_toggle, line})

  defp at(line, col \\ 1) do
    {:ok, _} = Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {line, col}})
    assert wait_until(fn -> working().cursor == {line, col} end)
    settle()
  end

  defp unfold do
    RealKeys.chord(:key_rightbrace, [:ctrl, :alt])
    assert wait_until(fn -> hidden(working()) == %{} end)
    settle()
    assert hidden(base()) == %{} and level?()
  end

  defp picture(name) do
    if folder = System.get_env("VCS_PICTURES") do
      Process.sleep(500)
      {_, 0} = System.cmd("xwd", ["-root", "-silent", "-out", "#{folder}/382_#{name}.xwd"])
    end
  end

  spex "Folding in a comparison" do
    scenario "the gutter" do
      given_ "a changed file, side by side", context do
        enter!()
        show!("code.ex")
        assert level?()
        picture("open")
        {:ok, context}
      end

      then_ "it is as wide as without a comparison: + and − are not beside the lines", context do
        assert working().decorations.marks[6] == "~"
        assert ScenicWidgets.TextField.State.mark_column_width(working()) == 0
        {:ok, context}
      end

      then_ "with the pointer beside a block there is a triangle, on either side", context do
        for id <- [:buffer_pane, :base_pane] do
          assert triangle(id, 1) == []
          {x, y} = gutter(id, 1)
          Probes.send_mouse_move(x, y)
          assert wait_until(fn -> triangle(id, 1) != [] end)
          Probes.send_mouse_move(x + 300, y)
          assert wait_until(fn -> triangle(id, 1) == [] end)
        end

        {:ok, context}
      end

      then_ "a press on it folds the block on both sides", context do
        rows = rows_of(working())
        click_gutter(:buffer_pane, 1)
        assert hidden(working()) == %{2 => 2}
        assert hidden(base()) == %{2 => 2}
        assert {folded(working()), folded(base())} == {[1], [1]}
        assert triangle(:buffer_pane, 1) != [] and triangle(:base_pane, 1) != []
        assert rows_of(working()) == rows - 1
        assert level?()
        {:ok, context}
      end

      then_ "from the left too, where the other side's block is longer", context do
        click_gutter(:base_pane, 17)
        assert hidden(base()) == %{2 => 2, 18 => 2}
        assert hidden(working()) == %{2 => 2, 18 => 5}
        assert working().decorations.collapsed[18].label == "  … 5 lines, 1 change"
        assert level?()
        {:ok, context}
      end

      then_ "a block that is on one side only faces a blank row", context do
        fresh = 36
        assert Enum.at(working().lines, fresh - 1) == "def fresh do"
        click_gutter(:buffer_pane, fresh)
        assert hidden(working())[fresh + 1] == 1
        assert hidden(base()) == %{2 => 2, 18 => 2}
        assert level?()
        picture("folded")
        {:ok, context}
      end

      then_ "scrolled, the two sides are still at the same lines", context do
        {x, y} = point_in(:base_pane)
        Probes.send_scroll(0, -8, x, y)
        assert wait_until(fn -> base().scroll.offset_y > 0 and level?() end)
        assert display_row(base(), 120) == display_row(working(), 126)
        Probes.send_scroll(0, 40, x, y)
        assert wait_until(fn -> working().scroll.offset_y == 0 and level?() end)
        {:ok, context}
      end

      then_ "a press on the row that says so, or on the triangle, unfolds it", context do
        {x, y} = gutter(:base_pane, 2)
        Probes.click(x + 200, y)
        assert wait_until(fn -> folded(working()) == [17, 36] end)
        settle()
        assert folded(base()) == [17]
        click_gutter(:buffer_pane, 17)
        assert folded(working()) == [36]
        assert level?()
        {:ok, context}
      end
    end

    scenario "the keys and the menu" do
      then_ "the caret's block is folded, and the caret is on its header", context do
        unfold()
        at(7)
        RealKeys.chord(:key_leftbrace, [:ctrl, :alt])
        assert wait_until(fn -> hidden(working()) == %{6 => 2} end)
        assert wait_until(fn -> working().cursor == {5, 15} end)
        settle()
        assert hidden(base()) == %{6 => 2}
        assert level?()
        {:ok, context}
      end

      then_ "Down steps over it, and the arrow into it opens it", context do
        Probes.send_keys("down", [])
        assert wait_until(fn -> elem(working().cursor, 0) == 8 end)
        at(5, 15)
        Probes.send_keys("right", [])
        assert wait_until(fn -> working().cursor == {6, 1} and hidden(working()) == %{} end)
        settle()
        assert level?()
        {:ok, context}
      end

      then_ "going to a change that is folded opens it", context do
        click_gutter(:buffer_pane, 5)
        assert hidden(working()) == %{6 => 2}
        # Nothing can be staged that is out of sight.
        refute 6 in Enum.map(section_buttons(), & &1.value)
        at(1)
        Probes.send_keys("down", ["alt"])
        assert wait_until(fn -> working().cursor == {6, 1} and hidden(working()) == %{} end)
        settle()
        assert 6 in Enum.map(section_buttons(), & &1.value)
        {:ok, context}
      end

      then_ "with the keyboard on the left it is the left caret's", context do
        ref = %{uuid: DiffStore.get_state().left.buffer_uuid}
        Probes.send_keys("f6", [])
        assert wait_until(fn -> root_state().keyboard_owner == :base_pane end)
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {15, 1}})
        assert wait_until(fn -> base().cursor == {15, 1} end)
        settle()
        RealKeys.chord(:key_leftbrace, [:ctrl, :alt])
        assert wait_until(fn -> hidden(base()) == %{14 => 2} end)
        assert wait_until(fn -> base().cursor == {13, 15} end)
        settle()
        assert level?()
        Probes.send_keys("f6", [])
        assert wait_until(fn -> root_state().keyboard_owner == :buffer end)
        unfold()
        {:ok, context}
      end

      then_ "a fold level is that of the whole file, on both sides", context do
        at(30)
        assert menu_item(:view, "toggle_fold").enabled?
        assert menu_item(:view, "fold_level").enabled?
        Scenic.Scene.put_child(root_scene(), :buffer_pane, {:action, {:fold_to_level, 1}})
        assert wait_until(fn -> length(folded(working())) == 61 end)
        settle()
        assert length(folded(base())) == 60
        assert level?()
        picture("level")
        unfold()
        {:ok, context}
      end
    end

    scenario "typing" do
      then_ "folds below follow the lines, and undo brings them back", context do
        click_gutter(:buffer_pane, 36)
        click_gutter(:buffer_pane, 17)
        at(3, 3)
        Probes.send_keys("enter", [])
        assert wait_until(fn -> folded(working()) == [18, 37] end)
        settle()
        assert folded(working()) == [18, 37] and folded(base()) == [17]
        assert level?()
        Probes.send_keys("z", ["ctrl"])
        assert wait_until(fn -> folded(working()) == [17, 36] end)
        settle()
        assert level?()
        {:ok, context}
      end

      then_ "Enter at the end of a folded header shows the new line", context do
        at(17, 15)
        Probes.send_keys("enter", [])
        assert wait_until(fn -> elem(working().cursor, 0) == 18 end)
        settle()
        assert folded(working()) == [37]
        assert level?()
        Probes.send_keys("z", ["ctrl"])
        settle()
        unfold()
        {:ok, context}
      end
    end

    scenario "with unchanged lines collapsed as well" do
      then_ "a folded block is in sight among them", context do
        at(6)
        click_gutter(:buffer_pane, 9)
        VcsStore.set_option(:collapse_unchanged, true)
        assert wait_until(fn -> map_size(hidden(working())) > 2 end)
        settle()
        assert 9 in folded(working())
        assert hidden(working())[10] == 2
        assert level?()
        VcsStore.set_option(:collapse_unchanged, false)
        settle()
        unfold()
        {:ok, context}
      end
    end

    scenario "the + and − beside the lines" do
      then_ "are there when asked for, from the menu", context do
        row = menu_item(:vcs, "vcs_change_marks")
        refute row.checked?
        width = working().line_number_width
        open_menu()
        Probes.click_element("icon_menu_vcs_vcs_change_marks")
        assert wait_until(fn -> working().line_number_width > width end)
        Probes.send_keys("escape", [])
        assert base().line_number_width > width
        settle()
        picture("marks")
        VcsStore.set_option(:change_marks, false)
        assert wait_until(fn -> working().line_number_width == width end)
        {:ok, context}
      end
    end

    scenario "a file that is gone, which is shown by itself" do
      then_ "is folded as a document is", context do
        click_row("gone.ex")
        assert wait_until(fn -> root_state().compare == :base_only end)
        settle()
        click_gutter(:base_pane, 1)
        assert wait_until(fn -> base().folds == MapSet.new([1]) end)
        RealKeys.chord(:key_rightbrace, [:ctrl, :alt])
        assert wait_until(fn -> base().folds == MapSet.new() end)
        {:ok, context}
      end
    end

    scenario "leaving" do
      then_ "the document's own folds are what they were: none", context do
        show!("code.ex")
        click_gutter(:buffer_pane, 1)
        leave!()
        assert working().folds == MapSet.new() and working().folding == true
        {:ok, context}
      end
    end
  end
end
