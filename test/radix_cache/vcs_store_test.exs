defmodule Quillex.RadixCache.VcsStoreTest do
  use ExUnit.Case, async: false

  alias Quillex.RadixCache.{Sources, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.Error
  alias Quillex.VCS.Git.Exec

  # main has two commits; `work` left it at the first and changed one file.
  setup do
    scratch = ScratchRepo.create!()

    fork =
      ScratchRepo.commit_files(scratch, %{"a.txt" => "one\ntwo\n", "b.txt" => "b\n"}, "fork")

    ScratchRepo.branch(scratch, "work")
    ScratchRepo.commit_files(scratch, %{"a.txt" => "one\nTWO\n"}, "work")
    ScratchRepo.checkout(scratch, "main")
    main = ScratchRepo.commit_files(scratch, %{"b.txt" => "b\nmore\n"}, "main moves")
    ScratchRepo.checkout(scratch, "work")

    on_exit(fn ->
      Application.delete_env(:quillex, :git_executable)
      Application.delete_env(:quillex, :vcs_poll_ms)

      for option <- [ignore_blank_lines: false, whitespace: :all, include_untracked: true],
          {name, value} = option,
          do: VcsStore.set_option(name, value)

      VcsStore.leave()
      VcsStore.show(:uncommitted)
      VcsStore.sync()
      ScratchRepo.cleanup(scratch)
    end)

    {:ok, scratch: scratch, fork: fork, main: main}
  end

  # Among the branches, which is what most of these are about.
  defp entered(scratch) do
    VcsStore.show(:branches)
    VcsStore.enter(scratch.path)
    settled()
  end

  # The snapshot once nothing is running. Reading through a subscription waits
  # for what the store has already published to be retained.
  defp settled do
    :ok = VcsStore.await_idle()
    published()
    # The editor closes its own question about the last test's base when it hears
    # of another repository; not after this one has started looking a name up.
    if scene = Process.whereis(Quillex.RootScene), do: :sys.get_state(scene)
    published()
  end

  defp published do
    VcsStore.sync()
    Scenic.PubSub.subscribe(Sources.vcs())
    VcsStore.get_state()
  end

  defp paths(view), do: Enum.map(view.changes, & &1.path)

  test "nothing runs before the mode is entered, or after it is left", %{scratch: scratch} do
    Application.put_env(:quillex, :vcs_poll_ms, 10)
    before = Exec.call_count()

    VcsStore.refresh()
    VcsStore.set_option(:whitespace, :eol)
    VcsStore.set_base("main")
    VcsStore.select("a.txt")
    view = settled()
    Process.sleep(50)

    refute view.active?
    assert Exec.call_count() == before
    assert :sys.get_state(VcsStore).poll == nil
    assert Task.Supervisor.children(Quillex.VCS.TaskSupervisor) == []

    entered(scratch)
    assert Exec.call_count() > before

    VcsStore.leave()
    view = settled()
    after_leaving = Exec.call_count()
    ScratchRepo.commit_files(scratch, %{"c" => "1\n"}, "unseen")
    VcsStore.refresh()
    VcsStore.sync()
    Process.sleep(50)

    refute view.active?
    assert view.selected == nil
    assert Exec.call_count() == after_leaving
    assert :sys.get_state(VcsStore).poll == nil
  end

  test "entering finds the base and lists what the branch changed", %{
    scratch: scratch,
    fork: fork
  } do
    ScratchRepo.write(scratch, "new.txt", "1\n")
    view = entered(scratch)

    assert view.active?
    assert view.availability == :ok
    assert view.load == :idle
    assert view.repo.root == scratch.path
    assert view.status.branch == "work"

    assert %{base: "main", target: :working_copy, mode: :since_branching, note: nil, right: nil} =
             view.comparison

    assert view.comparison.left.id == fork
    assert paths(view) == ["a.txt", "new.txt"]
    assert view.totals == %{files: 2, added: 1, removed: 1}
  end

  describe "Uncommitted and Branches" do
    defp shown(which) do
      VcsStore.show(which)
      settled()
    end

    test "each has its own sides, its own file, and they are not mixed", %{scratch: scratch} do
      ScratchRepo.write(scratch, "b.txt", "b\nedited\n")
      VcsStore.enter(scratch.path)
      view = settled()
      assert %{showing: :uncommitted, over: nil} = view
      assert %{base: "HEAD", target: :working_copy, note: nil} = view.comparison
      assert paths(view) == ["b.txt"]
      VcsStore.select("b.txt")

      view = shown(:branches)
      assert %{base: "main", mode: :since_branching} = view.comparison
      assert view.staging == nil
      VcsStore.set_mode(:direct)
      VcsStore.set_target("work")
      VcsStore.select("a.txt")
      settled()

      view = shown(:uncommitted)
      # The editor opens that file, and says so when it has.
      if Process.whereis(Quillex.RootScene), do: Process.sleep(300)
      assert %{base: "HEAD", target: :working_copy} = view.comparison
      assert {view.selected, view.area} == {"b.txt", :unstaged}
      view = shown(:branches)
      assert %{base: "main", target: "work", mode: :direct} = view.comparison
      assert view.selected == "a.txt"
      # Asked for again it is itself.
      assert %{comparison: comparison} = shown(:branches)
      assert comparison == view.comparison
    end

    test "choosing a side goes to the branches", %{scratch: scratch} do
      VcsStore.enter(scratch.path)
      settled()
      VcsStore.set_base("main")
      assert %{showing: :branches, comparison: %{base: "main"}} = settled()
    end

    test "HEAD is Uncommitted, and leaves the branches as they were",
         %{scratch: scratch} do
      entered(scratch)
      VcsStore.set_base("HEAD~1")
      settled()

      for name <- ["HEAD", "@"] do
        VcsStore.show(:branches)
        settled()
        VcsStore.choose(:base, name)
        view = settled()
        assert view.showing == :uncommitted
        assert view.review_news.message =~ "under Uncommitted"
        assert view.branches.base == "HEAD~1"
      end

      # Against another revision it is a comparison like any other.
      VcsStore.set_target("main")
      settled()
      VcsStore.set_base("HEAD")
      assert %{showing: :branches, comparison: %{base: "HEAD", target: "main"}} = settled()
      # The branch's own name can be the first half of another question.
      VcsStore.set_base("main")
      VcsStore.set_target(:working_copy)
      settled()
      VcsStore.set_base("work")
      assert %{showing: :branches, changes: []} = settled()
    end

    test "either is the way out of a commit that was opened", %{scratch: scratch, main: main} do
      VcsStore.enter(scratch.path)
      settled()

      commit = %Quillex.VCS.Blame.Commit{
        id: main,
        short: String.slice(main, 0, 7),
        author: "x",
        authored_at: DateTime.utc_now(),
        subject: "main moves",
        message: "main moves"
      }

      VcsStore.open_commit(commit, "b.txt", nil)
      assert %{showing: :uncommitted, over: :commit, back: %{to: %{over: nil}}} = settled()
      assert %{over: nil, back: nil, comparison: %{base: "HEAD"}} = shown(:uncommitted)
      VcsStore.open_commit(commit, "b.txt", nil)
      settled()
      assert %{showing: :branches, over: nil, comparison: %{base: "main"}} = shown(:branches)
    end

    test "a bisect's step is over whichever it was, which comes back", %{scratch: scratch} do
      entered(scratch)
      VcsStore.follow_step(%{base: "work^", target: "work"})
      assert %{over: :step, showing: :branches, selected: "a.txt"} = settled()
      VcsStore.follow_step(nil)
      assert %{over: nil, comparison: %{base: "main", target: :working_copy}} = settled()
    end
  end

  test "loading is published with the previous list still there", %{scratch: scratch} do
    first = entered(scratch)
    flush()
    ScratchRepo.write(scratch, "new.txt", "1\n")
    VcsStore.refresh()

    assert_receive {{Scenic.PubSub, :data}, {:radix_vcs, %{load: :loading} = loading, _}}, 1_000
    assert loading.changes == first.changes
    assert paths(settled()) == ["a.txt", "new.txt"]
  end

  test "directly compares with the base itself", %{scratch: scratch, main: main} do
    entered(scratch)
    VcsStore.set_mode(:direct)
    view = settled()

    assert view.comparison.mode == :direct
    assert view.comparison.left.id == main
    assert paths(view) == ["a.txt", "b.txt"]
  end

  test "two revisions, neither the working copy", %{scratch: scratch, main: main} do
    ScratchRepo.write(scratch, "new.txt", "1\n")
    entered(scratch)
    VcsStore.set_base("work")
    VcsStore.set_target("main")
    view = settled()

    assert view.comparison.right.id == main
    assert paths(view) == ["b.txt"]
  end

  test "rows of two revisions are never shown as files of the working copy", %{scratch: scratch} do
    ScratchRepo.write(scratch, "new.txt", "1\n")
    entered(scratch)
    VcsStore.set_target("main")
    VcsStore.set_base("work")
    assert paths(settled()) == ["b.txt"]

    Scenic.PubSub.subscribe(Sources.vcs())
    VcsStore.set_target(:working_copy)
    assert "new.txt" in paths(settled())

    lists =
      for {{Scenic.PubSub, :data}, {_source, %{comparison: %{target: :working_copy}} = view, _}} <-
            received([]),
          do: paths(view)

    assert [] in lists
    refute ["b.txt"] in lists
  end

  test "a typed revision is looked up before it is used", %{scratch: scratch} do
    before = entered(scratch)
    VcsStore.choose(:base, "mian")
    view = settled()

    assert view.refused == %{
             side: :base,
             revspec: "mian",
             message: "'mian' does not name a revision"
           }

    assert view.comparison == before.comparison
    assert view.changes == before.changes

    VcsStore.stop_choosing()
    assert settled().refused == nil

    VcsStore.choose(:base, "HEAD~1")
    view = settled()
    assert view.comparison.base == "HEAD~1"
    assert view.refused == nil

    VcsStore.choose(:target, "main")
    assert settled().comparison.target == "main"
  end

  test "swapping the sides needs two revisions", %{scratch: scratch, main: main, fork: fork} do
    entered(scratch)
    VcsStore.set_base("main")
    before = settled()
    VcsStore.swap_sides()
    assert settled() == before

    VcsStore.set_target("work")
    settled()
    VcsStore.swap_sides()
    view = settled()
    assert {view.comparison.base, view.comparison.target} == {"work", "main"}
    # What main did since the two parted, which is another question.
    assert view.comparison.left.id == fork
    assert view.comparison.right.id == main
    assert paths(view) == ["b.txt"]
  end

  test "an option that changes the comparison runs it again", %{scratch: scratch} do
    ScratchRepo.write(scratch, "new.txt", "1\n")
    ScratchRepo.write(scratch, "b.txt", "b  \n")
    assert %{changes: [_, %{path: "b.txt", added: 1}, %{path: "new.txt"}]} = entered(scratch)

    VcsStore.set_option(:whitespace, :eol)
    VcsStore.set_option(:include_untracked, false)
    assert %{changes: [_, %{path: "b.txt", added: 0}]} = settled()

    calls = Exec.call_count()
    VcsStore.set_option(:intraline, false)
    refute settled().options.intraline
    VcsStore.set_option(:intraline, true)
    assert settled().view.layout == :tree
    VcsStore.set_view(:layout, :list)
    assert settled().view.layout == :list
    VcsStore.set_view(:layout, :tree)
    assert Exec.call_count() == calls
  end

  test "what was typed in the filter goes with the field, and folders open as elsewhere" do
    VcsStore.set_view(:filter?, true)
    VcsStore.set_view(:filter, "abc")
    assert %{filter?: true, filter: "abc"} = settled().view
    VcsStore.set_view(:filter?, false)
    assert %{filter?: false, filter: ""} = settled().view

    VcsStore.set_view(:collapsed, MapSet.new(["lib/", {:section, :staged}]))
    VcsStore.open_as(["docs/"])
    view = settled().view
    assert view.collapsed == MapSet.new()
    assert view.opened == MapSet.new(["docs/", {:unstaged, "docs/"}])
    VcsStore.open_as([])
    assert settled().view.opened == MapSet.new()
  end

  test "an option that does not exist is refused where it is set" do
    assert_raise ArgumentError, fn -> VcsStore.set_option(:algorithm, :fastest) end
    assert_raise ArgumentError, fn -> VcsStore.set_option(:renames, :sometimes) end
  end

  test "a base that is gone is said, and the old list is not kept", %{scratch: scratch} do
    entered(scratch)
    VcsStore.set_base("feature-x")
    view = settled()

    assert view.comparison.note == {:base_gone, %{base: "feature-x"}}
    assert view.comparison.left == nil
    assert view.changes == []
    assert view.load == :idle

    VcsStore.set_base(nil)
    assert %{comparison: %{base: "main", note: nil}, changes: [_]} = settled()
  end

  test "no common ancestor compares directly, says so, and forgets it with the base", %{
    scratch: scratch
  } do
    ScratchRepo.git!(scratch, ["checkout", "--quiet", "--orphan", "island"])
    island = ScratchRepo.commit_files(scratch, %{"island.txt" => "1\n"}, "elsewhere")
    ScratchRepo.checkout(scratch, "work")
    entered(scratch)

    VcsStore.set_base("island")
    view = settled()
    assert view.comparison.mode == :direct
    assert view.comparison.left.id == island
    assert {:no_common_ancestor, %{base: "island"}} = view.comparison.note
    assert "island.txt" in paths(view)

    VcsStore.set_base("main")
    assert %{mode: :since_branching, note: nil} = settled().comparison
  end

  test "with no base to be found there is nothing listed, and no error", %{scratch: scratch} do
    ScratchRepo.checkout(scratch, "main")
    view = entered(scratch)

    assert view.comparison.base == nil
    assert view.changes == []
    assert view.load == :idle
  end

  test "a folder that is no repository, and one before its first commit" do
    folder = ScratchRepo.folder!()
    VcsStore.show(:uncommitted)
    VcsStore.enter(folder)
    assert %{availability: :no_repository, load: :idle, repo: nil} = settled()
    ScratchRepo.cleanup(folder)

    empty = ScratchRepo.create!()
    view = entered(empty)
    assert %{availability: :ok, status: %{head: nil, branch: "main"}, changes: []} = view
    assert view.comparison.base == nil
    ScratchRepo.cleanup(empty)
  end

  test "a git that fails is published in its own words, and recovered from", %{scratch: scratch} do
    entered(scratch)
    ScratchRepo.write(scratch, ".git/HEAD", "nonsense")
    VcsStore.refresh()

    assert %{load: {:error, %Error{message: "fatal: " <> _}}, changes: []} = settled()

    ScratchRepo.write(scratch, ".git/HEAD", "ref: refs/heads/work\n")
    VcsStore.refresh()
    assert %{load: :idle, changes: [_]} = settled()
  end

  test "no git at all is unavailable, not a crash", %{scratch: scratch} do
    Application.put_env(:quillex, :git_executable, "/no/such/git")
    view = entered(scratch)
    assert {:unavailable, %Error{kind: :not_installed}} = view.availability
    assert view.active?
  end

  test "a commit from outside is noticed by the poll", %{scratch: scratch} do
    Application.put_env(:quillex, :vcs_poll_ms, 20)
    entered(scratch)
    ScratchRepo.commit_files(scratch, %{"agent.txt" => "1\n"}, "an agent's commit")

    assert_receive {{Scenic.PubSub, :data},
                    {:radix_vcs, %{changes: [_, %{path: "agent.txt"}]}, _}},
                   2_000
  end

  test "an idle repository is polled without starting git", %{scratch: scratch} do
    Application.put_env(:quillex, :vcs_poll_ms, 10)
    entered(scratch)
    calls = Exec.call_count()
    Process.sleep(100)
    assert Exec.call_count() == calls
  end

  test "a file is let go of only while it is still the selected one" do
    VcsStore.select("a.txt")
    VcsStore.select("b.txt")
    VcsStore.deselect("a.txt")
    assert published().selected == "b.txt"
    VcsStore.deselect("b.txt")
    assert published().selected == nil
  end

  test "files that change after they were listed are touched, until selected", %{
    scratch: scratch
  } do
    assert entered(scratch).touched == MapSet.new()

    ScratchRepo.write(scratch, "a.txt", "one\nTWO\nthree\n")
    ScratchRepo.write(scratch, "new.txt", "1\n")
    VcsStore.refresh()
    assert settled().touched == MapSet.new([{nil, "a.txt"}, {nil, "new.txt"}])

    VcsStore.select("a.txt")
    assert %{selected: "a.txt", touched: touched} = settled()
    assert touched == MapSet.new([{nil, "new.txt"}])
  end

  test "entering again keeps the comparison; another folder starts a new one", %{
    scratch: scratch
  } do
    entered(scratch)
    VcsStore.set_mode(:direct)
    settled()
    VcsStore.leave()
    assert entered(scratch).comparison.mode == :direct

    other = ScratchRepo.create!()
    assert %{base: nil, mode: :since_branching} = entered(other).comparison
    ScratchRepo.cleanup(other)
  end

  test "replies of superseded tasks are dropped", %{scratch: scratch} do
    entered(scratch)
    state = :sys.get_state(VcsStore)
    stale = make_ref()

    assert {:noreply, ^state} =
             VcsStore.handle_info({stale, {:error, state.view.repo, :x}}, state)

    assert {:noreply, ^state} = VcsStore.handle_info({:DOWN, stale, :process, self(), :x}, state)
    assert {:noreply, ^state} = VcsStore.handle_info({:poll, stale}, state)
  end

  test "of several requests in a row only the last is answered", %{scratch: scratch} do
    entered(scratch)
    for base <- ["nope", "main", "gone", "work"], do: VcsStore.set_base(base)
    assert %{comparison: %{base: "work", note: nil}, changes: []} = settled()
  end

  defp flush do
    receive do
      _message -> flush()
    after
      20 -> :ok
    end
  end

  test "looking again publishes only another answer", %{scratch: scratch} do
    entered(scratch)
    calls = Exec.call_count()
    assert_receive {{Scenic.PubSub, :data}, {:radix_vcs, %{load: :idle}, _}}
    flush()

    VcsStore.look_again()
    :ok = VcsStore.await_idle()
    assert Exec.call_count() > calls
    refute_receive {{Scenic.PubSub, :data}, {:radix_vcs, _, _}}, 50

    ScratchRepo.write(scratch, "b.txt", "b\nedited\n")
    VcsStore.look_again()
    assert_receive {{Scenic.PubSub, :data}, {:radix_vcs, view, _}}, 2_000
    assert view.load == :idle
    assert paths(view) == ["a.txt", "b.txt"]
    assert MapSet.to_list(view.touched) == [{nil, "b.txt"}]
  end

  test "refs are read when asked for, and only then", %{scratch: scratch} do
    entered(scratch)
    assert published().refs == nil
    before = published().changes

    VcsStore.load_refs()
    :ok = VcsStore.await_idle()

    assert %{refs: {:ok, %{refs: refs, behind: behind, default: "main"}}, changes: ^before} =
             published()

    assert "main" in Enum.map(refs, & &1.name)
    # main has moved on since: HEAD does not contain it.
    assert behind == %{}

    # Another folder's are not this one's.
    VcsStore.leave()
    VcsStore.sync()
    assert published().refs == nil
    VcsStore.load_refs()
    VcsStore.sync()
    assert published().refs == nil
  end

  test "looking again does nothing while the mode is off" do
    calls = Exec.call_count()
    VcsStore.look_again()
    VcsStore.sync()
    assert Exec.call_count() == calls
    assert VcsStore.get_state().load == :idle
  end

  # As at startup: a second instance would need the name and the source.
  test "saved settings are in force from the start, without git", %{scratch: scratch} do
    dir = Path.join(System.tmp_dir!(), "qlx_vcs_settings_#{System.unique_integer([:positive])}")
    before = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", dir)

    restart = fn ->
      :ok = Supervisor.terminate_child(Quillex.RadixCache.Supervisor, VcsStore)
      {:ok, _} = Supervisor.restart_child(Quillex.RadixCache.Supervisor, VcsStore)
      published()
    end

    on_exit(fn ->
      if before,
        do: System.put_env("XDG_CONFIG_HOME", before),
        else: System.delete_env("XDG_CONFIG_HOME")

      File.rm_rf!(dir)
      restart.()
    end)

    {:ok, _} =
      Quillex.SettingsFile.save(%{
        vcs_algorithm: :minimal,
        vcs_show_files_as: :list,
        vcs_showing: :branches,
        vcs_branches: %{root: scratch.path, base: "work~1", target: "work", mode: :direct}
      })

    calls = Exec.call_count()
    view = restart.()
    assert view.options.algorithm == :minimal
    assert view.options.whitespace == :all
    assert view.view.layout == :list
    assert view.showing == :branches
    refute view.active?
    assert Exec.call_count() == calls

    # The branches are of one repository, and nowhere else.
    VcsStore.enter(scratch.path)

    assert %{base: "work~1", target: "work", mode: :direct, note: nil} = settled().comparison
    other = ScratchRepo.create!()
    VcsStore.enter(other.path)
    assert %{base: nil, target: :working_copy, mode: :since_branching} = settled().comparison
    ScratchRepo.cleanup(other)
  end

  defp received(messages) do
    receive do
      message -> received([message | messages])
    after
      0 -> Enum.reverse(messages)
    end
  end
end
