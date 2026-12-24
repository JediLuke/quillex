defmodule Quillex.VcsBisectInterruptedSpex do
  @moduledoc """
  A bisect nobody finished: found again on the way into the mode, taken up or
  stopped; asked about before the repository is written to for the first time; and
  one that a terminal has begun in the user's own folder, which is only shown.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{BisectStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  setup_all do
    start!()
    {scratch, ids} = bisect_fixture!()

    on_exit(fn ->
      VcsStore.leave()
      settle_bisect()
      ScratchRepo.cleanup(scratch)
    end)

    use_project(scratch.path)
    enter!()
    VcsStore.set_base("HEAD")
    settle()
    {:ok, scratch: scratch, ids: ids}
  end

  defp actions, do: Enum.map(child_state(:bisect_pane).header.actions, & &1.id)
  defp said, do: Enum.join(bisect_header(), "\n")

  # What there is of the editor's own memory of it goes, as when it is closed.
  defp restart_store! do
    pid = Process.whereis(BisectStore)
    ref = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, _, _, _}, 2_000
    assert wait_until(fn -> Process.whereis(BisectStore) not in [nil, pid] end)
  end

  spex "A bisect that was interrupted" do
    scenario "the first write to a repository" do
      then_ "is asked about, and a no is a no", context do
        open_menu()
        click_name("icon_menu_vcs_vcs_bisect")
        await_picker!(:bad)
        Probes.send_keys("enter", [])
        await_picker!(:good)
        Probes.send_keys("enter", [])
        assert wait_until(fn -> match?(%{about: :bisect_trust}, root_state().vcs_prompt) end)
        settle()
        assert root_state().vcs_picker == nil
        click_name("bisect_trust_prompt_btn_cancel")
        assert wait_until(fn -> root_state().vcs_prompt == nil end)
        settle_bisect()
        assert BisectStore.get_state().phase == :none
        refute File.exists?(ScratchRepo.path(context.scratch, ".git/worktrees"))
        {:ok, context}
      end
    end

    scenario "left in the middle" do
      given_ "one answer, and then the editor is closed and opened again", context do
        start_bisect!()
        click_name("bisect_pane_header_good")
        assert wait_until(fn -> length(BisectStore.get_state().session.answers) == 1 end)
        session = settle_bisect().session
        leave!()
        assert child_state(:bisect_pane) == nil
        restart_store!()
        assert File.dir?(session.folder)
        {:ok, Map.put(context, :session, session)}
      end

      then_ "it is offered, and nothing of it is compared yet", context do
        enter!()
        assert %{session: session} = await_bisect!(:offered)
        assert session == context.session
        assert list_in_place?()
        assert said() =~ "has not finished"
        assert actions() == [:resume, :stop]
        assert menu_item(:vcs, "vcs_bisect").label == "Resume Bisect (step 2)…"
        assert menu_item(:vcs, "vcs_bisect_good") == nil
        assert VcsStore.get_state().comparison.target == :working_copy
        # The list has the keyboard, as ever.
        assert root_state().keyboard_owner != :bisect_pane
        {:ok, context}
      end

      then_ "put away, it is still in the menu, and taken up from there", context do
        click_name("bisect_pane_close")
        assert wait_until(fn -> child_state(:bisect_pane) == nil end)
        settle_bisect()
        open_menu()
        click_name("icon_menu_vcs_vcs_bisect")
        assert wait_until(fn -> child_state(:bisect_pane) != nil end)
        settle_bisect()
        click_name("bisect_pane_header_resume")
        assert %{session: session} = await_bisect!(:going)
        assert session == context.session
        assert VcsStore.get_state().comparison.right.id == session.current
        assert root_state().keyboard_owner == :bisect_pane
        assert menu_item(:vcs, "vcs_bisect_good").enabled?
        {:ok, context}
      end

      then_ "offered again, it can be stopped without being taken up", context do
        leave!()
        enter!()
        await_bisect!(:offered)
        click_name("bisect_pane_header_stop")
        await_bisect!(:none)
        assert child_state(:bisect_pane) == nil
        refute File.exists?(context.session.folder)
        assert File.read!(ScratchRepo.path(context.scratch, "n.txt")) == "being edited\n"
        {:ok, context}
      end
    end

    scenario "one of a terminal's" do
      given_ "it is going on in the user's own folder", context do
        ScratchRepo.git!(context.scratch, ["checkout", "--quiet", "--", "n.txt"])
        ScratchRepo.git!(context.scratch, ["bisect", "start", "HEAD", "v1"])
        VcsStore.refresh()
        await_bisect!(:watching)
        {:ok, context}
      end

      then_ "it is shown, cannot be answered here, and is followed", context do
        log = ScratchRepo.git!(context.scratch, ["bisect", "log"])
        assert said() =~ "terminal"
        assert actions() == []
        assert length(Tuple.to_list(child_state(:bisect_pane).rows)) == 15
        for key <- ~w(g x j z), do: Probes.send_keys(key, ["ctrl", "alt"])
        settle_bisect()
        assert ScratchRepo.git!(context.scratch, ["bisect", "log"]) == log
        assert menu_item(:vcs, "vcs_bisect").label == "Bisect in a Terminal"

        # As the poll sees it: nobody asks for a refresh.
        ScratchRepo.git!(context.scratch, ["bisect", "good"])
        assert wait_until(fn -> length(BisectStore.get_state().session.answers) == 1 end, 10_000)
        settle_bisect()
        ScratchRepo.git!(context.scratch, ["bisect", "reset"])
        assert wait_until(fn -> BisectStore.get_state().phase == :none end, 10_000)
        settle_bisect()
        assert child_state(:bisect_pane) == nil
        {:ok, context}
      end
    end
  end
end
