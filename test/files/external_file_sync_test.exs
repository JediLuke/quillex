defmodule Quillex.Files.ExternalFileSyncTest do
  use ExUnit.Case, async: false

  alias Quillex.Buffer
  alias Quillex.Files.ExternalFileSync
  alias Quillex.RadixCache.ViewStore

  setup do
    path = temp_path("watched")
    File.write!(path, "original")
    {:ok, ref} = Buffer.open(%{source: %{filepath: path}, data: ["original"]})

    # Establish the disk baseline before the test performs its external write.
    :ok = ExternalFileSync.sync()

    on_exit(fn ->
      Buffer.close(ref, :discard)
      File.rm(path)
    end)

    {:ok, path: path, ref: ref}
  end

  test "a clean active buffer reloads and reports the external change", %{path: path, ref: ref} do
    File.write!(path, "changed\non disk")

    :ok = ExternalFileSync.poll_now()
    ViewStore.sync()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["changed", "on disk"]
    refute snapshot.ref.dirty?
    assert snapshot.ref.external_change == nil
    assert status_message() == "Reloaded #{Path.basename(path)} from disk"
  end

  test "a clean inactive buffer reloads without activating it", %{path: path, ref: ref} do
    other_path = temp_path("active")
    File.write!(other_path, "active")
    {:ok, active_ref} = Buffer.open(%{source: %{filepath: other_path}, data: ["active"]})
    :ok = ExternalFileSync.sync()

    on_exit(fn ->
      Buffer.close(active_ref, :discard)
      File.rm(other_path)
    end)

    assert Buffer.active().uuid == active_ref.uuid
    File.write!(path, "inactive tab updated")

    :ok = ExternalFileSync.poll_now()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["inactive tab updated"]
    assert Buffer.active().uuid == active_ref.uuid
  end

  test "an external write never overwrites a dirty buffer", %{path: path, ref: ref} do
    assert {:ok, dirty} = Buffer.dispatch(ref, {:insert, "local ", :at_cursor})
    assert dirty.ref.dirty?
    File.write!(path, "external replacement")

    :ok = ExternalFileSync.poll_now()
    ViewStore.sync()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["local original"]
    assert snapshot.ref.dirty?
    assert snapshot.ref.external_change == :modified
    assert status_message() =~ "unsaved edits preserved"
  end

  # QA B-199: the entry kept the disk state the buffer was marked against, so
  # every later poll was a no-op and the clean buffer stayed stale.
  test "undoing back to the saved text after an external write reloads the disk",
       %{path: path, ref: ref} do
    assert {:ok, _dirty} = Buffer.dispatch(ref, {:insert, "local ", :at_cursor})
    File.write!(path, "external replacement")
    :ok = ExternalFileSync.poll_now()
    assert {:ok, %{ref: %{external_change: :modified}}} = Buffer.fetch(ref)

    assert {:ok, undone} = Buffer.dispatch(ref, :undo)
    refute undone.ref.dirty?

    :ok = ExternalFileSync.poll_now()
    ViewStore.sync()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["external replacement"]
    assert snapshot.ref.external_change == nil
    assert status_message() == "Reloaded #{Path.basename(path)} from disk"
  end

  test "deleting a backing file preserves the buffer and marks it", %{path: path, ref: ref} do
    File.rm!(path)

    :ok = ExternalFileSync.poll_now()
    ViewStore.sync()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["original"]
    assert snapshot.ref.external_change == :deleted
    assert status_message() =~ "was deleted on disk; buffer preserved"
  end

  # The buffer is clean — the user never touched it — and it is nonetheless the
  # only place that content still exists. It must not be closeable by accident.
  test "a deleted backing file makes an untouched buffer unsaved", %{path: path, ref: ref} do
    File.rm!(path)

    :ok = ExternalFileSync.poll_now()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    refute snapshot.ref.dirty?
    assert snapshot.ref.external_change == :deleted

    # The buffer list carries the mark through to everything that reads it.
    Quillex.Buffer.BufferManager.sync()
    listed = Enum.find(Buffer.list(), &(&1.uuid == ref.uuid))
    assert listed.external_change == :deleted

    assert Buffer.unsaved?(listed)
    assert Enum.any?(Buffer.unsaved_buffers(), &(&1.uuid == ref.uuid))

    # Quit asks about exactly this list, so a deleted-file buffer now stops it.
    assert {:error, :deleted_on_disk} = Buffer.close(listed)
  end

  # The deleted file's buffer holds the only copy of its text. A different
  # file arriving at the same path was reloaded over it like any clean
  # buffer, its undo history wiped (QA B-253).
  test "a different file arriving at a deleted buffer's path does not replace it",
       %{path: path, ref: ref} do
    File.rm!(path)
    :ok = ExternalFileSync.poll_now()
    assert {:ok, %{ref: %{external_change: :deleted}}} = Buffer.fetch(ref)

    File.write!(path, "someone else's file")
    :ok = ExternalFileSync.poll_now()
    ViewStore.sync()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["original"]
    assert snapshot.ref.dirty?
    assert snapshot.ref.external_change == :modified
    assert Buffer.unsaved?(snapshot.ref)
    assert status_message() =~ "changed on disk; unsaved edits preserved"
  end

  test "the same text arriving back at a deleted buffer's path clears the mark",
       %{path: path, ref: ref} do
    File.rm!(path)
    :ok = ExternalFileSync.poll_now()
    File.write!(path, "original")
    :ok = ExternalFileSync.poll_now()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["original"]
    refute snapshot.ref.dirty?
    assert snapshot.ref.external_change == nil
  end

  # Another program replaced the file with a directory of the same name: the
  # read fails with :eisdir, not :enoent, so the buffer was never marked and
  # closed with no prompt, though it held the only copy (QA B-228).
  test "a backing file replaced by a directory counts as deleted", %{path: path, ref: ref} do
    File.rm!(path)
    File.mkdir!(path)
    on_exit(fn -> File.rmdir(path) end)

    :ok = ExternalFileSync.poll_now()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["original"]
    assert snapshot.ref.external_change == :deleted

    Quillex.Buffer.BufferManager.sync()
    listed = Enum.find(Buffer.list(), &(&1.uuid == ref.uuid))
    assert {:error, :deleted_on_disk} = Buffer.close(listed)
  end

  # The file's FOLDER was replaced by a plain file: the read fails with
  # :enotdir, and the buffer closed with no prompt though the file is gone
  # (QA B-230, B-228's sibling).
  test "a backing file whose folder became a file counts as deleted" do
    dir = Path.rootname(temp_path("parent"))
    File.mkdir!(dir)
    path = Path.join(dir, "inner.txt")
    File.write!(path, "inner")
    {:ok, ref} = Buffer.open(%{source: %{filepath: path}, data: ["inner"]})
    :ok = ExternalFileSync.sync()

    on_exit(fn ->
      Buffer.close(ref, :discard)
      File.rm_rf(dir)
    end)

    File.rm_rf!(dir)
    File.write!(dir, "now a file")

    :ok = ExternalFileSync.poll_now()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.ref.external_change == :deleted
  end

  # Another program wrote bytes Quillex cannot load (not UTF-8): only a status
  # said so, the tab kept no `!`, and the next Save overwrote them (QA B-229).
  test "a backing file that turns unreadable marks the buffer changed on disk",
       %{path: path, ref: ref} do
    {:ok, _} = Buffer.dispatch(ref, {:insert, "!", :at_cursor})
    File.write!(path, <<0x78, 0x00, 0xFF, 0xFE>>)

    :ok = ExternalFileSync.poll_now()
    ViewStore.sync()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.ref.dirty?
    assert snapshot.ref.external_change == :modified
    assert status_message() =~ "Cannot read"

    # Readable again with the buffer's own text: the mark goes.
    File.write!(path, "!original")
    :ok = ExternalFileSync.poll_now()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.ref.external_change == nil
  end

  # Quitting used to consult only the dirty buffers, so a clean buffer whose
  # file had been deleted let the whole app exit without a word. `pending?:
  # true` is the Coordinator saying it stopped to ask; the alternative branch
  # calls complete_quit/2 and returns {:stop, :normal, _}.
  test "quitting stops to ask about a deleted-file buffer", %{path: path, ref: ref} do
    File.rm!(path)
    :ok = ExternalFileSync.poll_now()
    assert {:ok, _snapshot} = Buffer.fetch(ref)
    Quillex.Buffer.BufferManager.sync()

    assert Enum.any?(Buffer.unsaved_buffers(), &(&1.uuid == ref.uuid))

    state = %{driver: self(), pending?: false, shutdown: {Function, :identity, [:never_called]}}

    assert {:noreply, %{pending?: true}} =
             Quillex.Lifecycle.Coordinator.handle_cast({:request_close, :window_close}, state)
  end

  test "save_as retargets synchronization to the new canonical path", %{path: old_path, ref: ref} do
    new_path = temp_path("retargeted")
    on_exit(fn -> File.rm(new_path) end)

    assert {:ok, saved} = Buffer.save_as(ref, new_path)
    assert saved.ref.path == Path.expand(new_path)
    Quillex.Buffer.BufferManager.sync()
    :ok = ExternalFileSync.sync()

    File.write!(old_path, "old path should no longer matter")
    File.write!(new_path, "new path changed")
    :ok = ExternalFileSync.poll_now()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["new path changed"]
    assert snapshot.ref.path == Path.expand(new_path)
  end

  # QA B-243: NavigatorOps.rename moves the file, then repoints its buffer. A
  # poll landing between the two saw the old path gone and marked the buffer
  # deleted; the entry made for the new path took its disk as settled, so the
  # mark never cleared. The interleaving, step by step:
  test "a rename caught half done by a poll does not leave the buffer deleted",
       %{path: path, ref: ref} do
    new_path = temp_path("renamed")
    on_exit(fn -> File.rm(new_path) end)

    :ok = File.rename(path, new_path)
    :ok = ExternalFileSync.poll_now()
    assert {:ok, %{ref: %{external_change: :deleted}}} = Buffer.fetch(ref)

    {:ok, _snapshot} = Buffer.dispatch(ref, {:set_file_path, new_path})
    Quillex.Buffer.BufferManager.sync()
    :ok = ExternalFileSync.sync()
    :ok = ExternalFileSync.poll_now()

    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.ref.path == Path.expand(new_path)
    assert snapshot.lines == ["original"]
    assert snapshot.ref.external_change == nil
  end

  test "Quillex's own save is absorbed without creating a conflict", %{path: path, ref: ref} do
    assert {:ok, _dirty} = Buffer.dispatch(ref, {:insert, "saved ", :at_cursor})
    assert {:ok, _saved} = Buffer.save(ref)
    :ok = ExternalFileSync.poll_now()

    assert File.read!(path) == "saved original"
    assert {:ok, snapshot} = Buffer.fetch(ref)
    assert snapshot.lines == ["saved original"]
    refute snapshot.ref.dirty?
    assert snapshot.ref.external_change == nil
  end

  defp status_message do
    case ViewStore.get_state() do
      {:data, %{status_message: message}, _meta} -> message
      %{status_message: message} -> message
    end
  end

  defp temp_path(label) do
    Path.join(
      System.tmp_dir!(),
      "quillex_external_sync_#{label}_#{System.unique_integer([:positive])}.txt"
    )
  end
end
