defmodule Quillex.Files.WorkingCopySyncTest do
  use ExUnit.Case, async: false

  alias Quillex.Files.WorkingCopySync
  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo

  setup do
    scratch = ScratchRepo.create!()
    ScratchRepo.commit_files(scratch, %{"a.txt" => "one\n", ".ci/b.yml" => "b\n"}, "first")
    Application.put_env(:quillex, :working_copy_poll_ms, 20)

    on_exit(fn ->
      Application.delete_env(:quillex, :working_copy_poll_ms)
      VcsStore.leave()
      VcsStore.sync()
      ScratchRepo.cleanup(scratch)
    end)

    {:ok, scratch: scratch}
  end

  defp wait_until(fun, tries \\ 200) do
    cond do
      fun.() ->
        :ok

      tries == 0 ->
        flunk("never happened")

      true ->
        Process.sleep(20)
        wait_until(fun, tries - 1)
    end
  end

  defp paths, do: Enum.map(VcsStore.get_state().changes, & &1.path)

  test "a file edited, made or deleted outside reaches the list by itself", %{scratch: scratch} do
    VcsStore.enter(scratch.path)
    VcsStore.set_base("HEAD")
    VcsStore.await_idle()
    wait_until(fn -> :sys.get_state(WorkingCopySync).root == scratch.path end)
    assert paths() == []

    ScratchRepo.write(scratch, "a.txt", "changed\n")
    wait_until(fn -> paths() == ["a.txt"] end)
    ScratchRepo.write(scratch, "new.txt", "new\n")
    wait_until(fn -> paths() == ["a.txt", "new.txt"] end)
    # A folder the navigator does not show.
    ScratchRepo.delete(scratch, ".ci/b.yml")
    wait_until(fn -> paths() == [".ci/b.yml", "a.txt", "new.txt"] end)
  end

  test "there is no timer before the mode is entered, or after it is left", %{scratch: scratch} do
    assert :sys.get_state(WorkingCopySync).poll == nil
    VcsStore.enter(scratch.path)
    wait_until(fn -> :sys.get_state(WorkingCopySync).poll != nil end)
    VcsStore.leave()
    wait_until(fn -> :sys.get_state(WorkingCopySync).poll == nil end)
  end

  test "a write in the same second as a look is not lost", %{scratch: scratch} do
    file = ScratchRepo.path(scratch, "a.txt")
    hot = WorkingCopySync.signature(scratch.path)
    assert {_entries, true} = hot
    long_ago = System.os_time(:second) - 100
    for name <- ["a.txt", ".ci/b.yml"], do: File.touch!(ScratchRepo.path(scratch, name), long_ago)
    assert {_entries, false} = cool = WorkingCopySync.signature(scratch.path)
    assert cool == WorkingCopySync.signature(scratch.path)
    File.touch!(file, long_ago + 1)
    assert WorkingCopySync.signature(scratch.path) != cool
  end
end
