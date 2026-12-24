defmodule Quillex.Utils.FileTreeTest do
  use ExUnit.Case, async: true

  alias Quillex.Utils.FileTree

  @moduletag :tmp_dir

  test "an unreadable directory is shown as empty rather than raising", %{tmp_dir: root} do
    locked = Path.join(root, "locked")
    File.mkdir_p!(locked)
    File.write!(Path.join(root, "readable.txt"), "")
    File.chmod!(locked, 0o000)
    on_exit(fn -> File.chmod!(locked, 0o700) end)

    assert [
             %{title: "locked", type: :group, children: []},
             %{title: "readable.txt", type: :page}
           ] = FileTree.build(root)
  end

  test "an unreadable root builds an empty tree", %{tmp_dir: root} do
    locked = Path.join(root, "locked")
    File.mkdir_p!(locked)
    File.chmod!(locked, 0o000)
    on_exit(fn -> File.chmod!(locked, 0o700) end)

    assert FileTree.build(locked) == []
  end
end
