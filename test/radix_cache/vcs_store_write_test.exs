defmodule Quillex.RadixCache.VcsStoreWriteTest do
  @moduledoc "The one writer there is: sections, the queue, trust, undo and commit."
  use ExUnit.Case, async: false

  alias Quillex.RadixCache.{DiffStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.{Error, Trust}
  alias Quillex.VCS.Git.Exec

  setup do
    config = ScratchRepo.folder!()
    before = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", config)

    scratch = ScratchRepo.create!()
    files = %{"a.txt" => "1\n2\n3\n4\n", "b.txt" => "b\n", "sub/c.txt" => "c\n"}
    ScratchRepo.commit_files(scratch, files, "base")
    ScratchRepo.write(scratch, "a.txt", "ONE\n2\n3\nFOUR\n")
    ScratchRepo.write(scratch, "b.txt", "bb\n")
    ScratchRepo.write(scratch, "new.txt", "new\n")

    on_exit(fn ->
      VcsStore.leave()
      VcsStore.set_view(:checklist?, false)
      VcsStore.show(:uncommitted)
      VcsStore.await_idle()

      if before,
        do: System.put_env("XDG_CONFIG_HOME", before),
        else: System.delete_env("XDG_CONFIG_HOME")

      ScratchRepo.cleanup(scratch)
      ScratchRepo.cleanup(config)
    end)

    Trust.trust(scratch.path)
    VcsStore.enter(scratch.path)
    view = settled()
    Exec.assert_writable!(view.repo.root)
    {:ok, scratch: scratch}
  end

  defp settled do
    :ok = VcsStore.await_idle()
    published()
    # The editor chooses the file it shows when it hears of a new list; not after
    # a test has chosen another.
    if scene = Process.whereis(Quillex.RootScene), do: :sys.get_state(scene)
    published()
  end

  # Subscribing waits for what the store has published to be passed on.
  defp published do
    VcsStore.sync()
    Scenic.PubSub.subscribe(Quillex.RadixCache.Sources.vcs())
    VcsStore.get_state()
  end

  defp listed(view), do: Enum.map(view.changes, &{&1.area, &1.path})

  defp change(view, area, path),
    do: Enum.find(view.changes, &({&1.area, &1.path} == {area, path}))

  test "against HEAD there are two lists, and otherwise one", %{scratch: scratch} do
    view = settled()
    assert view.staging != nil
    assert listed(view) == [{:unstaged, "a.txt"}, {:unstaged, "b.txt"}, {:unstaged, "new.txt"}]

    VcsStore.stage({:files, [change(view, :unstaged, "a.txt")]})
    view = settled()
    assert listed(view) == [{:staged, "a.txt"}, {:unstaged, "b.txt"}, {:unstaged, "new.txt"}]
    assert view.outcome.ok?
    assert view.outcome.message == "Staged a.txt"
    assert view.touched == MapSet.new()

    # Edited again: in both.
    ScratchRepo.write(scratch, "a.txt", "ONE\n2\n3\nfour\n")
    VcsStore.refresh()
    assert {:staged, "a.txt"} in listed(settled())
    assert {:unstaged, "a.txt"} in listed(settled())
    # It is one file for all that.
    assert settled().totals.files == 3

    VcsStore.set_base("main")
    view = settled()
    assert view.staging == nil
    assert Enum.uniq(Enum.map(view.changes, & &1.area)) == [nil]
  end

  test "writes asked for together are made one after the other", %{scratch: scratch} do
    view = settled()

    for change <- view.changes, do: VcsStore.stage({:files, [change]})
    view = settled()
    assert Enum.map(view.changes, & &1.area) |> Enum.uniq() == [:staged]
    VcsStore.unstage({:files, view.changes})
    view = settled()
    assert Enum.map(view.changes, & &1.area) |> Enum.uniq() == [:unstaged]
    assert ScratchRepo.git!(scratch, ["fsck", "--no-dangling"]) == ""
  end

  test "a write goes on when the mode is left", %{scratch: scratch} do
    VcsStore.stage({:files, [change(settled(), :unstaged, "a.txt")]})
    VcsStore.leave()
    settled()
    assert ScratchRepo.staged(scratch, "a.txt") == "ONE\n2\n3\nFOUR\n"
  end

  test "`git add` in a terminal is seen", %{scratch: scratch} do
    ScratchRepo.git!(scratch, ["add", "b.txt"])
    send(VcsStore, {:poll, :sys.get_state(VcsStore).poll})
    assert {:staged, "b.txt"} in listed(settled())
  end

  test "nothing is written to a repository until that is allowed, once", %{scratch: scratch} do
    File.rm!(Trust.file())
    change = change(settled(), :unstaged, "a.txt")
    VcsStore.stage({:files, [change]})
    view = settled()
    assert view.asking == :stage
    assert ScratchRepo.staged(scratch, "a.txt") == "1\n2\n3\n4\n"

    VcsStore.answer_trust(false)
    view = settled()
    assert view.asking == nil
    assert ScratchRepo.staged(scratch, "a.txt") == "1\n2\n3\n4\n"

    VcsStore.stage({:files, [change]})
    VcsStore.answer_trust(true)
    settled()
    assert ScratchRepo.staged(scratch, "a.txt") == "ONE\n2\n3\nFOUR\n"
    assert Trust.trusted?(scratch.path)

    VcsStore.stage({:files, [change(settled(), :unstaged, "b.txt")]})
    assert settled().asking == nil
  end

  test "a discard can be undone, and nothing else is offered after", %{scratch: scratch} do
    view = settled()

    VcsStore.discard(
      {:files, [change(view, :unstaged, "a.txt"), change(view, :unstaged, "new.txt")]}
    )

    view = settled()
    assert view.undo == %{label: "2 files"}
    assert view.outcome.message == "Discarded 2 files"
    assert listed(view) == [{:unstaged, "b.txt"}]

    VcsStore.undo_discard()
    view = settled()
    assert view.undo == nil
    assert length(view.changes) == 3
    assert File.read!(ScratchRepo.path(scratch, "new.txt")) == "new\n"

    # As by a second click on what was still there to be clicked.
    VcsStore.undo_discard()
    assert %{ok?: false, message: "There is no discard to undo"} = settled().outcome
  end

  test "an undo that is refused is still offered", %{scratch: scratch} do
    VcsStore.discard({:files, [change(settled(), :unstaged, "b.txt")]})
    settled()
    ScratchRepo.write(scratch, "b.txt", "other\n")
    VcsStore.undo_discard()
    view = settled()
    refute view.outcome.ok?
    assert view.outcome.message =~ "changed since"
    assert view.undo == %{label: "b.txt"}
  end

  test "an open document follows its file, and one that is not saved is refused", c do
    {:ok, ref} = Quillex.Buffer.open(%{filepath: ScratchRepo.path(c.scratch, "b.txt")})
    on_exit(fn -> Quillex.Buffer.BufferManager.close_tab(ref) end)
    VcsStore.discard({:files, [change(settled(), :unstaged, "b.txt")]})
    settled()
    assert {:ok, %{lines: ["b", ""], ref: %{dirty?: false}}} = Quillex.Buffer.fetch(ref)

    VcsStore.undo_discard()
    settled()
    assert {:ok, %{lines: ["bb", ""]}} = Quillex.Buffer.fetch(ref)

    {:ok, _} =
      Quillex.Buffer.BufferManager.call_buffer(ref, {:action, {:insert, "x", :at_cursor}})

    for act <- [&VcsStore.stage/1, &VcsStore.discard/1] do
      act.({:files, [change(settled(), :unstaged, "b.txt")]})
      view = settled()
      refute view.outcome.ok?
      assert view.outcome.message =~ "Save b.txt before"
    end

    assert ScratchRepo.staged(c.scratch, "b.txt") == "b\n"
    assert File.read!(ScratchRepo.path(c.scratch, "b.txt")) == "bb\n"
  end

  describe "commit" do
    setup do
      VcsStore.stage({:files, [change(settled(), :unstaged, "a.txt")]})
      settled()
      :ok
    end

    test "empties the staged list, and the draft", %{scratch: scratch} do
      VcsStore.put_draft("Words\n\nmore")
      assert VcsStore.draft() == "Words\n\nmore"
      VcsStore.commit("Words\n\nmore")
      view = settled()
      assert view.outcome.ok?
      assert view.outcome.message =~ ~r/\ACommitted [0-9a-f]+ Words\z/
      assert view.outcome.action == :commit
      assert listed(view) == [{:unstaged, "b.txt"}, {:unstaged, "new.txt"}]
      assert VcsStore.draft() == ""

      assert ScratchRepo.git!(scratch, ["show", "--name-only", "--format=%B"]) =~
               "Words\n\nmore\n"
    end

    test "refused by a hook, everything is as it was, with what it said", %{scratch: scratch} do
      ScratchRepo.hook(scratch, "pre-commit", "echo no trailing dots; exit 1\n")
      VcsStore.put_draft("Words.")
      VcsStore.commit("Words.")
      view = settled()
      refute view.outcome.ok?
      assert view.outcome.detail =~ "no trailing dots"
      assert VcsStore.draft() == "Words."
      assert {:staged, "a.txt"} in listed(view)
    end

    test "to amend, the last message is read first", %{scratch: scratch} do
      VcsStore.set_amend(true)
      view = settled()
      assert %{message: "base", short: short} = view.amend
      assert String.starts_with?(ScratchRepo.head(scratch), short)
      VcsStore.commit("base, better")
      view = settled()
      assert view.amend == nil
      assert ScratchRepo.git!(scratch, ["rev-list", "--count", "HEAD"]) == "1\n"
      assert view.outcome.message =~ "was #{short}"

      VcsStore.set_amend(true)
      VcsStore.set_amend(false)
      assert settled().amend == nil
    end
  end

  describe "the two sides of a file" do
    # The two sides once they are `target`'s, with this many changes.
    defp shown(target, changes, tries \\ 300) do
      settled()
      DiffStore.await_idle()

      case DiffStore.get_state() do
        %{state: :ready, target: ^target, change_count: ^changes} = view ->
          view

        view when tries == 0 ->
          flunk("not #{inspect(target)} with #{changes} changes: #{inspect(view)}")

        _not_yet ->
          Process.sleep(10)
          shown(target, changes, tries - 1)
      end
    end

    test "one is all that was done, staged or not, the other what will be committed", %{
      scratch: scratch
    } do
      ScratchRepo.git!(scratch, ["add", "a.txt"])
      ScratchRepo.write(scratch, "a.txt", "ONE\n2\n3\nFOUR\nfive\n")
      VcsStore.refresh()
      settled()
      {:ok, ref} = Quillex.Buffer.open(%{filepath: ScratchRepo.path(scratch, "a.txt")})
      on_exit(fn -> Quillex.Buffer.BufferManager.close_tab(ref) end)

      VcsStore.select("a.txt", :unstaged)
      view = shown(:working_copy, 3)
      assert view.area == :unstaged
      assert view.areas == [:staged, :staged, :unstaged]
      assert view.left.label =~ "HEAD"
      assert view.right.editable?

      # Each step is between the two texts it is made of.
      assert {:ok, part, 1} = DiffStore.part({:line, :right, 5}, :stage)
      assert %{change: %{path: "a.txt", area: :unstaged}, left: index} = part
      assert index == ["ONE", "2", "3", "FOUR", ""]
      assert {:ok, part, 2} = DiffStore.part({:line, :right, 1}, :unstage)
      assert %{change: %{area: :staged}, left: ["1" | _], right: ^index} = part
      assert DiffStore.part({:line, :right, 1}, :stage) == {:only, :staged}
      assert DiffStore.part({:line, :right, 5}, :unstage) == {:only, :unstaged}
      assert DiffStore.part({:line, :right, 2}, :stage) == :no_change

      %{marks: marks} = DiffStore.overview()
      assert Enum.map(marks, & &1.kind) == [:staged, :staged, :added]
      assert Enum.map(marks, & &1.actions) == [[:unstage], [:unstage], [:stage, :discard]]
      assert {:ok, _, 2} = DiffStore.part(hd(marks).key, :unstage)

      VcsStore.select("a.txt", :staged)
      view = shown(:index, 2)
      assert view.area == :staged
      assert view.left.label =~ "HEAD"
      refute view.right.editable?

      # Two changes, and lines picked across both of them.
      assert {:ok, %{hunks: [_]} = part, 2} = DiffStore.part({:line, :right, 1}, :unstage)
      assert {:ok, %{hunks: [_, _]}, 4} = DiffStore.part({:lines, :right, 1, 4}, :unstage)
      assert DiffStore.part({:line, :right, 2}, :unstage) == :no_change

      VcsStore.unstage({:part, part})
      shown(:index, 1)
      assert ScratchRepo.staged(scratch, "a.txt") == "1\n2\n3\nFOUR\n"
    end

    test "of a file that is gone it is known too which of the two is on show", c do
      ScratchRepo.delete(c.scratch, "b.txt")
      VcsStore.refresh()
      settled()
      VcsStore.select("b.txt", :unstaged)
      gone(:unstaged, :working_copy)

      VcsStore.stage({:files, [change(settled(), :unstaged, "b.txt")]})
      settled()
      VcsStore.select("b.txt", :staged)
      gone(:staged, :index)
    end

    defp gone(area, target, tries \\ 300) do
      settled()

      case DiffStore.get_state() do
        %{path: "b.txt", state: {:unshowable, :absent}, area: ^area, target: ^target} ->
          :ok

        view when tries == 0 ->
          flunk("not #{inspect({area, target})}: #{inspect(view)}")

        _not_yet ->
          Process.sleep(10)
          gone(area, target, tries - 1)
      end
    end

    test "after a commit, a staged file on show gives way to the file itself", c do
      {:ok, ref} = Quillex.Buffer.open(%{filepath: ScratchRepo.path(c.scratch, "a.txt")})
      on_exit(fn -> Quillex.Buffer.BufferManager.close_tab(ref) end)
      VcsStore.stage({:files, [change(settled(), :unstaged, "a.txt")]})
      assert {:staged, "a.txt"} in listed(settled())
      VcsStore.select("a.txt", :staged)
      shown(:index, 2)
      VcsStore.commit("done")
      assert shown(:working_copy, 0).path == "a.txt"
    end
  end

  test "an error of git's is an outcome, not a crash", %{scratch: scratch} do
    File.write!(ScratchRepo.path(scratch, ".git/index.lock"), "")
    VcsStore.stage({:files, [change(settled(), :unstaged, "a.txt")]})
    view = settled()
    assert %{ok?: false, kind: :locked, message: message} = view.outcome
    assert message == "Another git command is running in this repository. Try again."
    assert %Error{} = %Error{kind: :locked, message: ""}
  end

  describe "review ticks" do
    setup do
      VcsStore.set_view(:checklist?, true)
      settled()
      :ok
    end

    test "with the checklist off none is read, and they are there when it is on again", c do
      VcsStore.review(change(settled(), :unstaged, "a.txt"), true)
      assert map_size(settled().reviews) == 1
      VcsStore.set_view(:checklist?, false)
      assert settled().reviews == %{}
      ScratchRepo.write(c.scratch, "a.txt", "another\n")
      VcsStore.refresh()
      assert settled().review_news == nil
      VcsStore.set_view(:checklist?, true)
      assert settled().reviews == %{{:unstaged, "a.txt"} => :changed}
    end

    test "one made while the list is on its way is in it", c do
      change = change(settled(), :unstaged, "a.txt")
      VcsStore.refresh()
      VcsStore.review(change, true)
      assert settled().reviews == %{{:unstaged, "a.txt"} => :reviewed}

      ScratchRepo.write(c.scratch, "a.txt", "another\n")
      VcsStore.refresh()
      view = settled()
      assert view.reviews == %{{:unstaged, "a.txt"} => :changed}
      assert %{ok?: true, message: "a.txt changed since you reviewed it"} = view.review_news
      # Said once.
      VcsStore.refresh()
      assert settled().review_news == view.review_news
    end

    test "what the editor does not show yet is not ticked", c do
      {:ok, ref} = Quillex.Buffer.open(%{filepath: ScratchRepo.path(c.scratch, "a.txt")})
      on_exit(fn -> Quillex.Buffer.BufferManager.close_tab(ref) end)
      change = change(settled(), :unstaged, "a.txt")
      ScratchRepo.write(c.scratch, "a.txt", "written just now\n")
      VcsStore.review(change, true)
      view = settled()
      assert view.reviews == %{}
      assert view.review_news.message == "a.txt has just changed; look at it again"
      VcsStore.review(change, true)
      assert settled().reviews == %{{:unstaged, "a.txt"} => :reviewed}
    end

    test "a file of ticks that cannot be read is an error that names it", c do
      change = change(settled(), :unstaged, "a.txt")
      VcsStore.review(change, true)
      settled()
      file = Quillex.VCS.Reviews.file(VcsStore.get_state().repo.root)
      File.write!(file, "Reviewed in x\nnonsense\n")
      VcsStore.refresh()
      assert {:error, %Error{detail: detail}} = settled().load
      assert detail =~ file
      File.rm!(file)
      VcsStore.refresh()
      assert length(settled().changes) == 3
      assert ScratchRepo.path(c.scratch, "a.txt") |> File.exists?()
    end
  end
end
