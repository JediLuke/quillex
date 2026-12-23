defmodule Quillex.Buffer.PathIdentityTest do
  use ExUnit.Case, async: true

  alias Quillex.Buffer.PathIdentity
  alias Quillex.TestHelpers.ScratchRepo

  setup do
    root = ScratchRepo.folder!()
    on_exit(fn -> ScratchRepo.cleanup(root) end)
    File.mkdir_p!(Path.join(root, "real/lib"))
    File.ln_s!(Path.join(root, "real"), Path.join(root, "link"))
    {:ok, root: root}
  end

  test "a path is named below a folder, whichever links lead to either", %{root: root} do
    for path <- ["real/lib/a.ex", "link/lib/a.ex"], folder <- ["real", "link"] do
      assert PathIdentity.below(Path.join(root, path), Path.join(root, folder)) ==
               {:ok, "lib/a.ex"}
    end
  end

  test "a link in the folder is a file of the folder", %{root: root} do
    File.ln_s!("/etc/hostname", Path.join(root, "real/pointer"))

    assert PathIdentity.below(Path.join(root, "link/pointer"), Path.join(root, "real")) ==
             {:ok, "pointer"}
  end

  test "anything else is outside, a folder with a longer name included", %{root: root} do
    assert PathIdentity.below(Path.join(root, "realm/a.ex"), Path.join(root, "real")) == :outside
    assert PathIdentity.below("/etc/hostname", root) == :outside
  end
end
