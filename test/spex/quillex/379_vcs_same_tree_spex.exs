defmodule Quillex.VcsSameTreeSpex do
  @moduledoc """
  Showing file diffs is the file navigator with a section over it and colours in it:
  the folders that were open are open, and with every file listed what was in sight is
  in sight. Turned off, the navigator is as it was.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{VcsStore, ViewStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes
  alias ScenicWidgets.RowPane

  setup_all do
    scratch = start!()

    more = for i <- 10..60, into: %{}, do: {"assets/icons/icon_#{i}.svg", "#{i}\n"}
    ScratchRepo.commit_files(scratch, more, "Icons")
    ScratchRepo.write(scratch, "lib/calc.ex", "changed\n")
    ScratchRepo.write(scratch, "zzz_last.txt", "new\n")
    if not root_state().show_file_nav, do: ViewStore.toggle_file_nav()
    true = wait_until(fn -> child_state(:file_nav) != nil end)
    {:ok, scratch: scratch}
  end

  defp nav, do: Map.take(child_state(:file_nav), [:expanded, :selected_id, :scroll])

  defp open_in_nav(context, folder) do
    path = Path.join(context.scratch.path, folder)
    # The tree takes two presses within 100 ms for one.
    Process.sleep(120)
    click_name("item_text_" <> path)
    assert wait_until(fn -> MapSet.member?(nav().expanded, path) end), folder
    settle()
  end

  # The name in the row at the top of the list, and how much of it is over the edge.
  defp top_of_list do
    pane = child_state(:changes_pane)
    height = RowPane.State.row_height(pane)
    index = trunc(pane.scroll.offset_y / height)
    {RowPane.State.row_at(pane, index).label, round(pane.scroll.offset_y - index * height)}
  end

  spex "The list of changes is the same tree as the navigator" do
    scenario "folders that are open" do
      given_ "a folder with nothing changed in it is open in the navigator", context do
        open_in_nav(context, "assets")
        open_in_nav(context, "assets/icons")
        {:ok, Map.put(context, :before, nav())}
      end

      then_ "among every file it is open in the list", context do
        VcsStore.set_view(:show_unmodified?, true)
        enter!()
        assert wait_until(fn -> "assets/icons/icon_60.svg" in listed(:unstaged) end)
        # And what is shut is shut, but where there is something to see in it.
        assert "docs/" in listed(:unstaged)
        refute "docs/page_10.md" in listed(:unstaged)
        assert "lib/calc.ex" in listed(:unstaged)
        {:ok, context}
      end

      then_ "off again, the navigator is as it was", context do
        leave!()
        assert wait_until(fn -> child_state(:file_nav) != nil end)
        assert nav() == context.before
        {:ok, context}
      end
    end

    scenario "how far it is scrolled" do
      given_ "the navigator is scrolled, half way into a row", context do
        Probes.send_scroll(0, -5, 100, 400)
        assert wait_until(fn -> nav().scroll.offset_y > 0 end)
        settle()
        {:ok, Map.put(context, :before, nav())}
      end

      then_ "the same file is at the top of the list", context do
        offset = context.before.scroll.offset_y
        height = Quillex.RootScene.Renderizer.file_nav_theme(root_state()).item_height
        index = trunc(offset / height)
        # What is over it: the two folders, and the icons from the tenth on.
        name = Enum.at(["assets", "icons" | for(i <- 10..60, do: "icon_#{i}.svg")], index)

        enter!()
        expected = {name, round(offset - index * height)}
        assert wait_until(fn -> top_of_list() == expected end), inspect({top_of_list(), expected})
        settle()
        assert top_of_list() == expected
        leave!()
        assert nav() == context.before
        {:ok, context}
      end
    end

    scenario "with only what is changed" do
      then_ "the list starts at its top, and every change is in sight", context do
        VcsStore.set_view(:show_unmodified?, false)
        enter!()
        assert child_state(:changes_pane).scroll.offset_y == 0
        assert "lib/calc.ex" in listed(:unstaged)
        # A part that was shut is open when the mode is turned on again.
        click_name("row_pane_row_section_unstaged")
        assert wait_until(fn -> listed(:unstaged) == [] end)
        leave!()
        enter!()
        assert "lib/calc.ex" in listed(:unstaged)
        leave!()
        {:ok, context}
      end
    end
  end
end
