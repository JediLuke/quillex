defmodule Quillex.VCS.GitBlameTest do
  use ExUnit.Case, async: true

  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS
  alias Quillex.VCS.{Blame, Error}

  setup do
    scratch = ScratchRepo.create!()
    on_exit(fn -> ScratchRepo.cleanup(scratch) end)

    one =
      ScratchRepo.commit_files(scratch, %{"a.txt" => "one\ntwo\nthree\n"}, "First\n\nBody of it.")

    two =
      ScratchRepo.commit_files(
        scratch,
        %{"a.txt" => "one\nTWO\nthree\nfour"},
        "Second\n\nCo-authored-by: Some Agent <agent@example.com>"
      )

    {:ok, repo} = VCS.detect(scratch.path)
    {:ok, scratch: scratch, repo: repo, one: one, two: two}
  end

  defp blame(repo, revision, path, opts \\ []), do: repo.impl.blame(repo, revision, path, opts)

  defp who(%Blame{} = blame), do: Enum.map(blame.lines, & &1.commit)

  test "says who last changed each line, and what they said", c do
    assert MapSet.member?(c.repo.impl.capabilities(c.repo), :blame)
    assert {:ok, blame} = blame(c.repo, c.two, "a.txt")
    assert who(blame) == [c.one, c.two, c.one, c.two]
    assert blame.text == ["one", "TWO", "three", "four"]
    assert Enum.map(blame.lines, &{&1.path, &1.line}) == for(n <- 1..4, do: {"a.txt", n})

    assert %{short: short, author: "Scratch Author", subject: "Second", message: message} =
             blame.commits[c.two]

    assert String.starts_with?(c.two, short)
    assert message =~ "Co-authored-by: Some Agent"
    assert %DateTime{} = blame.commits[c.two].authored_at
    assert map_size(blame.commits) == 2
    # As it was before.
    assert {:ok, before} = blame(c.repo, c.one, "a.txt")
    assert who(before) == [c.one, c.one, c.one]
  end

  test "a line keeps the name and place it had where it was written", c do
    odd = "with \"quotes\"\tand tab é.txt"
    ScratchRepo.rename(c.scratch, "a.txt", odd)
    ScratchRepo.commit(c.scratch, "Renamed")
    ScratchRepo.write(c.scratch, odd, "zero\none\nTWO\nthree\nfour")
    ScratchRepo.add_all(c.scratch)
    head = ScratchRepo.commit(c.scratch, "Pushed down")
    ScratchRepo.rename(c.scratch, odd, "b.txt")
    later = ScratchRepo.commit(c.scratch, "Renamed again")

    assert {:ok, blame} = blame(c.repo, later, "b.txt")

    assert Enum.map(blame.lines, &{&1.commit, &1.path, &1.line}) == [
             {head, odd, 1},
             {c.one, "a.txt", 1},
             {c.two, "a.txt", 2},
             {c.one, "a.txt", 3},
             {c.two, "a.txt", 4}
           ]
  end

  test "spaces can be ignored, and moved lines followed", c do
    ScratchRepo.commit_files(c.scratch, %{"a.txt" => "  one\nTWO\nthree\nfour"}, "Indented")
    {:ok, plain} = blame(c.repo, "HEAD", "a.txt")
    refute hd(who(plain)) == c.one
    {:ok, ignored} = blame(c.repo, "HEAD", "a.txt", ignore_whitespace: true)
    assert hd(who(ignored)) == c.one

    long = for n <- 1..6, do: "a long enough line that is number #{n} of six\n"
    files = %{"from.txt" => ["stays\n", long], "to.txt" => "heading\n"}
    moved = ScratchRepo.commit_files(c.scratch, files, "Written")
    files = %{"from.txt" => "stays\n", "to.txt" => ["heading\n", long]}
    ScratchRepo.commit_files(c.scratch, files, "Moved")
    {:ok, plain} = blame(c.repo, "HEAD", "to.txt")
    assert Enum.count(who(plain), &(&1 == moved)) == 1
    {:ok, followed} = blame(c.repo, "HEAD", "to.txt", follow_moves: true)
    assert Enum.count(who(followed), &(&1 == moved)) == 7
    assert Enum.at(followed.lines, 3).path == "from.txt"
  end

  test "the commits a repository says to look past are looked past", c do
    tidy = ScratchRepo.commit_files(c.scratch, %{"a.txt" => "One\nTWO\nthree\nfour"}, "Tidied")
    {:ok, before} = blame(c.repo, tidy, "a.txt")
    assert hd(who(before)) == tidy
    ScratchRepo.write(c.scratch, ".git-blame-ignore-revs", "# formatting\n#{tidy}\n")
    {:ok, past} = blame(c.repo, tidy, "a.txt")
    assert hd(who(past)) == c.one

    # One that git cannot read is said, in its words.
    ScratchRepo.write(c.scratch, ".git-blame-ignore-revs", "nonsense\n")
    assert {:error, %Error{message: message}} = blame(c.repo, tidy, "a.txt")
    assert message =~ "nonsense"
  end

  test "a file that is not there is absent, and an empty one has no lines", c do
    assert {:error, :absent} = blame(c.repo, c.two, "none.txt")
    empty = ScratchRepo.commit_files(c.scratch, %{"empty" => ""}, "Empty")
    assert {:ok, %Blame{lines: [], text: []}} = blame(c.repo, empty, "empty")
  end

  test "endings are no part of a line", c do
    ScratchRepo.commit_files(c.scratch, %{"crlf.txt" => "a\r\nb\r\n"}, "Windows")
    assert {:ok, %Blame{text: ["a", "b"]}} = blame(c.repo, "HEAD", "crlf.txt")
  end

  test "of thousands of commits each is read", c do
    # One commit a line, made at once: a history is only text to fast-import.
    lines = 1_200

    stream =
      for n <- 1..lines do
        text = Enum.map(1..n, &"line #{&1}\n")
        message = "Line #{n}"

        [
          "commit refs/heads/long\n",
          "committer Scratch Author <s@example.com> #{1_700_000_000 + n} +0000\n",
          "data #{byte_size(message)}\n#{message}\n",
          "M 100644 inline long.txt\ndata #{IO.iodata_length(text)}\n",
          text,
          "\n"
        ]
      end

    ScratchRepo.write(c.scratch, "stream", stream)
    script = "exec git fast-import --quiet < stream"
    assert {_, 0} = System.cmd("sh", ["-c", script], cd: c.scratch.path, stderr_to_stdout: true)
    assert {:ok, blame} = blame(c.repo, "refs/heads/long", "long.txt")
    assert length(Enum.uniq(who(blame))) == lines
    last = List.last(blame.lines)
    assert blame.commits[last.commit].subject == "Line #{lines}"
  end
end
