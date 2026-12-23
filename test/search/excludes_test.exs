defmodule Quillex.Search.ExcludesTest do
  @moduledoc """
  The exclude list is a file the person using the editor owns.

  It used to be a constant compiled in — a snapshot of one author's languages.
  The day a project arrives with a `target/` or a `vendor/` in it, a hardcoded
  list has nothing to offer and no way to be told.
  """
  use ExUnit.Case, async: false

  alias Quillex.Search.{Excludes, IgnoreFile}

  setup do
    dir = Path.join(System.tmp_dir!(), "qlx_excludes_#{System.unique_integer([:positive])}")
    System.put_env("XDG_CONFIG_HOME", dir)
    on_exit(fn -> File.rm_rf(dir) end)
    :ok
  end

  describe "the list" do
    test "is written on first use, so it can be found and changed" do
      refute File.exists?(Excludes.path())

      patterns = Excludes.patterns()

      assert File.exists?(Excludes.path()),
             "asking for the list should leave one on disk to edit"

      assert "node_modules" in patterns
      assert "_build" in patterns
    end

    test "a directory pattern covers the directory and everything under it" do
      patterns = Excludes.patterns()

      # The walk prunes on the directory itself, but a path reported from
      # inside one has to be rejected too.
      assert "deps" in patterns
      assert "**/deps/**" in patterns
    end

    test "what the person writes is what the search uses" do
      File.mkdir_p!(Path.dirname(Excludes.path()))
      File.write!(Excludes.path(), "# mine\ntarget\nvendor/\n")

      patterns = Excludes.patterns()

      assert "target" in patterns
      assert "**/vendor/**" in patterns

      refute "vendor" in patterns,
             "vendor/ is a folder rule: a FILE named vendor is kept (QA B-276)"

      refute "node_modules" in patterns, "the defaults are a seed, not a floor"
    end

    test "comments and blank lines are not patterns" do
      assert Excludes.parse("# a comment\n\n  \nreal\n") == ["real", "**/real/**"]
    end

    # QA B-268: the file says its syntax is .gitignore's, where a leading
    # slash anchors. It compiled to `^/target$`, which no relative path is.
    test "a leading slash anchors to the project root" do
      File.mkdir_p!(Path.dirname(Excludes.path()))
      File.write!(Excludes.path(), "/target\n")
      globs = Excludes.compiled()

      assert Quillex.Search.Glob.any_match?("target", globs)
      assert Quillex.Search.Glob.any_match?("target/debug/x.rs", globs)
      refute Quillex.Search.Glob.any_match?("crates/a/target/x.rs", globs)
    end

    # QA B-268: a file open in a tab is checked by its own path, never via its
    # directory, so the contents pattern has to float as the name does.
    test "a bare name hides a nested folder's files, not only the root's" do
      File.mkdir_p!(Path.dirname(Excludes.path()))
      File.write!(Excludes.path(), "target\n")
      globs = Excludes.compiled()

      assert Quillex.Search.Glob.any_match?("crates/a/target/x.rs", globs)
      assert Quillex.Search.Glob.any_match?("target/x.rs", globs)
      refute Quillex.Search.Glob.any_match?("crates/a/targets.rs", globs)
    end
  end

  describe "the project's own ignore file" do
    setup do
      root = Path.join(System.tmp_dir!(), "qlx_ignore_#{System.unique_integer([:positive])}")
      File.mkdir_p!(root)
      on_exit(fn -> File.rm_rf(root) end)
      {:ok, root: root}
    end

    test "is read as exclusions", %{root: root} do
      File.write!(Path.join(root, ".gitignore"), "*.log\nbuild/\n")

      %{ignore: ignore} = IgnoreFile.rules(root)

      assert "*.log" in ignore
      refute "build" in ignore, "build/ is a folder rule: a FILE named build is kept (QA B-276)"
      assert "**/build/**" in ignore
    end

    test "comments and blanks are dropped", %{root: root} do
      File.write!(Path.join(root, ".gitignore"), "# generated\n\n*.beam\n")

      assert IgnoreFile.rules(root).ignore == ["*.beam", "**/*.beam/**"]
    end

    test "a negation un-ignores", %{root: root} do
      File.write!(Path.join(root, ".gitignore"), "*.log\n!keep.log\n")

      %{ignore: ignore, unignore: unignore} = IgnoreFile.rules(root)

      assert "*.log" in ignore
      assert "keep.log" in unignore
    end

    # QA B-268: this used to assert `"build" in rules`, the pattern that
    # matches at ANY depth, so it passed while `/build` hid `src/build/` too.
    test "a leading slash anchors to the root rather than matching at depth", %{root: root} do
      File.write!(Path.join(root, ".gitignore"), "/build\n")
      {ignore, _unignore} = IgnoreFile.compiled(root)

      assert Quillex.Search.Glob.any_match?("build", ignore)
      assert Quillex.Search.Glob.any_match?("build/out.txt", ignore)
      refute Quillex.Search.Glob.any_match?("src/build", ignore)
      refute Quillex.Search.Glob.any_match?("src/build/out.txt", ignore)
    end

    test "a directory rule hides a nested folder's files checked one by one", %{root: root} do
      File.write!(Path.join(root, ".gitignore"), "build/\n")
      {ignore, unignore} = IgnoreFile.compiled(root)

      # The walk prunes `src/build` itself; an open tab is checked by its
      # file path alone (QA B-268).
      assert Quillex.Search.Backend.excluded?(
               Path.join(root, "src/build/out.txt"),
               root,
               [],
               ignore,
               unignore
             )

      refute Quillex.Search.Backend.excluded?(
               Path.join(root, "src/builder.ex"),
               root,
               [],
               ignore,
               unignore
             )
    end

    test "no ignore file is not an error", %{root: root} do
      assert IgnoreFile.rules(root) == %{ignore: [], unignore: []}
    end
  end

  describe "what actually gets skipped" do
    setup do
      root = Path.join(System.tmp_dir!(), "qlx_skip_#{System.unique_integer([:positive])}")
      File.mkdir_p!(root)
      on_exit(fn -> File.rm_rf(root) end)
      {:ok, root: root}
    end

    test "a negation rescues a file the ignore rules caught", %{root: root} do
      globs = Quillex.Search.Glob.compile_list(["*.log"])
      unignore = Quillex.Search.Glob.compile_list(["keep.log"])

      assert Quillex.Search.Backend.excluded?(
               Path.join(root, "noise.log"),
               root,
               [],
               globs,
               unignore
             )

      refute Quillex.Search.Backend.excluded?(
               Path.join(root, "keep.log"),
               root,
               [],
               globs,
               unignore
             )
    end

    # QA B-276: gitignore's trailing `/` means "only a directory". It was
    # trimmed before matching, so `build/` also hid a FILE named `build`: a
    # build script beside an ignored build folder was never searched.
    test "a directory-only rule skips the folder, not a file of that name", %{root: root} do
      File.mkdir_p!(Path.join(root, "src/build"))
      File.write!(Path.join(root, "src/build/out.txt"), "tokb276 in a folder\n")
      File.write!(Path.join(root, "build"), "tokb276 in a file\n")
      File.write!(Path.join(root, ".gitignore"), "build/\n")
      %{ignore: ignore, unignore: unignore} = IgnoreFile.rules(root)

      {:ok, files} =
        Quillex.Search.Project.search(root, "tokb276",
          exclude_globs: ignore,
          unignore_globs: unignore
        )

      assert Enum.map(files, &elem(&1, 0)) == [Path.join(root, "build")]

      # A file open in a tab is checked by its own path, never via its folder.
      globs = Quillex.Search.Glob.compile_list(ignore)

      assert Quillex.Search.Backend.excluded?(
               Path.join(root, "src/build/out.txt"),
               root,
               [],
               globs
             )

      refute Quillex.Search.Backend.excluded?(Path.join(root, "build"), root, [], globs)
    end

    test "the exclude list's directory-only rule is read the same way", %{root: root} do
      File.mkdir_p!(Path.join(root, "vendor"))
      File.write!(Path.join(root, "vendor/lib.txt"), "tokb276\n")
      File.write!(Path.join(root, "src_vendor"), "tokb276\n")
      File.mkdir_p!(Path.join(root, "a"))
      File.write!(Path.join(root, "a/vendor"), "tokb276\n")
      File.mkdir_p!(Path.dirname(Excludes.path()))
      File.write!(Excludes.path(), "vendor/\n")

      {:ok, files} =
        Quillex.Search.Project.search(root, "tokb276", exclude_globs: Excludes.patterns())

      assert Enum.map(files, &elem(&1, 0)) == [
               Path.join(root, "a/vendor"),
               Path.join(root, "src_vendor")
             ]
    end

    test "but a negation does not override the scope tree", %{root: root} do
      # Unticking something in the pane is this person's decision about this
      # search; a project's .gitignore has no opinion about it.
      unignore = Quillex.Search.Glob.compile_list(["keep.log"])
      unticked = [Path.join(root, "keep.log")]

      assert Quillex.Search.Backend.excluded?(
               Path.join(root, "keep.log"),
               root,
               unticked,
               [],
               unignore
             )
    end
  end
end
