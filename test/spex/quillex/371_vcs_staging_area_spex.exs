defmodule Quillex.VcsStagingAreaSpex do
  @moduledoc """
  The staging area: a place at the top of the list that is there before there is
  anything in it, and buttons beside each file, in sight, that move it there and
  back. Files that git does not know yet are among the changes.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  setup_all do
    scratch = start!()
    ScratchRepo.write(scratch, "README.md", "# Changed\n")
    ScratchRepo.write(scratch, "docs/page_10.md", "changed\n")
    ScratchRepo.write(scratch, "docs/page_11.md", "changed\n")
    enter!()
    Quillex.VCS.Trust.trust(scratch_root!())
    {:ok, scratch: scratch}
  end

  defp goes(fun, check) do
    fun.()
    assert wait_until(check), inspect({row_ids(), VcsStore.get_state().outcome})
    settle()
  end

  # What is drawn, whatever the pointer is on.
  defp drawn_buttons(id) do
    pane = child_state(:changes_pane)
    layout = ScenicWidgets.RowPane.State.row_layout(pane, Map.fetch!(pane.index, id))
    if layout.actions_shown?, do: Enum.map(layout.actions, & &1.id), else: []
  end

  spex "The staging area" do
    scenario "before anything is staged" do
      then_ "it is there, and says how to fill it", context do
        assert [%{id: {:section, :staged}, label: "Staged"}, note | _] = rows()
        assert %{kind: :note, label: "Nothing staged yet"} = note
        assert note.sublabel =~ "+"
        {:ok, context}
      end

      then_ "everything else is under Changes, new files with a letter of their own", context do
        assert row({:section, :unstaged}).label == "Changes"

        assert listed(:unstaged) ==
                 ["README.md", "docs/page_10.md", "docs/page_11.md", "notes.txt"]

        assert row({:unstaged, "notes.txt"}).badge.text == "?"
        {:ok, context}
      end

      then_ "every row has its buttons in sight, with nothing under the pointer", context do
        Probes.send_mouse_move(1200, 700)
        settle()
        assert child_state(:changes_pane).hovered == nil

        for path <- listed(:unstaged),
            do: assert(drawn_buttons({:unstaged, path}) == [:discard, :stage])

        assert drawn_buttons({:section, :unstaged}) == [:stage]
        assert row({:unstaged, "README.md"}).trailing != []
        {:ok, context}
      end
    end

    scenario "moving files" do
      then_ "+ moves one up, and − down again", context do
        goes(fn -> click_action(:stage, "notes.txt", :unstaged) end, fn ->
          listed(:staged) == ["notes.txt"]
        end)

        assert ScratchRepo.staged(context.scratch, "notes.txt") == "not tracked\n"
        assert drawn_buttons({:staged, "notes.txt"}) == [:unstage]
        assert Enum.all?(rows(), &(&1.kind != :note))

        goes(fn -> click_action(:unstage, "notes.txt", :staged) end, fn ->
          listed(:staged) == []
        end)

        assert "notes.txt" in listed(:unstaged)
        assert Enum.at(rows(), 1).kind == :note
        {:ok, context}
      end

      then_ "a folder of the tree goes with all that is in it", context do
        VcsStore.set_view(:layout, :tree)
        settle()
        assert drawn_buttons({:unstaged, "docs/"}) == [:discard, :stage]

        goes(fn -> click_action(:stage, "docs/", :unstaged) end, fn ->
          listed(:staged) == ["docs/", "docs/page_10.md", "docs/page_11.md"]
        end)

        goes(fn -> click_action(:unstage, "docs/", :staged) end, fn -> listed(:staged) == [] end)
        VcsStore.set_view(:layout, :list)
        settle()
        {:ok, context}
      end

      then_ "the headings move everything", context do
        goes(fn -> click_name("row_pane_action_stage_section_unstaged") end, fn ->
          length(listed(:staged)) == 4
        end)

        # The other place is still there, and says that it is empty.
        assert row({:section, :unstaged}) != nil
        assert %{kind: :note} = List.last(rows())

        goes(fn -> click_name("row_pane_action_unstage_section_staged") end, fn ->
          listed(:staged) == []
        end)

        {:ok, context}
      end
    end

    scenario "from the branches" do
      then_ "there is no staging among them, and the switch leads to it", context do
        click_name("row_pane_header_show_branches")
        assert wait_until(fn -> VcsStore.get_state().staging == nil end)
        settle()
        assert Enum.all?(row_ids(), &is_binary/1)
        click_name("row_pane_header_show_uncommitted")
        assert wait_until(fn -> VcsStore.get_state().staging != nil end)
        settle()
        assert hd(rows()).label == "Staged"
        leave!()
        {:ok, context}
      end
    end
  end
end
