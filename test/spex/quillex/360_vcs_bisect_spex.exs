defmodule Quillex.VcsBisectSpex do
  @moduledoc """
  Finding the commit that broke something, by hand: from the menu, in a copy of
  the repository, answered with buttons and with keys, and stopped.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{BisectStore, DiffStore, VcsStore}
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

  defp row_of(ids, subject),
    do: Enum.find(Tuple.to_list(child_state(:bisect_pane).rows), &(&1.id == ids[subject]))

  # The words a row has at its right: nobody has to tell colours apart.
  defp mark(ids, subject), do: Enum.map(row_of(ids, subject).trailing, & &1.text)

  defp actions, do: Map.new(child_state(:bisect_pane).header.actions, &{&1.id, &1.enabled?})

  defp trace(scratch) do
    for args <- [["status", "--porcelain=v2", "--branch"], ["for-each-ref"], ["worktree", "list"]],
        do: ScratchRepo.git!(scratch, args)
  end

  # A row of the dialog, by what is typed for it.
  defp pick(side, text) do
    await_picker!(side)
    Probes.send_text(text)
    assert wait_until(fn -> root_state().vcs_picker.filter == text end)
    settle()
    Probes.send_keys("enter", [])
  end

  spex "Bisecting by hand" do
    scenario "what cannot be searched" do
      then_ "is refused in the dialog, with the reason, and can be corrected", context do
        before = trace(context.scratch)
        open_menu()
        assert menu_item(:vcs, "vcs_bisect").label =~ "Bisect"
        click_name("icon_menu_vcs_vcs_bisect")
        pick(:bad, "v1")
        pick(:good, "HEAD")
        assert wait_until(fn -> BisectStore.get_state().refused != nil end)
        settle_bisect()
        assert root_state().vcs_picker.side == :good
        said = Enum.map_join(child_state(:base_picker).header.lines, "\n", & &1.text)
        assert said =~ "other way round"

        # Back to the first question from the second.
        click_name("row_pane_header_bad")
        await_picker!(:bad)
        Probes.send_keys("escape", [])
        assert wait_until(fn -> root_state().vcs_picker == nil end)
        settle_bisect()
        assert BisectStore.get_state().phase == :none
        assert child_state(:bisect_pane) == nil
        assert trace(context.scratch) == before
        {:ok, context}
      end
    end

    scenario "from beginning to end" do
      given_ "the first step, between the two the dialogs suggest", context do
        before = trace(context.scratch)
        # Wide enough for who made a commit to be beside it.
        Quillex.RadixCache.ViewStore.set_file_nav_width(360)
        view = start_bisect!()
        assert view.session.bad.id == context.ids["c16"]
        assert view.session.good.id == context.ids["c1"]
        {:ok, Map.put(context, :before, before)}
      end

      then_ "the panel says what is asked, how much is left, and where the copy is", context do
        assert list_in_place?()
        session = BisectStore.get_state().session
        said = Enum.join(bisect_header(), "\n")
        assert said =~ in_question()
        assert said =~ "about 4 steps"
        # As much of its end as there is room for: that is what tells it from others.
        assert said =~ String.slice(session.folder, -25, 25)
        assert length(Tuple.to_list(child_state(:bisect_pane).rows)) == 15
        assert mark(context.ids, "c16") == ["bad"]
        assert mark(context.ids, in_question()) == ["testing"]
        assert mark(context.ids, "c2") == []
        assert row_of(context.ids, "c2").sublabel =~ " · Scratch Aut"
        assert %{good: true, bad: true, skip: true, undo: false, stop: true} = actions()
        assert root_state().keyboard_owner == :bisect_pane
        {:ok, context}
      end

      then_ "what that commit changed is in the list and side by side", context do
        assert wait_until(fn -> DiffStore.get_state().state == :ready end)
        settle()
        now = VcsStore.get_state()
        assert now.comparison.right.subject == in_question()
        assert "n.txt" in Enum.map(now.changes, & &1.path)
        assert root_state().compare == :both
        assert working().read_only

        # The file the user is editing is where it was, as it was.
        assert File.read!(ScratchRepo.path(context.scratch, "n.txt")) == "being edited\n"
        [status, refs, _] = context.before
        assert [^status, ^refs, _] = trace(context.scratch)
        {:ok, context}
      end

      when_ "it is answered with a button, a letter and a shortcut", context do
        first = in_question()
        click_name("bisect_pane_header_good")
        assert wait_until(fn -> mark(context.ids, first) == ["good"] end)
        settle_bisect()
        second = in_question()
        assert VcsStore.get_state().comparison.right.subject == second

        Probes.send_keys("s", [])
        assert wait_until(fn -> mark(context.ids, second) == ["skipped"] end)
        settle_bisect()
        third = in_question()
        # From wherever the keyboard is.
        click_name("row_pane_row_n.txt")
        assert wait_until(fn -> root_state().keyboard_owner == :buffer end)
        settle()
        Probes.send_keys("x", ["ctrl", "alt"])
        assert wait_until(fn -> length(BisectStore.get_state().session.answers) == 3 end)
        settle_bisect()
        assert mark(context.ids, third) == ["bad"]
        {:ok, Map.merge(context, %{first: first, second: second, third: third})}
      end

      then_ "an answer can be taken back", context do
        click_name("bisect_pane_header_undo")
        assert wait_until(fn -> in_question() == context.third end)
        settle_bisect()
        assert mark(context.ids, context.third) == ["testing"]
        assert mark(context.ids, context.second) == ["skipped"]
        {:ok, context}
      end

      then_ "another commit of the list can be looked at, and is not answered for", context do
        click_name("bisect_pane_row_#{context.ids["c16"]}")

        assert wait_until(fn ->
                 VcsStore.get_state().load == :idle and
                   match?(%{subject: "c16"}, VcsStore.get_state().comparison.right)
               end)

        settle()
        assert in_question() == context.third
        {:ok, context}
      end

      then_ "the fault is found, named, open, and its id can be copied", context do
        answer = fn answer ->
          if BisectStore.get_state().session.result == nil do
            "c" <> n = in_question()
            count = length(BisectStore.get_state().session.answers)
            how = if String.to_integer(n) >= 11, do: "bad", else: "good"
            click_name("bisect_pane_header_#{how}")

            assert wait_until(fn ->
                     length(BisectStore.get_state().session.answers) == count + 1
                   end)

            settle_bisect()
            answer.(answer)
          end
        end

        answer.(answer)
        said = Enum.join(bisect_header(), "\n")
        assert said =~ "First bad commit"
        assert said =~ "c11"
        assert mark(context.ids, "c11") == ["first bad"]
        assert %{good: false, bad: false, undo: true, stop: true, copy_id: true} = actions()
        assert VcsStore.get_state().comparison.right.id == context.ids["c11"]
        assert wait_until(fn -> DiffStore.get_state().path == "answer.txt" end)
        settle()

        click_name("bisect_pane_header_copy_id")
        copied = "/tmp/quillex_test_clipboard"
        assert wait_until(fn -> File.read(copied) == {:ok, context.ids["c11"]} end)
        {:ok, context}
      end

      then_ "stopped, everything is as it was before", context do
        folder = BisectStore.get_state().session.folder
        assert File.dir?(folder)
        click_name("bisect_pane_header_stop")
        await_bisect!(:none)
        assert wait_until(fn -> child_state(:bisect_pane) == nil end)
        assert list_in_place?()
        refute File.exists?(folder)
        assert trace(context.scratch) == context.before
        assert %{base: "HEAD", target: :working_copy} = VcsStore.get_state().comparison
        assert root_state().keyboard_owner != :bisect_pane
        assert root_state().status_message =~ "kept in"
        {:ok, context}
      end
    end
  end
end
