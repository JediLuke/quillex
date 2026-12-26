defmodule Quillex.VcsModeEnterLeaveSpex do
  @moduledoc """
  Entering Version Control and leaving it: what the sidebar held comes back as
  it was, and nothing in the editor moves.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{VcsStore, ViewStore}
  alias Quillex.TestHelpers.{RealKeys, ScratchRepo}
  alias ScenicMcp.Probes

  setup_all do
    {:ok, scratch: start!(:list)}
  end

  # Everything about the editor that must not notice.
  defp editor do
    pane = child_state(:buffer_pane)
    root = root_state()

    %{
      tabs: Enum.map(root.buffers, & &1.uuid),
      active: root.active_buf.uuid,
      cursor: child_cursor(root.active_buf),
      scroll: pane.scroll.offset_y
    }
  end

  defp child_cursor(ref) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot.cursor
  end

  defp navigator do
    nav = child_state(:file_nav)

    %{
      expanded: nav.expanded,
      scroll: nav.scroll.offset_y,
      selected: nav.selected_ids,
      focused_id: nav.focused_id
    }
  end

  defp close_sidebar do
    ViewStore.close_project_search()
    ViewStore.close_file_nav()
    ViewStore.sync()

    assert wait_until(fn ->
             root_state().side_mode == :files and not root_state().show_file_nav
           end)
  end

  spex "Entering and leaving Version Control" do
    scenario "from a scrolled document, with no sidebar" do
      given_ "two tabs, the second scrolled down with its cursor on line 150", context do
        for name <- ["same.txt", "lib/calc.ex"],
            do:
              {:ok, _} = Quillex.Buffer.open(%{filepath: ScratchRepo.path(context.scratch, name)})

        assert wait_until(fn -> root_state().active_buf.name == "calc.ex" end)
        {:ok, _} = Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {150, 3}})
        assert wait_until(fn -> child_state(:buffer_pane).scroll.offset_y > 0 end)
        settle()
        {:ok, Map.put(context, :before, editor())}
      end

      when_ "Ctrl+Shift+G is pressed", context do
        enter_branches!()
        {:ok, context}
      end

      then_ "the sidebar opens with the changed files, and the editor has hardly moved",
            context do
        assert row_ids() == fixture_paths()
        assert root_state().side_mode == :changes
        # Its two sides open by themselves, under headers that leave the pane a
        # little lower: it may scroll by that much, to keep the caret in view.
        await_split!("lib/calc.ex")
        header = Quillex.RootScene.Renderizer.editor_layout(root_state()).base_header.size.height
        assert Map.delete(editor(), :scroll) == Map.delete(context.before, :scroll)
        assert_in_delta editor().scroll, context.before.scroll, header
        {:ok, context}
      end

      then_ "the active file, being one of them, is the selected one", context do
        assert wait_until(fn -> child_state(:changes_pane).selected_id == "lib/calc.ex" end)
        {:ok, context}
      end

      then_ "the list has the keyboard, and the document does not", context do
        assert child_state(:changes_pane).focused
        refute child_state(:buffer_pane).focused
        {:ok, context}
      end

      then_ "Ctrl+Shift+G again closes it, and still nothing has moved", context do
        leave!()
        refute changes_open?()
        refute root_state().show_file_nav
        assert editor() == context.before
        assert child_state(:buffer_pane).focused
        {:ok, context}
      end
    end

    scenario "from a file navigator opened, expanded and scrolled" do
      given_ "the navigator with docs open, scrolled down", context do
        docs = ScratchRepo.path(context.scratch, "docs")
        ViewStore.open_file_nav()
        assert wait_until(fn -> child_state(:file_nav) != nil end)
        settle()
        Probes.click_element("item_text_" <> docs)
        assert wait_until(fn -> MapSet.member?(child_state(:file_nav).expanded, docs) end)

        Probes.send_scroll(0, -5, 100, 400)
        assert wait_until(fn -> child_state(:file_nav).scroll.offset_y > 0 end)
        settle()

        {:ok, Map.merge(context, %{navigator: navigator(), width: root_state().file_nav_width})}
      end

      when_ "the mode is entered, and left with Escape in the list", context do
        enter_branches!()
        assert child_state(:file_nav) == nil
        assert root_state().file_nav_width == context.width
        Probes.send_keys("escape", [])
        assert wait_until(fn -> child_state(:file_nav) != nil end)
        settle()
        {:ok, context}
      end

      then_ "the navigator is as it was: open folders, scroll, selection and width", context do
        assert navigator() == context.navigator
        assert root_state().file_nav_width == context.width
        close_sidebar()
        {:ok, context}
      end
    end

    scenario "from project search, and project search from the mode" do
      given_ "the project search is open", context do
        Probes.send_keys("f", ["ctrl", "shift"])
        assert wait_until(fn -> child_state(:project_search_pane) != nil end)
        {:ok, context}
      end

      then_ "leaving the mode brings the search back", context do
        enter_branches!()
        assert child_state(:project_search_pane) == nil
        refute root_state().show_project_search
        leave!()
        assert root_state().show_project_search
        assert child_state(:project_search_pane) != nil
        assert child_state(:buffer_pane).focused
        refute child_state(:project_search_pane).focused
        close_sidebar()
        {:ok, context}
      end

      then_ "a search opened in the mode does not end it, and gives way to the list", context do
        enter_branches!()
        Probes.send_keys("f", ["ctrl", "shift"])
        assert wait_until(fn -> child_state(:project_search_pane) != nil end)
        assert VcsStore.get_state().active?
        ViewStore.close_project_search()
        assert wait_until(&changes_open?/0)
        settle()
        assert row_ids() == fixture_paths()
        leave!()
        refute root_state().show_project_search
        {:ok, context}
      end
    end

    scenario "the keyboard, and the shortcuts that belong to the mode" do
      then_ "F5 does nothing outside the mode", context do
        calls = Quillex.VCS.Git.Exec.call_count()
        Probes.send_keys("f5", [])
        settle()
        assert Quillex.VCS.Git.Exec.call_count() == calls
        {:ok, context}
      end

      then_ "F5 compares again inside it", context do
        enter_branches!()
        calls = Quillex.VCS.Git.Exec.call_count()
        Probes.send_keys("f5", [])
        assert wait_until(fn -> Quillex.VCS.Git.Exec.call_count() > calls end)
        settle()
        {:ok, context}
      end

      then_ "a click in the editor gives it the keyboard, and typing lands there", context do
        {x, y} = point_in(:buffer_pane)
        Probes.click(x, y)
        assert wait_until(fn -> child_state(:buffer_pane).focused end)
        settle()
        refute child_state(:changes_pane).focused
        filter = VcsStore.get_state().view.filter
        RealKeys.letter("z", [])

        assert wait_until(fn ->
                 {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)
                 snapshot.ref.dirty?
               end)

        settle()
        assert VcsStore.get_state().view.filter == filter
        {:ok, context}
      end

      then_ "Escape in the editor does not leave the mode; the list's cross does", context do
        Probes.send_keys("escape", [])
        settle()
        assert VcsStore.get_state().active?
        Probes.click_element("row_pane_close")
        assert wait_until(fn -> not changes_open?() end)
        settle()
        {:ok, context}
      end
    end
  end
end
