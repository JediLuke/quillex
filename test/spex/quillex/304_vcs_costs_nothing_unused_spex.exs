defmodule Quillex.VcsCostsNothingUnusedSpex do
  @moduledoc """
  For someone who never enters the mode there is one more icon, and nothing
  else: no git process, no timer, no comparison.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.Files.WorkingCopySync
  alias Quillex.RadixCache.{BisectStore, BlameStore, TreeStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.Git.Exec
  alias ScenicMcp.Probes
  alias ScenicWidgets.TextField.State

  setup_all do
    {:ok, scratch: start!()}
  end

  defp idle! do
    assert Map.take(:sys.get_state(WorkingCopySync), [:root, :signature, :poll]) ==
             %{root: nil, signature: nil, poll: nil}

    assert :sys.get_state(VcsStore).poll == nil
    refute VcsStore.get_state().active?
    assert %{following: nil, reading: nil, kept: []} = :sys.get_state(BlameStore)
    assert %{repo: nil, job: nil, step: nil, runner: nil} = :sys.get_state(BisectStore)
    assert %{phase: :none, session: nil, panel?: false} = BisectStore.get_state()
    assert %{asked: nil, reading: nil, walking: nil, poll: nil} = :sys.get_state(TreeStore)
  end

  spex "Version Control costs nothing until it is used" do
    scenario "opening, editing, searching and saving in a repository" do
      given_ "nothing has been started", context do
        idle!()
        {:ok, Map.merge(context, %{calls: Exec.call_count(), store: VcsStore.get_state()})}
      end

      when_ "a file is opened, edited and saved, and the project searched", context do
        file = ScratchRepo.path(context.scratch, "lib/calc.ex")
        {:ok, ref} = Quillex.Buffer.open(%{filepath: file})
        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        settle()
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:insert, "typed ", :at_cursor})
        Probes.send_keys("s", ["ctrl"])
        assert wait_until(fn -> File.read!(file) =~ "typed " end)

        Probes.send_keys("f", ["ctrl", "shift"])
        assert wait_until(fn -> child_state(:project_search_pane) != nil end)
        Probes.send_text("line 15")
        settle()
        Quillex.RadixCache.ViewStore.close_project_search()
        Quillex.RadixCache.ViewStore.open_file_nav()
        assert wait_until(fn -> child_state(:file_nav) != nil end)
        open_menu()
        Probes.send_keys("escape", [])
        settle()
        {:ok, context}
      end

      then_ "git was never run, and nothing is waiting to run it", context do
        # In a suite another spex may have used the mode; alone, this is zero.
        assert Exec.call_count() == context.calls
        assert VcsStore.get_state() == context.store
        idle!()
        assert root_state().side_mode == :files
        assert child_state(:changes_pane) == nil
        {:ok, context}
      end

      then_ "the editor is as it was: no row, strip or pane more, and no key taken", context do
        # As somebody has it who once saved it as the default.
        VcsStore.set_option(:collapse_unchanged, true)
        VcsStore.set_view(:show_unmodified?, true)
        settle()
        pane = working()
        assert pane.decorations == nil
        assert pane.annotations == nil
        assert State.annotation_width(pane) == 0
        assert pane.host_keys == []
        assert rows_of(pane) == length(pane.lines)

        layout = Quillex.RootScene.Renderizer.editor_layout(root_state())
        assert layout.buffer_pane == layout.editor
        assert pane.frame.size.width == layout.editor.size.width

        for id <- [
              :overview,
              :base_pane,
              :base_header,
              :working_header,
              :margin_actions,
              :commit_box,
              :bisect_pane
            ],
            do: assert(Scenic.Scene.child(root_scene(), id) == {:ok, []}, "#{id}")

        # Revert, stage, unstage, discard, commit, tick, the next one to tick, blame,
        # a line's commit, and before it; the answers in a bisect.
        for key <- ~w(r s u k c v n b o p g x j z), do: Probes.send_keys(key, ["ctrl", "alt"])
        settle()
        assert working().lines == pane.lines
        assert root_state().vcs_prompt == nil
        assert root_state().keyboard_owner == :buffer
        assert Exec.call_count() == context.calls

        for row <- ~w(vcs_stage vcs_unstage vcs_discard vcs_undo_discard vcs_commit
                      vcs_blame vcs_bisect),
            do: refute(menu_item(:vcs, row).enabled?, row)

        for row <-
              ~w(vcs_reviewed vcs_next_unreviewed vcs_blame_whitespace vcs_blame_moves vcs_open_commit vcs_blame_before
                      vcs_back vcs_bisect_good vcs_bisect_bad vcs_bisect_skip
                      vcs_bisect_undo),
            do: assert(menu_item(:vcs, row) == nil, row)

        assert ScratchRepo.git!(context.scratch, ["diff", "--cached", "--name-only"]) == ""
        refute menu_item(:vcs, "vcs_revert_change").enabled?
        VcsStore.set_option(:collapse_unchanged, false)
        VcsStore.set_view(:show_unmodified?, false)
        {:ok, context}
      end
    end
  end
end
