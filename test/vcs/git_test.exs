defmodule Quillex.VCS.GitTest do
  use ExUnit.Case, async: true

  alias Quillex.Diff.Options
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS
  alias Quillex.VCS.{Change, Error, Git}

  setup do
    scratch = ScratchRepo.create!()
    on_exit(fn -> ScratchRepo.cleanup(scratch) end)
    {:ok, scratch: scratch}
  end

  defp repo(scratch) do
    {:ok, repo} = VCS.detect(scratch.path)
    repo
  end

  # The change list against `base`, by path.
  defp changes(scratch, base, to \\ :working_copy, opts \\ []) do
    {:ok, changes} = Git.changes(repo(scratch), {:rev, base}, to, opts)
    paths = Enum.map(changes, & &1.path)
    assert paths == Enum.uniq(paths), "a path is listed twice: #{inspect(paths)}"
    Map.new(changes, &{&1.path, &1})
  end

  describe "detect" do
    test "finds the root from a folder below it", %{scratch: scratch} do
      ScratchRepo.write(scratch, "deep/er/file", "x")

      assert {:ok, repo} = VCS.detect(ScratchRepo.path(scratch, "deep/er"))
      assert %VCS.Repo{system: :git, impl: Git} = repo
      assert repo.root == scratch.path
    end

    test "a folder outside any repository is :none" do
      folder = ScratchRepo.folder!()
      assert VCS.detect(folder) == :none
      ScratchRepo.cleanup(folder)
    end

    test "a folder that is not there is an error" do
      assert {:error, %Error{kind: :failed}} = VCS.detect("/no/such/folder")
    end
  end

  describe "status" do
    test "before the first commit there is a branch and no head", %{scratch: scratch} do
      assert {:ok, %VCS.Status{head: nil, branch: "main", in_progress: nil, shallow?: false}} =
               Git.status(repo(scratch))
    end

    test "names the branch and its commit", %{scratch: scratch} do
      id = ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "First: a subject")
      ScratchRepo.branch(scratch, "feature/one")

      assert {:ok, %{branch: "feature/one", head: head}} = Git.status(repo(scratch))
      assert head.id == id
      assert String.starts_with?(id, head.short)
      assert head.subject == "First: a subject"
      assert head.author == "Scratch Author"
      assert head.committed_at == ~U[2025-06-15 15:07:40Z]
    end

    test "a detached head has no branch name", %{scratch: scratch} do
      id = ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")
      ScratchRepo.checkout(scratch, id)

      assert {:ok, %{branch: nil, head: %{id: ^id}}} = Git.status(repo(scratch))
    end

    test "says what is in progress", %{scratch: scratch} do
      conflict(scratch)
      assert {:ok, %{in_progress: :merge}} = Git.status(repo(scratch))

      ScratchRepo.git!(scratch, ["merge", "--abort"])
      assert {:ok, %{in_progress: nil}} = Git.status(repo(scratch))

      {_output, 1} = ScratchRepo.git(scratch, ["rebase", "other"])
      assert {:ok, %{in_progress: :rebase}} = Git.status(repo(scratch))
    end
  end

  describe "refs" do
    test "branches, remote branches and tags, newest commit first", %{scratch: scratch} do
      old = ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "old")
      ScratchRepo.git!(scratch, ["tag", "light"])
      ScratchRepo.git!(scratch, ["update-ref", "refs/remotes/origin/main", old])

      ScratchRepo.git!(scratch, [
        "symbolic-ref",
        "refs/remotes/origin/HEAD",
        "refs/remotes/origin/main"
      ])

      ScratchRepo.branch(scratch, "work")
      new = ScratchRepo.commit_files(scratch, %{"a" => "2\n"}, "new")
      # Annotated: it must be listed under the commit it names, not its own id.
      ScratchRepo.git!(scratch, ["tag", "-a", "v1", "-m", "the tag's message"])
      ScratchRepo.git!(scratch, ["tag", "of-a-file", "HEAD:a"])

      assert {:ok, refs} = Git.refs(repo(scratch))

      assert Enum.map(refs, &{&1.name, &1.kind, &1.revision, &1.subject, &1.current?}) == [
               {"v1", :tag, new, "new", false},
               {"work", :branch, new, "new", true},
               {"light", :tag, old, "old", false},
               {"main", :branch, old, "old", false},
               {"origin/main", :remote, old, "old", false}
             ]
    end

    test "a name shared by a branch and a tag still says which it is", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")
      ScratchRepo.git!(scratch, ["tag", "main"])
      two = ScratchRepo.commit_files(scratch, %{"a" => "2\n"}, "two")

      {:ok, refs} = Git.refs(repo(scratch))
      branch = Enum.find(refs, &(&1.kind == :branch))
      assert {:ok, %{id: ^two}} = Git.resolve(repo(scratch), branch.name)
    end

    test "none before the first commit", %{scratch: scratch} do
      assert Git.refs(repo(scratch)) == {:ok, []}
    end
  end

  describe "default_base" do
    setup %{scratch: scratch} do
      {:ok, first: ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")}
    end

    test "on main with nothing else there is none, and HEAD is not guessed", %{scratch: scratch} do
      assert Git.default_base(repo(scratch)) == :none
    end

    test "main, from another branch or a detached head", %{scratch: scratch, first: first} do
      ScratchRepo.branch(scratch, "work")
      assert Git.default_base(repo(scratch)) == {:ok, "main"}
      ScratchRepo.checkout(scratch, first)
      assert Git.default_base(repo(scratch)) == {:ok, "main"}
    end

    test "the remote's default branch comes before main", %{scratch: scratch, first: first} do
      ScratchRepo.git!(scratch, ["update-ref", "refs/remotes/origin/trunk", first])

      ScratchRepo.git!(scratch, [
        "symbolic-ref",
        "refs/remotes/origin/HEAD",
        "refs/remotes/origin/trunk"
      ])

      ScratchRepo.branch(scratch, "work")
      assert Git.default_base(repo(scratch)) == {:ok, "origin/trunk"}

      # A default that is no longer there is passed over.
      ScratchRepo.git!(scratch, ["update-ref", "-d", "refs/remotes/origin/trunk"])
      assert Git.default_base(repo(scratch)) == {:ok, "main"}
    end

    test "master when there is no main, then the upstream", %{scratch: scratch, first: first} do
      ScratchRepo.git!(scratch, ["branch", "-m", "main", "master"])
      ScratchRepo.branch(scratch, "work")
      assert Git.default_base(repo(scratch)) == {:ok, "master"}

      ScratchRepo.git!(scratch, ["branch", "-D", "master"])
      assert Git.default_base(repo(scratch)) == :none

      ScratchRepo.git!(scratch, ["update-ref", "refs/remotes/origin/work", first])
      ScratchRepo.git!(scratch, ["config", "remote.origin.url", "/nowhere"])

      ScratchRepo.git!(scratch, [
        "config",
        "remote.origin.fetch",
        "+refs/heads/*:refs/remotes/origin/*"
      ])

      ScratchRepo.git!(scratch, ["branch", "--set-upstream-to=origin/work"])
      assert Git.default_base(repo(scratch)) == {:ok, "origin/work"}

      ScratchRepo.git!(scratch, ["update-ref", "-d", "refs/remotes/origin/work"])
      assert Git.default_base(repo(scratch)) == :none
    end
  end

  describe "resolve and fork_point" do
    test "a branch, an id and an expression", %{scratch: scratch} do
      one = ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")
      ScratchRepo.commit_files(scratch, %{"a" => "2\n"}, "two")

      for spec <- ["main~1", one, String.slice(one, 0, 8)],
          do: assert({:ok, %{id: ^one, subject: "one"}} = Git.resolve(repo(scratch), spec))
    end

    test "anything that is not one revision is a bad revision", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")

      for spec <- ["nope", "", "--help", "-x", "main..main", "HEAD:a", "main^{tree}", "HEAD~9"] do
        assert {:error, %Error{kind: :bad_revision} = error} = Git.resolve(repo(scratch), spec)
        assert error.message != ""
      end
    end

    test "fork_point is where a branch left another", %{scratch: scratch} do
      fork = ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "fork")
      ScratchRepo.branch(scratch, "work")
      ScratchRepo.commit_files(scratch, %{"b" => "1\n"}, "work")
      ScratchRepo.checkout(scratch, "main")
      ScratchRepo.commit_files(scratch, %{"c" => "1\n"}, "main moves")

      assert {:ok, %{id: ^fork}} = Git.fork_point(repo(scratch), "main", "work")

      assert {:error, %Error{kind: :bad_revision}} =
               Git.fork_point(repo(scratch), "main", "nope")
    end

    test "how far one is from the other, in commits and in files", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{"a" => "1\n", "b" => "1\n"}, "fork")
      ScratchRepo.branch(scratch, "work")
      ScratchRepo.commit_files(scratch, %{"a" => "2\n"}, "one")
      ScratchRepo.commit_files(scratch, %{"b" => "2\n", "c" => "\n"}, "two")
      ScratchRepo.write(scratch, "untracked", "x")
      ScratchRepo.write(scratch, "a", "3\n")
      repo = repo(scratch)

      assert Git.commits_since(repo, "main", "work") == {:ok, 2}
      assert Git.commits_since(repo, "work", "main") == {:ok, 0}
      assert {:error, %Error{}} = Git.commits_since(repo, "main", "nope")

      assert Git.count_files(repo, {:rev, "main"}, {:rev, "work"}) == {:ok, 3}
      assert Git.count_files(repo, {:rev, "work"}, :working_copy) == {:ok, 1}
    end

    test "fork_point is :none for histories that share nothing", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")
      ScratchRepo.git!(scratch, ["checkout", "--quiet", "--orphan", "island"])
      ScratchRepo.commit_files(scratch, %{"b" => "1\n"}, "elsewhere")

      assert Git.fork_point(repo(scratch), "main", "island") == :none
    end
  end

  describe "changes" do
    test "each kind of change is told apart", %{scratch: scratch} do
      body = Enum.map_join(1..20, "\n", &"line #{&1}")

      base =
        ScratchRepo.commit_files(
          scratch,
          %{
            "modified" => "a\nb\nc\n",
            "deleted" => "x\ny\n",
            "old_name" => body,
            "original" => body <> "\nmore\n",
            "linked" => "text\n",
            "mode" => "same\n",
            "binary" => <<0, 1, 2>>,
            "same" => "same\n"
          },
          "base"
        )

      ScratchRepo.write(scratch, "modified", "a\nB\nc\nd\n")
      ScratchRepo.delete(scratch, "deleted")
      ScratchRepo.rename(scratch, "old_name", "new_name")
      ScratchRepo.write(scratch, "original", body <> "\nmore\nand more\n")
      ScratchRepo.write(scratch, "copy", body <> "\nmore\n")
      ScratchRepo.delete(scratch, "linked")
      File.ln_s!("modified", ScratchRepo.path(scratch, "linked"))
      File.chmod!(ScratchRepo.path(scratch, "mode"), 0o755)
      ScratchRepo.write(scratch, "binary", <<0, 1, 3>>)
      ScratchRepo.write(scratch, "added", "1\n2\n3\n")
      ScratchRepo.add_all(scratch)
      ScratchRepo.write(scratch, "untracked", "new\n")

      changes =
        changes(scratch, base, :working_copy, copies: true, include_untracked: true)

      assert Map.new(changes, fn {path, c} -> {path, {c.status, c.added, c.removed}} end) == %{
               "modified" => {:modified, 2, 1},
               "deleted" => {:deleted, 0, 2},
               "new_name" => {:renamed, 0, 0},
               "original" => {:modified, 1, 0},
               "copy" => {:copied, 0, 0},
               "linked" => {:type_changed, 1, 1},
               "mode" => {:modified, 0, 0},
               "binary" => {:modified, nil, nil},
               "added" => {:added, 3, 0},
               "untracked" => {:untracked, nil, nil}
             }

      assert %{old_path: "old_name", similarity: 100} = changes["new_name"]
      assert %{old_path: "original", similarity: 100} = changes["copy"]
      assert %{old_mode: 0o100644, new_mode: 0o100755} = changes["mode"]
      assert Change.symlink?(changes["linked"])
      assert changes["binary"].binary?
      assert %{old_mode: nil, old_id: nil} = changes["added"]
      assert %{new_mode: nil, new_id: nil, old_id: <<_::binary-size(40)>>} = changes["deleted"]
    end

    test "with renames off, a rename is a deletion and an addition", %{scratch: scratch} do
      base = ScratchRepo.commit_files(scratch, %{"old" => "1\n2\n3\n"}, "base")
      ScratchRepo.rename(scratch, "old", "new")

      assert %{"old" => %{status: :deleted}, "new" => %{status: :added}} =
               changes(scratch, base, :working_copy, renames: false)
    end

    test "paths come back byte for byte", %{scratch: scratch} do
      awkward = ["sp ace", "new\nline", "-n", "tab\there", "quo\"te", "héllo", <<"lat", 0xE9>>]
      awkward = awkward ++ [":(top)x", "*"]

      ScratchRepo.commit_files(scratch, Map.new(awkward, &{&1, "1\n"}), "base")
      Enum.each(awkward, &ScratchRepo.write(scratch, &1, "1\n2\n"))
      ScratchRepo.write(scratch, <<"new ", 0xFF, "\n">>, "untracked")

      changes = changes(scratch, "HEAD", :working_copy, include_untracked: true)

      assert Enum.sort(Map.keys(changes)) == Enum.sort([<<"new ", 0xFF, "\n">> | awkward])
      for path <- awkward, do: assert(%{added: 1, removed: 0} = changes[path])

      for path <- awkward,
          do: assert(Git.read_file(repo(scratch), {:rev, "HEAD"}, path) == {:ok, "1\n"})
    end

    test "awkward names survive a rename too", %{scratch: scratch} do
      body = Enum.map_join(1..9, "\n", &"line #{&1}")
      ScratchRepo.commit_files(scratch, %{"-old\nname" => body}, "base")
      ScratchRepo.rename(scratch, "-old\nname", <<"new ", 0xE9>>)

      assert %{<<"new ", 0xE9>> => %{status: :renamed, old_path: "-old\nname", added: 0}} =
               changes(scratch, "HEAD")
    end

    test "untracked files are listed only when asked for, ignored ones never", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{".gitignore" => "*.log\n"}, "base")
      ScratchRepo.write(scratch, "dir/new.txt", "1\n")
      ScratchRepo.write(scratch, "dir/x.log", "1\n")

      assert changes(scratch, "HEAD") == %{}

      assert %{"dir/new.txt" => %{status: :untracked}} =
               untracked = changes(scratch, "HEAD", :working_copy, include_untracked: true)

      assert map_size(untracked) == 1
    end

    test "a file dropped from the index but kept on disk is one entry", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{"kept" => "1\n"}, "base")
      ScratchRepo.git!(scratch, ["rm", "--quiet", "--cached", "kept"])

      assert %{"kept" => %{status: :modified, added: nil}} =
               changes(scratch, "HEAD", :working_copy, include_untracked: true)
    end

    test "a conflicted file is unmerged, once", %{scratch: scratch} do
      conflict(scratch)

      assert %{"a" => %{status: :unmerged, added: added}} = changes(scratch, "HEAD")
      assert added > 0

      # Resolved on disk to exactly the base, but not yet marked as resolved.
      ScratchRepo.write(scratch, "a", "ours\n")
      assert %{"a" => %{status: :unmerged, added: 0, removed: 0}} = changes(scratch, "HEAD")
    end

    test "git's double listing of a conflicted file is folded into one" do
      zeros = String.duplicate("0", 40)
      raw = ":000000 000000 #{zeros} #{zeros} U\0f.ex\0:100644 100644 #{zeros} #{zeros} M\0f.ex\0"

      assert [%Change{path: "f.ex", status: :unmerged, added: 4, removed: 1}] =
               Git.parse_changes(raw <> "4\t1\tf.ex\0")
    end

    test "between two revisions, whatever is checked out", %{scratch: scratch} do
      one = ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")
      two = ScratchRepo.commit_files(scratch, %{"a" => "2\n", "b" => "1\n"}, "two")
      ScratchRepo.write(scratch, "c", "on disk\n")

      changes = changes(scratch, one, {:rev, two}, include_untracked: true)

      assert %{"a" => %{status: :modified}, "b" => %{status: :added}} = changes
      assert map_size(changes) == 2
      assert is_binary(changes["a"].new_id)
    end

    test "whitespace options change the counts and not the list", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{"a" => "x y\n", "crlf" => "1\n2\n"}, "base")
      ScratchRepo.write(scratch, "a", "x  y\n")
      ScratchRepo.write(scratch, "crlf", "1\r\n2\r\n")

      assert %{"a" => %{added: 1, removed: 1}, "crlf" => %{added: 0, removed: 0}} =
               changes(scratch, "HEAD")

      assert %{"a" => %{status: :modified, added: 0, removed: 0}} =
               changes(scratch, "HEAD", :working_copy, diff: %Options{whitespace: :amount})
    end

    test "a submodule's commit id is not counted as a line", %{scratch: scratch} do
      one = ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")
      ScratchRepo.git!(scratch, ["update-index", "--add", "--cacheinfo", "160000,#{one},sub"])
      ScratchRepo.git!(scratch, ["commit", "--quiet", "-m", "sub"])

      assert %{"sub" => %{added: nil, removed: nil} = change} =
               changes(scratch, one, {:rev, "HEAD"})

      assert Change.submodule?(change)
    end

    test "the user's own configuration does not change the answer", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{"sub/a" => "1\n"}, "base")
      ScratchRepo.write(scratch, "sub/a", "2\n")
      marker = ScratchRepo.path(scratch, ".git/ran")

      for {key, value} <- [
            {"color.ui", "always"},
            {"diff.external", "touch #{marker} #"},
            {"core.fsmonitor", "touch #{marker} #"},
            {"diff.noprefix", "true"},
            {"diff.renames", "copies"},
            {"core.quotePath", "true"},
            {"core.pager", "touch #{marker}"}
          ],
          do: ScratchRepo.git!(scratch, ["config", key, value])

      assert %{"sub/a" => %{status: :modified, added: 1, removed: 1}} = changes(scratch, "HEAD")
      refute File.exists?(marker)
    end

    test "a base that does not exist is git's own error", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")

      assert {:error, %Error{kind: :bad_revision, message: message}} =
               Git.changes(repo(scratch), {:rev, "nope"}, :working_copy, [])

      assert message =~ "nope"
    end
  end

  describe "read_file" do
    test "the committed bytes, unconverted", %{scratch: scratch} do
      content = <<"caf", 0xE9, "\r\nno newline">>
      ScratchRepo.commit_files(scratch, %{"a" => content, "empty" => ""}, "one")
      ScratchRepo.write(scratch, "a", "changed")

      assert Git.read_file(repo(scratch), {:rev, "HEAD"}, "a") == {:ok, content}
      assert Git.read_file(repo(scratch), {:rev, "HEAD"}, "empty") == {:ok, ""}
    end

    test "absent, not a file, and no such revision are different", %{scratch: scratch} do
      ScratchRepo.commit_files(scratch, %{"dir/a" => "1\n"}, "one")
      repo = repo(scratch)

      assert Git.read_file(repo, {:rev, "HEAD"}, "nope") == {:error, :absent}
      assert {:error, %Error{kind: :failed}} = Git.read_file(repo, {:rev, "HEAD"}, "dir")
      assert {:error, %Error{kind: :bad_revision}} = Git.read_file(repo, {:rev, "x"}, "dir/a")
    end
  end

  describe "what there is in a revision" do
    setup %{scratch: scratch} do
      odd = <<"odd ", 0xE9>>
      paths = ["a", "dir/b", "dir/sub/c", "dir/sub/deeper/d", "-x/new\nline", "*/star", odd]
      ScratchRepo.commit_files(scratch, Map.new(paths, &{&1, "1\n"}), "one")
      ScratchRepo.delete(scratch, "a")
      {:ok, paths: paths, odd: odd}
    end

    test "every file", %{scratch: scratch, paths: paths} do
      assert {:ok, files} = Git.files(repo(scratch), "HEAD")
      assert Enum.sort(files) == Enum.sort(paths)
      assert {:error, %Error{kind: :bad_revision}} = Git.files(repo(scratch), "x")
    end

    test "or what is in some folders, one of them in another", %{scratch: scratch, odd: odd} do
      asked = ["", "dir/", "dir/sub/", "-x/", "*/", "gone/"]
      assert {:ok, inside} = Git.folders(repo(scratch), "HEAD", asked)

      assert Map.new(inside, fn {folder, entries} -> {folder, Enum.sort(entries)} end) == %{
               "" =>
                 Enum.sort([
                   {"a", :file},
                   {"dir", :folder},
                   {"-x", :folder},
                   {"*", :folder},
                   {odd, :file}
                 ]),
               "dir/" => [{"b", :file}, {"sub", :folder}],
               "dir/sub/" => [{"c", :file}, {"deeper", :folder}],
               "-x/" => [{"new\nline", :file}],
               "*/" => [{"star", :file}],
               "gone/" => []
             }
    end
  end

  test "file_size is the committed size, or absent", %{scratch: scratch} do
    ScratchRepo.commit_files(scratch, %{"a" => <<0, 1, 2>>}, "one")
    ScratchRepo.write(scratch, "a", "longer than that")
    assert Git.file_size(repo(scratch), {:rev, "HEAD"}, "a") == {:ok, 3}
    assert Git.file_size(repo(scratch), {:rev, "HEAD"}, "nope") == {:error, :absent}
    assert {:error, %Error{}} = Git.file_size(repo(scratch), {:rev, "x"}, "a")
  end

  test "ancestors are the branches HEAD contains, and how far back each is", %{scratch: scratch} do
    assert Git.ancestors(repo(scratch)) == {:ok, %{}}
    ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")
    ScratchRepo.branch(scratch, "parent")
    ScratchRepo.commit_files(scratch, %{"a" => "2\n"}, "two")
    ScratchRepo.branch(scratch, "aside")
    ScratchRepo.commit_files(scratch, %{"a" => "3\n"}, "three")
    ScratchRepo.checkout(scratch, "parent")
    ScratchRepo.branch(scratch, "work")
    ScratchRepo.commit_files(scratch, %{"b" => "1\n"}, "four")

    # Not `aside`, which has something HEAD has not, nor HEAD's own branch.
    assert Git.ancestors(repo(scratch)) == {:ok, %{"main" => 2, "parent" => 1}}
  end

  test "fingerprint moves with a commit, a stage and a branch, and not by itself", %{
    scratch: scratch
  } do
    ScratchRepo.commit_files(scratch, %{"a" => "1\n"}, "one")
    repo = repo(scratch)
    calls = Git.fingerprint(repo)
    assert Git.fingerprint(repo) == calls

    ScratchRepo.commit_files(scratch, %{"a" => "2\n"}, "two")
    committed = Git.fingerprint(repo)
    assert committed != calls

    ScratchRepo.write(scratch, "new", "1\n")
    ScratchRepo.add_all(scratch)
    staged = Git.fingerprint(repo)
    assert staged != committed

    ScratchRepo.branch(scratch, "work")
    assert Git.fingerprint(repo) != staged
  end

  # Two branches change the same line, and the merge stops on it.
  defp conflict(scratch) do
    ScratchRepo.commit_files(scratch, %{"a" => "base\n"}, "base")
    ScratchRepo.branch(scratch, "other")
    ScratchRepo.commit_files(scratch, %{"a" => "theirs\n"}, "theirs")
    ScratchRepo.checkout(scratch, "main")
    ScratchRepo.commit_files(scratch, %{"a" => "ours\n"}, "ours")
    {_output, 1} = ScratchRepo.git(scratch, ["merge", "other"])
  end
end
