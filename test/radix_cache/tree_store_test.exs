defmodule Quillex.RadixCache.TreeStoreTest do
  @moduledoc "Which folders are read, and when; what a filter finds; and nothing when it is off."
  use ExUnit.Case, async: false

  alias Quillex.RadixCache.{TreeStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.Git.Exec

  setup do
    scratch = ScratchRepo.create!()
    files = for n <- 1..600, into: %{}, do: {"many/f#{n}.txt", "#{n}\n"}
    files = Map.merge(files, %{"a.txt" => "a\n", "lib/b.ex" => "b\n", "deps/c.ex" => "c\n"})
    ScratchRepo.commit_files(scratch, files, "base")
    ScratchRepo.write(scratch, "lib/b.ex", "bb\n")

    on_exit(fn ->
      for {field, value} <- [show_unmodified?: false, filter: "", opened: MapSet.new()],
          do: VcsStore.set_view(field, value)

      VcsStore.leave()
      VcsStore.show(:uncommitted)
      VcsStore.await_idle()
      TreeStore.await_idle()
      ScratchRepo.cleanup(scratch)
    end)

    VcsStore.enter(scratch.path)
    {:ok, scratch: scratch}
  end

  defp tree do
    VcsStore.await_idle()
    VcsStore.sync()
    # What it has published is passed on.
    :sys.get_state(Scenic.PubSub)
    TreeStore.await_idle()
    :sys.get_state(Scenic.PubSub)
    TreeStore.get_state()
  end

  defp set(field, value), do: VcsStore.set_view(field, value)

  test "off, there is nothing; on, the folders that are open; and off again nothing" do
    assert tree() == TreeStore.initial()
    set(:show_unmodified?, true)

    assert tree().folders == %{
             "" => [{"lib", :folder}, {"many", :folder}, {"a.txt", :file}],
             "lib/" => [{"b.ex", :file}]
           }

    set(:opened, MapSet.new([{:unstaged, "many/"}]))
    assert length(tree().folders["many/"]) == 600
    set(:opened, MapSet.new())
    refute is_map_key(tree().folders, "many/")
    set(:show_unmodified?, false)
    assert tree() == TreeStore.initial()
  end

  test "what comes and goes on disk is seen", %{scratch: scratch} do
    set(:show_unmodified?, true)
    tree()
    ScratchRepo.write(scratch, "lib/new.ex", "")
    poll()
    assert {"new.ex", :file} in tree().folders["lib/"]
    # In the same second as it was read.
    ScratchRepo.delete(scratch, "lib/new.ex")
    poll()
    assert tree().folders["lib/"] == [{"b.ex", :file}]
  end

  defp poll do
    %{poll: ref} = :sys.get_state(TreeStore)
    send(TreeStore, {:poll, ref})
  end

  test "a filter finds files wherever they are, but not all of too many" do
    set(:show_unmodified?, true)
    set(:filter, "B.EX")
    assert %{found: %{paths: ["lib/b.ex"], more?: false}, looking?: false} = tree()
    set(:filter, "many/f12")

    assert Enum.sort(tree().found.paths) ==
             Enum.sort(for n <- [12 | Enum.to_list(120..129)], do: "many/f#{n}.txt")

    set(:filter, ".txt")
    assert %{paths: paths, more?: true} = tree().found
    assert length(paths) == 500
    set(:filter, "")
    assert tree().found == nil
  end

  test "of two revisions it is the second one's, whatever is on disk", %{scratch: scratch} do
    ScratchRepo.commit_files(scratch, %{"lib/later.ex" => ""}, "later")
    VcsStore.set_base("HEAD~1")
    VcsStore.set_target("HEAD~1")
    set(:show_unmodified?, true)
    set(:opened, MapSet.new(["lib/"]))
    assert tree().folders["lib/"] == [{"b.ex", :file}]
    VcsStore.set_target("HEAD")
    assert tree().folders["lib/"] == [{"b.ex", :file}, {"later.ex", :file}]
    set(:filter, "later")
    assert tree().found.paths == ["lib/later.ex"]

    # And neither reading it again nor a poll asks git once more.
    set(:filter, "")
    tree()
    calls = Exec.call_count()
    assert :sys.get_state(TreeStore).poll == nil
    assert Exec.call_count() == calls
  end
end
