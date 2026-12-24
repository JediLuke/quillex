defmodule Quillex.VCS.ReviewsTest do
  use ExUnit.Case, async: false

  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS
  alias Quillex.VCS.{Change, Error, Reviews}

  setup do
    config = ScratchRepo.folder!()
    before = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", config)
    scratch = ScratchRepo.create!()
    ScratchRepo.commit_files(scratch, %{"a.txt" => "one\n", "run.sh" => "ls\n"}, "base")

    on_exit(fn ->
      if before,
        do: System.put_env("XDG_CONFIG_HOME", before),
        else: System.delete_env("XDG_CONFIG_HOME")

      ScratchRepo.cleanup(scratch)
      ScratchRepo.cleanup(config)
    end)

    {:ok, repo} = VCS.detect(scratch.path)
    {:ok, scratch: scratch, repo: repo, root: repo.root}
  end

  defp changes(repo, from, to) do
    {:ok, changes} = repo.impl.changes(repo, from, to, include_untracked: true)
    changes
  end

  defp state(root, change, disk?) do
    {:ok, reviews} = Reviews.load(root)
    Reviews.states(root, reviews, [change], fn _ -> disk? end)[Change.key(change)]
  end

  test "a tick goes with its content: to the index, and into a commit", ctx do
    names = ["a.txt", "with space and\nnewline \\n.txt", <<"odd ", 0xFF>>]
    for name <- names, do: ScratchRepo.write(ctx.scratch, name, "two\n")
    head = {:rev, "HEAD"}
    on_disk = changes(ctx.repo, head, :working_copy)
    assert length(on_disk) == 3
    for change <- on_disk, do: assert(state(ctx.root, change, true) == nil)
    for change <- on_disk, do: :ok = Reviews.mark(ctx.root, change, true, true)
    for change <- on_disk, do: assert(state(ctx.root, change, true) == :reviewed)

    ScratchRepo.add_all(ctx.scratch)
    staged = changes(ctx.repo, head, :index)
    assert length(staged) == 3
    for change <- staged, do: assert(state(ctx.root, change, false) == :reviewed)

    ScratchRepo.commit(ctx.scratch, "two")

    for change <- changes(ctx.repo, {:rev, "HEAD^"}, {:rev, "HEAD"}),
        do: assert(state(ctx.root, change, false) == :reviewed)
  end

  test "any change to what was read takes it away, and undoing that puts it back", ctx do
    head = {:rev, "HEAD"}
    ScratchRepo.write(ctx.scratch, "run.sh", "ls -l\n")
    path = ScratchRepo.path(ctx.scratch, "run.sh")
    [change] = changes(ctx.repo, head, :working_copy)
    :ok = Reviews.mark(ctx.root, change, true, true)

    File.chmod!(path, 0o755)
    [run] = changes(ctx.repo, head, :working_copy)
    assert state(ctx.root, run, true) == :changed
    File.chmod!(path, 0o644)
    assert state(ctx.root, change, true) == :reviewed

    File.rm!(path)
    [gone] = changes(ctx.repo, head, :working_copy)
    assert state(ctx.root, gone, true) == :changed
    :ok = Reviews.mark(ctx.root, gone, true, true)
    assert state(ctx.root, gone, true) == :reviewed
    # Against another base it was never read.
    assert state(ctx.root, %{gone | old_id: String.duplicate("b", 40)}, true) == nil

    :ok = Reviews.mark(ctx.root, gone, false, true)
    assert state(ctx.root, gone, true) == nil
  end

  test "a link is what it leads to, not what is there", ctx do
    path = ScratchRepo.path(ctx.scratch, "link")
    File.ln_s!("a.txt", path)
    [link] = changes(ctx.repo, {:rev, "HEAD"}, :working_copy)
    :ok = Reviews.mark(ctx.root, link, true, true)
    ScratchRepo.add_all(ctx.scratch)
    [staged] = changes(ctx.repo, {:rev, "HEAD"}, :index)
    assert state(ctx.root, staged, false) == :reviewed
  end

  test "each repository has its own, and one that cannot be read says so", ctx do
    ScratchRepo.write(ctx.scratch, "a.txt", "two\n")
    [change] = changes(ctx.repo, {:rev, "HEAD"}, :working_copy)
    :ok = Reviews.mark(ctx.root, change, true, true)
    assert Reviews.load("/elsewhere") == {:ok, %{}}

    assert File.ls!(Path.dirname(Reviews.file(ctx.root))) == [
             Path.basename(Reviews.file(ctx.root))
           ]

    File.write!(Reviews.file(ctx.root), "Reviewed in x\nnonsense\n")
    assert {:error, %Error{message: message, detail: detail}} = Reviews.load(ctx.root)
    assert message =~ "The review ticks cannot be read"
    assert detail =~ Reviews.file(ctx.root)
    assert {:error, %Error{}} = Reviews.mark(ctx.root, change, true, true)
    assert File.read!(Reviews.file(ctx.root)) =~ "nonsense"
  end

  test "another repository inside this one has no tick", _ctx do
    refute Reviews.tickable?(%Change{path: "vendor/", status: :untracked})
    refute Reviews.tickable?(%Change{path: "sub", status: :modified, new_mode: 0o160000})
    assert Reviews.tickable?(%Change{path: "a", status: :untracked})
  end
end
