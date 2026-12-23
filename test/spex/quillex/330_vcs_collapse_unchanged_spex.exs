defmodule Quillex.VcsCollapseUnchangedSpex do
  @moduledoc """
  Collapse Unchanged: runs of lines that are the same on both sides are one row
  on each, three lines away from every change, and are shown again by a click or
  by the caret going there. Typing, scrolling and going from change to change
  work as they do without it.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{VcsStore, ViewStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  # Line 50 is another one, two come after line 100, lines 150 to 152 go.
  setup_all do
    scratch = start!()
    lines = Enum.map(1..200, &"line #{&1}")
    ScratchRepo.commit_files(scratch, %{"story.txt" => Enum.join(lines, "\n")}, "Story")

    now =
      Enum.flat_map(1..200, fn
        50 -> ["line fifty"]
        100 -> ["line 100", "new one", "new two"]
        n when n in 150..152 -> []
        n -> ["line #{n}"]
      end)

    ScratchRepo.write(scratch, "story.txt", Enum.join(now, "\n"))
    on_exit(fn -> VcsStore.set_option(:collapse_unchanged, false) end)
    {:ok, scratch: scratch}
  end

  # %{first hidden line => how many}
  defp hidden(pane), do: Map.new(pane.decorations.collapsed, fn {at, run} -> {at, run.count} end)

  defp at(line, col \\ 1) do
    {:ok, _} = Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {line, col}})
    assert wait_until(fn -> working().cursor == {line, col} end)
    settle()
  end

  # On the screen, a row of a pane counted from the top of its document.
  defp row_point(id, row) do
    pane = child_state(id)
    {x, _y} = point_in(id)
    {_x, top} = Map.fetch!(Quillex.RootScene.Renderizer.editor_layout(root_state()), id).pin.point
    y = top + (row - 0.5) * pane.font.size + 4 - pane.scroll.offset_y
    assert y > top and y < top + pane.frame.size.height, "row #{row} is not in view"
    {x, y}
  end

  defp click_collapsed(id, line) do
    row = display_row(child_state(id), line)
    {x, y} = row_point(id, row)
    Probes.click(x, y)
  end

  defp toggle do
    open_menu()
    Probes.click_element("icon_menu_vcs_vcs_collapse_unchanged")
    Probes.send_keys("escape", [])
    settle()
  end

  spex "Collapse Unchanged" do
    scenario "turning it on" do
      given_ "a comparison with the last commit, every line of it on show", context do
        enter!()
        VcsStore.set_base("HEAD")
        settle()
        show!("story.txt")
        assert wait_until(fn -> working().cursor == {50, 1} end)
        refute menu_item(:vcs, "vcs_collapse_unchanged").checked?
        assert hidden(base()) == %{}
        assert hidden(working()) == %{}
        {:ok, context}
      end

      then_ "from the menu, three lines are left around each change, on both sides", context do
        height = caret_height(working())
        toggle()
        assert menu_item(:vcs, "vcs_collapse_unchanged").checked?
        assert hidden(base()) == %{1 => 46, 54 => 44, 104 => 43, 156 => 45}
        assert hidden(working()) == %{1 => 46, 54 => 44, 106 => 43, 155 => 45}
        assert working().decorations.collapsed[54].label == "… 44 unchanged lines"
        assert level?()
        # 200 lines and two blank rows, and four rows for 178 of them.
        assert rows_of(working()) == 202 - 178 + 4
        assert display_row(base(), 149) == display_row(working(), 151)
        assert caret_height(working()) <= height
        {:ok, context}
      end
    end

    # For the eye: how the rows look among the changes.
    scenario "what it looks like" do
      then_ "it is pictured", context do
        for theme <- [:alchemical_light, :typewriter, :high_contrast, :alchemical_dark] do
          ViewStore.set_theme(theme)
          assert wait_until(fn -> root_state().theme == theme end)
          settle()
          Process.sleep(500)
          Probes.take_screenshot("330_collapsed_#{theme}")
        end

        {:ok, context}
      end
    end

    scenario "going from change to change" do
      then_ "Alt+Down finds each of them", context do
        for line <- [101, 152] do
          Probes.send_keys("down", ["alt"])
          assert wait_until(fn -> working().cursor == {line, 1} end), inspect(working().cursor)
          settle()
          assert level?()
        end

        assert says(:working_header) =~ "change 3 of 3"
        Probes.send_keys("up", ["alt"])
        Probes.send_keys("up", ["alt"])
        assert wait_until(fn -> working().cursor == {50, 1} end)
        settle()
        assert map_size(hidden(working())) == 4
        {:ok, context}
      end

      then_ "the arrows step over what is hidden", context do
        at(53)
        Probes.send_keys("down", [])
        assert wait_until(fn -> working().cursor == {98, 1} end)
        settle()
        Probes.send_keys("up", [])
        assert wait_until(fn -> working().cursor == {53, 1} end)
        assert map_size(hidden(working())) == 4
        {:ok, context}
      end
    end

    scenario "showing lines again" do
      then_ "a click on the row on the right shows them on both sides", context do
        click_collapsed(:buffer_pane, 54)
        assert wait_until(fn -> hidden(working()) == %{1 => 46, 106 => 43, 155 => 45} end)
        settle()
        assert hidden(base()) == %{1 => 46, 104 => 43, 156 => 45}
        assert level?()
        assert working().cursor == {53, 1}
        {:ok, context}
      end

      then_ "so does one on the left", context do
        # The rows above are out of the way first: what is clicked is in view.
        at(98)
        Probes.send_keys("down", ["alt"])
        assert wait_until(fn -> working().cursor == {101, 1} end)
        settle()
        click_collapsed(:base_pane, 104)
        assert wait_until(fn -> hidden(base()) == %{1 => 46, 156 => 45} end)
        settle()
        assert hidden(working()) == %{1 => 46, 155 => 45}
        assert level?()
        {:ok, context}
      end

      then_ "a line that is gone to is shown, with those around it", context do
        at(20)

        assert wait_until(fn -> hidden(working()) == %{1 => 16, 24 => 23, 155 => 45} end),
               inspect(hidden(working()))

        settle()
        assert hidden(base()) == %{1 => 16, 24 => 23, 156 => 45}
        assert level?()
        {:ok, context}
      end

      then_ "from the base too", context do
        ref = %{uuid: Quillex.RadixCache.DiffStore.get_state().left.buffer_uuid}
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {180, 1}})

        assert wait_until(fn -> hidden(base()) == %{1 => 16, 24 => 23, 156 => 21, 184 => 17} end),
               inspect(hidden(base()))

        settle()
        assert hidden(working()) == %{1 => 16, 24 => 23, 155 => 21, 183 => 17}
        assert level?()
        {:ok, context}
      end
    end

    scenario "typing" do
      then_ "off and on, everything is hidden again but where the caret is", context do
        at(50)
        toggle()
        assert hidden(working()) == %{}
        assert level?()
        toggle()
        assert hidden(working()) == %{1 => 46, 54 => 44, 106 => 43, 155 => 45}
        {:ok, context}
      end

      then_ "a new change keeps its lines on show, and the root scene hears nothing", context do
        at(53, 8)
        # The first key makes the document dirty, which a tab does show.
        Probes.send_text("x")

        assert wait_until(fn ->
                 hidden(working()) == %{1 => 46, 57 => 41, 106 => 43, 155 => 45}
               end)

        messages =
          root_hears(fn ->
            Probes.send_keys("enter", [])

            assert wait_until(fn ->
                     hidden(working()) == %{1 => 46, 58 => 41, 107 => 43, 156 => 45}
                   end),
                   inspect(hidden(working()))

            assert hidden(base())[57] == 41
          end)

        assert messages == [], inspect(messages, limit: 5)
        settle()
        assert level?()
        {:ok, context}
      end

      then_ "undone, the change is gone and the caret still in sight", context do
        assert Enum.any?(1..5, fn _ ->
                 Probes.send_keys("z", ["ctrl"])
                 settle()
                 Enum.at(working().lines, 52) == "line 53" and length(working().lines) == 199
               end)

        assert wait_until(fn -> not is_map_key(working().decorations.marks, 53) end)
        {line, _} = working().cursor
        refute ScenicWidgets.TextField.Decorations.hidden?(working().decorations, line)
        assert level?()
        {:ok, context}
      end
    end

    scenario "leaving" do
      then_ "the editor has every line, and the caret is where it was", context do
        cursor = working().cursor
        leave!()
        assert working().decorations == nil
        assert working().cursor == cursor
        assert rows_of(working()) == 199
        {:ok, context}
      end
    end
  end
end
