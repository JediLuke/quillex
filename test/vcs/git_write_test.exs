defmodule Quillex.VCS.GitWriteTest do
  @moduledoc "Staging, discarding and committing, against scratch repositories only."
  use ExUnit.Case, async: true

  alias Quillex.Diff
  alias Quillex.Diff.{Hunk, Options}
  alias Quillex.Files.TextFile
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS
  alias Quillex.VCS.{Change, Error, Git, Part}
  alias Quillex.VCS.Git.Exec

  setup do
    scratch = ScratchRepo.create!()
    on_exit(fn -> ScratchRepo.cleanup(scratch) end)
    {:ok, repo} = VCS.detect(scratch.path)
    Exec.assert_writable!(repo.root)
    {:ok, scratch: scratch, repo: repo}
  end

  defp put(scratch, path, content), do: ScratchRepo.write(scratch, path, content)
  defp file(scratch, path), do: File.read!(ScratchRepo.path(scratch, path))
  defp status(scratch), do: ScratchRepo.git!(scratch, ["status", "--porcelain=v1", "-uall"])

  defp unstaged(repo) do
    {:ok, changes} = Git.changes(repo, :index, :working_copy, include_untracked: true)
    Map.new(changes, &{&1.path, &1})
  end

  defp staged(repo) do
    {:ok, changes} = Git.changes(repo, {:rev, "HEAD"}, :index, [])
    Map.new(changes, &{&1.path, &1})
  end

  # What the editor has: the two sides as they are shown, and the hunks.
  defp part(repo, scratch, area, path, pick) do
    change = Map.fetch!(if(area == :staged, do: staged(repo), else: unstaged(repo)), path)

    {old, new} =
      case area do
        :staged ->
          {read(repo, {:rev, "HEAD"}, change.old_path || path), read(repo, :index, path)}

        :unstaged ->
          disk =
            case File.read(ScratchRepo.path(scratch, path)) do
              {:ok, content} -> content
              {:error, :enoent} -> nil
            end

          {read(repo, :index, path), disk}
      end

    {left, right} = {shown(old), shown(new)}
    {:ok, aligned} = Diff.compute(left || [""], right || [""], %Options{intraline: false})
    %Part{change: change, left: left, right: right, hunks: pick.(aligned.hunks)}
  end

  defp read(repo, side, path) do
    case Git.read_file(repo, side, path) do
      {:ok, content} -> content
      {:error, :absent} -> nil
    end
  end

  defp shown(nil), do: nil
  defp shown(content), do: content |> TextFile.split() |> elem(0)

  defp nth(n), do: &[Enum.at(&1, n)]
  defp only(old, new), do: fn _hunks -> [sub(old, new)] end

  defp sub({old_start, old_count}, {new_start, new_count}),
    do: %Hunk{
      old_start: old_start,
      old_count: old_count,
      new_start: new_start,
      new_count: new_count
    }

  describe "whole files" do
    setup %{scratch: scratch} do
      ScratchRepo.commit_files(
        scratch,
        %{
          "edited" => "1\n",
          "gone" => "x\n",
          "old name" => "a\nb\nc\nd\n",
          "bin" => <<0, 1>>,
          "run" => "#!\n"
        },
        "base"
      )

      put(scratch, "edited", "2\n")
      put(scratch, "bin", <<0, 2>>)
      put(scratch, "new file.txt", "n\n")
      put(scratch, "new name", "a\nb\nc\nd\n")
      File.rm!(ScratchRepo.path(scratch, "gone"))
      File.rm!(ScratchRepo.path(scratch, "old name"))
      File.chmod!(ScratchRepo.path(scratch, "run"), 0o755)
      :ok
    end

    test "every kind is staged, and unstaged again", %{scratch: scratch, repo: repo} do
      before = status(scratch)
      assert :ok = Git.stage(repo, {:files, Map.values(unstaged(repo))})
      assert unstaged(repo) == %{}

      assert %{
               "edited" => %{status: :modified},
               "gone" => %{status: :deleted},
               "new file.txt" => %{status: :added},
               "new name" => %{status: :renamed, old_path: "old name"},
               "bin" => %{binary?: true},
               "run" => %{old_mode: 0o100644, new_mode: 0o100755}
             } = staged(repo)

      assert :ok = Git.unstage(repo, {:files, Map.values(staged(repo))})
      assert staged(repo) == %{}
      assert status(scratch) == before
    end

    test "one, and no other", %{repo: repo} do
      assert :ok = Git.stage(repo, {:files, [unstaged(repo)["edited"]]})
      assert Map.keys(staged(repo)) == ["edited"]
      refute Map.has_key?(unstaged(repo), "edited")
    end

    test "a staged file edited again is in both lists", %{scratch: scratch, repo: repo} do
      Git.stage(repo, {:files, [unstaged(repo)["edited"]]})
      put(scratch, "edited", "3\n")
      assert %{"edited" => %{status: :modified}} = staged(repo)
      assert %{"edited" => %{status: :modified}} = unstaged(repo)
      assert ScratchRepo.staged(scratch, "edited") == "2\n"
    end

    test "names git would read as something else", %{scratch: scratch, repo: repo} do
      for name <- [":(top)x", "*", "a\"b\\c", "new\nline", <<"lat", 0xE9>>, "-x"],
          do: put(scratch, name, "it\n")

      changes = unstaged(repo)
      assert :ok = Git.stage(repo, {:files, [changes["*"], changes["new\nline"]]})
      assert Enum.sort(Map.keys(staged(repo))) == ["*", "new\nline"]
      assert :ok = Git.stage(repo, {:files, Map.values(unstaged(repo))})
      assert unstaged(repo) == %{}
    end
  end

  test "a conflicted file is not staged while the markers are in it", c do
    ScratchRepo.commit_files(c.scratch, %{"a" => "1\n"}, "base")
    ScratchRepo.branch(c.scratch, "other")
    ScratchRepo.commit_files(c.scratch, %{"a" => "2\n"}, "other")
    ScratchRepo.checkout(c.scratch, "main")
    ScratchRepo.commit_files(c.scratch, %{"a" => "3\n"}, "main")
    {_, 1} = ScratchRepo.git(c.scratch, ["merge", "other"])

    assert %{status: :unmerged} = change = unstaged(c.repo)["a"]
    assert {:error, %Error{message: message}} = Git.stage(c.repo, {:files, [change]})
    assert message =~ "conflict"
    put(c.scratch, "a", "4\n")
    assert :ok = Git.stage(c.repo, {:files, [change]})
    assert ScratchRepo.staged(c.scratch, "a") == "4\n"
  end

  test "a repository inside this one is refused", c do
    ScratchRepo.commit_files(c.scratch, %{"a" => "1\n"}, "base")
    ScratchRepo.git!(c.scratch, ["init", "--quiet", "inner"])
    ScratchRepo.git!(c.scratch, ["-C", "inner", "commit", "-q", "--allow-empty", "-m", "x"])
    change = unstaged(c.repo)["inner/"]

    for act <- [&Git.stage/2, &Git.discard/2] do
      assert {:error, %Error{message: message}} = act.(c.repo, {:files, [change]})
      assert message =~ "repository of its own"
    end

    assert File.dir?(ScratchRepo.path(c.scratch, "inner/.git"))
  end

  describe "part of a file" do
    test "adjacent changes, one at a time, there and back", c do
      ScratchRepo.commit_files(c.scratch, %{"a b.txt" => "1\n2\n3\n4\n5\n"}, "base")
      put(c.scratch, "a b.txt", "1\nII\n3\nIV\n5\n")

      assert :ok =
               Git.stage(c.repo, {:part, part(c.repo, c.scratch, :unstaged, "a b.txt", nth(1))})

      assert ScratchRepo.staged(c.scratch, "a b.txt") == "1\n2\n3\nIV\n5\n"

      assert :ok =
               Git.stage(c.repo, {:part, part(c.repo, c.scratch, :unstaged, "a b.txt", nth(0))})

      assert unstaged(c.repo) == %{}

      assert :ok =
               Git.unstage(c.repo, {:part, part(c.repo, c.scratch, :staged, "a b.txt", nth(1))})

      assert ScratchRepo.staged(c.scratch, "a b.txt") == "1\nII\n3\n4\n5\n"
      assert file(c.scratch, "a b.txt") == "1\nII\n3\nIV\n5\n"
    end

    test "half of a replaced block", c do
      ScratchRepo.commit_files(c.scratch, %{"f" => "1\na\nb\nc\n9\n"}, "base")
      put(c.scratch, "f", "1\nA\nB\nC\n9\n")
      part = part(c.repo, c.scratch, :unstaged, "f", only({3, 1}, {3, 1}))
      assert :ok = Git.stage(c.repo, {:part, part})
      assert ScratchRepo.staged(c.scratch, "f") == "1\na\nB\nc\n9\n"
    end

    test "every row of the end-of-file table reaches the index as it should", c do
      for {{old, new, pick, expected}, n} <-
            Enum.with_index([
              {"a\nb", "a\nb\nc\n", only({2, 0}, {3, 1}), "a\nb\nc\n"},
              {"a\nb", "a\nb\nc\n", only({2, 1}, {2, 1}), "a\nb\n"},
              {"x\ny", "x\nY\nz", only({2, 0}, {2, 1}), "x\ny\nY\n"},
              {"x\ny", "x\nY\nz", only({2, 0}, {3, 1}), "x\ny\nz"},
              {"x\ny", "x\nY\nz", only({2, 1}, {1, 0}), "x\n"},
              {"x\ny", "x\nY\nz", & &1, "x\nY\nz"},
              {"a\nb\nc", "a\nB\nc", & &1, "a\nB\nc"},
              {"a\nb\n", "a\nb\nc", & &1, "a\nb\nc"},
              {"a\nb\n", "a\nb", & &1, "a\nb"},
              {"p\nq\nr", "P\nq\nr\ns", nth(0), "P\nq\nr"}
            ]) do
        name = "eof#{n}"
        ScratchRepo.commit_files(c.scratch, %{name => old}, name)
        put(c.scratch, name, new)
        assert :ok = Git.stage(c.repo, {:part, part(c.repo, c.scratch, :unstaged, name, pick)})
        assert {n, ScratchRepo.staged(c.scratch, name)} == {n, expected}
        # And all of it back out.
        assert :ok = Git.unstage(c.repo, {:part, part(c.repo, c.scratch, :staged, name, & &1)})
        assert {n, ScratchRepo.staged(c.scratch, name)} == {n, old}
      end
    end

    test "CRLF lines stay CRLF", c do
      ScratchRepo.commit_files(c.scratch, %{"w" => "a\r\nb\r\nc\r\n"}, "base")
      put(c.scratch, "w", "A\r\nb\r\nC\r\n")
      assert :ok = Git.stage(c.repo, {:part, part(c.repo, c.scratch, :unstaged, "w", nth(0))})
      assert ScratchRepo.staged(c.scratch, "w") == "A\r\nb\r\nc\r\n"

      assert {:ok, _} =
               Git.discard(c.repo, {:part, part(c.repo, c.scratch, :unstaged, "w", & &1)})

      assert file(c.scratch, "w") == "A\r\nb\r\nc\r\n"
    end

    test "with core.autocrlf the index has LF and the file CRLF", c do
      ScratchRepo.commit_files(c.scratch, %{"w" => "a\nb\nc\n"}, "base")
      ScratchRepo.git!(c.scratch, ["config", "core.autocrlf", "true"])
      put(c.scratch, "w", "A\r\nb\r\nC\r\n")
      assert :ok = Git.stage(c.repo, {:part, part(c.repo, c.scratch, :unstaged, "w", nth(0))})
      assert ScratchRepo.staged(c.scratch, "w") == "A\nb\nc\n"

      assert {:ok, _} =
               Git.discard(c.repo, {:part, part(c.repo, c.scratch, :unstaged, "w", & &1)})

      assert file(c.scratch, "w") == "A\r\nb\r\nc\r\n"
    end

    test "a new file and a deleted one", c do
      ScratchRepo.commit_files(c.scratch, %{"gone" => "1\n2\n3\n"}, "base")
      File.rm!(ScratchRepo.path(c.scratch, "gone"))
      put(c.scratch, "new one", "a\nb\nc\n")

      part = part(c.repo, c.scratch, :unstaged, "new one", only({0, 0}, {2, 1}))
      assert :ok = Git.stage(c.repo, {:part, part})
      assert ScratchRepo.staged(c.scratch, "new one") == "b\n"
      assert staged(c.repo)["new one"].status == :added

      part = part(c.repo, c.scratch, :unstaged, "gone", only({2, 1}, {0, 0}))
      assert :ok = Git.stage(c.repo, {:part, part})
      assert ScratchRepo.staged(c.scratch, "gone") == "1\n3\n"

      # All that is left of it goes with its last lines.
      part = part(c.repo, c.scratch, :unstaged, "gone", only({1, 2}, {0, 0}))
      assert :ok = Git.stage(c.repo, {:part, part})
      assert staged(c.repo)["gone"].status == :deleted

      # Some of a staged deletion is taken back.
      part = part(c.repo, c.scratch, :staged, "gone", only({2, 2}, {0, 0}))
      assert :ok = Git.unstage(c.repo, {:part, part})
      assert ScratchRepo.staged(c.scratch, "gone") == "2\n3\n"
    end

    test "a rename and a change of mode stay as they are", c do
      body = Enum.map_join(1..20, &"line #{&1}\n")
      ScratchRepo.commit_files(c.scratch, %{"old name" => body}, "base")
      ScratchRepo.git!(c.scratch, ["mv", "old name", "new name"])
      edited = body |> String.replace("line 3\n", "LINE 3\n") |> String.replace("line 18\n", "")
      put(c.scratch, "new name", edited)
      File.chmod!(ScratchRepo.path(c.scratch, "new name"), 0o755)

      assert :ok =
               Git.stage(c.repo, {:part, part(c.repo, c.scratch, :unstaged, "new name", nth(0))})

      assert %{status: :renamed, new_mode: 0o100644, old_path: "old name"} =
               staged(c.repo)["new name"]

      assert :ok =
               Git.unstage(c.repo, {:part, part(c.repo, c.scratch, :staged, "new name", nth(0))})

      assert %{status: :renamed, similarity: 100} = staged(c.repo)["new name"]
    end

    test "what is no longer as it was shown is refused, and nothing is written", c do
      ScratchRepo.commit_files(c.scratch, %{"f" => "1\n2\n"}, "base")
      put(c.scratch, "f", "1\nTWO\n")
      part = part(c.repo, c.scratch, :unstaged, "f", & &1)
      put(c.scratch, "f", "0\n1\nTWO\n")

      assert {:error, %Error{kind: :stale_patch}} = Git.stage(c.repo, {:part, part})
      assert {:error, %Error{kind: :stale_patch}} = Git.discard(c.repo, {:part, part})
      assert ScratchRepo.staged(c.scratch, "f") == "1\n2\n"
      assert file(c.scratch, "f") == "0\n1\nTWO\n"

      put(c.scratch, "f", "1\nTWO\n")
      ScratchRepo.git!(c.scratch, ["add", "f"])
      assert {:error, %Error{kind: :stale_patch}} = Git.stage(c.repo, {:part, part})
    end

    test "a binary file and one a filter rewrites are for whole files only", c do
      ScratchRepo.commit_files(c.scratch, %{"b" => <<0, "\n">>, "f" => "abc\n"}, "base")
      put(c.scratch, "b", <<0, "\n1\n">>)
      part = part(c.repo, c.scratch, :unstaged, "b", & &1)
      assert {:error, %Error{message: message}} = Git.stage(c.repo, {:part, part})
      assert message =~ "binary"

      put(c.scratch, ".gitattributes", "f filter=up\n")
      ScratchRepo.git!(c.scratch, ["config", "filter.up.clean", "tr a-z A-Z"])
      put(c.scratch, "f", "abc\ndef\n")
      part = part(c.repo, c.scratch, :unstaged, "f", & &1)
      assert {:error, %Error{message: message}} = Git.stage(c.repo, {:part, part})
      assert message =~ "filter"
    end
  end

  describe "the index lock" do
    setup c do
      ScratchRepo.commit_files(c.scratch, %{"f" => "1\n"}, "base")
      put(c.scratch, "f", "2\n")
      lock = ScratchRepo.path(c.scratch, ".git/index.lock")
      File.write!(lock, "")
      {:ok, lock: lock}
    end

    test "held for good is said, and it is never removed", c do
      changes = [unstaged(c.repo)["f"]]
      assert {:error, %Error{kind: :locked}} = Git.stage(c.repo, {:files, changes})
      part = part(c.repo, c.scratch, :unstaged, "f", & &1)
      assert {:error, %Error{kind: :locked}} = Git.stage(c.repo, {:part, part})
      assert {:error, %Error{kind: :locked}} = Git.discard(c.repo, {:files, changes})
      assert file(c.scratch, "f") == "2\n"
      assert File.exists?(c.lock)
    end

    test "let go of in time is waited for", c do
      change = unstaged(c.repo)["f"]
      Task.start(fn -> Process.sleep(120) && File.rm!(c.lock) end)
      assert :ok = Git.stage(c.repo, {:files, [change]})
      assert ScratchRepo.staged(c.scratch, "f") == "2\n"
    end
  end

  describe "discard" do
    setup c do
      ScratchRepo.commit_files(c.scratch, %{"f" => "1\n2\n3\n", "gone" => "g\n"}, "base")
      put(c.scratch, "f", "1\nTWO\n3\nfour\n")
      put(c.scratch, "new", "only copy\n")
      File.rm!(ScratchRepo.path(c.scratch, "gone"))
      :ok
    end

    test "whole files, saved first and put back", c do
      changes = Map.values(unstaged(c.repo))
      assert {:ok, discards} = Git.discard(c.repo, {:files, changes})
      assert status(c.scratch) == ""
      refute File.exists?(ScratchRepo.path(c.scratch, "new"))

      # What was lost is in the repository under a name, so gc keeps it.
      names =
        ScratchRepo.git!(c.scratch, [
          "for-each-ref",
          "--format=%(refname)",
          "refs/quillex/discards"
        ])

      assert names |> String.split("\n", trim: true) |> length() == 2
      saved = Enum.find(discards, &(&1.path == "new"))
      assert ScratchRepo.git!(c.scratch, ["cat-file", "blob", saved.ref]) == "only copy\n"
      assert file(c.scratch, ".git/quillex/discards.log") =~ saved.ref

      assert :ok = Git.undo_discard(c.repo, discards)
      assert file(c.scratch, "f") == "1\nTWO\n3\nfour\n"
      assert file(c.scratch, "new") == "only copy\n"
      refute File.exists?(ScratchRepo.path(c.scratch, "gone"))
    end

    test "what is staged stays staged", c do
      ScratchRepo.git!(c.scratch, ["add", "f"])
      put(c.scratch, "f", "more\n")
      assert {:ok, _} = Git.discard(c.repo, {:files, [unstaged(c.repo)["f"]]})
      assert file(c.scratch, "f") == "1\nTWO\n3\nfour\n"
    end

    test "one change, and some lines of one", c do
      part = part(c.repo, c.scratch, :unstaged, "f", nth(0))
      assert {:ok, [discard]} = Git.discard(c.repo, {:part, part})
      assert file(c.scratch, "f") == "1\n2\n3\nfour\n"
      assert Git.saved(c.repo, discard) == {:ok, "1\nTWO\n3\nfour\n"}

      part = part(c.repo, c.scratch, :unstaged, "f", & &1)
      assert {:ok, [second]} = Git.discard(c.repo, {:part, part})
      assert file(c.scratch, "f") == "1\n2\n3\n"
      assert :ok = Git.undo_discard(c.repo, [second])
      assert :ok = Git.undo_discard(c.repo, [discard])
      assert file(c.scratch, "f") == "1\nTWO\n3\nfour\n"
    end

    test "is not undone over work done since", c do
      {:ok, discards} =
        Git.discard(c.repo, {:files, [unstaged(c.repo)["f"], unstaged(c.repo)["new"]]})

      put(c.scratch, "new", "another\n")
      assert {:error, %Error{message: message}} = Git.undo_discard(c.repo, discards)
      assert message =~ "new"
      # All or nothing.
      assert file(c.scratch, "f") == "1\n2\n3\n"
      assert file(c.scratch, "new") == "another\n"
    end

    test "a symbolic link is refused", c do
      File.ln_s!("f", ScratchRepo.path(c.scratch, "link"))

      assert {:error, %Error{message: message}} =
               Git.discard(c.repo, {:files, [unstaged(c.repo)["link"]]})

      assert message =~ "symbolic link"
      assert {:ok, _} = File.read_link(ScratchRepo.path(c.scratch, "link"))
    end
  end

  describe "commit" do
    setup c do
      first = ScratchRepo.commit_files(c.scratch, %{"f" => "1\n"}, "base")
      put(c.scratch, "f", "2\n")
      {:ok, first: first}
    end

    defp stage_all(c), do: :ok = Git.stage(c.repo, {:files, Map.values(unstaged(c.repo))})
    defp log(c, format), do: ScratchRepo.git!(c.scratch, ["log", "-1", "--format=" <> format])

    test "what is staged, with the message as it was written", c do
      stage_all(c)
      message = "Subject: 'quotes' $HOME\n\n# not a comment\n- é\n"
      assert {:ok, revision} = Git.commit(c.repo, message, [])
      assert revision.id == ScratchRepo.head(c.scratch)
      assert log(c, "%B") == message <> "\n"
      assert log(c, "%an <%ae>") == "Scratch Author <author@example.invalid>\n"
      assert staged(c.repo) == %{}
    end

    test "nothing staged and an empty message are refused", c do
      assert {:error, %Error{message: message}} = Git.commit(c.repo, "words", [])
      assert message =~ "Nothing is staged"
      stage_all(c)
      assert {:error, %Error{message: message}} = Git.commit(c.repo, " \n\t\n", [])
      assert message =~ "message"
      assert ScratchRepo.head(c.scratch) == c.first
    end

    test "a hook that says no is heard", c do
      stage_all(c)

      ScratchRepo.hook(
        c.scratch,
        "pre-commit",
        "echo 'checking'\necho 'line 3: too long' >&2\nexit 1\n"
      )

      assert {:error, %Error{kind: :commit_failed} = error} = Git.commit(c.repo, "words", [])
      assert error.detail =~ "line 3: too long"
      assert error.detail =~ "checking"
      assert ScratchRepo.head(c.scratch) == c.first
      assert Map.has_key?(staged(c.repo), "f")
    end

    test "only a commit runs hooks", c do
      ScratchRepo.hook(
        c.scratch,
        "post-index-change",
        "touch \"$(git rev-parse --show-toplevel)/../#{Path.basename(c.scratch.path)}/.git/ran\"\n"
      )

      stage_all(c)
      refute File.exists?(ScratchRepo.path(c.scratch, ".git/ran"))
    end

    test "amend takes the place of the last one", c do
      assert Git.last_message(c.repo) == {:ok, "base\n"}
      stage_all(c)
      assert {:ok, revision} = Git.commit(c.repo, "better", amend: true)
      assert revision.id != c.first
      assert ScratchRepo.git!(c.scratch, ["rev-list", "--count", "HEAD"]) == "1\n"
      # The message alone can be amended.
      assert {:ok, _} = Git.commit(c.repo, "better still", amend: true)
      assert log(c, "%s") == "better still\n"
    end

    test "nobody to commit as is said before anything runs", c do
      stage_all(c)
      ScratchRepo.git!(c.scratch, ["config", "user.name", ""])
      assert {:error, %Error{kind: :no_identity}} = Git.commit(c.repo, "words", [])
      assert ScratchRepo.head(c.scratch) == c.first
    end
  end

  test "the index can be read, a file it lacks is absent", c do
    ScratchRepo.commit_files(c.scratch, %{"a b" => "1\n"}, "base")
    assert Git.read_file(c.repo, :index, "a b") == {:ok, "1\n"}
    assert Git.file_size(c.repo, :index, "a b") == {:ok, 2}
    assert Git.read_file(c.repo, :index, "none") == {:error, :absent}
    assert Git.file_size(c.repo, :index, "none") == {:error, :absent}
    assert MapSet.member?(Git.capabilities(c.repo), :staging)
    assert %Change{} = %Change{path: "x", status: :modified}
  end
end
