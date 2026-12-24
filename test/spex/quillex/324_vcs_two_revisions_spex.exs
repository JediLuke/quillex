defmodule Quillex.VcsTwoRevisionsSpex do
  @moduledoc """
  One branch against another, with neither checked out: both sides are read,
  neither is written, they can change places, and with the working copy back on
  the right everything is as it was.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    scratch = start!()

    # Two branches off main, and then back to `work`.
    ScratchRepo.commit_files(scratch, %{"notes.txt" => "kept\n"}, "Tidy")
    ScratchRepo.checkout(scratch, "main")
    ScratchRepo.branch(scratch, "one")

    ScratchRepo.commit_files(
      scratch,
      %{"both.ex" => "def a, do: 1\nsame\n", "gone.txt" => "x\n"},
      "One"
    )

    ScratchRepo.checkout(scratch, "main")
    ScratchRepo.branch(scratch, "two")

    ScratchRepo.commit_files(
      scratch,
      %{"both.ex" => "def a, do: 2\nsame\nmore\n", "new.txt" => "y\n"},
      "Two"
    )

    ScratchRepo.checkout(scratch, "work")
    on_exit(fn -> VcsStore.set_mode(:since_branching) end)
    {:ok, scratch: scratch}
  end

  defp picker, do: child_state(:base_picker)
  defp tabs, do: Enum.map(root_state().buffers, & &1.name)

  defp pick!(header, row) do
    Probes.click_element("row_pane_header_#{header}")
    assert wait_until(fn -> picker() != nil and match?({:ok, _}, VcsStore.get_state().refs) end)
    settle()
    click_row(row)
    assert wait_until(fn -> picker() == nil end)
    settle()
  end

  defp lines(pane), do: Enum.reject(pane.lines, &(&1 == ""))

  spex "Two branches, neither of them checked out" do
    scenario "choosing the other side" do
      given_ "the working copy against main, with a file in a tab", context do
        enter_branches!()
        show!("lib/calc.ex")
        {:ok, context}
      end

      then_ "the button names the target, and its own dialog has the working copy first",
            context do
        assert side(:target).label == "Your files now"
        refute side(:target).beside.enabled?
        Probes.click_element("row_pane_header_target")

        assert wait_until(fn ->
                 picker() != nil and match?({:ok, _}, VcsStore.get_state().refs)
               end)

        settle()
        assert hd(picker().header.lines).text == "Show the changes in"
        assert picker().selected_id == {:suggested, "Working copy"}
        click_row("branch_two")
        assert wait_until(fn -> VcsStore.get_state().comparison.target == "two" end)
        settle()
        {:ok, context}
      end

      then_ "two against one: the list and the header are about those", context do
        pick!(:base, "branch_one")
        VcsStore.set_mode(:direct)
        settle()

        assert wait_until(fn -> row_ids() == ["both.ex", "gone.txt", "new.txt"] end),
               inspect(row_ids())

        assert {side(:base).label, side(:target).label} == {"one", "two"}
        assert hd(header()) =~ "Everything that differs"
        {:ok, context}
      end
    end

    scenario "a file that is in neither working copy nor tab" do
      then_ "is shown from both branches, side by side", context do
        show!("both.ex")
        assert lines(base()) == ["def a, do: 1", "same"]
        assert lines(working()) == ["def a, do: 2", "same", "more"]
        assert working().decorations.ranges == %{1 => [{11, 12, :changed}]}
        assert says(:base_header) =~ ~r/^one \([0-9a-f]{7}\)$/
        assert says(:working_header) =~ ~r/^two \([0-9a-f]{7}\) · both.ex/
        assert wait_until(fn -> is_map(working().highlights) and is_map(base().highlights) end)
        refute File.exists?(ScratchRepo.path(context.scratch, "both.ex"))
        {:ok, context}
      end

      then_ "neither side can be typed into, and it says why", context do
        assert working().read_only
        before = {base().lines, working().lines}
        assert working().focused
        Probes.send_text("x")
        assert wait_until(fn -> Query.text_visible?("and cannot be edited") end)
        assert root_state().status_message =~ ~r/^This side is two as of [0-9a-f]{7}/
        settle()
        assert {base().lines, working().lines} == before
        {:ok, context}
      end

      then_ "another file takes over the same tab, and a missing side says so", context do
        count = length(tabs())
        show!("new.txt")
        assert says(:base_header) == "Not in one"
        assert length(tabs()) == count
        assert Enum.count(tabs(), &(&1 =~ "new.txt (")) == 1

        click_row("gone.txt")
        assert wait_until(fn -> root_state().compare == :base_only end)
        settle()
        assert Query.text_visible?("Not in two")
        {:ok, context}
      end
    end

    scenario "swapping the sides" do
      then_ "what was added is removed, and what was gone is there", context do
        assert side(:target).beside.enabled?
        Probes.click_element("row_pane_header_swap")
        assert wait_until(fn -> VcsStore.get_state().comparison.target == "one" end)
        settle()
        assert {side(:base).label, side(:target).label} == {"two", "one"}
        await_split!("gone.txt")
        assert says(:base_header) == "Not in two"
        show!("both.ex")
        assert lines(base()) == ["def a, do: 2", "same", "more"]
        assert lines(working()) == ["def a, do: 1", "same"]
        {:ok, context}
      end
    end

    scenario "going away and coming back" do
      given_ "the tabs there were before the comparison opened its own", context do
        mine = Enum.reject(root_state().buffers, & &1.revision_of)
        assert length(mine) == length(tabs()) - 1
        active = Enum.find(mine, &(&1.name =~ "calc.ex"))
        {:ok, Map.merge(context, %{tabs: Enum.map(mine, & &1.name), active: active.uuid})}
      end

      then_ "another tab is an ordinary one, and the row brings the comparison back", context do
        Quillex.Buffer.activate(%{uuid: context.active})
        assert wait_until(fn -> root_state().compare == :off end)
        settle()
        refute working().read_only
        show!("both.ex")
        assert lines(working()) == ["def a, do: 1", "same"]
        {:ok, context}
      end

      then_ "its tab closed, the row opens it again", context do
        Quillex.Buffer.close(root_state().active_buf)
        assert wait_until(fn -> root_state().compare == :off end)
        settle()
        show!("both.ex")
        assert lines(working()) == ["def a, do: 1", "same"]
        {:ok, context}
      end

      then_ "with the working copy on the right again it can be edited", context do
        VcsStore.set_mode(:since_branching)
        VcsStore.set_base("main")
        pick!(:target, "suggested_Working copy")
        assert wait_until(fn -> "lib/calc.ex" in row_ids() end)
        settle()
        show!("lib/calc.ex")
        refute working().read_only
        assert Enum.sort(tabs()) == Enum.sort(context.tabs)
        {:ok, context}
      end

      then_ "and leaving from two branches leaves no tab behind", context do
        pick!(:target, "branch_two")
        show!("both.ex")
        assert length(tabs()) == length(context.tabs) + 1
        leave!()
        assert wait_until(fn -> tabs() == context.tabs end), inspect(tabs())
        assert root_state().active_buf.uuid == context.active
        refute working().read_only
        {:ok, context}
      end
    end
  end
end
