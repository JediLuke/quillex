defmodule Quillex.VcsSidebarLikeSearchSpex do
  @moduledoc """
  The list of changes is the file navigator with a slim section over it, which looks
  like the search pane's: a title with a gear and a close, the switch between what is
  not committed and two branches, and a bar over each part of the list. What is
  seldom wanted is behind the gear.
  """
  use SexySpex
  @moduletag timeout: 180_000

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{VcsStore, ViewStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}
  alias ScenicWidgets.RowPane
  alias ScenicWidgets.SearchPane

  setup_all do
    scratch = start!()
    ScratchRepo.write(scratch, "README.md", "# Changed\n")
    ScratchRepo.write(scratch, "lib/calc.ex", "changed\n")

    on_exit(fn ->
      VcsStore.set_view(:show_unmodified?, false)
      VcsStore.set_view(:layout, :tree)
      VcsStore.set_view(:sort, :path)
      VcsStore.set_view(:collapsed, MapSet.new())
      filter_field(false)
      commit_section(false)
    end)

    {:ok, scratch: scratch}
  end

  defp pane, do: child_state(:changes_pane)
  defp part(id), do: Enum.find(RowPane.State.header_widgets(pane()), &(&1.id == id))
  defp place(w), do: Map.take(w, [:x, :y, :w, :h])

  spex "The list of changes looks like the search pane" do
    scenario "the section on top" do
      given_ "where the search pane has its parts", context do
        Probes.send_keys("f", ["ctrl", "shift"])
        assert wait_until(fn -> child_state(:project_search_pane) != nil end)
        search = child_state(:project_search_pane)
        close = Enum.find(SearchPane.State.header_widgets(search), &(&1.id == :close))
        ViewStore.close_project_search()
        {:ok, Map.merge(context, %{close: place(close), width: root_state().file_nav_width})}
      end

      then_ "the title, the close and the gear are where they are there", context do
        enter!()
        assert root_state().file_nav_width == context.width
        assert Query.text_visible?("VERSION CONTROL")
        assert place(part(:close)) == context.close
        gear = place(part(:gear))
        assert Map.take(gear, [:y, :w, :h]) == Map.take(context.close, [:y, :w, :h])
        assert gear.x + gear.w < context.close.x
        {:ok, context}
      end

      then_ "under them is the switch, and nothing else", context do
        ids = for w <- RowPane.State.header_widgets(pane()), do: w.id

        assert Enum.sort(ids) ==
                 Enum.sort([
                   :title,
                   :gear,
                   :close,
                   {:option, :show_uncommitted},
                   {:option, :show_branches}
                 ])

        for gone <- ["since its last commit", "HEAD", " files", "Show unmodified"],
            do: refute(Query.text_visible?(gone), gone)

        assert commit_label() == nil
        {:ok, context}
      end

      then_ "what is compared, and how much of it there is, is said over the switch", context do
        said = compared()
        assert said =~ "work · since its last commit (HEAD "
        assert said =~ "3 files"

        %{x: x, y: y, w: w, h: h} = part({:option, :show_uncommitted})
        {left, top} = pane().frame.pin.point
        Probes.send_mouse_move(left + x + w / 2, top + y + h / 2)
        assert wait_until(fn -> Query.text_visible?("since its last") end)
        Probes.send_mouse_move(left + 900, top + 500)
        {:ok, context}
      end
    end

    scenario "a bar over each part" do
      then_ "it says what it is and how many there are, and an empty one no more", context do
        assert [
                 %{id: {:section, :staged}, kind: :section, label: "Staged"},
                 %{id: {:section, :unstaged}, kind: :section, label: "Changes"} | files
               ] = rows()

        assert count(:staged) == "0" and count(:unstaged) == "3"
        refute Enum.any?(files, &(&1.kind == :note))
        {:ok, context}
      end

      then_ "its caret is at the far right, with what is done to all of them beside it",
            context do
        layout = RowPane.State.row_layout(pane(), 1)
        assert [%{id: :stage} = all] = layout.actions
        assert all.x + all.w <= layout.toggle.x
        assert layout.toggle.x + layout.toggle.w > pane().frame.size.width - 20
        {:ok, context}
      end

      then_ "a click on it minimises it, and it stays so through a refresh and the branches",
            context do
        click_name("row_pane_row_section_unstaged")
        assert wait_until(fn -> length(rows()) == 2 end)
        VcsStore.refresh()
        settle()
        VcsStore.show(:branches)
        settle()
        VcsStore.show(:uncommitted)
        settle()
        assert length(rows()) == 2
        click_name("row_pane_toggle_section_unstaged")
        assert wait_until(fn -> length(rows()) > 2 end)
        {:ok, context}
      end

      then_ "the button on it is for all of them", context do
        Quillex.VCS.Trust.trust(scratch_root!())
        click_name("row_pane_action_stage_section_unstaged")
        assert wait_until(fn -> count(:staged) == "3" and count(:unstaged) == "0" end)
        settle()
        click_name("row_pane_action_unstage_section_staged")
        assert wait_until(fn -> count(:staged) == "0" end)
        settle()
        {:ok, context}
      end
    end

    scenario "the rows are the navigator's" do
      then_ "as high, as far in, with the name of a file where the navigator has it", context do
        nav = Quillex.RootScene.Renderizer.file_nav_theme(root_state())
        theme = pane().theme
        assert theme.row_height == nav.item_height and theme.indent == nav.indent
        assert theme.font_size == nav.font_size and theme.row_selected == nav.active_bg

        for {%{kind: kind} = row, i} <- Enum.with_index(rows()), kind in [:leaf, :branch] do
          assert RowPane.State.row_layout(pane(), i).label_x ==
                   nav.padding_left + row.depth * nav.indent + nav.chevron_size +
                     nav.chevron_margin
        end

        {:ok, context}
      end

      then_ "a tree, unless a list is asked for", context do
        assert listed(:unstaged) == ["lib/", "lib/calc.ex", "notes.txt", "README.md"]
        setting("layout_list")
        assert wait_until(fn -> length(listed(:unstaged)) == 3 end)
        setting("layout_tree")
        assert wait_until(fn -> length(listed(:unstaged)) == 4 end)
        {:ok, context}
      end
    end

    scenario "behind the gear" do
      then_ "are the settings, over the list and over the pill that resizes it", context do
        open_settings()
        ids = for row <- pane().header.settings, do: row.id

        assert ids ==
                 ~w(show_unmodified filter commit layout sort include_untracked checklist)a

        assert root_state().side_settings_open?
        assert Scenic.Graph.get(root_scene().assigns.graph, :file_nav_resize_handle) == []
        Probes.send_keys("escape", [])
        assert wait_until(fn -> not pane().settings_open? end)
        assert root_state().vcs.active?
        assert wait_until(fn -> not root_state().side_settings_open? end)
        {:ok, context}
      end

      then_ "every file of the project, when that is asked for", context do
        refute "same.txt" in listed(:unstaged)
        setting("show_unmodified")
        assert wait_until(fn -> "same.txt" in listed(:unstaged) end)
        setting("show_unmodified")
        assert wait_until(fn -> "same.txt" not in listed(:unstaged) end)
        {:ok, context}
      end

      then_ "a field to filter with, which has the keyboard when it comes", context do
        assert part(:filter) == nil
        setting("filter")
        assert wait_until(fn -> part(:filter) != nil and pane().keys == :filter end)
        assert part(:filter).y > part({:option, :show_uncommitted}).y
        Probes.send_text("calc")
        assert wait_until(fn -> listed(:unstaged) == ["lib/", "lib/calc.ex"] end)
        {:ok, context}
      end

      then_ "and whose text goes with it", context do
        setting("filter")
        assert wait_until(fn -> part(:filter) == nil end)
        assert VcsStore.get_state().view.filter == ""
        assert wait_until(fn -> length(listed(:unstaged)) == 4 end)
        {:ok, context}
      end

      then_ "the order of the files", context do
        open_settings()
        click_name("row_pane_setting_sort")
        assert wait_until(fn -> pane().settings_select == :sort end)
        click_name("row_pane_setting_sort_most_changed")
        assert wait_until(fn -> VcsStore.get_state().view.sort == :most_changed end)
        close_settings()
        VcsStore.set_view(:sort, :path)
        {:ok, context}
      end

      then_ "and the menu has them no more", context do
        ids = for item <- menu_items(:vcs), do: Map.get(item, :id)
        for id <- ~w(vcs_sort vcs_include_untracked vcs_review_checklist), do: refute(id in ids)
        for id <- ~w(vcs_algorithm vcs_whitespace), do: assert(id in ids)
        {:ok, context}
      end
    end

    scenario "branches" do
      then_ "have the two sides under the switch, one bar, and no box to commit from", context do
        click_name("row_pane_header_show_branches")
        settle()
        ids = for w <- RowPane.State.header_widgets(pane()), do: w.id
        [from, to] = for side <- [:base, :target], do: place(part({:picker, side}))
        assert Map.take(from, [:x, :w, :h]) == Map.take(to, [:x, :w, :h])
        refute Enum.any?(ids, &match?({:line, _}, &1))
        assert [%{id: {:section, :changes}, label: "Changes"} | _] = rows()
        assert count(:changes) == Integer.to_string(length(VcsStore.get_state().changes))
        {:ok, context}
      end

      then_ "and everything that differs is asked for behind the gear", context do
        assert VcsStore.get_state().comparison.mode == :since_branching
        setting("everything")
        assert wait_until(fn -> VcsStore.get_state().comparison.mode == :direct end)
        settle()
        assert compared() =~ "Everything that differs"
        setting("everything")
        assert wait_until(fn -> VcsStore.get_state().comparison.mode == :since_branching end)
        settle()
        click_name("row_pane_header_show_uncommitted")
        settle()
        {:ok, context}
      end
    end

    scenario "the box to commit from" do
      then_ "comes once for whoever asks to commit, and goes with Escape", context do
        assert child_state(:commit_box) == nil
        Probes.send_keys("c", ["ctrl", "alt"])
        assert wait_until(fn -> root_state().keyboard_owner == :commit_box end)
        assert wait_until(fn -> child_state(:commit_box) != nil end)
        settle()
        Probes.send_text("Half a thought")
        assert wait_until(fn -> child_state(:commit_box).text == "Half a thought" end)
        Probes.send_keys("escape", [])
        assert wait_until(fn -> child_state(:commit_box) == nil end)
        assert root_state().keyboard_owner == :side_pane
        refute VcsStore.get_state().view.commit?
        {:ok, context}
      end

      then_ "is there to stay when it is turned on, with the draft", context do
        setting("commit")
        assert wait_until(fn -> child_state(:commit_box) != nil end)
        settle()
        assert child_state(:commit_box).text == "Half a thought"
        assert list_in_place?()
        Probes.send_keys("c", ["ctrl", "alt"])
        assert wait_until(fn -> root_state().keyboard_owner == :commit_box end)
        Probes.send_keys("escape", [])
        assert wait_until(fn -> root_state().keyboard_owner == :side_pane end)
        assert child_state(:commit_box) != nil
        setting("commit")
        assert wait_until(fn -> child_state(:commit_box) == nil end)
        settle()
        assert list_in_place?()
        {:ok, context}
      end

      then_ "and goes when a commit that was asked for once is done", context do
        click_action(:stage, "README.md", :unstaged)
        assert wait_until(fn -> count(:staged) == "1" end)
        settle()
        Probes.send_keys("c", ["ctrl", "alt"])
        assert wait_until(fn -> root_state().keyboard_owner == :commit_box end)
        settle()
        Probes.send_keys("enter", ["ctrl"])
        assert wait_until(fn -> count(:staged) == "0" end)
        assert wait_until(fn -> child_state(:commit_box) == nil end)
        assert ScratchRepo.git!(context.scratch, ["log", "-1", "--format=%s"]) =~ "Half a thought"
        assert wait_until(fn -> root_state().keyboard_owner == :side_pane end)
        leave!()
        {:ok, context}
      end
    end
  end
end
