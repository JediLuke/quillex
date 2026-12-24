defmodule Quillex.VCS.GitBisectTest do
  @moduledoc """
  Finding the commit that broke something, in a copy of the repository beside it.
  Against scratch repositories only, each with a fault planted in it.
  """
  use ExUnit.Case, async: true

  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS
  alias Quillex.VCS.{Bisect, Error, Git}
  alias Quillex.VCS.Git.Exec

  setup do
    scratch = ScratchRepo.create!()
    on_exit(fn -> ScratchRepo.cleanup(scratch) end)
    {:ok, scratch: scratch}
  end

  # c1 to c`count`, the fault planted in c`broken`. Returns their ids, by name.
  defp history(scratch, count, broken) do
    for i <- 1..count, into: %{} do
      says = if i >= broken, do: "wrong", else: "right"
      files = %{"answer.txt" => says, "n.txt" => "#{i}\n"}
      {"c#{i}", ScratchRepo.commit_files(scratch, files, "c#{i}")}
    end
  end

  defp repo(scratch) do
    {:ok, repo} = VCS.detect(scratch.path)
    Exec.assert_writable!(repo.root)
    repo
  end

  defp start!(repo, bad, good) do
    {:ok, range} = Git.bisect_range(repo, bad, good)
    {:ok, bisect} = Git.bisect_start(repo, range)
    bisect
  end

  defp states(bisect), do: Map.new(bisect.commits, &{&1.revision.subject, &1.state})

  defp subject(bisect, id),
    do: Enum.find(bisect.commits, &(&1.revision.id == id)).revision.subject

  defp broken?(bisect), do: File.read!(Path.join(bisect.folder, "answer.txt")) == "wrong"

  # Answers as the text in the copy says, until there is an answer; `skip` are the
  # subjects that cannot be judged.
  defp finish(repo, bisect, skip \\ [], asked \\ 0)

  defp finish(_repo, %{result: result} = bisect, _skip, asked) when result != nil,
    do: {bisect, asked}

  defp finish(repo, bisect, skip, asked) do
    answer =
      cond do
        subject(bisect, bisect.current) in skip -> :skip
        broken?(bisect) -> :bad
        true -> :good
      end

    {:ok, bisect} = Git.bisect_mark(repo, bisect.current, answer)
    finish(repo, bisect, skip, asked + 1)
  end

  # What must be the same whatever a bisect does: the user's own files and refs.
  defp trace(scratch) do
    for args <- [
          ["status", "--porcelain=v2", "--branch"],
          ["for-each-ref"],
          ["worktree", "list", "--porcelain"],
          ["stash", "list"]
        ],
        do: ScratchRepo.git!(scratch, args)
  end

  test "a line of commits: the fault is found, and nothing is left of the search", c do
    ids = history(c.scratch, 16, 11)
    # Unsaved work of the user's, which must not move.
    ScratchRepo.write(c.scratch, "n.txt", "being edited\n")
    ScratchRepo.write(c.scratch, "mine.txt", "not tracked\n")
    before = trace(c.scratch)
    repo = repo(c.scratch)
    assert Git.bisect(repo) == {:ok, nil}

    bisect = start!(repo, "HEAD", ids["c1"])
    assert %Bisect{where: :copy, result: nil} = bisect
    assert bisect.bad.id == ids["c16"]
    assert bisect.good.id == ids["c1"]
    assert Enum.map(bisect.commits, & &1.revision.subject) == for(i <- 16..2//-1, do: "c#{i}")
    assert states(bisect)["c16"] == :bad
    assert bisect.answers == []
    assert Bisect.suspects(bisect) == 15
    assert Bisect.steps_left(bisect) == 4

    # Somewhere else, and there it is the commit in question.
    assert Path.dirname(bisect.folder) == Application.fetch_env!(:quillex, :bisect_folder)
    n = String.trim(File.read!(Path.join(bisect.folder, "n.txt")))
    assert subject(bisect, bisect.current) == "c#{n}"
    assert File.read!(ScratchRepo.path(c.scratch, "n.txt")) == "being edited\n"
    assert ScratchRepo.git!(c.scratch, ["for-each-ref", "refs/bisect"]) == ""

    {bisect, asked} = finish(repo, bisect)
    assert bisect.result == {:found, ids["c11"]}
    assert asked <= 4
    assert bisect.current == nil
    assert states(bisect)["c11"] == :culprit
    assert states(bisect)["c10"] == :good
    assert states(bisect)["c2"] == :before
    assert states(bisect)["c15"] in [:after, :bad]
    # The copy has it, to look at.
    assert File.read!(Path.join(bisect.folder, "n.txt")) == "11\n"

    {:ok, log} = Git.bisect_stop(repo)
    assert Git.bisect(repo) == {:ok, nil}
    refute File.exists?(bisect.folder)
    assert trace(c.scratch) == before

    refute File.exists?(
             ScratchRepo.path(c.scratch, ".git/worktrees/#{Path.basename(bisect.folder)}")
           )

    # What is kept of it does the same again.
    assert File.read!(log) =~ "# first bad commit: [#{ids["c11"]}] c11"
    ScratchRepo.git!(c.scratch, ["checkout", "--quiet", "--", "n.txt"])
    ScratchRepo.git!(c.scratch, ["bisect", "replay", log])
    assert ScratchRepo.git!(c.scratch, ["bisect", "log"]) =~ "# first bad commit: [#{ids["c11"]}]"
  end

  test "a merge: a fault from the other side of it is found there", c do
    history(c.scratch, 4, 99)
    good = ScratchRepo.head(c.scratch)
    ScratchRepo.branch(c.scratch, "side")
    ScratchRepo.commit_files(c.scratch, %{"side.txt" => "1"}, "s1")
    s2 = ScratchRepo.commit_files(c.scratch, %{"answer.txt" => "wrong"}, "s2")
    ScratchRepo.commit_files(c.scratch, %{"side.txt" => "3"}, "s3")
    ScratchRepo.checkout(c.scratch, "main")
    for i <- 5..9, do: ScratchRepo.commit_files(c.scratch, %{"n.txt" => "#{i}\n"}, "c#{i}")
    ScratchRepo.git!(c.scratch, ["merge", "--quiet", "--no-ff", "-m", "merged", "side"])
    ScratchRepo.commit_files(c.scratch, %{"n.txt" => "10\n"}, "c10")

    repo = repo(c.scratch)
    bisect = start!(repo, "main", good)
    assert length(bisect.commits) == 10
    {bisect, _asked} = finish(repo, bisect)
    assert bisect.result == {:found, s2}
  end

  test "a commit that cannot be judged is skipped, and said to be", c do
    ids = history(c.scratch, 16, 11)
    repo = repo(c.scratch)
    bisect = start!(repo, "HEAD", ids["c1"])
    first = subject(bisect, bisect.current)
    {bisect, _asked} = finish(repo, bisect, [first])
    assert bisect.result == {:found, ids["c11"]}
    assert states(bisect)[first] == :skipped
    assert {:skip, ids[first]} in bisect.answers
  end

  test "with nothing but skipped commits left it says which it can be", c do
    ids = history(c.scratch, 16, 11)
    repo = repo(c.scratch)
    {bisect, _asked} = finish(repo, start!(repo, "HEAD", ids["c1"]), ["c10", "c11"])
    assert {:one_of, possible} = bisect.result
    assert Enum.sort(possible) == Enum.sort([ids["c10"], ids["c11"], ids["c12"]])
    assert bisect.current == nil
    # Taking back an answer goes on from there.
    {:ok, bisect} = Git.bisect_undo(repo)
    assert bisect.result == nil
    assert bisect.current != nil
  end

  test "one commit between them is the one", c do
    ids = history(c.scratch, 3, 3)
    repo = repo(c.scratch)
    assert start!(repo, "HEAD", "HEAD~1").result == {:found, ids["c3"]}
    assert {:error, %Error{kind: :refused, message: message}} = Git.bisect_undo(repo)
    assert message =~ "no answer to take back"
  end

  test "an answer can be taken back, more than once", c do
    ids = history(c.scratch, 16, 11)
    repo = repo(c.scratch)
    one = start!(repo, "HEAD", ids["c1"])
    {:ok, two} = Git.bisect_mark(repo, one.current, :bad)
    {:ok, three} = Git.bisect_mark(repo, two.current, :skip)
    assert three.answers == [{:bad, one.current}, {:skip, two.current}]
    assert Git.bisect_undo(repo) == {:ok, two}
    assert Git.bisect_undo(repo) == {:ok, one}
    n = String.trim(File.read!(Path.join(one.folder, "n.txt")))
    assert subject(one, one.current) == "c#{n}"
  end

  test "an answer about another commit than the one in question is refused", c do
    ids = history(c.scratch, 16, 11)
    repo = repo(c.scratch)
    one = start!(repo, "HEAD", ids["c1"])
    {:ok, two} = Git.bisect_mark(repo, one.current, :good)
    assert {:error, %Error{kind: :refused}} = Git.bisect_mark(repo, one.current, :good)
    assert Git.bisect(repo) == {:ok, two}
  end

  test "what a test changed in the copy is not in the way of the next step", c do
    ids = history(c.scratch, 16, 11)
    ScratchRepo.write(c.scratch, ".gitignore", "build/\n")
    ScratchRepo.commit(c.scratch, "ignore")
    repo = repo(c.scratch)
    bisect = start!(repo, "HEAD", ids["c1"])
    File.write!(Path.join(bisect.folder, "n.txt"), "changed by a test\n")
    File.write!(Path.join(bisect.folder, "test.sh"), "exit 0\n")
    File.mkdir_p!(Path.join(bisect.folder, "build"))
    File.write!(Path.join(bisect.folder, "build/kept"), "")
    {:ok, bisect} = Git.bisect_mark(repo, bisect.current, :bad)
    n = String.trim(File.read!(Path.join(bisect.folder, "n.txt")))
    assert subject(bisect, bisect.current) == "c#{n}"
    # What is not tracked is the user's, or what was built: it stays.
    assert File.exists?(Path.join(bisect.folder, "test.sh"))
    assert File.exists?(Path.join(bisect.folder, "build/kept"))
  end

  describe "what cannot be searched is refused, in words" do
    setup c do
      ids = history(c.scratch, 6, 4)
      ScratchRepo.checkout(c.scratch, ids["c3"])
      ScratchRepo.branch(c.scratch, "other")
      other = ScratchRepo.commit_files(c.scratch, %{"o.txt" => "o"}, "elsewhere")
      {:ok, ids: ids, other: other, repo: repo(c.scratch)}
    end

    defp refused(repo, bad, good) do
      assert {:error, %Error{kind: kind, message: message}} = Git.bisect_range(repo, bad, good)
      assert kind in [:refused, :bad_revision]
      message
    end

    test "a good commit the bad one was not made from", c do
      assert refused(c.repo, "main", "other") =~ "is not one that main was made from"
    end

    test "the two the wrong way round", c do
      assert refused(c.repo, c.ids["c2"], "main") =~ "the other way round"
    end

    test "the same commit twice, and a name that is none", c do
      assert refused(c.repo, "main", c.ids["c6"]) =~ "the same commit"
      assert refused(c.repo, "main", "nowhere") =~ "nowhere"
      assert Git.bisect(c.repo) == {:ok, nil}
      assert File.ls(ScratchRepo.path(c.scratch, ".git/worktrees")) == {:error, :enoent}
    end

    test "a second one while there is one", c do
      start!(c.repo, "main", c.ids["c1"])
      assert refused(c.repo, "main", c.ids["c1"]) =~ "already"
    end
  end

  test "one begun in a terminal, in the user's own folder, is seen and not touched", c do
    ids = history(c.scratch, 16, 11)
    ScratchRepo.git!(c.scratch, ["bisect", "start", "HEAD", ids["c1"]])
    first = ScratchRepo.head(c.scratch)
    ScratchRepo.git!(c.scratch, ["bisect", "good"])
    repo = repo(c.scratch)
    before = {trace(c.scratch), ScratchRepo.git!(c.scratch, ["bisect", "log"])}

    {:ok, bisect} = Git.bisect(repo)
    assert bisect.where == :checkout
    assert bisect.folder == c.scratch.path
    assert bisect.current == ScratchRepo.head(c.scratch)
    assert bisect.answers == [{:good, first}]

    for act <- [
          fn -> Git.bisect_mark(repo, bisect.current, :good) end,
          fn -> Git.bisect_undo(repo) end,
          fn -> Git.bisect_stop(repo) end,
          fn -> Git.bisect_range(repo, "main", ids["c1"]) end
        ] do
      assert {:error, %Error{kind: :refused, message: message}} = act.()
      assert message =~ "terminal"
    end

    assert {trace(c.scratch), ScratchRepo.git!(c.scratch, ["bisect", "log"])} == before
  end

  test "one begun there with other words, and no answers yet", c do
    history(c.scratch, 4, 3)
    ScratchRepo.git!(c.scratch, ["bisect", "start", "--term-new=fast", "--term-old=slow"])
    repo = repo(c.scratch)
    assert {:ok, %{bad: nil, good: nil, commits: [], current: nil}} = Git.bisect(repo)
    ScratchRepo.git!(c.scratch, ["bisect", "fast", "HEAD"])
    ScratchRepo.git!(c.scratch, ["bisect", "slow", "HEAD~3"])
    {:ok, bisect} = Git.bisect(repo)
    assert length(bisect.commits) == 3
    assert states(bisect)["c4"] == :bad
  end

  test "a copy that somebody deleted is made again", c do
    ids = history(c.scratch, 8, 5)
    repo = repo(c.scratch)
    bisect = start!(repo, "HEAD", ids["c1"])
    File.rm_rf!(bisect.folder)
    assert Git.bisect(repo) == {:ok, nil}
    assert start!(repo, "HEAD", ids["c1"]) == bisect
    # And one that was there before the search had begun.
    ScratchRepo.git!(c.scratch, ["worktree", "remove", "--force", bisect.folder])
    File.mkdir_p!(bisect.folder)
    File.write!(Path.join(bisect.folder, "left"), "over")
    assert start!(repo, "HEAD", ids["c1"]) == bisect
    refute File.exists?(Path.join(bisect.folder, "left"))
  end

  test "stopped between an answer and the next commit's files, it goes on", c do
    ids = history(c.scratch, 16, 11)
    repo = repo(c.scratch)
    bisect = start!(repo, "HEAD", ids["c1"])
    # As a crash leaves it: git has the answer, the files are the last commit's.
    {:ok, _} = Exec.run(bisect.folder, ["bisect", "bad", bisect.current], kind: :write)
    {:ok, now} = Git.bisect_resume(repo)
    n = String.trim(File.read!(Path.join(now.folder, "n.txt")))
    assert subject(now, now.current) == "c#{n}"
    refute now.current == bisect.current
  end
end
