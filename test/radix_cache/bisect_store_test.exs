defmodule Quillex.RadixCache.BisectStoreTest do
  @moduledoc "The search for a bad commit, as the panel follows it; and a command that answers."
  use ExUnit.Case, async: false

  alias Quillex.Buffer
  alias Quillex.Buffer.BufferManager
  alias Quillex.RadixCache.{BisectStore, Sources, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.{Bisect, Trust}
  alias Quillex.VCS.Git.Exec

  setup do
    config = ScratchRepo.folder!()
    before = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", config)
    scratch = ScratchRepo.create!()

    # Broken in c11.
    ids =
      for i <- 1..16, into: %{} do
        says = if i >= 11, do: "wrong", else: "right"
        files = %{"answer.txt" => says, "n.txt" => "#{i}\n"}
        {"c#{i}", ScratchRepo.commit_files(scratch, files, "c#{i}")}
      end

    ScratchRepo.write(scratch, "n.txt", "being edited\n")

    on_exit(fn ->
      VcsStore.leave()
      settled()
      VcsStore.set_base(nil)
      VcsStore.show(:uncommitted)
      VcsStore.await_idle()

      for ref <- Buffer.list(), ref.name == "bisect output", do: BufferManager.close_tab(ref)

      if before,
        do: System.put_env("XDG_CONFIG_HOME", before),
        else: System.delete_env("XDG_CONFIG_HOME")

      ScratchRepo.cleanup(scratch)
      ScratchRepo.cleanup(config)
    end)

    Trust.trust(scratch.path)
    VcsStore.enter(scratch.path)
    VcsStore.set_base("HEAD")
    settled()
    Exec.assert_writable!(VcsStore.get_state().repo.root)
    {:ok, scratch: scratch, ids: ids}
  end

  # The one follows the other, and is followed by it.
  defp settled do
    for _ <- 1..2 do
      :ok = VcsStore.await_idle(20_000)
      VcsStore.sync()
      Scenic.PubSub.subscribe(Sources.vcs())
      :ok = BisectStore.await_idle(20_000)
    end

    BisectStore.get_state()
  end

  defp begin!(ids) do
    BisectStore.start("HEAD", ids["c1"])
    settled()
  end

  defp subject(%{session: %{current: id} = session}),
    do: Bisect.commit(session, id).revision.subject

  defp until(condition, tries \\ 500) do
    cond do
      condition.() -> :ok
      tries == 0 -> flunk("it did not come about: #{inspect(BisectStore.get_state())}")
      true -> Process.sleep(10) && until(condition, tries - 1)
    end
  end

  defp output do
    ref = Enum.find(Buffer.list(), &(&1.name == "bisect output"))
    {:ok, %{lines: lines}} = Buffer.fetch(ref)
    Enum.join(lines, "\n")
  end

  test "there is none, then there is, and the commit in question is what is compared", c do
    assert %{phase: :none, session: nil, doing: nil} = settled()
    view = begin!(c.ids)
    assert %{phase: :going, panel?: true, refused: nil} = view
    n = subject(view)
    now = VcsStore.get_state()
    short = Bisect.commit(view.session, view.session.current).revision.short
    assert %{base: base, target: ^short, mode: :direct} = now.comparison
    assert base == short <> "^"
    assert now.selected == "n.txt"
    assert now.comparison.right.subject == n

    # And afterwards what the user had, in the same place.
    BisectStore.stop()
    view = settled()
    assert %{phase: :none, session: nil} = view
    assert view.news.ok?
    assert view.news.message =~ "ended"
    assert %{base: "HEAD", target: :working_copy} = VcsStore.get_state().comparison
  end

  test "answered to the end, one taken back on the way", c do
    view = begin!(c.ids)
    first = view.session.current
    BisectStore.mark(:good)
    second = settled().session.current
    refute second == first
    BisectStore.undo()
    assert settled().session.current == first

    answer = fn answer, view ->
      if view.session.result do
        view
      else
        "c" <> n = subject(view)
        BisectStore.mark(if String.to_integer(n) >= 11, do: :bad, else: :good)
        answer.(answer, settled())
      end
    end

    view = answer.(answer, BisectStore.get_state())
    assert view.session.result == {:found, c.ids["c11"]}
    assert VcsStore.get_state().comparison.right.id == c.ids["c11"]
    assert VcsStore.get_state().selected == "answer.txt"
  end

  test "what cannot be searched changes nothing, and is said", c do
    BisectStore.start(c.ids["c1"], "HEAD")
    view = settled()
    assert view.phase == :none
    assert view.refused =~ "the other way round"
    BisectStore.stop_choosing()
    assert settled().refused == nil
  end

  test "a repository that may not be written to is asked about first", c do
    File.rm!(Trust.file())
    view = begin!(c.ids)
    assert view.asking?
    assert view.phase == :none
    BisectStore.answer_trust(false)
    assert %{asking?: false, phase: :none} = settled()
    begin!(c.ids)
    BisectStore.answer_trust(true)
    assert %{asking?: false, phase: :going} = settled()
  end

  test "left and entered again it is offered, not gone on with", c do
    view = begin!(c.ids)
    BisectStore.mark(:good)
    session = settled().session
    VcsStore.leave()
    assert %{phase: :none, session: nil} = settled()
    # It is not remembered: whoever starts next reads it.
    pid = Process.whereis(BisectStore)
    ref = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, _, _, _}
    until(fn -> Process.whereis(BisectStore) not in [nil, pid] end)

    VcsStore.enter(c.scratch.path)
    assert %{phase: :offered, session: ^session, panel?: true} = settled()
    assert VcsStore.get_state().comparison.target == :working_copy
    # No answer before it is taken up.
    BisectStore.mark(:good)
    assert settled().session == session

    BisectStore.resume()
    assert %{phase: :going, session: ^session} = settled()
    assert VcsStore.get_state().comparison.right.id == session.current
    refute session.current == view.session.current
  end

  test "one of a terminal's is watched as it goes", c do
    ScratchRepo.git!(c.scratch, ["checkout", "--quiet", "--", "n.txt"])
    ScratchRepo.git!(c.scratch, ["bisect", "start", "HEAD", c.ids["c1"]])
    VcsStore.refresh()
    assert %{phase: :watching, session: %{answers: []}} = settled()
    ScratchRepo.git!(c.scratch, ["bisect", "good"])
    VcsStore.refresh()
    assert %{phase: :watching, session: %{answers: [_]}} = settled()
    BisectStore.mark(:good)
    BisectStore.stop()
    assert %{phase: :watching, session: %{answers: [_]}} = settled()
    ScratchRepo.git!(c.scratch, ["bisect", "reset"])
    VcsStore.refresh()
    assert %{phase: :none, session: nil} = settled()
  end

  describe "a command that answers" do
    test "finds it by itself, and what it printed is there to read", c do
      begin!(c.ids)
      BisectStore.run("cat answer.txt; echo; grep -q right answer.txt", "")
      view = settled()
      assert view.session.result == {:found, c.ids["c11"]}
      assert %{state: :done} = view.run
      assert output() =~ "wrong"
      assert output() =~ "right"
      assert output() =~ "c11"
      assert VcsStore.get_state().comparison.right.id == c.ids["c11"]
    end

    test "125 is no answer, and neither is a commit that cannot be prepared", c do
      first = subject(begin!(c.ids))
      n = String.trim_leading(first, "c")
      BisectStore.run("grep -qx #{n} n.txt && exit 125; grep -q right answer.txt", "")
      view = settled()
      assert view.session.result == {:found, c.ids["c11"]}
      assert {:skip, c.ids[first]} in view.session.answers

      BisectStore.stop()
      settled()
      begin!(c.ids)
      BisectStore.run("grep -q right answer.txt", "! grep -qx #{n} n.txt")
      view = settled()
      assert view.session.result == {:found, c.ids["c11"]}
      assert {:skip, c.ids[first]} in view.session.answers
    end

    test "one that cannot be run says nothing of the commit", c do
      session = begin!(c.ids).session
      BisectStore.run("no-such-program --at-all", "")
      view = settled()
      assert view.session == session
      assert %{state: {:failed, message}} = view.run
      assert message =~ "could not be run"
      BisectStore.run("kill -9 $$", "")
      assert %{session: ^session, run: %{state: {:failed, message}}} = settled()
      assert message =~ "137"
    end

    test "is given the user's own folder, and its output while it runs; and is cancelled", c do
      session = begin!(c.ids).session
      BisectStore.run(~s(echo "from $QUILLEX_PROJECT in $PWD"; echo $$ > pid; sleep 600), "")
      file = Path.join(session.folder, "pid")
      until(fn -> File.exists?(file) and File.read!(file) != "" end)
      pid = String.trim(File.read!(file))
      until(fn -> output() =~ "from #{c.scratch.path} in #{session.folder}" end)
      assert %{run: %{state: :running}} = BisectStore.get_state()
      # Nothing else meanwhile.
      BisectStore.mark(:good)
      BisectStore.undo()
      BisectStore.cancel_run()
      assert %{run: %{state: :cancelled}, session: ^session, doing: nil} = settled()
      assert {_, 1} = System.cmd("kill", ["-0", pid], stderr_to_stdout: true)
    end

    test "is stopped with the bisect, and with the mode, which keeps the bisect", c do
      session = begin!(c.ids).session
      hang = "trap '' TERM; echo $$ > pid; sleep 600"
      file = Path.join(session.folder, "pid")
      BisectStore.run(hang, "")
      until(fn -> File.exists?(file) and File.read!(file) != "" end)
      pid = String.trim(File.read!(file))
      VcsStore.leave()
      settled()
      assert {_, 1} = System.cmd("kill", ["-0", pid], stderr_to_stdout: true)
      assert File.dir?(session.folder)

      VcsStore.enter(c.scratch.path)
      assert %{phase: :offered, session: ^session} = settled()
      BisectStore.resume()
      settled()
      File.rm!(file)
      BisectStore.run(hang, "")
      until(fn -> File.exists?(file) and File.read!(file) != "" end)
      pid = String.trim(File.read!(file))
      BisectStore.stop()
      assert %{phase: :none, session: nil} = settled()
      assert {_, 1} = System.cmd("kill", ["-0", pid], stderr_to_stdout: true)
      refute File.exists?(session.folder)
    end
  end
end
