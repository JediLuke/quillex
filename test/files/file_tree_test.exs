defmodule Quillex.Utils.FileTreeTest do
  use ExUnit.Case, async: true

  alias Quillex.Utils.FileTree

  # B-099: one directory the user cannot read (a root-owned folder, a
  # `lost+found`) made `File.ls!` raise inside the root scene's render, which
  # crash-looped until the whole app went down.
  @tag :tmp_dir
  test "an unreadable directory is listed, with no children, instead of crashing the build",
       %{tmp_dir: root} do
    locked = Path.join(root, "locked")
    File.mkdir_p!(locked)
    File.write!(Path.join(root, "notes.txt"), "notes")
    File.chmod!(locked, 0o000)
    on_exit(fn -> File.chmod(locked, 0o755) end)

    assert [
             %{id: ^locked, title: "locked", type: :group, children: []},
             %{title: "notes.txt", type: :page}
           ] = FileTree.build(root)
  end

  @tag :tmp_dir
  test "an unreadable directory deeper down leaves its siblings listed", %{tmp_dir: root} do
    locked = Path.join(root, "outer/locked")
    File.mkdir_p!(locked)
    File.write!(Path.join(root, "outer/kept.txt"), "kept")
    File.chmod!(locked, 0o000)
    on_exit(fn -> File.chmod(locked, 0o755) end)

    assert [%{title: "outer", children: [%{title: "locked", children: []}, %{title: "kept.txt"}]}] =
             FileTree.build(root)
  end

  # B-101: `File.dir?` follows links, so `up -> ..` was walked until Linux's
  # 40-link limit: the project 41 times over, rebuilt by the 500 ms poll.
  @tag :tmp_dir
  test "a link back to an ancestor is listed but not walked into", %{tmp_dir: root} do
    File.mkdir_p!(Path.join(root, "inner"))
    File.write!(Path.join(root, "inner/kept.txt"), "kept")
    File.ln_s!("..", Path.join(root, "inner/up"))
    File.mkdir_p!(Path.join(root, "elsewhere"))
    File.ln_s!("../inner", Path.join(root, "elsewhere/inner_link"))

    assert [
             %{title: "elsewhere", children: [%{title: "inner_link", children: linked}]},
             %{title: "inner", children: [%{title: "up", type: :group, children: []}, _kept]}
           ] = FileTree.build(root)

    # A link to a folder that is NOT an ancestor is still followed; its `up`
    # is the root again, an ancestor on this path too.
    assert [%{title: "up", children: []}, %{title: "kept.txt"}] = linked
    assert is_integer(FileTree.signature(root))
  end

  # B-331: `File.dir?` and then `File.stat!` on each folder: one deleted
  # between the two calls (a build or test run churning `tmp/`, a branch
  # switch) raised File.Error in the root scene, which renders the tree, and
  # in the navigator's 500 ms poll: the window disappeared.
  @tag :tmp_dir
  test "folders created and deleted while the tree is walked never crash it", %{tmp_dir: root} do
    File.write!(Path.join(root, "kept.txt"), "kept")
    churners = start_churners(root)

    walks =
      walk_for(2000, fn ->
        assert Enum.any?(FileTree.build(root), &(&1.title == "kept.txt"))
        assert is_integer(FileTree.signature(root))
      end)

    stop_churners(churners)
    assert walks > 0
  end

  @tag :tmp_dir
  test "a folder by itself, and the files below, are those of the tree", %{tmp_dir: root} do
    for path <- ~w(B.txt a.txt .hidden .gitignore lib/x/y.ex deps/one.ex _build/z sub/deps/two.ex) do
      File.mkdir_p!(Path.dirname(Path.join(root, path)))
      File.write!(Path.join(root, path), "")
    end

    File.ln_s!("..", Path.join(root, "lib/up"))

    assert FileTree.entries(root) ==
             [{"lib", :folder}, {"sub", :folder}] ++
               [{".gitignore", :file}, {"a.txt", :file}, {"B.txt", :file}]

    assert Enum.map(FileTree.build(root), & &1.title) == ~w(lib sub .gitignore a.txt B.txt)
    assert Enum.sort(FileTree.files(root)) == ~w(.gitignore B.txt a.txt lib/x/y.ex)
    assert FileTree.entries(Path.join(root, "gone")) == []
  end

  # Each churner makes all of its folders, then removes them all, so a folder
  # exists half the time and a removal can land inside a walker's
  # `File.dir?` → stat gap. (mkdir-then-rmdir of ONE folder at a time left it
  # alive for microseconds: the walk never met it, QA shift 20261018-160501.)
  defp start_churners(root) do
    test = self()

    for c <- 1..3 do
      dirs = for n <- 1..20, do: Path.join(root, "churn_#{c}_#{n}")

      spawn_link(fn ->
        send(test, :churning)
        churn(dirs)
      end)
    end
    |> tap(fn _ -> for _ <- 1..3, do: assert_receive(:churning) end)
  end

  defp stop_churners(churners) do
    Enum.each(churners, fn pid ->
      Process.unlink(pid)
      Process.exit(pid, :kill)
    end)
  end

  defp walk_for(ms, fun) do
    deadline = System.monotonic_time(:millisecond) + ms

    Stream.repeatedly(fun)
    |> Stream.take_while(fn _ -> System.monotonic_time(:millisecond) < deadline end)
    |> Enum.count()
  end

  defp churn(dirs) do
    Enum.each(dirs, &File.mkdir/1)
    Enum.each(dirs, &File.rmdir/1)
    churn(dirs)
  end
end
