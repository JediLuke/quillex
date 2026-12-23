defmodule Quillex.RadixCache.VcsStore do
  @moduledoc """
  The version control RadixCache store: what is being compared with what, and
  the files that differ, published as a full snapshot on the retained
  `:radix_vcs` source.

  It is idle until `enter/0`: no process has been started, no timer is running
  and nothing has been read. `leave/0` returns it to that.

  Speaks `Quillex.VCS` only; which system answers is not known here.

  ## Snapshot

      %{
        active?: boolean,                # is the mode on
        repo: Quillex.VCS.Repo | nil,
        availability: :unknown | :ok | :no_repository | {:unavailable, VCS.Error},
        capabilities: MapSet of atoms,
        status: Quillex.VCS.Status | nil,
        comparison: %{
          base: revspec | nil,           # as chosen, or the default; nil: ask
          target: :working_copy | revspec,
          mode: :since_branching | :direct,        # the mode IN FORCE, see below
          left: VCS.Revision | nil,      # the revision really on the left
          right: VCS.Revision | nil,     # nil when the target is the working copy
          note: nil | {:no_common_ancestor | :shallow | :base_gone, map}
        },
        options: %{algorithm:, whitespace:, ignore_blank_lines:, intraline:,
                   renames:, include_untracked:},
        view: %{layout: :list | :tree, filter:, sort:, collapsed: MapSet},
        changes: [VCS.Change],           # every one; filtering is the pane's job
        totals: %{files:, added:, removed:},
        load: :idle | :loading | {:error, VCS.Error},
        selected: path | nil,
        touched: MapSet of paths,        # changed since they were last selected
        refs: nil                        # for a picker; see load_refs/0
            | :loading
            | {:ok, %{refs: [VCS.Ref], behind: %{name => commits},
                      default: name | nil}}     # the base when none is chosen
            | {:error, VCS.Error}
      }

  While `load` is `:loading`, `changes` and `comparison.left` are still the
  previous answer, for the pane to fade.

  When two histories share nothing, "since branching" has no meaning. The mode
  in the snapshot is then `:direct` and the note says why, so the comparison on
  screen is always the one named. The user's own choice is remembered and comes
  back with a base that allows it.
  """
  use GenServer

  alias Quillex.Diff.Options
  alias Quillex.RadixCache.{Sources, ViewStore}
  alias Quillex.VCS
  alias Quillex.VCS.Error

  @poll_ms 2_000

  @no_totals %{files: 0, added: 0, removed: 0}

  @no_comparison %{
    base: nil,
    target: :working_copy,
    mode: :since_branching,
    left: nil,
    right: nil,
    note: nil
  }

  @initial %{
    active?: false,
    repo: nil,
    availability: :unknown,
    capabilities: MapSet.new(),
    status: nil,
    comparison: @no_comparison,
    options: %{
      algorithm: :patience,
      whitespace: :all,
      ignore_blank_lines: false,
      intraline: true,
      renames: true,
      include_untracked: true
    },
    view: %{layout: :list, filter: "", sort: :path, collapsed: MapSet.new()},
    changes: [],
    totals: @no_totals,
    load: :idle,
    selected: nil,
    touched: MapSet.new(),
    refs: nil
  }

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  # ── Selectors ──

  @doc "The retained snapshot (instant ETS read)."
  def get_state, do: Scenic.PubSub.get(Sources.vcs())

  @doc "The snapshot before anything has happened."
  def initial, do: @initial

  # Setting => where it is kept in the snapshot.
  @saved %{
    vcs_algorithm: [:options, :algorithm],
    vcs_whitespace: [:options, :whitespace],
    vcs_ignore_blank_lines: [:options, :ignore_blank_lines],
    vcs_intraline: [:options, :intraline],
    vcs_include_untracked: [:options, :include_untracked],
    vcs_changes_view: [:view, :layout]
  }

  @doc """
  A snapshot's part of "Save Settings as Default": how the user likes to
  compare. What is compared is not in it. A stale base is worse than none.
  """
  def saved_settings(snapshot),
    do: Map.new(@saved, fn {setting, where} -> {setting, get_in(snapshot, where)} end)

  defp with_settings(snapshot, settings) do
    for {setting, where} <- @saved, is_map_key(settings, setting), reduce: snapshot do
      snapshot -> put_in(snapshot, where, settings[setting])
    end
  end

  @doc "The snapshot's options as the diff engine takes them."
  @spec diff_options(map()) :: Options.t()
  def diff_options(%{algorithm: _, whitespace: _, ignore_blank_lines: _} = options),
    do: struct!(Options, Map.take(options, [:algorithm, :whitespace, :ignore_blank_lines]))

  # ── Actions (casts — never block the GUI) ──

  @doc "Turn the mode on for the project folder the file navigator shows."
  def enter, do: enter(ViewStore.get_state().file_nav_path)

  @doc "Turn the mode on for `folder`. A different folder starts a new comparison."
  def enter(folder) when is_binary(folder), do: GenServer.cast(__MODULE__, {:enter, folder})

  @doc "Turn the mode off: stop whatever is running, and the poll."
  def leave, do: GenServer.cast(__MODULE__, :leave)

  @doc "Compare against `revspec`; nil goes back to the repository's default."
  def set_base(revspec) when is_binary(revspec) or is_nil(revspec),
    do: GenServer.cast(__MODULE__, {:compare, %{base: revspec}})

  @doc "What is compared with the base: `:working_copy`, or a revspec."
  def set_target(target) when is_binary(target) or target == :working_copy,
    do: GenServer.cast(__MODULE__, {:compare, %{target: target}})

  @doc "Compare with the point the branch left the base, or with the base itself."
  def set_mode(mode) when mode in [:since_branching, :direct],
    do: GenServer.cast(__MODULE__, {:compare, %{mode: mode}})

  @doc "Set one of the snapshot's `options`. All but `:intraline` compare again."
  def set_option(option, value) do
    if not valid_option?(option, value),
      do: raise(ArgumentError, "not an option: #{inspect(option)}, #{inspect(value)}")

    GenServer.cast(__MODULE__, {:set_option, option, value})
  end

  defp valid_option?(:algorithm, value), do: value in Options.algorithms()
  defp valid_option?(:whitespace, value), do: value in Options.whitespace_choices()

  defp valid_option?(option, value)
       when option in [:ignore_blank_lines, :intraline, :renames, :include_untracked],
       do: is_boolean(value)

  defp valid_option?(_option, _value), do: false

  @doc "Set one of the snapshot's `view` fields: how the list is drawn."
  def set_view(field, value) when field in [:layout, :filter, :sort, :collapsed],
    do: GenServer.cast(__MODULE__, {:set_view, field, value})

  @doc "Show a file's comparison, by its path in the repository. nil shows none."
  def select(path) when is_binary(path) or is_nil(path),
    do: GenServer.cast(__MODULE__, {:select, path})

  @doc """
  Show no comparison any more, if `path`'s is the one that is shown. Whoever
  lets go of a file may be behind someone who has just chosen another.
  """
  def deselect(path) when is_binary(path), do: GenServer.cast(__MODULE__, {:deselect, path})

  @doc """
  Read the names there are to compare with into `refs`, with how many commits
  behind HEAD each branch it contains is. Read again every time: they move.
  """
  def load_refs, do: GenServer.cast(__MODULE__, :load_refs)

  @doc "Compare again now. Does nothing while the mode is off."
  def refresh, do: GenServer.cast(__MODULE__, :refresh)

  @doc """
  As `refresh/0`, for when a file may have changed and nobody asked: nothing is
  published unless the answer is another one, so the list does not flicker.
  """
  def look_again, do: GenServer.cast(__MODULE__, :look_again)

  @doc "Synchronous heartbeat: returns once every earlier cast has been processed."
  def sync, do: GenServer.call(__MODULE__, :sync)

  @doc "Block until nothing is being compared or read (tests)."
  def await_idle(timeout \\ 5_000), do: GenServer.call(__MODULE__, :await_idle, timeout)

  # ── GenServer ──

  @impl true
  def init(:ok) do
    Scenic.PubSub.register(Sources.vcs())
    view = with_settings(@initial, Quillex.SettingsFile.load())
    Scenic.PubSub.publish(Sources.vcs(), view)

    {:ok,
     %{
       view: view,
       folder: nil,
       # The mode asked for, which a missing common ancestor can override.
       mode: @initial.comparison.mode,
       task: nil,
       refs_task: nil,
       # What the running task was asked, and what the list on show answers.
       request: nil,
       answered: nil,
       fingerprint: nil,
       poll: nil,
       waiters: []
     }}
  end

  @impl true
  def handle_call(:sync, _from, state), do: {:reply, :ok, state}

  def handle_call(:await_idle, _from, %{task: nil, refs_task: nil} = state),
    do: {:reply, :ok, state}

  def handle_call(:await_idle, from, state),
    do: {:noreply, %{state | waiters: [from | state.waiters]}}

  @impl true
  def handle_cast({:enter, folder}, state) do
    state = if folder == state.folder, do: state, else: start_over(state, folder)

    {:noreply, state |> put_view(%{active?: true}) |> schedule_poll() |> run()}
  end

  def handle_cast(:leave, state) do
    state = state |> cancel_task() |> cancel_refs() |> cancel_poll()

    {:noreply,
     state
     |> put_view(%{active?: false, load: :idle, selected: nil, touched: MapSet.new(), refs: nil})
     |> publish()
     |> notify_waiters()}
  end

  def handle_cast({:compare, %{mode: mode}}, state) do
    comparison = %{state.view.comparison | mode: mode}
    {:noreply, run_or_publish(put_view(%{state | mode: mode}, %{comparison: comparison}))}
  end

  def handle_cast({:compare, chosen}, state) do
    comparison = Map.merge(state.view.comparison, chosen)
    {:noreply, state |> put_view(%{comparison: comparison}) |> run_or_publish()}
  end

  def handle_cast({:set_option, option, value}, state) do
    unchanged? = Map.fetch!(state.view.options, option) == value
    state = put_view(state, %{options: Map.put(state.view.options, option, value)})

    cond do
      unchanged? -> {:noreply, state}
      # Drawn differently, compared the same.
      option == :intraline -> {:noreply, publish(state)}
      true -> {:noreply, run_or_publish(state)}
    end
  end

  def handle_cast({:set_view, field, value}, state),
    do: {:noreply, state |> put_view(%{view: %{state.view.view | field => value}}) |> publish()}

  def handle_cast({:select, path}, state) do
    touched = MapSet.delete(state.view.touched, path)
    {:noreply, state |> put_view(%{selected: path, touched: touched}) |> publish()}
  end

  def handle_cast({:deselect, path}, %{view: %{selected: path}} = state),
    do: {:noreply, state |> put_view(%{selected: nil}) |> publish()}

  def handle_cast({:deselect, _path}, state), do: {:noreply, state}

  def handle_cast(:load_refs, %{view: %{active?: true, repo: %VCS.Repo{} = repo}} = state) do
    head = state.view.status && state.view.status.head
    state = cancel_refs(state)

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn -> read_refs(repo, head) end)

    {:noreply, %{state | refs_task: task} |> put_view(%{refs: :loading}) |> publish()}
  end

  # Nothing to read them from.
  def handle_cast(:load_refs, state), do: {:noreply, state}

  def handle_cast(:refresh, %{view: %{active?: false}} = state), do: {:noreply, state}
  def handle_cast(:refresh, state), do: {:noreply, run(state)}

  def handle_cast(:look_again, %{view: %{active?: false}} = state), do: {:noreply, state}
  # Whoever is waiting for the running comparison is still waiting for this one.
  def handle_cast(:look_again, %{view: %{load: :loading}} = state), do: {:noreply, run(state)}
  def handle_cast(:look_again, state), do: {:noreply, start_task(state)}

  @impl true
  def handle_info({:poll, ref}, %{poll: ref} = state) do
    state = schedule_poll(state)
    {:noreply, if(moved?(state), do: run(state), else: state)}
  end

  def handle_info({:poll, _stale}, state), do: {:noreply, state}

  # The comparison finished. Only the current one is published: a superseded
  # task's answer belongs to a question nobody is asking any more.
  def handle_info({ref, result}, %{task: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])

    before = state.view
    state = put_answer(%{state | task: nil}, result)
    state = if state.view == before, do: state, else: publish(state)
    {:noreply, notify_waiters(state)}
  end

  def handle_info({ref, result}, %{refs_task: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])

    {:noreply,
     %{state | refs_task: nil} |> put_view(%{refs: result}) |> publish() |> notify_waiters()}
  end

  def handle_info({ref, _late_result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task: %Task{ref: ref}} = state) do
    state = put_error(%{state | task: nil}, crash(reason))
    {:noreply, state |> publish() |> notify_waiters()}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{refs_task: %Task{ref: ref}} = state) do
    state = put_view(%{state | refs_task: nil}, %{refs: {:error, crash(reason)}})
    {:noreply, state |> publish() |> notify_waiters()}
  end

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}

  defp crash(reason) do
    detail = Exception.format_exit(reason)
    [message | _] = String.split(detail, "\n", parts: 2)
    %Error{kind: :failed, message: message, detail: detail}
  end

  # Runs in the task. Before the first commit HEAD contains nothing.
  defp read_refs(repo, head) do
    with {:ok, refs} <- repo.impl.refs(repo),
         {:ok, behind} <- if(head, do: repo.impl.ancestors(repo), else: {:ok, %{}}),
         {:ok, default} <- base(%{base: nil, repo: repo}),
         do: {:ok, %{refs: refs, behind: behind, default: default}}
  end

  # ── Running a comparison ──

  defp run_or_publish(%{view: %{active?: true}} = state), do: run(state)
  defp run_or_publish(state), do: publish(state)

  defp run(state), do: state |> start_task() |> put_view(%{load: :loading}) |> publish()

  defp start_task(state) do
    state = cancel_task(state)

    request = %{
      folder: state.folder,
      repo: state.view.repo,
      base: state.view.comparison.base,
      target: state.view.comparison.target,
      mode: state.mode,
      options: state.view.options
    }

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn -> compare(request) end)

    %{state | task: task, request: request}
  end

  # Everything below here to `put_answer` runs in the task.

  defp compare(%{repo: nil} = request) do
    case VCS.detect(request.folder) do
      {:ok, repo} -> compare(%{request | repo: repo})
      :none -> :no_repository
      {:error, error} -> {:unavailable, error}
    end
  end

  defp compare(%{repo: repo} = request) do
    # Taken first: whatever moves while the rest is read shows at the next poll.
    fingerprint = repo.impl.fingerprint(repo)

    with {:ok, status} <- repo.impl.status(repo),
         {:ok, base} <- base(request),
         {:ok, comparison} <- sides(request, base, status),
         {:ok, changes} <- changes(request, comparison) do
      {:ok,
       %{
         repo: repo,
         availability: :ok,
         capabilities: repo.impl.capabilities(repo),
         status: status,
         comparison: comparison,
         changes: changes,
         totals: totals(changes)
       }, fingerprint}
    else
      {:error, error} -> {:error, repo, error}
    end
  end

  defp base(%{base: nil, repo: repo}) do
    case repo.impl.default_base(repo) do
      :none -> {:ok, nil}
      found_or_failed -> found_or_failed
    end
  end

  defp base(%{base: chosen}), do: {:ok, chosen}

  # No base to compare with is something to ask the user, not an error.
  defp sides(request, nil, _status),
    do: {:ok, %{@no_comparison | target: request.target, mode: request.mode}}

  defp sides(%{repo: repo} = request, base, status) do
    comparison = %{@no_comparison | base: base, target: request.target, mode: request.mode}

    case repo.impl.resolve(repo, base) do
      {:ok, revision} ->
        with {:ok, right} <- right(repo, request.target),
             do: left(repo, comparison, revision, right, status)

      {:error, %Error{kind: :bad_revision}} ->
        {:ok, %{comparison | note: {:base_gone, %{base: base}}}}

      {:error, _error} = error ->
        error
    end
  end

  defp right(_repo, :working_copy), do: {:ok, nil}
  defp right(repo, revspec), do: repo.impl.resolve(repo, revspec)

  defp left(_repo, %{mode: :direct} = comparison, base, right, _status),
    do: {:ok, %{comparison | left: base, right: right}}

  defp left(repo, %{mode: :since_branching} = comparison, base, right, status) do
    case fork_point(repo, base, right || status.head) do
      {:ok, fork} ->
        {:ok, %{comparison | left: fork, right: right}}

      :none ->
        reason = if status.shallow?, do: :shallow, else: :no_common_ancestor
        note = {reason, %{base: comparison.base, target: comparison.target}}
        {:ok, %{comparison | left: base, right: right, mode: :direct, note: note}}

      {:error, _error} = error ->
        error
    end
  end

  # Before the first commit there is no history to have branched from.
  defp fork_point(_repo, _base, nil), do: :none
  defp fork_point(repo, base, tip), do: repo.impl.fork_point(repo, base.id, tip.id)

  defp changes(_request, %{left: nil}), do: {:ok, []}

  defp changes(%{repo: repo, options: options}, comparison) do
    to = if comparison.right, do: {:rev, comparison.right.id}, else: :working_copy

    repo.impl.changes(repo, {:rev, comparison.left.id}, to,
      diff: diff_options(options),
      renames: options.renames,
      include_untracked: options.include_untracked
    )
  end

  # Files whose lines were not counted add nothing.
  defp totals(changes) do
    counted = Enum.reject(changes, &is_nil(&1.added))

    %{
      files: length(changes),
      added: Enum.sum_by(counted, & &1.added),
      removed: Enum.sum_by(counted, & &1.removed)
    }
  end

  # ── Taking the answer ──

  defp put_answer(state, {:ok, found, fingerprint}) do
    answered = {found.comparison.left, found.comparison.right, state.request.options}

    # Only the same question asked again can say that a file has changed.
    touched =
      if answered == state.answered,
        do: MapSet.union(state.view.touched, touched(state.view, found.changes)),
        else: MapSet.new()

    %{state | fingerprint: fingerprint, answered: answered}
    |> put_view(Map.merge(found, %{load: :idle, touched: touched}))
  end

  defp put_answer(state, :no_repository),
    do: state |> forget_repo() |> put_view(%{availability: :no_repository, load: :idle})

  defp put_answer(state, {:unavailable, error}) do
    state
    |> forget_repo()
    |> put_view(%{availability: {:unavailable, error}, load: {:error, error}})
  end

  defp put_answer(state, {:error, repo, error}),
    do: state |> put_view(%{repo: repo, availability: :ok}) |> put_error(error)

  # The list is cleared, not kept: it would be read as the answer.
  defp put_error(state, error) do
    %{state | answered: nil}
    |> put_view(%{
      load: {:error, error},
      changes: [],
      totals: @no_totals,
      comparison: %{state.view.comparison | left: nil, right: nil, note: nil}
    })
  end

  defp forget_repo(state) do
    %{state | answered: nil, fingerprint: nil}
    |> put_view(
      Map.take(@initial, [:repo, :capabilities, :status, :comparison, :changes, :totals])
    )
  end

  defp touched(%{changes: before, selected: selected}, changes) do
    before = Map.new(before, &{&1.path, &1})

    for change <- changes,
        change.path != selected,
        before[change.path] != change,
        into: MapSet.new(),
        do: change.path
  end

  # ── Internals ──

  # Options and the list's layout are the user's, not the repository's.
  defp start_over(state, folder) do
    state = state |> cancel_task() |> cancel_refs()

    %{state | folder: folder, mode: @initial.comparison.mode, answered: nil, fingerprint: nil}
    |> put_view(%{@initial | options: state.view.options, view: state.view.view})
  end

  defp moved?(%{task: nil, fingerprint: fingerprint, view: %{repo: %VCS.Repo{} = repo}})
       when fingerprint != nil,
       do: repo.impl.fingerprint(repo) != fingerprint

  # Nothing to compare with yet, or an answer is already on its way.
  defp moved?(_state), do: false

  defp schedule_poll(state) do
    ref = make_ref()

    Process.send_after(
      self(),
      {:poll, ref},
      Application.get_env(:quillex, :vcs_poll_ms, @poll_ms)
    )

    %{state | poll: ref}
  end

  defp cancel_poll(state), do: %{state | poll: nil}

  defp cancel_task(%{task: nil} = state), do: state

  # Git.Exec sees its caller go and stops the process it was waiting for.
  defp cancel_task(%{task: task} = state) do
    Task.shutdown(task, :brutal_kill)
    %{state | task: nil}
  end

  defp cancel_refs(%{refs_task: nil} = state), do: state

  defp cancel_refs(%{refs_task: task} = state) do
    Task.shutdown(task, :brutal_kill)
    %{state | refs_task: nil}
  end

  defp notify_waiters(%{task: nil, refs_task: nil, waiters: waiters} = state) do
    Enum.each(waiters, &GenServer.reply(&1, :ok))
    %{state | waiters: []}
  end

  defp notify_waiters(state), do: state

  defp put_view(state, fields), do: %{state | view: Map.merge(state.view, fields)}

  # The single commit point.
  defp publish(state) do
    Scenic.PubSub.publish(Sources.vcs(), state.view)
    state
  end
end
