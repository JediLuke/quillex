defmodule Quillex.VcsChangesListSpex do
  @moduledoc """
  The list of changed files: what it says, what choosing a row does, and that
  it follows the files on disk with no key pressed.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    {:ok, scratch: start!()}
  end

  defp selected, do: child_state(:changes_pane).selected_id
  defp active_name, do: root_state().active_buf.name
  defp tabs, do: Enum.map(root_state().buffers, & &1.name)

  spex "The list of changed files" do
    scenario "what it says" do
      when_ "the mode is entered from an unsaved buffer", context do
        enter_branches!()
        {:ok, context}
      end

      then_ "the header spells the comparison out", context do
        assert [
                 "What work added since it left main" <> _,
                 _included,
                 since,
                 _other,
                 "6 files" <> totals
               ] =
                 header()

        assert since =~ ~r/^left at [0-9a-f]{7}/
        assert totals =~ "+4" and totals =~ "−4"
        assert {side(:base).label, side(:target).label} == {"main", "Your files now"}
        {:ok, context}
      end

      then_ "each row has its letter, its counts and its folder", context do
        assert Enum.map(rows(), &{&1.badge.text, &1.label, &1.sublabel}) == [
                 {"M", "calc.ex", "lib"},
                 {"R", "new_name.ex ← old_name.ex", "lib/gui"},
                 {"D", "unused.ex", "lib/gui"},
                 {"A", "added.ex", "lib/vcs"},
                 {"M", "logo.bin", nil},
                 {"?", "notes.txt", nil}
               ]

        assert Enum.map(row("lib/calc.ex").trailing, & &1.text) == ["+2", "−1"]
        assert Enum.map(row("logo.bin").trailing, & &1.text) == ["bin"]
        assert row("lib/gui/unused.ex").struck?
        {:ok, context}
      end
    end

    scenario "choosing a row" do
      when_ "a changed file's row is clicked", context do
        click_row("lib/calc.ex")
        assert wait_until(fn -> active_name() == "calc.ex" end)
        settle()
        {:ok, context}
      end

      then_ "it opens as a tab, is selected, and the editor has the keyboard", context do
        assert VcsStore.get_state().selected == "lib/calc.ex"
        assert selected() == "lib/calc.ex"
        assert child_state(:buffer_pane).focused
        refute child_state(:changes_pane).focused
        {:ok, context}
      end

      then_ "Space on another row opens it and the list keeps the keyboard", context do
        Probes.click_element("row_pane_close")
        assert wait_until(fn -> not changes_open?() end)
        enter_branches!()
        assert child_state(:changes_pane).focused
        Probes.send_keys("down", [])
        settle()
        Probes.send_keys("space", [])
        assert wait_until(fn -> active_name() == "new_name.ex" end)
        settle()
        assert child_state(:changes_pane).focused
        refute child_state(:buffer_pane).focused
        assert selected() == "lib/gui/new_name.ex"
        {:ok, context}
      end

      then_ "a deleted file is selected, and no tab is opened for it", context do
        before = tabs()
        click_row("lib/gui/unused.ex")
        assert wait_until(fn -> VcsStore.get_state().selected == "lib/gui/unused.ex" end)
        settle()
        assert tabs() == before
        assert selected() == "lib/gui/unused.ex"
        {:ok, context}
      end

      then_ "switching to a changed file's tab moves the selection to its row", context do
        ref = Enum.find(root_state().buffers, &(&1.name == "calc.ex"))
        Quillex.Buffer.activate(ref)
        assert wait_until(fn -> selected() == "lib/calc.ex" end)
        {:ok, context}
      end
    end

    scenario "narrowing the list" do
      then_ "typing in the filter leaves the paths that contain it", context do
        Probes.click_element("row_pane_filter")
        assert wait_until(fn -> child_state(:changes_pane).focused end)
        Probes.send_text("gui")
        wanted = ["lib/gui/new_name.ex", "lib/gui/unused.ex"]
        assert wait_until(fn -> row_ids() == wanted end), inspect(row_ids())
        VcsStore.set_view(:filter, "nothing like it")
        assert wait_until(fn -> rows() == [] end)
        settle()
        VcsStore.set_view(:filter, "")
        assert wait_until(fn -> row_ids() == fixture_paths() end)
        {:ok, context}
      end

      then_ "a folder of the tree closes and opens", context do
        VcsStore.set_view(:layout, :tree)
        assert wait_until(fn -> "lib/gui/" in row_ids() end)
        settle()
        assert Query.text_visible?("gui")
        Probes.click_element("row_pane_toggle_lib/gui/")
        assert wait_until(fn -> "lib/gui/unused.ex" not in row_ids() end)
        settle()
        Probes.click_element("row_pane_toggle_lib/gui/")
        assert wait_until(fn -> "lib/gui/unused.ex" in row_ids() end)
        VcsStore.set_view(:layout, :list)
        assert wait_until(fn -> row_ids() == fixture_paths() end)
        settle()
        {:ok, context}
      end
    end

    scenario "the header" do
      then_ "clicking the comparison opens the names there are to compare with", context do
        Probes.click_element("row_pane_header_base")
        assert wait_until(fn -> child_state(:base_picker) != nil end)
        settle()
        Probes.send_keys("escape", [])
        assert wait_until(fn -> child_state(:base_picker) == nil end)
        settle()
        {:ok, context}
      end
    end

    scenario "files that change while the list is open" do
      then_ "a file written by someone else appears with no key pressed", context do
        ScratchRepo.write(context.scratch, "docs/agent.md", "by an agent\n")
        assert wait_until(fn -> "docs/agent.md" in row_ids() end, 10_000)
        assert row("docs/agent.md").marker == :dot
        {:ok, context}
      end

      then_ "an edit to a file that is in no tab does too", context do
        ScratchRepo.write(context.scratch, "README.md", "# Edited\n")
        assert wait_until(fn -> "README.md" in row_ids() end, 10_000)
        {:ok, context}
      end

      then_ "so does what is saved from a tab", context do
        same = ScratchRepo.path(context.scratch, "same.txt")
        {:ok, ref} = Quillex.Buffer.open(%{filepath: same})
        assert wait_until(fn -> active_name() == "same.txt" end)
        settle()
        refute "same.txt" in row_ids()
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:insert, "typed ", :at_cursor})
        Probes.send_keys("s", ["ctrl"])
        assert wait_until(fn -> "same.txt" in row_ids() end, 10_000)
        assert wait_until(fn -> selected() == "same.txt" end)
        {:ok, context}
      end

      then_ "undone outside, its row goes", context do
        ScratchRepo.git!(context.scratch, ["checkout", "--quiet", "--", "README.md"])
        assert wait_until(fn -> "README.md" not in row_ids() end, 10_000)
        leave!()
        {:ok, context}
      end
    end
  end
end
