defmodule Quillex.Files.WorkingCopySync do
  @moduledoc """
  Notices that a file of the compared repository changed on disk, and asks
  `Quillex.RadixCache.VcsStore` to look again. This is how an agent's edits
  reach the list of changes without a key press.

  The other watchers cannot tell it that: `NavigatorTreeSync` sees entries come
  and go but not their contents change, and `ExternalFileSync` reads only the
  files that are open. `VcsStore`'s own poll watches `.git` alone.

  It walks the repository's folder and remembers the size and times of every
  file. Nothing is read and no process is started. The folders the navigator
  hides for their size (`deps`, `_build`, `node_modules`) are not walked, so a
  change in one shows at the next refresh.

  It runs only while the mode is on: otherwise it has no timer. A walk that is
  slow is done less often, so that it never takes more than a twentieth of the
  time.
  """
  use GenServer

  alias Quillex.RadixCache.{Sources, VcsStore}

  @default_poll_ms 1_000
  @idle %{root: nil, signature: nil, poll: nil}

  @not_walked ~w(.git _build deps node_modules .elixir_ls .lexical)

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @impl true
  def init(:ok) do
    Scenic.PubSub.subscribe(Sources.vcs())
    {:ok, @idle}
  end

  @impl true
  def handle_info({{Scenic.PubSub, :data}, {:radix_vcs, vcs, _timestamp}}, state) do
    root = if vcs.active? and vcs.repo != nil, do: vcs.repo.root

    cond do
      root == state.root -> {:noreply, state}
      root == nil -> {:noreply, @idle}
      true -> {:noreply, look(%{@idle | root: root})}
    end
  end

  def handle_info({{Scenic.PubSub, :registered}, _}, state), do: {:noreply, state}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, state), do: {:noreply, state}

  def handle_info({:poll, ref}, %{poll: ref} = state), do: {:noreply, look(state)}
  def handle_info({:poll, _stale}, state), do: {:noreply, state}

  defp look(state) do
    {microseconds, signature} = :timer.tc(fn -> signature(state.root) end)
    if signature != state.signature and state.signature != nil, do: VcsStore.look_again()

    every = Application.get_env(:quillex, :working_copy_poll_ms, @default_poll_ms)
    ref = make_ref()
    Process.send_after(self(), {:poll, ref}, max(every, div(microseconds * 20, 1_000)))
    %{state | signature: signature, poll: ref}
  end

  @doc false
  # Times are whole seconds, so a second write within the second of the first
  # would look like nothing. A tree written to in the last moment is therefore
  # marked as such: the mark going away is one more change, and one more look.
  def signature(root) do
    entries = walk(root)
    newest = entries |> Enum.map(&elem(&1, 2)) |> Enum.max(fn -> 0 end)
    {:erlang.phash2(entries, 4_294_967_296), newest >= System.os_time(:second) - 1}
  end

  defp walk(folder) do
    case :file.list_dir_all(folder) do
      {:ok, names} ->
        names |> Enum.sort() |> Enum.flat_map(&entry(:filename.join(folder, &1)))

      # Gone since it was listed, or not ours to read: the entry above said so.
      {:error, _reason} ->
        []
    end
  end

  # Links are not followed: git does not follow them either.
  defp entry(path) do
    with {:ok, info} <- :file.read_link_info(path, [:raw, time: :posix]) do
      case File.Stat.from_record(info) do
        %{type: :directory} -> if Path.basename(path) in @not_walked, do: [], else: walk(path)
        stat -> [{path, stat.size, stat.mtime, stat.ctime, stat.inode}]
      end
    else
      # Gone since its folder was listed.
      {:error, _reason} -> []
    end
  end
end
