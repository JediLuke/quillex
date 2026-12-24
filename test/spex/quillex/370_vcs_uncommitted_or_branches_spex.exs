defmodule Quillex.VcsUncommittedOrBranchesSpex do
  @moduledoc """
  What is compared is said, and chosen, at the top of the list itself: what is
  not committed yet, or two branches. The first is what the mode opens with,
  whatever the repository has to offer for the second.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  # `work` has left main, has an upstream, and origin has a default branch: three
  # things there are to compare with, and none of them is what is wanted first.
  setup_all do
    scratch = start!()
    git = &ScratchRepo.git!(scratch, &1)
    git.(["config", "remote.origin.url", "/nowhere"])
    git.(["config", "remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*"])
    git.(["update-ref", "refs/remotes/origin/main", "main"])
    git.(["update-ref", "refs/remotes/origin/work", "work"])
    git.(["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main"])
    git.(["config", "branch.work.remote", "origin"])
    git.(["config", "branch.work.merge", "refs/heads/work"])
    ScratchRepo.write(scratch, "same.txt", "edited\n")
    {:ok, scratch: scratch}
  end

  defp said, do: Enum.join(header(), " ")
  defp short(scratch), do: scratch |> ScratchRepo.head() |> String.slice(0, 7)

  defp switch(to) do
    click_name("row_pane_header_show_#{to}")

    assert wait_until(fn ->
             %{showing: showing, load: load} = VcsStore.get_state()
             showing == to and load == :idle
           end)

    settle()
  end

  defp lit do
    %{controls: controls} = child_state(:changes_pane).header
    %{options: options} = Enum.find(controls, &(&1.kind == :segmented))
    for %{active?: true, id: id} <- options, do: id
  end

  spex "Uncommitted, or Branches" do
    scenario "the first time" do
      when_ "Show File Diffs is chosen from the menu", context do
        open_menu()
        assert menu_item(:vcs, "vcs_compare").label == "Show File Diffs"
        assert hd(menu_items(:vcs)).id == "vcs_compare"
        click_name("icon_menu_vcs_vcs_compare")
        assert wait_until(fn -> changes_open?() and VcsStore.get_state().load == :idle end)
        settle()
        {:ok, context}
      end

      then_ "it is the work that is not committed, and it says so in full", context do
        assert lit() == [:show_uncommitted]
        assert said() =~ "work · since its last commit (HEAD #{short(context.scratch)})"
        assert VcsStore.get_state().comparison.base == "HEAD"
        paths = VcsStore.get_state().changes |> Enum.map(& &1.path) |> Enum.sort()
        assert paths == ["notes.txt", "same.txt"]
        {:ok, context}
      end

      then_ "so do the two sides of a file", context do
        show!("same.txt")
        assert says(:base_header) =~ "Last commit"
        assert says(:working_header) =~ "Your file"
        {:ok, context}
      end
    end

    scenario "over to the branches, and back" do
      when_ "Branches is clicked", context do
        switch(:branches)
        {:ok, context}
      end

      then_ "what the branch did is listed, between two buttons that name it", context do
        assert lit() == [:show_branches]
        assert row_ids() == Enum.sort(fixture_paths() ++ ["same.txt"])
        %{controls: controls} = child_state(:changes_pane).header
        assert %{label: "origin/main"} = Enum.find(controls, &(&1[:id] == :base))
        assert %{label: "Your files now"} = Enum.find(controls, &(&1[:id] == :target))
        assert said() =~ "What work added since it left origin/main, uncommitted work included"
        {:ok, context}
      end

      then_ "which commit is meant can be switched there", context do
        click_name("row_pane_header_mode")
        assert wait_until(fn -> VcsStore.get_state().comparison.mode == :direct end)
        settle()
        assert said() =~ "Everything that differs between origin/main and your files"
        {:ok, context}
      end

      then_ "a side can be chosen there, and then they can be swapped", context do
        click_name("row_pane_header_target")
        await_picker!(:target)
        Probes.send_text("origin/work")
        assert wait_until(fn -> child_state(:base_picker).filter_text == "origin/work" end)
        settle()
        Probes.send_keys("enter", [])
        assert wait_until(fn -> VcsStore.get_state().comparison.target == "origin/work" end)
        settle()
        click_name("row_pane_header_swap")
        assert wait_until(fn -> VcsStore.get_state().comparison.target == "origin/main" end)
        settle()
        {:ok, context}
      end

      then_ "each comes back as it was left", context do
        click_row("lib/calc.ex")
        assert wait_until(fn -> VcsStore.get_state().selected == "lib/calc.ex" end)
        settle()
        switch(:uncommitted)
        assert VcsStore.get_state().selected == "same.txt"
        assert %{base: "HEAD", target: :working_copy} = VcsStore.get_state().comparison
        switch(:branches)
        assert VcsStore.get_state().selected == "lib/calc.ex"

        assert %{base: "origin/work", target: "origin/main", mode: :direct} =
                 VcsStore.get_state().comparison

        leave!()
        enter!()
        assert lit() == [:show_branches]
        assert VcsStore.get_state().comparison.target == "origin/main"
        {:ok, context}
      end
    end

    scenario "the last commit asked for among the branches" do
      then_ "it is Uncommitted, and there are not two of it", context do
        VcsStore.set_target(:working_copy)
        settle()
        click_name("row_pane_header_base")
        await_picker!(:base)
        Probes.send_text("HEAD")
        assert wait_until(fn -> child_state(:base_picker).filter_text == "HEAD" end)
        settle()
        Probes.send_keys("enter", [])
        assert wait_until(fn -> VcsStore.get_state().showing == :uncommitted end)
        settle()
        assert child_state(:base_picker) == nil
        assert lit() == [:show_uncommitted]
        {:ok, context}
      end

      then_ "the branch one is on, typed, may be half a question, and leads there", context do
        switch(:branches)
        click_name("row_pane_header_base")
        await_picker!(:base)
        Probes.send_text("work")
        assert wait_until(fn -> child_state(:base_picker).filter_text == "work" end)
        settle()
        Probes.send_keys("enter", [])
        assert wait_until(fn -> VcsStore.get_state().comparison.base == "work" end)
        settle()
        assert child_state(:base_picker) == nil
        assert said() =~ "work is the branch you are on: Uncommitted shows the same"
        click_name("row_pane_header_show_uncommitted")
        assert wait_until(fn -> VcsStore.get_state().showing == :uncommitted end)
        settle()
        {:ok, context}
      end
    end

    scenario "where there is no branch, or no commit" do
      then_ "a commit that no branch is at is named by its id", context do
        ScratchRepo.git!(context.scratch, ["checkout", "--quiet", "--detach"])
        assert wait_until(fn -> said() =~ "No branch" end, 10_000)
        assert said() =~ "since commit #{short(context.scratch)} (HEAD)"
        ScratchRepo.git!(context.scratch, ["checkout", "--quiet", "work"])
        assert wait_until(fn -> said() =~ "work · since its last commit" end, 10_000)
        leave!()
        {:ok, context}
      end

      then_ "a repository without a commit says that", context do
        empty = ScratchRepo.create!()
        ScratchRepo.write(empty, "a.txt", "a\n")
        use_project(empty.path)
        enter!()
        assert said() =~ "main · no commits yet"
        assert child_state(:changes_pane).empty.text =~ "no commits yet"
        leave!()
        use_project(context.scratch.path)
        ScratchRepo.cleanup(empty)
        {:ok, context}
      end
    end
  end
end
