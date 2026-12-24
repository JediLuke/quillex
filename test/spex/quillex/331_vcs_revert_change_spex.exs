defmodule Quillex.VcsRevertChangeSpex do
  @moduledoc """
  Revert This Change: the base's text put back in the working copy for the change
  the caret is in. An edit like any other, which undo takes back and which is not
  saved, and nothing that git gets to know of.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, VcsStore, ViewStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  @story Enum.map(1..60, &"line #{&1}")

  # A line before the first, line 20 is two others, 30 to 32 are gone, and so is
  # the last.
  @now ["before"] ++
         Enum.flat_map(1..59, fn
           20 -> ["line twenty", "and more"]
           n when n in 30..32 -> []
           n -> ["line #{n}"]
         end)

  setup_all do
    scratch = start!()
    ScratchRepo.commit_files(scratch, %{"story.txt" => Enum.join(@story, "\n")}, "Story")
    ScratchRepo.write(scratch, "story.txt", Enum.join(@now, "\n"))
    ScratchRepo.write(scratch, "fresh.txt", "one\ntwo\n")
    {:ok, scratch: scratch}
  end

  defp at(line) do
    {:ok, _} = Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {line, 1}})
    assert wait_until(fn -> working().cursor == {line, 1} end)
    settle()
  end

  defp revert do
    before = working().lines
    Probes.send_keys("r", ["ctrl", "alt"])

    assert wait_until(fn -> working().lines != before end),
           inspect(root_state().status_message)

    settle()
  end

  defp refused(words) do
    before = working().lines
    Probes.send_keys("r", ["ctrl", "alt"])
    assert wait_until(fn -> Query.text_visible?(words) end), inspect(root_state().status_message)
    settle()
    assert working().lines == before
  end

  # What a git command that writes would change. The number of commands says
  # nothing: the store looks every so often whether the repository has moved.
  defp repository(scratch) do
    {File.read!(ScratchRepo.path(scratch, ".git/index")), ScratchRepo.head(scratch),
     ScratchRepo.git!(scratch, ["for-each-ref"]), ScratchRepo.git!(scratch, ["count-objects"])}
  end

  defp changes, do: DiffStore.get_state().change_count

  defp undone(lines) do
    Probes.send_keys("z", ["ctrl"])
    assert wait_until(fn -> working().lines == lines end), inspect(working().lines)
    settle()
  end

  defp dirty?,
    do: Enum.any?(Quillex.Buffer.list(), &(&1.uuid == root_state().active_buf.uuid and &1.dirty?))

  spex "Reverting a change" do
    scenario "each kind of change" do
      given_ "a file with four of them, the file saved", context do
        enter!()
        VcsStore.set_base("HEAD")
        settle()
        show!("story.txt")
        assert changes() == 4
        refute dirty?()
        assert menu_item(:vcs, "vcs_revert_change").enabled?
        assert menu_item(:vcs, "vcs_revert_change").shortcut == "Ctrl+Alt+R"
        {:ok, context}
      end

      then_ "changed lines are what they were, in one step that undo takes back", context do
        git = repository(context.scratch)
        # In the second line of the change, which is not where it starts.
        at(22)
        revert()
        assert working().lines == List.replace_at(@now, 20, "line 20") |> List.delete_at(21)
        assert working().cursor == {21, 1}
        assert changes() == 3
        assert level?()
        assert dirty?()
        assert File.read!(ScratchRepo.path(context.scratch, "story.txt")) == Enum.join(@now, "\n")

        undone(@now)
        assert changes() == 4
        refute dirty?()
        assert repository(context.scratch) == git
        {:ok, context}
      end

      then_ "lines that were added go, at the very top", context do
        at(1)
        revert()
        assert working().lines == tl(@now)
        undone(@now)
        {:ok, context}
      end

      then_ "lines that were removed come back where they were", context do
        # Where Next Change puts the caret for them.
        at(22)
        Probes.send_keys("down", ["alt"])
        assert wait_until(fn -> working().cursor == {32, 1} end), inspect(working().cursor)
        settle()
        revert()
        assert Enum.slice(working().lines, 30, 4) == ["line 29", "line 30", "line 31", "line 32"]
        assert working().cursor == {32, 1}
        undone(@now)
        {:ok, context}
      end

      then_ "at the end of the file too, and from the menu", context do
        at(length(@now))
        open_menu()
        Probes.click_element("icon_menu_vcs_vcs_revert_change")
        assert wait_until(fn -> List.last(working().lines) == "line 60" end)
        settle()
        assert changes() == 3
        undone(@now)
        {:ok, context}
      end

      then_ "one after the other they leave the base's text", context do
        for _ <- 1..4 do
          at(1)
          if hd(working().lines) != "before", do: Probes.send_keys("down", ["alt"])
          settle()
          revert()
        end

        assert working().lines == @story
        assert says(:working_header) =~ "No differences"
        {:ok, context}
      end
    end

    # For the eye: the menu it is in, and a change before and after.
    scenario "what it looks like" do
      then_ "it is pictured", context do
        lines = working().lines

        {:ok, _} =
          Quillex.Buffer.dispatch(root_state().active_buf, [
            :select_all,
            {:insert, Enum.join(@now, "\n"), :at_cursor}
          ])

        assert wait_until(fn -> changes() == 4 end)

        for theme <- [:high_contrast, :alchemical_dark] do
          ViewStore.set_theme(theme)
          assert wait_until(fn -> root_state().theme == theme end)
          at(22)
          open_menu()
          settle()
          Process.sleep(500)
          Probes.take_screenshot("331_menu_#{theme}")
          Probes.send_keys("escape", [])
          settle()
        end

        revert()
        Process.sleep(500)
        Probes.take_screenshot("331_reverted")

        {:ok, _} =
          Quillex.Buffer.dispatch(root_state().active_buf, [
            :select_all,
            {:insert, Enum.join(lines, "\n"), :at_cursor}
          ])

        assert wait_until(fn -> changes() == 0 end)
        {:ok, context}
      end
    end

    scenario "when there is nothing to put back" do
      then_ "away from any change it says so", context do
        at(40)
        refused("no change here")
        {:ok, context}
      end

      then_ "in a file that is not in the base there is no text of it", context do
        show!("fresh.txt")
        refused("is not in")
        {:ok, context}
      end

      then_ "with the keyboard in the base it is the base that is meant", context do
        show!("story.txt")
        Probes.send_keys("f6", [])
        assert wait_until(fn -> base().focused end)
        refused("and cannot be edited")
        Probes.send_keys("f6", [])
        assert wait_until(fn -> working().focused end)
        {:ok, context}
      end

      then_ "nor can a revision be changed", context do
        VcsStore.set_base("main")
        VcsStore.set_target("work")
        settle()
        click_row("lib/calc.ex")
        assert wait_until(fn -> root_state().compare == :both end)
        refute menu_item(:vcs, "vcs_revert_change").enabled?
        refused("and cannot be edited")
        VcsStore.set_target(:working_copy)
        settle()
        {:ok, context}
      end
    end

    scenario "outside the mode" do
      then_ "the keys do nothing", context do
        leave!()
        before = working().lines
        Probes.send_keys("r", ["ctrl", "alt"])
        settle()
        assert working().lines == before
        refute menu_item(:vcs, "vcs_revert_change").enabled?
        {:ok, context}
      end
    end
  end
end
