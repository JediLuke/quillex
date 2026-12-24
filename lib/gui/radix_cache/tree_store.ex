defmodule Quillex.RadixCache.TreeStore do
  @moduledoc """
  The files there are, changed or not, for the list of changes to show them in
  when "Show unmodified files" is on. Off, or outside the mode, nothing here
  runs and nothing is read.

  It follows `Quillex.RadixCache.VcsStore` and publishes on `Sources.tree/0`:

      %{
        folders: %{"lib/" => [{"calc.ex", :file}, {"gui", :folder}]},   # "" is the root
        found: nil | %{filter: String.t(), paths: [path], more?: boolean},
        looking?: boolean                # a filter is on, and `found` is to come
      }

  They are the files the file navigator shows (`Quillex.Utils.FileTree`): those of
  the working copy as they are on disk, or of the revision when two are compared.

  ## A large project

  Only the folders that are open in the list are read, each on its own, in a task.
  Every two seconds those of the working copy are looked at again, and read again if
  their time has changed. The whole project is walked for a filter alone, once for
  as long as there is one, and no more than 500 files are said to match it.
  """
  use GenServer

  require Logger

  alias Quillex.GUI.ChangesPaneModel
  alias Quillex.RadixCache.Sources
  alias Quillex.Utils.FileTree
  alias Quillex.VCS.Error

  @poll_ms 2_000
  @most_found 500

  @initial %{folders: %{}, found: nil, looking?: false}

  @nothing %{
    asked: nil,
    # When each folder was last changed, and when it was read.
    stamps: %{},
    reading: nil,
    again?: false,
    walking: nil,
    files: nil,
    poll: nil
  }

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @doc "The retained snapshot (instant ETS read)."
  def get_state, do: Scenic.PubSub.get(Sources.tree())

  @doc "The snapshot while there is nothing to show."
  def initial, do: @initial

  @doc "Block until nothing is being read (tests)."
  def await_idle(timeout \\ 5_000), do: GenServer.call(__MODULE__, :await_idle, timeout)

  # ── GenServer ──

  @impl true
  def init(:ok) do
    {:ok, _} = Scenic.PubSub.register(Sources.tree(), description: "The files there are")
    Scenic.PubSub.publish(Sources.tree(), @initial)
    Scenic.PubSub.subscribe(Sources.vcs())
    {:ok, Map.merge(@nothing, %{view: @initial, waiters: []})}
  end

  @impl true
  def handle_call(:await_idle, from, state),
    do: {:noreply, notify_waiters(%{state | waiters: [from | state.waiters]})}

  @impl true
  def handle_info({{Scenic.PubSub, :data}, {:radix_vcs, vcs, _ts}}, state),
    do: {:noreply, state |> ask(asked(vcs)) |> notify_waiters()}

  def handle_info({{Scenic.PubSub, :registered}, _}, state), do: {:noreply, state}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, state), do: {:noreply, state}

  def handle_info({:poll, ref}, %{poll: ref} = state),
    do: {:noreply, state |> read() |> schedule_poll()}

  def handle_info({:poll, _stale}, state), do: {:noreply, state}

  def handle_info({ref, result}, %{reading: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, state |> put_folders(result) |> done_reading()}
  end

  def handle_info({ref, result}, %{walking: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, state |> put_files(result) |> notify_waiters()}
  end

  def handle_info({ref, _late_result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, state}
  end

  # The task has said why in the log.
  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{reading: %Task{ref: ref}} = state),
    do: {:noreply, done_reading(state)}

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{walking: %Task{ref: ref}} = state),
    do: {:noreply, state |> put_files({:ok, []}) |> notify_waiters()}

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}

  # ── What is asked for ──

  defp asked(%{active?: true, view: %{show_unmodified?: true}, repo: %{} = repo} = vcs) do
    case vcs.comparison do
      %{left: nil} -> nil
      %{target: :working_copy} -> asked(vcs, repo, :working_copy)
      # Still being looked up.
      %{right: nil} -> nil
      %{right: %{id: id}} -> asked(vcs, repo, {:rev, id})
    end
  end

  defp asked(_vcs), do: nil

  defp asked(vcs, repo, of) do
    folders = MapSet.new(["" | ChangesPaneModel.open_folders(vcs)])
    %{of: {repo, of}, folders: folders, filter: vcs.view.filter}
  end

  defp ask(%{asked: asked} = state, asked), do: state

  defp ask(state, nil), do: state |> stop() |> publish(@initial)

  defp ask(%{asked: %{of: of} = before} = state, %{of: of} = asked) do
    state = %{state | asked: asked}
    state = if asked.folders != before.folders, do: read(state), else: state
    if asked.filter != before.filter, do: find(state), else: state
  end

  # Another project or another revision. What is on show stays until it is read.
  defp ask(state, asked), do: %{stop(state) | asked: asked} |> read() |> find() |> schedule_poll()

  defp stop(state) do
    for %Task{} = task <- [state.reading, state.walking], do: Task.shutdown(task, :brutal_kill)
    Map.merge(state, @nothing)
  end

  defp schedule_poll(%{asked: %{of: {_repo, :working_copy}}} = state) do
    ref = make_ref()

    Process.send_after(
      self(),
      {:poll, ref},
      Application.get_env(:quillex, :vcs_poll_ms, @poll_ms)
    )

    %{state | poll: ref}
  end

  # A revision does not change.
  defp schedule_poll(state), do: state

  defp task(fun), do: Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fun)

  # ── The folders that are open ──

  defp read(%{reading: %Task{}} = state), do: %{state | again?: true}

  defp read(%{asked: %{of: {repo, of}, folders: folders}, stamps: stamps} = state),
    do: %{state | reading: task(fn -> changed_folders(of, repo, folders, stamps) end)}

  defp done_reading(%{again?: true} = state), do: read(%{state | reading: nil, again?: false})
  defp done_reading(state), do: notify_waiters(%{state | reading: nil})

  # Those that are not known as they are: %{folder => {stamp, entries}}.
  defp changed_folders(:working_copy, repo, folders, stamps) do
    now = System.os_time(:second)

    for folder <- folders,
        path = Path.join(repo.root, folder),
        changed = changed_at(path),
        # A time is a whole second, in which more can happen after it was read.
        not match?({^changed, read_at} when read_at > changed + 1, stamps[folder]),
        into: %{},
        do: {folder, {{changed, now}, FileTree.entries(path)}}
  end

  defp changed_folders({:rev, id}, repo, folders, stamps) do
    case Enum.reject(folders, &is_map_key(stamps, &1)) do
      [] ->
        %{}

      unread ->
        with {:ok, inside} <- repo.impl.folders(repo, id, unread) do
          Map.new(inside, fn {folder, entries} ->
            shown = for {name, kind} <- entries, FileTree.shown?(name, kind), do: {name, kind}
            {folder, {:read, shown}}
          end)
        end
    end
  end

  # Gone, it has nothing in it, and may come back.
  defp changed_at(path) do
    case File.stat(path, time: :posix) do
      {:ok, %{mtime: time}} -> time
      {:error, _gone} -> 0
    end
  end

  defp put_folders(state, {:error, %Error{} = error}), do: failed(state, error)

  # The first answer for a project replaces what another one's was.
  defp put_folders(%{stamps: stamps, asked: %{folders: asked}} = state, read) do
    before = if stamps == %{}, do: %{}, else: state.view.folders
    entries = Map.new(read, fn {folder, {_stamp, entries}} -> {folder, entries} end)
    now = Map.new(read, fn {folder, {stamp, _entries}} -> {folder, stamp} end)
    asked = MapSet.to_list(asked)

    %{state | stamps: stamps |> Map.merge(now) |> Map.take(asked)}
    |> publish(%{state.view | folders: before |> Map.merge(entries) |> Map.take(asked)})
  end

  # VcsStore asks the same repository, and says it to the user.
  defp failed(state, error) do
    Logger.warning("The files could not be listed: #{error.message}")
    state
  end

  # ── The files a filter finds ──

  defp find(%{asked: %{filter: ""}} = state) do
    if state.walking, do: Task.shutdown(state.walking, :brutal_kill)
    publish(%{state | walking: nil, files: nil}, %{state.view | found: nil, looking?: false})
  end

  defp find(%{files: nil, walking: nil, asked: %{of: {repo, of}}} = state) do
    state = %{state | walking: task(fn -> files(of, repo) end)}
    publish(state, %{state.view | looking?: true})
  end

  # It looks for whatever the filter is when it is there.
  defp find(%{files: nil} = state), do: state

  defp find(%{files: files, asked: %{filter: filter}} = state) do
    wanted = String.downcase(filter)

    found =
      files
      |> Stream.filter(fn {_path, name} -> String.contains?(name, wanted) end)
      |> Enum.take(@most_found + 1)
      |> Enum.map(&elem(&1, 0))

    {paths, more} = Enum.split(found, @most_found)
    found = %{filter: filter, paths: paths, more?: more != []}
    publish(state, %{state.view | found: found, looking?: false})
  end

  defp files(:working_copy, repo), do: {:ok, repo.root |> FileTree.files() |> named()}

  defp files({:rev, id}, repo) do
    with {:ok, paths} <- repo.impl.files(repo, id),
         do: {:ok, paths |> Enum.filter(&shown?/1) |> named()}
  end

  defp named(paths), do: for(path <- paths, do: {path, String.downcase(path)})

  defp shown?(path) do
    {folders, [name]} = path |> Path.split() |> Enum.split(-1)
    FileTree.shown?(name, :file) and Enum.all?(folders, &FileTree.shown?(&1, :folder))
  end

  defp put_files(state, {:ok, files}), do: find(%{state | walking: nil, files: files})

  defp put_files(state, {:error, %Error{} = error}),
    do: state |> failed(error) |> put_files({:ok, []})

  # ── Telling ──

  defp publish(%{view: view} = state, view), do: state

  defp publish(state, view) do
    Scenic.PubSub.publish(Sources.tree(), view)
    %{state | view: view}
  end

  defp notify_waiters(%{reading: nil, walking: nil} = state) do
    Enum.each(state.waiters, &GenServer.reply(&1, :ok))
    %{state | waiters: []}
  end

  defp notify_waiters(state), do: state
end
