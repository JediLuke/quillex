defmodule Quillex.VcsBasePickerSpex do
  @moduledoc """
  Choosing what to compare against: the dialog, its filter, a typed revision,
  the two ways to compare, and two branches that share no history.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    scratch = start!()

    # `half` is a commit behind `work`; `side` left `main` by itself.
    ScratchRepo.git!(scratch, ["branch", "half"])
    ScratchRepo.commit_files(scratch, %{"later.txt" => "later\n"}, "After half")
    ScratchRepo.checkout(scratch, "main")
    ScratchRepo.branch(scratch, "side")
    ScratchRepo.commit_files(scratch, %{"only_on_side.txt" => "side\n"}, "On the side")
    ScratchRepo.checkout(scratch, "work")

    strangers = ScratchRepo.create!()
    ScratchRepo.commit_files(strangers, %{"a.txt" => "a\n"}, "One history")
    ScratchRepo.git!(strangers, ["branch", "-M", "elsewhere"])
    ScratchRepo.git!(strangers, ["checkout", "-q", "--orphan", "lonely"])
    ScratchRepo.commit_files(strangers, %{"b.txt" => "b\n"}, "Another")

    on_exit(fn -> ScratchRepo.cleanup(strangers) end)
    {:ok, scratch: scratch, strangers: strangers}
  end

  defp picker, do: child_state(:base_picker)
  defp picker_ids, do: for(row <- Tuple.to_list(picker().rows), do: row.id)

  defp picker_open! do
    assert wait_until(fn -> picker() != nil and match?({:ok, _}, VcsStore.get_state().refs) end)
    settle()
  end

  defp said, do: Enum.join(header(), " ")

  defp gone?, do: picker() == nil
  defp short(scratch, rev), do: String.slice(ScratchRepo.git!(scratch, ["rev-parse", rev]), 0, 7)

  spex "What to compare against" do
    scenario "opening it" do
      then_ "the button names the base, and opens the list of names", context do
        enter_branches!()
        assert %{caption: "From", label: "main"} = side(:base)
        Probes.click_element("row_pane_header_base")
        picker_open!()
        ids = picker_ids()
        assert {:suggested, "main"} in ids
        assert {:suggested, "half"} in ids
        assert {:suggested, "HEAD"} in ids
        assert {:branch, "side"} in ids
        assert Query.text_visible?("1 commit behind HEAD")
        assert Query.text_visible?("Compare against")
        {:ok, context}
      end

      then_ "neither side of the editor has the keyboard, and Escape gives it back", context do
        refute working().focused
        assert picker().focused
        lines = working().lines
        Probes.send_text("si")
        assert wait_until(fn -> picker().filter_text == "si" end)
        assert working().lines == lines
        assert wait_until(fn -> {:branch, "side"} in picker_ids() end)
        refute {:branch, "half"} in picker_ids()
        Probes.send_keys("escape", [])
        assert wait_until(&gone?/0)
        settle()
        assert VcsStore.get_state().active?
        {:ok, context}
      end
    end

    scenario "choosing" do
      then_ "another branch: the list and the headers follow", context do
        Probes.click_element("row_pane_header_base")
        picker_open!()
        click_row("suggested_half")
        assert wait_until(&gone?/0)
        assert wait_until(fn -> row_ids() == ["later.txt", "notes.txt"] end), inspect(row_ids())
        settle()
        assert side(:base).label == "half"
        assert said() =~ "What work added since it left half"
        assert said() =~ "left at " <> short(context.scratch, "half")
        show!("later.txt")
        assert says(:base_header) == "Not in half"
        {:ok, context}
      end

      then_ "a revision that is typed", context do
        Probes.click_element("row_pane_header_base")
        picker_open!()
        Probes.send_text("HEAD~1")
        assert wait_until(fn -> {:typed, "HEAD~1"} in picker_ids() end)
        settle()
        Probes.send_keys("enter", [])
        assert wait_until(&gone?/0)
        assert wait_until(fn -> VcsStore.get_state().comparison.base == "HEAD~1" end)
        settle()
        assert row_ids() == ["later.txt", "notes.txt"]
        {:ok, context}
      end

      then_ "a click beside it closes it and changes nothing", context do
        Probes.click_element("row_pane_header_base")
        picker_open!()
        frame = root_state().frame
        Probes.click(frame.size.width - 5, frame.size.height - 5)
        assert wait_until(&gone?/0)
        assert VcsStore.get_state().comparison.base == "HEAD~1"
        {:ok, context}
      end
    end

    scenario "what was added, or everything that differs" do
      then_ "the list changes, and the header names the commit really used", context do
        VcsStore.set_base("side")
        settle()
        assert said() =~ "left at #{short(context.scratch, "main")}"
        refute "only_on_side.txt" in row_ids()

        VcsStore.set_mode(:direct)
        settle()
        assert wait_until(fn -> "only_on_side.txt" in row_ids() end)
        assert said() =~ "Everything that differs between side and your files"
        assert said() =~ "now at #{short(context.scratch, "side")}"

        VcsStore.set_mode(:since_branching)
        settle()
        assert wait_until(fn -> "only_on_side.txt" not in row_ids() end)
        leave!()
        {:ok, context}
      end
    end

    scenario "no base to begin with" do
      then_ "the list of names opens by itself", context do
        use_project(context.strangers.path)
        enter_branches!()
        assert VcsStore.get_state().comparison.base == nil
        picker_open!()
        {:ok, context}
      end

      then_ "branches with no common history are compared directly, and it says so", context do
        click_row("branch_elsewhere")
        assert wait_until(&gone?/0)
        assert wait_until(fn -> row_ids() == ["b.txt"] end), inspect(row_ids())
        settle()
        assert VcsStore.get_state().comparison.mode == :direct
        assert Enum.join(header(), " ") =~ "share no history; comparing directly"
        leave!()
        {:ok, context}
      end
    end
  end
end
