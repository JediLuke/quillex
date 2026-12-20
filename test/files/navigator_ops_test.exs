defmodule Quillex.Files.NavigatorOpsTest do
  use ExUnit.Case, async: true

  alias Quillex.Files.NavigatorOps

  @tag :tmp_dir
  test "moves multiple files after validating the complete request", %{tmp_dir: root} do
    source_dir = Path.join(root, "source")
    target_dir = Path.join(root, "target")
    File.mkdir_p!(source_dir)
    File.mkdir_p!(target_dir)
    one = Path.join(source_dir, "one.txt")
    two = Path.join(source_dir, "two.txt")
    File.write!(one, "one")
    File.write!(two, "two")

    assert {:ok, moves} = NavigatorOps.move([one, two], target_dir)
    assert length(moves) == 2
    assert File.read!(Path.join(target_dir, "one.txt")) == "one"
    assert File.read!(Path.join(target_dir, "two.txt")) == "two"
    refute File.exists?(one)
    refute File.exists?(two)
  end

  @tag :tmp_dir
  test "rejects collisions and directory descendant moves without changing disk", %{tmp_dir: root} do
    source = Path.join(root, "source")
    child = Path.join(source, "child")
    target = Path.join(root, "target")
    File.mkdir_p!(child)
    File.mkdir_p!(target)
    File.write!(Path.join(source, "same.txt"), "source")
    File.write!(Path.join(target, "same.txt"), "target")

    assert {:error, {:destination_exists, _}} =
             NavigatorOps.move([Path.join(source, "same.txt")], target)

    assert File.read!(Path.join(source, "same.txt")) == "source"
    assert File.read!(Path.join(target, "same.txt")) == "target"
    assert {:error, {:move_into_descendant, _, _}} = NavigatorOps.move([source], child)
    assert File.dir?(source)
  end

  # B-039: two selected files with one name in different folders both mapped
  # to target/<name>; validation only looked at destinations that existed
  # before the batch, so the second File.rename silently overwrote the first.
  @tag :tmp_dir
  test "refuses a move where two selected entries share a name, without touching disk",
       %{tmp_dir: root} do
    first = Path.join([root, "a", "same.txt"])
    second = Path.join([root, "b", "same.txt"])
    target = Path.join(root, "target")
    File.mkdir_p!(Path.dirname(first))
    File.mkdir_p!(Path.dirname(second))
    File.mkdir_p!(target)
    File.write!(first, "first")
    File.write!(second, "second")

    assert {:error, {:duplicate_destination, destination}} =
             NavigatorOps.move([first, second], target)

    assert destination == Path.join(target, "same.txt")
    assert File.read!(first) == "first"
    assert File.read!(second) == "second"
    refute File.exists?(destination)
  end

  @tag :tmp_dir
  test "deletes confirmed files and directories recursively", %{tmp_dir: root} do
    file = Path.join(root, "file.txt")
    directory = Path.join(root, "directory")
    File.write!(file, "text")
    File.mkdir_p!(directory)
    File.write!(Path.join(directory, "nested.txt"), "nested")

    assert {:ok, deleted} = NavigatorOps.delete([file, directory])
    assert MapSet.new(deleted) == MapSet.new([file, directory])
    refute File.exists?(file)
    refute File.exists?(directory)
  end

  # QA B-303: rm_rf removed every child it could before the refused folder
  # itself failed, so the tree said "Delete failed" with the contents gone.
  @tag :tmp_dir
  test "a delete the OS refuses removes nothing", %{tmp_dir: root} do
    locked = Path.join(root, "locked")
    sub = Path.join(locked, "sub")
    File.mkdir_p!(sub)
    File.write!(Path.join(sub, "deep.txt"), "deep")
    free = Path.join(root, "free.txt")
    File.write!(free, "free")
    File.chmod!(locked, 0o555)
    on_exit(fn -> File.chmod(locked, 0o755) end)

    assert {:error, {:delete_failed, ^sub, :eacces}} = NavigatorOps.delete([sub])
    assert File.read!(Path.join(sub, "deep.txt")) == "deep"

    assert {:error, {:delete_failed, ^sub, :eacces}} = NavigatorOps.delete([free, sub])
    assert File.read!(free) == "free"
    assert File.read!(Path.join(sub, "deep.txt")) == "deep"

    # A read-only folder deep inside: nothing above or beside it goes either.
    File.chmod!(locked, 0o755)
    outer = Path.join(root, "outer")
    inner = Path.join(outer, "inner")
    File.mkdir_p!(inner)
    File.write!(Path.join(outer, "beside.txt"), "beside")
    File.write!(Path.join(inner, "kept.txt"), "kept")
    File.chmod!(inner, 0o555)
    on_exit(fn -> File.chmod(inner, 0o755) end)

    assert {:error, {:delete_failed, ^inner, :eacces}} = NavigatorOps.delete([outer])
    assert File.read!(Path.join(outer, "beside.txt")) == "beside"
    assert File.read!(Path.join(inner, "kept.txt")) == "kept"
  end

  # B-303's check must not refuse what the OS allows: an EMPTY folder goes
  # whatever its own mode, selected itself or (if listable) inside a folder
  # being deleted.
  @tag :tmp_dir
  test "empty read-only and unreadable folders are still deleted", %{tmp_dir: root} do
    top_ro = Path.join(root, "top_ro")
    top_none = Path.join(root, "top_none")
    holder = Path.join(root, "holder")
    File.mkdir_p!(top_ro)
    File.mkdir_p!(top_none)
    File.mkdir_p!(Path.join(holder, "ro"))
    File.mkdir_p!(Path.join(holder, "none"))
    File.write!(Path.join(holder, "file.txt"), "text")

    for dir <- [top_ro, Path.join(holder, "ro")], do: File.chmod!(dir, 0o555)
    for dir <- [top_none, Path.join(holder, "none")], do: File.chmod!(dir, 0o000)

    on_exit(fn ->
      for dir <- [Path.join(holder, "ro"), Path.join(holder, "none")], do: File.chmod(dir, 0o755)
    end)

    assert {:ok, _} = NavigatorOps.delete([top_ro, top_none])
    refute File.exists?(top_ro)
    refute File.exists?(top_none)

    # A folder it cannot list, INSIDE the one being deleted, may hold files:
    # refused before anything goes (the price: an empty one blocks too).
    none = Path.join(holder, "none")
    assert {:error, {:delete_failed, ^none, :eacces}} = NavigatorOps.delete([holder])
    assert File.read!(Path.join(holder, "file.txt")) == "text"

    File.chmod!(none, 0o755)
    assert {:ok, [^holder]} = NavigatorOps.delete([holder])
    refute File.exists?(holder)
  end

  # QA B-304: rm_rf cannot list an unreadable folder, so it tries rmdir, which
  # fails ENOTEMPTY, which Erlang reports as :eexist: "file already exists".
  @tag :tmp_dir
  test "a non-empty unreadable folder is refused as permission denied", %{tmp_dir: root} do
    sealed = Path.join(root, "sealed")
    File.mkdir_p!(sealed)
    File.write!(Path.join(sealed, "kept.txt"), "kept")
    File.chmod!(sealed, 0o000)
    on_exit(fn -> File.chmod(sealed, 0o755) end)

    assert {:error, {:delete_failed, ^sealed, :eacces}} = NavigatorOps.delete([sealed])
    File.chmod!(sealed, 0o755)
    assert File.read!(Path.join(sealed, "kept.txt")) == "kept"
  end

  # QA B-107: File.exists? follows a link, so a dangling link or a link loop
  # "no longer existed": the tree could not delete or rename it, and a rename
  # or move onto its name replaced it without asking.
  @tag :tmp_dir
  test "a dangling link or a link loop is an entry like any other", %{tmp_dir: root} do
    dangling = Path.join(root, "dangling.txt")
    loop_a = Path.join(root, "loop_a")
    File.ln_s!("does_not_exist.txt", dangling)
    File.ln_s!("loop_b", loop_a)
    File.ln_s!("loop_a", Path.join(root, "loop_b"))
    file = Path.join(root, "file.txt")
    File.write!(file, "text")

    assert {:error, {:destination_exists, ^dangling}} = NavigatorOps.rename(file, "dangling.txt")
    target = Path.join(root, "target")
    File.mkdir_p!(target)
    File.ln_s!("nowhere", Path.join(target, "file.txt"))

    assert {:error, {:destination_exists, _}} = NavigatorOps.move([file], target)
    assert File.read!(file) == "text"

    assert {:ok, {^loop_a, renamed}} = NavigatorOps.rename(loop_a, "loop_c")
    assert File.lstat!(renamed).type == :symlink
    assert {:ok, [^dangling]} = NavigatorOps.delete([dangling])
    assert {:error, :enoent} = File.lstat(dangling)
  end

  @tag :tmp_dir
  test "renames files and directories without changing their parent", %{tmp_dir: root} do
    file = Path.join(root, "before.txt")
    directory = Path.join(root, "before-dir")
    File.write!(file, "text")
    File.mkdir_p!(directory)
    File.write!(Path.join(directory, "nested.txt"), "nested")

    assert {:ok, {^file, renamed_file}} = NavigatorOps.rename(file, "after.txt")
    assert renamed_file == Path.join(root, "after.txt")
    assert File.read!(renamed_file) == "text"

    assert {:ok, {^directory, renamed_directory}} = NavigatorOps.rename(directory, "after-dir")
    assert File.read!(Path.join(renamed_directory, "nested.txt")) == "nested"
  end

  @tag :tmp_dir
  test "rename rejects invalid names and collisions without touching disk", %{tmp_dir: root} do
    source = Path.join(root, "source.txt")
    existing = Path.join(root, "existing.txt")
    File.write!(source, "source")
    File.write!(existing, "existing")

    assert {:error, :empty_name} = NavigatorOps.rename(source, "   ")
    assert {:error, :invalid_name} = NavigatorOps.rename(source, "nested/name.txt")

    assert {:error, {:destination_exists, ^existing}} =
             NavigatorOps.rename(source, "existing.txt")

    assert File.read!(source) == "source"
    assert File.read!(existing) == "existing"
  end
end
