defmodule Quillex.VcsStagingPartsSpex do
  @moduledoc """
  One change of a file, or some of its lines, staged and taken out again: by the
  buttons between the two sides, and by keys for where the caret or the selection
  is.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, VcsStore, ViewStore}
  alias Quillex.RootScene.Renderizer
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  @story Enum.map(1..120, &"line #{&1}")

  # Line 10 is another one, three lines come after 30, 60 and 61 are two others,
  # and 100 is gone.
  @now Enum.flat_map(1..120, fn
         10 -> ["line ten"]
         30 -> ["line 30", "a", "b", "c"]
         60 -> ["sixty"]
         61 -> ["sixty-one"]
         100 -> []
         n -> ["line #{n}"]
       end)

  setup_all do
    scratch = start!()
    ScratchRepo.commit_files(scratch, %{"story.txt" => text(@story)}, "Story")
    ScratchRepo.write(scratch, "story.txt", text(@now))
    {:ok, scratch: scratch}
  end

  defp text(lines), do: Enum.join(lines, "\n") <> "\n"
  defp staged(context), do: ScratchRepo.staged(context.scratch, "story.txt")
  defp areas, do: DiffStore.get_state().areas
  defp changes, do: DiffStore.get_state().change_count

  defp at(line) do
    {:ok, _} = Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {line, 1}})
    assert wait_until(fn -> working().cursor == {line, 1} end)
    settle()
  end

  # Of each change in sight.
  defp buttons, do: for(mark <- section_buttons(), do: Enum.map(mark.buttons, & &1.id))

  defp press(key), do: Probes.send_keys(key, ["ctrl", "alt"])

  # The index holds exactly this, and the views have caught up with it.
  defp staged!(context, lines, fun) do
    fun.()
    assert wait_until(fn -> staged(context) == text(lines) end), inspect(outcome())
    settle()
  end

  defp outcome, do: {VcsStore.get_state().outcome, root_state().status_message}

  # Everything that is staged of it taken out, in a terminal.
  defp afresh(context) do
    ScratchRepo.git!(context.scratch, ["reset", "-q", "--", "story.txt"])
    assert wait_until(fn -> listed(:staged) == [] end)
    click_row("story.txt", :unstaged)
    await_split!("story.txt")
    assert wait_until(fn -> changes() == 4 end)
    settle()
  end

  defp says!(words),
    do: assert(wait_until(fn -> Query.text_visible?(words) end), inspect(outcome()))

  spex "Staging parts of a file" do
    scenario "between the two sides" do
      given_ "a file with four changes, against the last commit", context do
        enter!()
        start_staging!()
        click_row("story.txt", :unstaged)
        await_split!("story.txt")
        assert changes() == 4
        {:ok, context}
      end

      then_ "each change has its buttons, in words, and the sides are equally wide", context do
        layout = Renderizer.editor_layout(root_state())
        assert layout.buffer_pane.pin.x == layout.base_pane.pin.x + layout.base_pane.size.width
        assert [%{buttons: [%{label: "Stage"}, %{label: "Discard"}]} | _] = section_buttons()
        assert abs(layout.base_pane.size.width - layout.buffer_pane.size.width) <= 1
        assert Enum.uniq(buttons()) == [[:stage, :discard]]
        {:ok, context}
      end

      then_ "the buttons are over the changes, wherever they are scrolled to", context do
        level = fn ->
          for %{top: top, value: line} <- section_buttons() do
            pane = working()
            row = ScenicWidgets.TextField.Renderer.row_top(pane, display_row(pane, line))
            assert top == row - pane.scroll.offset_y
          end
        end

        assert length(level.()) >= 1
        {x, y} = point_in(:buffer_pane)
        Probes.send_scroll(0, -12, x, y)
        assert wait_until(fn -> working().scroll.offset_y > 0 end)
        settle()
        assert length(level.()) >= 1
        Probes.send_scroll(0, 50, x, y)
        assert wait_until(fn -> working().scroll.offset_y == 0 end)
        settle()
        {:ok, context}
      end

      then_ "one stages its change and no other", context do
        only = List.insert_at(@story, 30, ["a", "b", "c"]) |> List.flatten()
        staged!(context, only, fn -> click_section(:stage, 31) end)
        # It keeps its place, as what is staged.
        assert wait_until(fn -> areas() == [:unstaged, :staged, :unstaged, :unstaged] end)
        assert "story.txt" in listed(:staged) and "story.txt" in listed(:unstaged)
        assert Query.text_visible?("Staged")
        # The file on disk is as it was.
        assert File.read!(ScratchRepo.path(context.scratch, "story.txt")) == text(@now)
        {:ok, context}
      end

      then_ "and beside what is staged, one takes it out again", context do
        click_row("story.txt", :staged)
        assert wait_until(fn -> working().read_only end)
        settle()
        assert buttons() == [[:unstage]]
        staged!(context, @story, fn -> click_section(:unstage, 31) end)
        {:ok, context}
      end
    end

    scenario "with keys" do
      given_ "nothing staged", context do
        afresh(context)
        {:ok, context}
      end

      then_ "the change the caret is in is staged", context do
        at(10)
        staged!(context, List.replace_at(@story, 9, "line ten"), fn -> press("s") end)
        assert wait_until(fn -> areas() == [:staged, :unstaged, :unstaged, :unstaged] end)
        {:ok, context}
      end

      then_ "of lines that were added, those that are selected", context do
        at(32)
        Probes.send_keys("down", ["shift"])
        assert wait_until(fn -> working().selection != nil end)
        settle()

        lines =
          @story |> List.replace_at(9, "line ten") |> List.insert_at(30, "b")

        staged!(context, lines, fn -> press("s") end)
        # Its neighbours are still to be staged, before it and after it.
        assert wait_until(fn ->
                 areas() == [:staged, :unstaged, :staged, :unstaged, :unstaged, :unstaged]
               end)

        {:ok, context}
      end

      then_ "and half of a replaced block, with what it replaces", context do
        afresh(context)
        at(64)
        Probes.send_keys("end", ["shift"])
        assert wait_until(fn -> working().selection != nil end)
        settle()
        assert Enum.at(working().lines, 63) == "sixty-one"
        staged!(context, List.replace_at(@story, 60, "sixty-one"), fn -> press("s") end)
        {:ok, context}
      end

      then_ "what is staged is taken out the same way, from either side", context do
        click_row("story.txt", :staged)
        assert wait_until(fn -> working().read_only end)
        await_split!("story.txt")
        assert changes() == 1
        Probes.send_keys("f6", [])
        assert wait_until(fn -> base() != nil and root_state().keyboard_owner == :base_pane end)
        settle()
        # The caret of the base follows; it is put on the change by its key.
        Probes.send_keys("home", ["ctrl"])
        Probes.send_keys("down", ["alt"])
        settle()
        staged!(context, @story, fn -> press("u") end)
        {:ok, context}
      end

      then_ "lines that are gone are staged from the base, where they still are", context do
        afresh(context)
        {x, y} = point_in(:base_pane)
        Probes.click(x, y)
        assert wait_until(fn -> root_state().keyboard_owner == :base_pane end)
        Probes.send_keys("end", ["ctrl"])
        settle()
        for _ <- 1..21, do: Probes.send_keys("up", [])
        settle()
        assert {100, _} = base().cursor
        staged!(context, List.delete_at(@story, 99), fn -> press("s") end)
        {:ok, context}
      end

      then_ "from the menu as well", context do
        afresh(context)
        at(10)
        open_menu()
        assert menu_item(:vcs, "vcs_stage").shortcut == "Ctrl+Alt+S"
        assert menu_item(:vcs, "vcs_unstage").shortcut == "Ctrl+Alt+U"
        assert menu_item(:vcs, "vcs_discard").shortcut == "Ctrl+Alt+K"

        staged!(context, List.replace_at(@story, 9, "line ten"), fn ->
          Probes.click_element("icon_menu_vcs_vcs_stage")
        end)

        {:ok, context}
      end
    end

    scenario "with the unchanged lines collapsed" do
      then_ "the buttons are beside the same changes", context do
        afresh(context)
        VcsStore.set_option(:collapse_unchanged, true)
        assert wait_until(fn -> length(section_buttons()) == 4 end)
        settle()

        staged!(context, List.delete_at(@story, 99), fn ->
          click_section(:stage, List.last(section_buttons()).value)
        end)

        VcsStore.set_option(:collapse_unchanged, false)
        settle()
        {:ok, context}
      end
    end

    # For the eye.
    scenario "what it looks like" do
      then_ "it is pictured", context do
        afresh(context)

        for theme <- [:high_contrast, :alchemical_dark] do
          ViewStore.set_theme(theme)
          assert wait_until(fn -> root_state().theme == theme end)
          at(32)
          Process.sleep(500)
          Probes.take_screenshot("341_unstaged_#{theme}")
        end

        staged!(
          context,
          List.insert_at(@story, 30, ["a", "b", "c"]) |> List.flatten(),
          fn -> press("s") end
        )

        Process.sleep(500)
        Probes.take_screenshot("341_after_one")
        click_row("story.txt", :staged)
        assert wait_until(fn -> working().read_only end)
        settle()
        Process.sleep(500)
        Probes.take_screenshot("341_staged")
        {:ok, context}
      end
    end

    scenario "when it cannot be done it says why" do
      then_ "away from any change", context do
        afresh(context)
        at(50)
        press("s")
        says!("no change here to stage")
        assert staged(context) == text(@story)
        {:ok, context}
      end

      then_ "what is staged is not discarded, nor staged again", context do
        at(10)
        staged!(context, List.replace_at(@story, 9, "line ten"), fn -> press("s") end)
        press("s")
        says!("This is staged already")
        press("k")
        says!("Unstage it first")
        at(32)
        press("u")
        says!("This is not staged")
        click_row("story.txt", :staged)
        assert wait_until(fn -> working().read_only end)
        settle()
        press("k")
        says!("Unstage it first")
        press("s")
        says!("choose it under Changes")
        {:ok, context}
      end

      then_ "with unsaved text it is to be saved first", context do
        afresh(context)
        at(10)
        Probes.send_text("x")
        assert wait_until(fn -> Enum.at(working().lines, 9) == "xline ten" end)
        settle()
        press("s")
        says!("Save story.txt before staging")
        assert staged(context) == text(@story)
        press("k")
        says!("Save story.txt before discarding")
        assert root_state().vcs_prompt == nil
        Probes.send_keys("z", ["ctrl"])
        assert wait_until(fn -> Enum.at(working().lines, 9) == "line ten" end)
        settle()
        {:ok, context}
      end

      then_ "against another base there are no buttons, and nothing to stage", context do
        VcsStore.set_base("main")
        settle()
        await_split!("story.txt")
        assert section_buttons() == []
        press("s")
        says!("Staging is under Uncommitted")
        refute menu_item(:vcs, "vcs_stage").enabled?
        {:ok, context}
      end

      then_ "outside the mode there is neither, and the keys do nothing", context do
        leave!()
        assert section_buttons() == []
        before = {working().lines, staged(context)}
        for key <- ["s", "u", "k"], do: press(key)
        settle()
        assert {working().lines, staged(context)} == before
        refute menu_item(:vcs, "vcs_stage").enabled?
        {:ok, context}
      end
    end
  end
end
