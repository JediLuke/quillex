defmodule Quillex.RadixCache.BisectStore do
  @moduledoc """
  The bisect RadixCache store: the search for the commit that broke something, as
  the panel shows it, on the retained `:radix_bisect` source.

  Idle until `VcsStore` is on. The search itself is in the repository
  (`Quillex.VCS.Bisect`) and is read from there: this store can crash, or the
  editor be closed, and it goes on where it was. One thing is done at a time, and
  what is asked for meanwhile is dropped: an answer is about the commit on show.

  ## Snapshot

      %{
        phase: :none
             | :offered,       # there is one from before: resume/0 or stop/0
             | :going,
             | :watching,      # a terminal's, in the user's own folder: only shown
        session: Quillex.VCS.Bisect | nil,
        panel?: boolean,       # close_panel/0 puts it away; the search stays
        doing: nil | :starting | :resuming | :good | :bad | :skip | :undoing |
               :stopping | :cancelling,
        refused: nil | String.t(),           # why start/2 did nothing
        asking?: boolean,                    # waits for answer_trust/1
        news: nil | %{id: integer, ok?: boolean, message: String.t()},
        run: nil | %{command:, prepare:,     # the last that was run
                     state: :running | :done | :cancelled | {:failed, message}}
      }

  ## A command that answers

  `run/2` runs a command of the user's in the copy, at each commit, and takes its
  exit status for the answer as `git bisect run` does: 0 is good, 125 is no answer,
  anything else below 126 is bad. Two things are not as there. A command that
  could not be run (126, 127), or was killed (128 and up), says nothing about the
  commit, so the run ends and the search stays where it is. And there can be a
  second command to prepare the commit with; one that cannot be prepared is
  skipped.

  What they print goes to a tab that cannot be edited, a few times a second.
  """
  use GenServer

  alias Quillex.Buffer
  alias Quillex.Buffer.BufferManager
  alias Quillex.RadixCache.{Sources, VcsStore}
  alias Quillex.UserCommand
  alias Quillex.VCS.{Bisect, Error, Trust}

  @initial %{
    phase: :none,
    session: nil,
    panel?: false,
    doing: nil,
    refused: nil,
    asking?: false,
    news: nil,
    run: nil
  }

  @output_name "bisect output"
  @show_output_ms 200
  # The end of what was printed is what is read.
  @output_bytes 200_000

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @doc "The retained snapshot (instant ETS read)."
  def get_state, do: Scenic.PubSub.get(Sources.bisect())

  @doc "The snapshot before anything has happened."
  def initial, do: @initial

  # ── Actions (casts — never block the GUI) ──

  @doc "Search between two revisions, by name. `refused` says why not."
  def start(bad, good) when is_binary(bad) and is_binary(good),
    do: GenServer.cast(__MODULE__, {:start, bad, good})

  @doc "Whoever was choosing has stopped."
  def stop_choosing, do: GenServer.cast(__MODULE__, :stop_choosing)

  @doc "The answer to `asking?`, as `VcsStore.answer_trust/1`."
  def answer_trust(allowed?) when is_boolean(allowed?),
    do: GenServer.cast(__MODULE__, {:answer_trust, allowed?})

  @doc "Go on with the one that is offered."
  def resume, do: GenServer.cast(__MODULE__, :resume)

  @doc "The answer for the commit in question."
  def mark(answer) when answer in [:good, :bad, :skip],
    do: GenServer.cast(__MODULE__, {:mark, answer})

  @doc "Take back the last answer."
  def undo, do: GenServer.cast(__MODULE__, :undo)

  @doc "End it: the copy is deleted, and what was compared before is compared again."
  def stop, do: GenServer.cast(__MODULE__, :stop)

  @doc "Let a command answer, after another (or \"\") has prepared the commit."
  def run(command, prepare) when is_binary(command) and is_binary(prepare),
    do: GenServer.cast(__MODULE__, {:run, command, prepare})

  @doc "Stop the command. The search stays at the commit it was at."
  def cancel_run, do: GenServer.cast(__MODULE__, :cancel_run)

  @doc "Bring what the last run printed to the front."
  def show_output, do: GenServer.cast(__MODULE__, :show_output)

  def open_panel, do: GenServer.cast(__MODULE__, {:panel, true})
  def close_panel, do: GenServer.cast(__MODULE__, {:panel, false})

  @doc "Block until nothing is being done or run (tests)."
  def await_idle(timeout \\ 5_000), do: GenServer.call(__MODULE__, :await_idle, timeout)

  # ── GenServer ──

  @impl true
  def init(:ok) do
    Scenic.PubSub.register(Sources.bisect())
    Scenic.PubSub.publish(Sources.bisect(), @initial)
    Scenic.PubSub.subscribe(Sources.vcs())

    {:ok,
     %{
       view: @initial,
       # Of VcsStore's snapshot: the repository while the mode is on, and what git
       # said of it last.
       repo: nil,
       status: nil,
       # What is being done, {kind, task}; reading is no news to anybody.
       job: nil,
       # To read once that is done.
       stale?: false,
       # The step that is being run, and the process that has the command.
       step: nil,
       runner: nil,
       # To do once a cancelled command has gone.
       then: nil,
       # What waits for answer_trust/1: {bad, good}.
       asked_for: nil,
       output: %{ref: nil, text: "", timer: nil},
       waiters: []
     }}
  end

  @impl true
  def handle_call(:await_idle, from, state),
    do: {:noreply, notify_waiters(%{state | waiters: [from | state.waiters]})}

  @impl true
  def handle_cast({:start, bad, good}, %{job: nil, view: %{phase: :none}} = state)
      when state.repo != nil do
    repo = state.repo
    trusted? = Trust.trusted?(repo.root)

    state = put_view(state, %{refused: nil})

    {:noreply,
     do_job(%{state | asked_for: {bad, good}}, :starting, fn ->
       with {:ok, range} <- repo.impl.bisect_range(repo, bad, good) do
         if trusted?, do: repo.impl.bisect_start(repo, range), else: :ask
       end
     end)}
  end

  # The repository has not been read yet, or there is a search in it: that is said.
  def handle_cast({:start, _bad, _good}, %{view: view} = state) do
    refused =
      if view.phase == :none,
        do: "The repository is still being read",
        else: "A bisect is already going on in this repository"

    {:noreply, state |> put_view(%{refused: refused}) |> publish()}
  end

  def handle_cast(:stop_choosing, %{view: %{refused: nil}} = state), do: {:noreply, state}

  def handle_cast(:stop_choosing, state),
    do: {:noreply, state |> put_view(%{refused: nil}) |> publish()}

  def handle_cast({:answer_trust, _allowed?}, %{view: %{asking?: false}} = state),
    do: {:noreply, state}

  def handle_cast({:answer_trust, allowed?}, %{asked_for: {bad, good}} = state) do
    state = put_view(%{state | asked_for: nil}, %{asking?: false})

    if allowed? do
      :ok = Trust.trust(state.repo.root)
      handle_cast({:start, bad, good}, state)
    else
      {:noreply, publish(state)}
    end
  end

  def handle_cast(:resume, %{job: nil, view: %{phase: :offered}, repo: repo} = state),
    do: {:noreply, do_job(state, :resuming, fn -> repo.impl.bisect_resume(repo) end)}

  def handle_cast({:mark, answer}, state) do
    if answerable?(state),
      do: {:noreply, do_mark(state, answer)},
      else: {:noreply, state}
  end

  def handle_cast(:undo, %{repo: repo} = state) do
    if own?(state) and state.view.phase == :going and not running?(state),
      do: {:noreply, do_job(state, :undoing, fn -> repo.impl.bisect_undo(repo) end)},
      else: {:noreply, state}
  end

  def handle_cast(:stop, state) do
    cond do
      running?(state) -> {:noreply, cancel(%{state | then: :stop})}
      own?(state) -> {:noreply, do_stop(state)}
      true -> {:noreply, state}
    end
  end

  def handle_cast({:run, command, prepare}, state) do
    if answerable?(state) do
      run = %{command: command, prepare: prepare, state: :running}
      state = state |> put_view(%{run: run}) |> open_output() |> run_step() |> publish()
      {:noreply, state}
    else
      {:noreply, state}
    end
  end

  def handle_cast(:cancel_run, state),
    do: {:noreply, if(running?(state), do: cancel(state), else: state)}

  def handle_cast(:show_output, %{output: %{ref: nil}} = state), do: {:noreply, state}

  def handle_cast(:show_output, %{output: output} = state) do
    if open?(output.ref) do
      BufferManager.activate_buffer(output.ref)
      {:noreply, state}
    else
      {:noreply, open_output(state)}
    end
  end

  def handle_cast({:panel, open?}, state),
    do: {:noreply, state |> put_view(%{panel?: open?}) |> publish()}

  # Asked for in a phase, or while something is being done, where it means nothing.
  def handle_cast(:resume, state), do: {:noreply, state}

  @impl true
  def handle_info({{Scenic.PubSub, :data}, {:radix_vcs, vcs, _ts}}, state) do
    able? = vcs.active? and MapSet.member?(vcs.capabilities, :bisect)
    repo = if able?, do: vcs.repo

    cond do
      repo != state.repo ->
        state = forget(state)
        {:noreply, read(%{state | repo: repo, status: vcs.status})}

      # Somebody may have gone on with it in a terminal.
      repo != nil and vcs.status != state.status ->
        {:noreply, read(%{state | status: vcs.status})}

      true ->
        {:noreply, state}
    end
  end

  def handle_info({{Scenic.PubSub, :registered}, _}, state), do: {:noreply, state}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, state), do: {:noreply, state}

  def handle_info({ref, result}, %{job: {kind, %Task{ref: ref}}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, finish(state, kind, result)}
  end

  def handle_info({ref, result}, %{step: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, stepped(%{state | step: nil}, result)}
  end

  def handle_info({ref, _late_result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, state}
  end

  # The command is there, and is waited for when it is cancelled.
  def handle_info({:runner, pid}, state),
    do: {:noreply, %{state | runner: Process.monitor(pid)}}

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{runner: ref} = state),
    do: {:noreply, gone(%{state | runner: nil})}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{job: {kind, %Task{ref: ref}}} = state),
    do: {:noreply, finish(state, kind, {:error, crash(reason)})}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{step: %Task{ref: ref}} = state),
    do: {:noreply, stepped(%{state | step: nil}, {:crashed, crash(reason).message})}

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}

  def handle_info({:printed, text}, state), do: {:noreply, print(state, text)}

  def handle_info(:show_output, state),
    do: {:noreply, put_output(put_in(state.output.timer, nil))}

  # ── What can be done now ──

  defp own?(%{job: nil, view: %{session: %Bisect{where: :copy}}}), do: true
  defp own?(_state), do: false

  defp running?(%{view: %{run: %{state: :running}}}), do: true
  defp running?(_state), do: false

  defp answerable?(%{view: %{phase: :going, doing: nil, session: %{current: current}}} = state)
       when current != nil,
       do: own?(state) and not running?(state)

  defp answerable?(_state), do: false

  # ── Doing it ──

  defp do_job(state, kind, work) do
    task = Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, work)
    state = %{state | job: {kind, task}}
    if kind == :reading, do: state, else: state |> put_view(%{doing: kind}) |> publish()
  end

  defp do_mark(%{repo: repo, view: %{session: %{current: id}}} = state, answer),
    do: do_job(state, answer, fn -> repo.impl.bisect_mark(repo, id, answer) end)

  defp do_stop(%{repo: repo} = state),
    do: do_job(state, :stopping, fn -> repo.impl.bisect_stop(repo) end)

  # A step is read again when it is done, and a run reads after each.
  defp read(%{repo: nil} = state), do: notify_waiters(state)
  defp read(%{job: {_kind, _task}} = state), do: %{state | stale?: true}

  defp read(%{repo: repo} = state),
    do: do_job(%{state | stale?: false}, :reading, fn -> repo.impl.bisect(repo) end)

  defp finish(state, kind, result) do
    state = put_view(%{state | job: nil}, %{doing: nil})
    before = state.view
    state = put_result(state, kind, result)
    state = if state.view == before and kind == :reading, do: state, else: publish(state)
    state = if state.stale? and state.job == nil, do: read(state), else: state
    notify_waiters(state)
  end

  defp put_result(state, :reading, {:ok, session}) do
    phase =
      case session do
        nil -> :none
        %{where: :checkout} -> :watching
        %{where: :copy} -> if state.view.phase == :going, do: :going, else: :offered
      end

    before = state.view
    # One that has just been found is shown.
    panel? = session != nil and (before.panel? or before.phase == :none)
    state = put_view(state, %{session: session, phase: phase, panel?: panel?})

    cond do
      # Ended in a terminal.
      before.phase == :going and phase != :going ->
        tap(state, fn _ -> VcsStore.follow_step(nil) end)

      session != before.session ->
        show_step(state)

      true ->
        state
    end
  end

  defp put_result(state, :starting, :ask), do: put_view(state, %{asking?: true})

  defp put_result(state, :starting, {:error, %Error{message: message}}),
    do: put_view(%{state | asked_for: nil}, %{refused: message})

  defp put_result(state, :starting, {:ok, session}) do
    %{state | asked_for: nil}
    |> put_view(%{session: session, phase: :going, panel?: true, run: nil})
    |> show_step()
  end

  defp put_result(state, :stopping, {:ok, file}) do
    VcsStore.follow_step(nil)

    state
    |> put_view(%{
      @initial
      | news: news(true, "The bisect has ended. Its answers are kept in #{file}")
    })
  end

  # Looked at again: perhaps it is not as it was any more, and that is why.
  defp put_result(state, _kind, {:error, %Error{message: message}}) do
    state = if running?(state), do: end_run(state, {:failed, message}), else: state
    read(put_view(state, %{news: news(false, message)}))
  end

  defp put_result(state, _kind, {:ok, %Bisect{} = session}) do
    state = put_view(state, %{session: session, phase: :going})

    cond do
      not running?(state) -> show_step(state)
      session.result == nil -> run_step(state)
      true -> state |> print(["\n", result(session), "\n"]) |> end_run(:done)
    end
  end

  # What is compared follows the search, but not while a command goes through it:
  # nobody is reading, and it would be read from git each time.
  defp show_step(%{view: %{phase: :going, session: session}} = state) do
    id =
      case session.result do
        nil -> session.current
        {:found, id} -> id
        {:one_of, [id | _]} -> id
      end

    if not running?(state) do
      %{revision: %{short: short}} = Bisect.commit(session, id)
      VcsStore.follow_step(%{base: short <> "^", target: short})
    end

    state
  end

  defp show_step(state), do: state

  # Left, or another project: the copy stays, and what runs in it does not.
  defp forget(state) do
    state = if running?(state), do: cancel(%{state | then: nil}), else: state

    state =
      case state.job do
        nil ->
          state

        {_kind, task} ->
          Task.shutdown(task, :brutal_kill)
          %{state | job: nil}
      end

    %{state | stale?: false, asked_for: nil, then: nil}
    |> put_view(%{@initial | news: state.view.news, run: state.view.run})
    |> publish()
  end

  # ── Letting a command answer ──

  defp run_step(%{view: %{session: session, run: run}, repo: repo} = state) do
    store = self()
    %{revision: revision} = Bisect.commit(session, session.current)

    opts = [
      env: %{"QUILLEX_PROJECT" => repo.root},
      output: &send(store, {:printed, &1}),
      started: &send(store, {:runner, &1})
    ]

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        case if(run.prepare == "",
               do: 0,
               else: UserCommand.run(session.folder, run.prepare, opts)
             ) do
          0 -> {:tested, UserCommand.run(session.folder, run.command, opts)}
          status -> {:not_prepared, status}
        end
      end)

    heading = "── #{Bisect.step(session)}: #{revision.short} #{revision.subject} ──\n"
    print(%{state | step: task}, heading)
  end

  defp stepped(state, {:tested, 0}), do: answered(state, :good, 0)
  defp stepped(state, {:tested, 125}), do: answered(state, :skip, 125)
  defp stepped(state, {:tested, status}) when status < 126, do: answered(state, :bad, status)

  defp stepped(state, {:not_prepared, status}) when status < 126,
    do: answered(state, :skip, status)

  defp stepped(state, {what, status}) when what in [:tested, :not_prepared] do
    said = if what == :tested, do: "The command", else: "The command that prepares"

    message =
      if status in [126, 127],
        do: "#{said} could not be run (exit status #{status})",
        else: "#{said} was killed (exit status #{status})"

    failed(state, message)
  end

  defp stepped(state, {:crashed, message}), do: failed(state, message)

  defp answered(state, answer, status) do
    said = %{good: "good", bad: "bad", skip: "skipped"}[answer]
    state |> print("── exit status #{status}: #{said} ──\n\n") |> do_mark(answer)
  end

  defp failed(state, message) do
    state
    |> print("── #{message} ──\n")
    |> end_run({:failed, message})
    |> put_view(%{news: news(false, message)})
    |> publish()
    |> notify_waiters()
  end

  defp end_run(state, how),
    do: state |> put_view(%{run: %{state.view.run | state: how}}) |> show_step()

  # Between two steps there is no command to stop, only git, which is let finish.
  defp cancel(state) do
    if state.step, do: Task.shutdown(state.step, :brutal_kill)

    state =
      %{state | step: nil}
      |> print("── cancelled ──\n")
      |> put_view(%{run: %{state.view.run | state: :cancelled}})

    if state.runner,
      do: state |> put_view(%{doing: :cancelling}) |> publish(),
      else: gone(state)
  end

  # Nothing of the command is left; also after every one that ended by itself.
  defp gone(%{view: %{run: %{state: :cancelled}}, job: nil} = state) do
    state = put_view(state, %{doing: nil})

    if state.then == :stop and own?(state),
      do: do_stop(%{state | then: nil}),
      else: %{state | then: nil} |> show_step() |> publish() |> notify_waiters()
  end

  defp gone(state), do: notify_waiters(state)

  # ── What it prints ──

  defp open_output(state) do
    if open?(state.output.ref) do
      BufferManager.activate_buffer(state.output.ref)
      put_in(state.output.text, "")
    else
      {:ok, ref} =
        Buffer.new(%{name: @output_name, data: lines(state.output.text), read_only?: true})

      put_in(state.output.ref, ref)
    end
  end

  defp open?(nil), do: false
  defp open?(ref), do: Enum.any?(Buffer.list(), &(&1.uuid == ref.uuid))

  defp print(%{output: output} = state, printed) do
    text = output.text <> IO.iodata_to_binary(printed)
    cut = max(byte_size(text) - @output_bytes, 0)
    timer = output.timer || Process.send_after(self(), :show_output, @show_output_ms)

    %{
      state
      | output: %{output | text: binary_part(text, cut, byte_size(text) - cut), timer: timer}
    }
  end

  # The caret goes along with the end, unless the user has taken it somewhere.
  defp put_output(%{output: %{ref: ref, text: text}} = state) do
    lines = lines(text)

    # A closed tab stays closed.
    with {:ok, %{cursor: cursor, data: shown}} <- BufferManager.call_buffer(ref, :get_state),
         {:ok, _} <- BufferManager.call_buffer(ref, {:reload_from_disk_if_clean, lines, :lf}) do
      if cursor.line >= length(shown),
        do: BufferManager.call_buffer(ref, {:action, {:set_cursor, {length(lines), 1}}})
    end

    notify_waiters(state)
  end

  # Colours are for terminals, and a line drawn over is what it was drawn over with.
  defp lines(text) do
    text
    |> String.replace_invalid()
    |> String.replace(~r/\e\[[0-9;?]*[A-Za-z]/, "")
    |> String.split("\n")
    |> Enum.map(&(&1 |> String.trim_trailing("\r") |> String.split("\r") |> List.last()))
  end

  defp result(%{result: {:found, id}} = session) do
    %{revision: revision} = Bisect.commit(session, id)
    "#{revision.short} #{revision.subject} is the first bad commit"
  end

  defp result(%{result: {:one_of, ids}}),
    do: "The first bad commit is one of #{length(ids)}: the others were skipped"

  # ── Internals ──

  defp news(ok?, message),
    do: %{id: System.unique_integer([:positive, :monotonic]), ok?: ok?, message: message}

  defp crash(reason) do
    detail = Exception.format_exit(reason)
    [message | _] = String.split(detail, "\n", parts: 2)
    %Error{kind: :failed, message: message, detail: detail}
  end

  defp notify_waiters(%{job: nil, step: nil, runner: nil, output: %{timer: nil}} = state) do
    Enum.each(state.waiters, &GenServer.reply(&1, :ok))
    %{state | waiters: []}
  end

  defp notify_waiters(state), do: state

  defp put_view(state, fields), do: %{state | view: Map.merge(state.view, fields)}

  # The single commit point.
  defp publish(state) do
    Scenic.PubSub.publish(Sources.bisect(), state.view)
    state
  end
end
