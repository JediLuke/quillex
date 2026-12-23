defmodule Quillex.VcsMenuSpex do
  @moduledoc """
  The Version Control menu: the fifth icon, its rows, and that each option acts
  at once with the menu still open.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias ScenicMcp.{Probes, Query}

  setup_all do
    scratch = start!()
    on_exit(fn -> for {o, v} <- VcsStore.initial().options, do: VcsStore.set_option(o, v) end)
    {:ok, scratch: scratch}
  end

  defp options, do: VcsStore.get_state().options

  # A row's own menu entry, clicked, with the result waited for.
  defp click(row, done?) do
    Probes.click_element("icon_menu_vcs_#{row}")
    assert wait_until(done?), "clicking #{row} did nothing"
    settle()
    assert child_state(:icon_menu).active_menu == :vcs, "the menu closed after #{row}"
  end

  # Open a Select row and take its nth choice, which is drawn beneath the row.
  defp choose(row, nth, done?) do
    click(row, fn -> menu_item(:vcs, row).expanded? end)
    state = child_state(:icon_menu)
    bounds = state.dropdown_bounds.vcs.items[row]
    {x, y} = root_point(:icon_menu, {bounds.x + bounds.width - 40, bounds.y})
    height = state.theme.dropdown_item_height
    Probes.click(round(x), round(y + height * (nth + 0.5)))
    assert wait_until(done?), "choosing #{nth} of #{row} did nothing"
    settle()
    assert child_state(:icon_menu).active_menu == :vcs
  end

  defp root_point(id, {x, y}) do
    [primitive] = Scenic.Graph.get(root_scene().assigns.graph, id)
    {left, top} = primitive.transforms.translate
    {left + x, top + y}
  end

  spex "The Version Control menu" do
    scenario "five icons, and everything beside them where it should be" do
      then_ "the branch icon is between View and Help, inside the window", context do
        icons = child_state(:icon_menu)
        assert Enum.map(icons.menus, & &1.id) == [:file, :edit, :view, :vcs, :help]
        width = root_state().frame.size.width
        {left, _top} = root_point(:icon_menu, {0, 0})
        assert left + 5 * 35 == width
        assert icons.frame.size.width == 5 * 35
        {:ok, context}
      end

      then_ "the tab bar and the cursor label end where the icons begin", context do
        {label, _} = root_point(:cursor_pos_label, {0, 0})
        {icons, _} = root_point(:icon_menu, {0, 0})
        assert child_state(:tab_bar).frame.size.width == label
        assert label + 170 == icons
        {:ok, context}
      end
    end

    scenario "before the mode is entered" do
      when_ "the menu is opened", context do
        open_menu()
        {:ok, context}
      end

      then_ "its rows are there, in plain words", context do
        for text <- [
              "Compare Changes",
              "COMPARING",
              "HOW TO COMPARE",
              "SHOW",
              "Since branching",
              "Directly",
              "Ignore blank lines",
              "Changes within lines",
              "Include untracked files",
              "Patience",
              "Show all changes",
              "Refresh"
            ],
            do: assert(Query.text_visible?(text), "#{text} is not in the menu")

        refute menu_item(:vcs, "vcs_compare").checked?
        refute menu_item(:vcs, "vcs_refresh").enabled?
        assert menu_item(:vcs, "vcs_compare").shortcut == "Ctrl+Shift+G"
        {:ok, context}
      end

      then_ "an option is set without starting git, and the menu stays open", context do
        calls = Quillex.VCS.Git.Exec.call_count()
        click("vcs_ignore_blank_lines", fn -> options().ignore_blank_lines end)
        assert menu_item(:vcs, "vcs_ignore_blank_lines").checked?
        click("vcs_ignore_blank_lines", fn -> not options().ignore_blank_lines end)
        click("vcs_intraline", fn -> not options().intraline end)
        click("vcs_intraline", fn -> options().intraline end)
        assert Quillex.VCS.Git.Exec.call_count() == calls
        {:ok, context}
      end

      then_ "a method and a whitespace choice can be picked, and say what they do", context do
        choose("vcs_algorithm", 2, fn -> options().algorithm == :histogram end)
        choose("vcs_whitespace", 4, fn -> options().whitespace == :ignore end)
        assert menu_item(:vcs, "vcs_whitespace").tooltip =~ "Whitespace is ignored completely"
        choose("vcs_whitespace", 1, fn -> options().whitespace == :all end)
        choose("vcs_algorithm", 1, fn -> options().algorithm == :patience end)
        {:ok, context}
      end
    end

    scenario "choosing Compare Changes, and options that change the list" do
      when_ "the row is clicked", context do
        Probes.click_element("icon_menu_vcs_vcs_compare")
        assert wait_until(&changes_open?/0), "the list did not open"
        settle()
        {:ok, context}
      end

      then_ "the menu has closed, and its row is ticked", context do
        assert child_state(:icon_menu).active_menu == nil
        assert menu_item(:vcs, "vcs_compare").checked?
        assert menu_item(:vcs, "vcs_refresh").enabled?
        assert menu_item(:vcs, "vcs_base").label == "Base  main ▸"
        assert row_ids() == fixture_paths()
        {:ok, context}
      end

      then_ "untracked files go and come back while the menu stays open", context do
        open_menu()
        click("vcs_include_untracked", fn -> "notes.txt" not in row_ids() end)
        click("vcs_include_untracked", fn -> "notes.txt" in row_ids() end)
        {:ok, context}
      end

      then_ "the comparison is made directly, and says so", context do
        click("vcs_mode_direct", fn -> root_state().vcs.comparison.mode == :direct end)
        assert Enum.any?(header(), &String.starts_with?(&1, "directly"))
        assert menu_item(:vcs, "vcs_mode").value == :direct

        click("vcs_mode_since_branching", fn ->
          root_state().vcs.comparison.mode == :since_branching
        end)

        {:ok, context}
      end

      then_ "the files are shown as a tree, and as a list again", context do
        click("vcs_changes_view_tree", fn -> "lib/" in row_ids() end)
        click("vcs_changes_view_list", fn -> row_ids() == fixture_paths() end)
        {:ok, context}
      end

      then_ "choosing Compare Changes again leaves", context do
        Probes.click_element("icon_menu_vcs_vcs_compare")
        assert wait_until(fn -> not changes_open?() end)
        settle()
        refute VcsStore.get_state().active?
        refute child_state(:buffer_pane).overlay_open, "the editor was left ignoring clicks"
        {:ok, context}
      end
    end
  end
end
