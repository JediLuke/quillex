defmodule Quillex.VCS.WriteGuardTest do
  @moduledoc """
  No test can write to a real repository: what stands in the way is tried here,
  on a folder that is not a scratch one, before any other test relies on it.
  """
  use ExUnit.Case, async: true

  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.Git.Exec

  # Looks like a project, is nobody's, and is not a scratch repository.
  setup do
    name = "quillex-not-scratch-#{System.unique_integer([:positive])}"
    folder = Path.join(System.tmp_dir!(), name)
    File.mkdir!(folder)
    on_exit(fn -> File.rm_rf!(folder) end)
    {:ok, folder: folder}
  end

  test "a writing command is refused before git is started", %{folder: folder} do
    assert_raise ArgumentError, ~r/not a scratch repository/, fn ->
      Exec.run(folder, ["init"], kind: :write)
    end

    assert File.ls!(folder) == []

    # The project these tests are run from. Only asked about: were the guard
    # broken, a command given here would be carried out.
    assert_raise ArgumentError, ~r/not a scratch repository/, fn ->
      Exec.assert_writable!(File.cwd!())
    end
  end

  test "a scratch repository can be written to, and is one of its own" do
    scratch = ScratchRepo.create!()
    on_exit(fn -> ScratchRepo.cleanup(scratch) end)

    assert Exec.assert_writable!(scratch.path) == :ok
    assert {:ok, _} = Exec.run(scratch.path, ["update-index", "--refresh"], kind: :write)
    assert {:ok, root} = Exec.run(scratch.path, ["rev-parse", "--show-toplevel"])
    assert String.trim(root) == scratch.path
    refute String.starts_with?(scratch.path, File.cwd!())
  end

  test "a copy for bisecting is kept in a scratch folder too, and can be written to" do
    folder = Application.fetch_env!(:quillex, :bisect_folder)
    assert Path.basename(folder) =~ ~r/\Aquillex-scratch-/
    copy = Path.join(folder, "copy")
    File.mkdir_p!(copy)
    assert Exec.assert_writable!(copy) == :ok

    # One step in, and no further; and only in the temporary folder.
    File.mkdir_p!(Path.join(copy, "deeper"))

    for dir <- [Path.join(copy, "deeper"), "/quillex-scratch-x/copy"] do
      assert_raise ArgumentError, ~r/not a scratch repository/, fn ->
        Exec.assert_writable!(dir)
      end
    end
  end

  test "it has an identity and hooks of its own, not the machine's" do
    scratch = ScratchRepo.create!()
    on_exit(fn -> ScratchRepo.cleanup(scratch) end)
    config = &(ScratchRepo.git!(scratch, ["config", "--local", &1]) |> String.trim())

    assert config.("user.name") == "Scratch Author"
    assert config.("user.email") == "author@example.invalid"
    assert config.("core.hooksPath") == ScratchRepo.path(scratch, ".git/hooks")
    assert config.("commit.gpgSign") == "false"

    assert Path.wildcard(ScratchRepo.path(scratch, ".git/hooks/*"))
           |> Enum.all?(&(&1 =~ ".sample"))
  end
end
