defmodule Quillex.RadixCache.BlameStore do
  @moduledoc """
  The blame RadixCache store: who last changed each line of the document in one
  pane, published for its `TextField` to draw beside the line numbers
  (`ScenicWidgets.TextField.Annotations`) on `Sources.annotations/1`. That is nil
  for a pane without it, and then nothing here runs and no pane is followed.

  `Quillex.RadixCache.VcsStore` says which pane (`blame.pane`), and how; and with
  `Quillex.RadixCache.DiffStore`, which revision the document in it is of. The
  working copy, and what is staged, are what they are of HEAD.

  ## What is typed

  The revision is read once, through its whole history, and kept. What is in the
  editor is then compared with the revision's text, as a side by side view would
  be, 150 ms after the last key: a line that is in a difference is not
  committed, and any other is its line in the revision. The history of a line does
  not change by typing in another one, so git need not be asked again.

  A merge that is not finished has a second parent that is not looked at. Its
  lines are then not committed, which is so.
  """
  use GenServer

  alias Quillex.Buffer.PathIdentity
  alias Quillex.Diff
  alias Quillex.Diff.{Hunk, Options}
  alias Quillex.GUI.BlameNotes
  alias Quillex.RadixCache.{PaneStore, Sources, VcsStore}
  alias Quillex.VCS.{Blame, Error, Revision}

  @debounce_ms 150

  # Stepping back through the history, and forth again, reads nothing twice.
  @kept 8

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @doc """
  The commit that a line on show is from, with the path and the line number the
  file had in it. Or:

    * `:uncommitted` - it is in none
    * `:nothing` - there is no line, or no blame of it
    * `:reading` - the blame is not there yet
    * `:changed` - the text was edited a moment ago, and is being compared
  """
  @spec at(:main | :base, pos_integer()) ::
          {:ok, %{commit: Blame.Commit.t(), path: binary(), line: pos_integer()}}
          | :uncommitted
          | :nothing
          | :reading
          | :changed
  def at(pane, line) when pane in [:main, :base] and is_integer(line),
    do: GenServer.call(__MODULE__, {:at, pane, line})

  @doc "The pane it is shown in, or nil."
  def pane, do: GenServer.call(__MODULE__, :pane)

  @doc "Block until nothing is read, compared or waiting to be (tests)."
  def await_idle(timeout \\ 35_000), do: GenServer.call(__MODULE__, :await_idle, timeout)

  # ── GenServer ──

  @impl true
  def init(:ok) do
    for pane <- [:main, :base] do
      Scenic.PubSub.register(Sources.annotations(pane))
      Scenic.PubSub.publish(Sources.annotations(pane), nil)
    end

    Scenic.PubSub.subscribe(Sources.diff_shown())
    Scenic.PubSub.subscribe(Sources.vcs())

    {:ok,
     %{
       # The parts of the two stores' snapshots that decide what is asked.
       vcs: nil,
       shown: nil,
       # The pane that is followed, and its document: %{uuid:, lines:, source:}.
       following: nil,
       live: nil,
       # What is asked: see question/1; and its answer, a Blame, :uncommitted
       # or {:error, _}; nil until it is there.
       question: nil,
       answer: nil,
       # Answers there have been, {question, answer}, the latest first.
       kept: [],
       reading: nil,
       # The text laid over the answer: {lines, tuple of what each line is}.
       laid: nil,
       laying: nil,
       debounce: nil,
       waiters: []
     }}
  end

  @impl true
  def handle_call({:at, pane, line}, _from, %{following: pane} = state),
    do: {:reply, line_at(state, line), state}

  def handle_call({:at, _pane, _line}, _from, state), do: {:reply, :nothing, state}
  def handle_call(:pane, _from, state), do: {:reply, state.following, state}

  def handle_call(:await_idle, from, state),
    do: {:noreply, notify_waiters(%{state | waiters: [from | state.waiters]})}

  @impl true
  def handle_info({{Scenic.PubSub, :data}, {:radix_vcs, vcs, _ts}}, state) do
    vcs = %{
      blame: if(vcs.active? and MapSet.member?(vcs.capabilities, :blame), do: vcs.blame),
      repo: vcs.repo,
      head: vcs.status && vcs.status.head
    }

    {:noreply, follow(%{state | vcs: vcs})}
  end

  def handle_info({{Scenic.PubSub, :data}, {:radix_diff_shown, shown, _ts}}, state),
    do: {:noreply, follow(%{state | shown: shown})}

  # The document in the pane, on every keystroke and cursor movement.
  def handle_info({{Scenic.PubSub, :data}, {source, buf, _ts}}, state)
      when source in [:radix_pane_main, :radix_pane_base] do
    live = buf && %{uuid: buf.uuid, lines: buf.data, source: buf.source}

    cond do
      # The last word of a pane that was followed until just now.
      state.following == nil or source != Sources.pane(state.following) ->
        {:noreply, state}

      live == state.live ->
        {:noreply, state}

      live == nil or state.live == nil or live.uuid != state.live.uuid ->
        {:noreply, ask(%{state | live: live, laid: nil})}

      live.source != state.live.source ->
        {:noreply, ask(%{state | live: live})}

      true ->
        {:noreply, debounce(%{state | live: live})}
    end
  end

  def handle_info({{Scenic.PubSub, :registered}, _}, state), do: {:noreply, state}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, state), do: {:noreply, state}

  def handle_info({:lay, ref}, %{debounce: ref} = state),
    do: {:noreply, lay(%{state | debounce: nil})}

  def handle_info({:lay, _stale}, state), do: {:noreply, state}

  def handle_info({ref, result}, %{reading: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, answered(%{state | reading: nil}, result)}
  end

  def handle_info({ref, result}, %{laying: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, laid(%{state | laying: nil}, result)}
  end

  def handle_info({ref, _late_result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{reading: %Task{ref: ref}} = state),
    do: {:noreply, failed(%{state | reading: nil}, crash(reason))}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{laying: %Task{ref: ref}} = state),
    do: {:noreply, failed(%{state | laying: nil}, crash(reason))}

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}

  # ── Which pane ──

  defp follow(state) do
    pane = pane_of(state)

    if pane == state.following do
      if pane, do: ask(state), else: state
    else
      state = stop(state)
      if state.following, do: Scenic.PubSub.unsubscribe(Sources.pane(state.following))
      if state.following, do: Scenic.PubSub.publish(Sources.annotations(state.following), nil)
      # What it shows comes with this, and is the first that is asked about.
      if pane, do: Scenic.PubSub.subscribe(PaneStore.source(pane))

      notify_waiters(%{
        state
        | following: pane,
          live: nil,
          question: nil,
          answer: nil,
          laid: nil
      })
    end
  end

  defp pane_of(%{vcs: nil}), do: nil
  defp pane_of(%{vcs: %{blame: nil}}), do: nil

  # There is no left side, or nothing on it: the file starts on the right.
  defp pane_of(%{vcs: %{blame: %{pane: :base}}, shown: shown}) do
    case shown do
      %{state: :ready, left: %{absent?: false}} -> :base
      %{state: {:unshowable, :absent}} -> :base
      # The next file is on its way, or the same one of another revision.
      %{state: state} when state in [:loading, :waiting] -> :base
      _ -> :main
    end
  end

  defp pane_of(%{vcs: %{blame: %{pane: pane}}}), do: pane

  # ── What is asked ──

  # Which revision of which file the document is, and how it is blamed. That is
  # all there is to it, but for the text, so the answer is kept by it. Or
  # :nothing, for a document that is of no revision and not in the repository;
  # or :wait, for one that DiffStore has opened and not yet said what it is.
  defp question(%{vcs: vcs} = state) do
    case revision_and_path(state) do
      unknown when unknown in [:nothing, :wait] ->
        unknown

      {id, path} ->
        options = [
          ignore_whitespace: vcs.blame.ignore_whitespace?,
          follow_moves: vcs.blame.follow_moves?
        ]

        {vcs.repo, id, path, options, vcs.repo.impl.blame_fingerprint(vcs.repo)}
    end
  end

  defp revision_and_path(%{live: %{uuid: uuid}, shown: shown, vcs: vcs} = state) do
    case shown do
      %{left: %{buffer_uuid: ^uuid} = left} -> {id(left.revision, vcs), left.path}
      %{right: %{buffer_uuid: ^uuid} = right} -> {id(right.revision, vcs), shown.path}
      _ -> in_repository(state)
    end
  end

  # nil before the first commit.
  defp id(%Revision{id: id}, _vcs), do: id
  defp id(nil, %{head: nil}), do: nil
  defp id(nil, %{head: head}), do: head.id

  defp in_repository(%{following: :base}), do: :wait
  defp in_repository(%{live: %{source: %{revision_of: _path}}}), do: :wait

  defp in_repository(%{live: %{source: %{filepath: path}}, vcs: vcs}) when is_binary(path) do
    case PathIdentity.below(path, vcs.repo.root) do
      {:ok, relative} -> {id(nil, vcs), relative}
      :outside -> :nothing
    end
  end

  defp in_repository(_state), do: :nothing

  defp ask(%{live: nil} = state), do: state

  defp ask(state) do
    case question(state) do
      same when same == state.question ->
        if state.laid == nil and state.answer != nil, do: lay(state), else: state

      question ->
        state = stop(%{state | question: question, answer: nil})

        case List.keyfind(state.kept, question, 0) do
          {_question, answer} -> lay(keep(%{state | answer: answer}))
          nil -> read(state)
        end
    end
  end

  # The note is there at once: the column, and the text beside it, do not move
  # when the answer comes.
  defp read(%{question: :nothing} = state), do: nothing(state, BlameNotes.outside())
  defp read(%{question: :wait} = state), do: nothing(state, BlameNotes.reading())
  defp read(%{question: {_repo, nil, _, _, _}} = state), do: lay(%{state | answer: :uncommitted})

  defp read(%{question: {repo, id, path, options, _}} = state) do
    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        blame(repo, id, path, options)
      end)

    nothing(%{state | reading: task}, BlameNotes.reading())
  end

  # Runs in the task. What is staged under another name is in HEAD by the old one.
  defp blame(repo, id, path, options) do
    with {:error, :absent} <- repo.impl.blame(repo, id, path, options),
         {:ok, changes} <- repo.impl.changes(repo, {:rev, id}, :index, diff: %Options{}),
         %{old_path: old} when is_binary(old) <- Enum.find(changes, &(&1.path == path)) do
      repo.impl.blame(repo, id, old, options)
    else
      {:ok, %Blame{}} = found -> found
      {:error, %Error{}} = error -> error
      # It is new, or not in git's hands at all.
      _not_renamed -> {:ok, :uncommitted}
    end
  end

  defp answered(state, {:ok, answer}), do: %{state | answer: answer} |> keep() |> lay()
  defp answered(state, {:error, %Error{} = error}), do: failed(state, error)

  defp keep(%{question: question, answer: answer} = state) do
    kept = [{question, answer} | List.keydelete(state.kept, question, 0)]
    %{state | kept: Enum.take(kept, @kept)}
  end

  # ── The text over it ──

  defp debounce(state) do
    ref = make_ref()
    Process.send_after(self(), {:lay, ref}, @debounce_ms)
    %{state | debounce: ref}
  end

  # Nothing to lay it over, yet or at all: what is said of that goes with it.
  defp lay(%{answer: nil} = state), do: notify_waiters(state)

  defp lay(%{answer: answer, live: live} = state) do
    whitespace = if state.vcs.blame.ignore_whitespace?, do: :ignore, else: :all
    now = DateTime.utc_now()
    state = stop_laying(state)

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        with {:ok, lines} <- lines(answer, live.lines, whitespace),
             do: {:ok, live, List.to_tuple(lines), BlameNotes.payload(answer, lines, live, now)}
      end)

    %{state | laying: task}
  end

  # What each line is: a line of the blame, `:uncommitted`, or nil for the one
  # after the last newline.
  defp lines(:uncommitted, text, _whitespace), do: {:ok, not_the_last(text, new(text))}

  defp lines(%Blame{text: text, lines: lines}, live, whitespace) do
    # The editor has a line after the last newline, and one more is no more than
    # git's want of one at the end.
    text = text ++ [""]

    if text == live do
      {:ok, lines ++ [nil]}
    else
      options = %Options{whitespace: whitespace, intraline: false}

      with {:ok, aligned} <- Diff.compute(text, live, options) do
        known = List.to_tuple(lines ++ [:uncommitted])
        {:ok, not_the_last(live, mapped(aligned.hunks, known, 1, 1, length(live), []))}
      end
    end
  end

  # From one difference to the next the two go side by side.
  defp mapped([], known, old, new, count, acc) do
    level = for offset <- 0..(count - new)//1, do: elem(known, old + offset - 1)
    [level | acc] |> Enum.reverse() |> Enum.concat()
  end

  defp mapped([%Hunk{} = hunk | hunks], known, old, new, count, acc) do
    # An empty side is counted from the line before it.
    from = if hunk.new_count == 0, do: hunk.new_start + 1, else: hunk.new_start
    from_old = if hunk.old_count == 0, do: hunk.old_start + 1, else: hunk.old_start
    level = for offset <- 0..(from - new - 1)//1, do: elem(known, old + offset - 1)
    typed = List.duplicate(:uncommitted, hunk.new_count)

    mapped(hunks, known, from_old + hunk.old_count, from + hunk.new_count, count, [
      typed,
      level | acc
    ])
  end

  defp new(text), do: List.duplicate(:uncommitted, length(text))

  defp not_the_last(text, lines),
    do: if(List.last(text) == "", do: List.replace_at(lines, -1, nil), else: lines)

  # Of a text that has been typed in since: the next one is coming.
  defp laid(state, {:ok, live, lines, payload}) do
    if live.lines == state.live.lines and live.uuid == state.live.uuid do
      publish(state, payload)
      notify_waiters(%{state | laid: {live.lines, lines}})
    else
      notify_waiters(state)
    end
  end

  defp laid(state, {:error, reason}),
    do:
      failed(state, %Error{
        kind: :failed,
        message: "The text could not be compared",
        detail: inspect(reason)
      })

  defp line_at(%{question: :nothing}, _line), do: :nothing
  defp line_at(%{question: :wait}, _line), do: :reading
  defp line_at(%{laid: nil, reading: nil, laying: nil}, _line), do: :nothing
  defp line_at(%{laid: nil}, _line), do: :reading

  defp line_at(%{laid: {text, _lines}, live: %{lines: lines}}, _line) when text != lines,
    do: :changed

  defp line_at(%{laid: {_text, lines}, answer: answer}, line)
       when line in 1..tuple_size(lines)//1 do
    case elem(lines, line - 1) do
      nil -> :nothing
      :uncommitted -> :uncommitted
      %{commit: id} = from -> {:ok, %{from | commit: Map.fetch!(answer.commits, id)}}
    end
  end

  defp line_at(_state, _line), do: :nothing

  # ── Without an answer ──

  # Said in the column itself, for as long as it is so.
  defp failed(state, %Error{} = error),
    do: nothing(stop(%{state | answer: nil}), BlameNotes.failed(error.message))

  defp nothing(state, note) do
    publish(state, BlameNotes.only(note, state.live))
    notify_waiters(%{state | laid: nil})
  end

  # ── Internals ──

  defp publish(%{following: pane}, payload),
    do: Scenic.PubSub.publish(Sources.annotations(pane), payload)

  defp stop(state), do: %{stop_laying(state) | reading: stop_task(state.reading)}
  defp stop_laying(state), do: %{state | laying: stop_task(state.laying), debounce: nil}

  defp stop_task(nil), do: nil

  # Git.Exec sees its caller go and stops the process it was waiting for.
  defp stop_task(%Task{} = task) do
    Task.shutdown(task, :brutal_kill)
    nil
  end

  defp crash(reason) do
    detail = Exception.format_exit(reason)
    [message | _] = String.split(detail, "\n", parts: 2)
    %Error{kind: :failed, message: message, detail: detail}
  end

  defp notify_waiters(%{reading: nil, laying: nil, debounce: nil, waiters: waiters} = state) do
    Enum.each(waiters, &GenServer.reply(&1, :ok))
    %{state | waiters: []}
  end

  defp notify_waiters(state), do: state
end
