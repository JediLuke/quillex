defmodule Quillex.Files.ExternalFileSync do
  @moduledoc """
  Keeps open file-backed buffers synchronized with their files on disk.

  The service is part of the common buffer backend, so it runs in standalone
  and headless modes. It polls with ordinary Elixir/OTP file APIs;
  no platform watcher, NIF, or GUI process owns document synchronization.

  Each open canonical path has a remembered disk-content digest. A changed
  clean file is reloaded through `Quillex.Buffer`; a changed dirty file is
  preserved and marked with durable conflict metadata. Comparing the new disk
  content with the live buffer, and with the content the buffer last saved,
  suppresses the filesystem reflection of Quillex's own save without a timing
  window, even when the user has typed again before the next poll.
  """

  use GenServer
  require Logger

  alias Quillex.Buffer
  alias Quillex.Files.TextFile
  alias Quillex.RadixCache.Sources
  alias Quillex.RadixCache.ViewStore

  @default_poll_ms 500

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc false
  def poll_now do
    GenServer.call(__MODULE__, :poll_now)
  end

  @doc false
  def sync do
    GenServer.call(__MODULE__, :sync)
  end

  @impl GenServer
  def init(opts) do
    Scenic.PubSub.subscribe(Sources.buffers())

    interval_ms =
      Keyword.get(
        opts,
        :poll_interval_ms,
        Application.get_env(:quillex, :external_file_poll_ms, @default_poll_ms)
      )

    state = %{entries: %{}, interval_ms: interval_ms, timer: nil}
    {:ok, schedule(state)}
  end

  @impl GenServer
  def handle_call(:sync, _from, state), do: {:reply, :ok, refresh_entries(state)}

  def handle_call(:poll_now, _from, state) do
    state = state |> refresh_entries() |> poll_entries()
    {:reply, :ok, state}
  end

  @impl GenServer
  def handle_info(
        {{Scenic.PubSub, :data}, {:radix_buffers, %{buffers: buffers}, _timestamp}},
        state
      ) do
    {:noreply, sync_entries(state, buffers)}
  end

  def handle_info(:poll, state) do
    state = state |> Map.put(:timer, nil) |> refresh_entries() |> poll_entries()
    {:noreply, schedule(state)}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp refresh_entries(state) do
    sync_entries(state, Buffer.list())
  catch
    :exit, _reason -> state
  end

  defp sync_entries(state, buffers) do
    entries =
      buffers
      |> Enum.filter(&(is_binary(&1.path) and &1.path != ""))
      |> Map.new(fn ref ->
        case Map.get(state.entries, ref.uuid) do
          %{path: path} = existing when path == ref.path ->
            {ref.uuid, %{existing | ref: ref, disk: settled_disk(existing, ref)}}

          _new_or_repointed ->
            {ref.uuid, %{ref: ref, path: ref.path, disk: first_disk(ref)}}
        end
      end)

    %{state | entries: entries}
  end

  # A buffer marked "changed on disk" and then undone back to its saved text
  # has nothing unsaved left. Forget the disk state it was marked against, so
  # the next poll reconciles it like any clean buffer and reloads it; the
  # unchanged disk would otherwise keep it stale for good, and Save would
  # write the stale text over the outside edit (QA B-199). Only on that
  # transition: a reload that fails would otherwise be retried every poll.
  defp settled_disk(%{ref: %{dirty?: true}}, %{dirty?: false, external_change: :modified}),
    do: :unknown

  defp settled_disk(%{disk: disk}, _ref), do: disk

  # A buffer that arrives already marked deleted is reconciled at the next
  # poll, not taken as settled. A tree rename moves the file and THEN repoints
  # its buffer; a poll landing in between marks it deleted, and an entry seeded
  # with the new path's disk state never cleared that: a `!` tab and "was
  # deleted on disk" for a file sitting right there (QA B-243).
  defp first_disk(%{external_change: :deleted}), do: :unknown
  defp first_disk(ref), do: disk_state(ref.path)

  defp poll_entries(state) do
    entries =
      Map.new(state.entries, fn {uuid, entry} ->
        current_disk = disk_state(entry.path)
        {uuid, reconcile(entry, current_disk)}
      end)

    %{state | entries: entries}
  end

  defp reconcile(%{disk: disk} = entry, disk), do: entry

  defp reconcile(entry, {:ok, disk_digest, content} = current_disk) do
    case Buffer.fetch(entry.ref) do
      {:ok, snapshot} ->
        buffer_content = TextFile.join(snapshot.lines, snapshot.line_ending)

        cond do
          digest(buffer_content) == disk_digest ->
            maybe_clear_conflict(snapshot)

          # The disk holds what this buffer last saved or loaded: Quillex's own
          # write, seen after the user had already typed past it.
          own_write?(snapshot, disk_digest) ->
            maybe_clear_conflict(snapshot)

          snapshot.ref.dirty? ->
            mark_conflict(snapshot.ref, :modified)

          # A deleted file's buffer is the only copy of its text (unsaved?/1).
          # A different file arriving at its path (a tree rename, a Save As,
          # another program) was reloaded over it like any clean buffer, its
          # undo history wiped (QA B-253). Its text becomes unsaved edits
          # against the file now on disk.
          snapshot.ref.external_change == :deleted ->
            {disk_lines, _ending} = TextFile.split(content)
            {:ok, _snapshot} = Buffer.dispatch(snapshot.ref, {:mark_clean, disk_lines})
            mark_conflict(snapshot.ref, :modified)

          true ->
            reload(snapshot.ref, content)
        end

      {:error, reason} ->
        Logger.debug("external file sync skipped #{entry.path}: #{inspect(reason)}")
    end

    %{entry | disk: current_disk}
  end

  defp reconcile(entry, :missing) do
    if entry.disk != :missing do
      case Buffer.fetch(entry.ref) do
        {:ok, snapshot} -> mark_conflict(snapshot.ref, :deleted)
        {:error, _reason} -> :ok
      end
    end

    %{entry | disk: :missing}
  end

  defp reconcile(entry, {:error, reason} = error) do
    if entry.disk != error do
      Logger.warning("Cannot inspect #{entry.path}: #{inspect(reason)}")

      ViewStore.show_status(
        "Cannot read #{Path.basename(entry.path)}: #{TextFile.describe_error(reason)}",
        :warning,
        entry.ref.uuid
      )

      # The disk no longer holds what the buffer shows, as for any outside
      # edit: mark it, so the tab says so after the status is gone (QA B-229).
      # No mark_conflict/2: its status would replace the more precise one.
      case Buffer.fetch(entry.ref) do
        {:ok, snapshot} -> Buffer.dispatch(snapshot.ref, {:mark_external_change, :modified})
        {:error, _reason} -> :ok
      end
    end

    %{entry | disk: error}
  end

  defp reload(ref, content) do
    {lines, ending} = TextFile.split(content)

    case Buffer.reload_if_clean(ref, lines, ending) do
      {:ok, _snapshot} ->
        ViewStore.show_status("Reloaded #{display_name(ref)} from disk", :info)

      {:error, :dirty} ->
        mark_conflict(ref, :modified)

      {:error, reason} ->
        Logger.warning("Failed to reload #{ref.path}: #{inspect(reason)}")
        ViewStore.show_status("Failed to reload #{display_name(ref)}", :warning, ref.uuid)
    end
  end

  defp mark_conflict(ref, change) do
    case Buffer.dispatch(ref, {:mark_external_change, change}) do
      {:ok, _snapshot} ->
        message =
          case change do
            :modified -> "#{display_name(ref)} changed on disk; unsaved edits preserved"
            :deleted -> "#{display_name(ref)} was deleted on disk; buffer preserved"
          end

        ViewStore.show_status(message, :warning, ref.uuid)

      {:error, reason} ->
        Logger.warning("Failed to mark external change for #{ref.path}: #{inspect(reason)}")
    end
  end

  defp own_write?(%{clean_lines: nil}, _disk_digest), do: false

  defp own_write?(snapshot, disk_digest),
    do: digest(TextFile.join(snapshot.clean_lines, snapshot.line_ending)) == disk_digest

  defp maybe_clear_conflict(%{ref: %{external_change: nil}}), do: :ok

  # The disk holds the buffer's text again: the warning that said otherwise
  # goes with the mark (QA B-232).
  defp maybe_clear_conflict(snapshot) do
    Buffer.dispatch(snapshot.ref, :clear_external_change)
    ViewStore.clear_status_about(snapshot.ref.uuid)
    :ok
  end

  defp disk_state(path) do
    case Quillex.Files.TextFile.read(path) do
      {:ok, content} -> {:ok, digest(content), content}
      {:error, :enoent} -> :missing
      # A directory took the file's name, or a file took its folder's: the
      # file is gone just the same, and the buffer may hold the only copy
      # (QA B-228, B-230).
      {:error, :eisdir} -> :missing
      {:error, :enotdir} -> :missing
      {:error, reason} -> {:error, reason}
    end
  end

  defp digest(content), do: :erlang.phash2(content)

  defp display_name(%{path: path}) when is_binary(path), do: Path.basename(path)
  defp display_name(%{name: name}), do: name

  defp schedule(%{interval_ms: interval_ms} = state)
       when is_integer(interval_ms) and interval_ms > 0 do
    %{state | timer: Process.send_after(self(), :poll, interval_ms)}
  end

  defp schedule(state), do: state
end
