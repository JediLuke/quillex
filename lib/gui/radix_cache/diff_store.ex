defmodule Quillex.RadixCache.DiffStore do
  @moduledoc """
  The diff RadixCache store: one file on show, the base version of it, and how
  the two differ, kept live while it is edited.

  Follows `Quillex.RadixCache.VcsStore` for which file and which comparison,
  and, only while a file is selected, the main pane for the text being typed.
  Nothing on the typing path waits for it: it is one more subscriber.

  Publishes four retained sources. `:radix_diff` is the snapshot below, and
  `:radix_diff_shown` its path, state, sides and sizes alone: that one is not
  published again while the user types, so a layout can follow it.
  `:radix_decor_main` and `:radix_decor_base` are each a
  `Quillex.Diff.Decorations.payload/1`, or nil when no diff is on show.

  ## Snapshot

      %{
        path: path | nil,              # in the repository, raw bytes
        state: :none                   # nothing selected, or nothing to compare with
             | :loading                # the base is being read, or first compared
             | :waiting                # the main pane shows some other document
             | :ready                  # both sides are up, and decorated
             | {:unshowable, reason}
             | {:error, VCS.Error},
        left: nil | %{
          label: "a4465ae · main",
          mode: :since_branching | :direct,
          revision: VCS.Revision,
          path: path,                  # the old name, for a rename
          absent?: boolean,            # not in that revision; shown as empty
          line_ending: :lf | :crlf,
          final_newline?: boolean,
          buffer_uuid: uuid | nil      # what PaneStore.Base is showing
        },
        right: nil | %{label:, editable?: true, buffer_uuid: uuid | nil,
                       line_ending:, final_newline?:},
        sizes: nil | {bytes | nil, bytes | nil},  # of a binary file; nil: not there
        hunks: [Diff.Hunk],
        change_starts: [{left_line, right_line}],
        change_count: n,
        generation: n                  # which text this is a diff of: goes up
                                       # with every edit, option and reload
      }

  An unshowable `reason` is one of:

    * `:binary` - or not UTF-8, which the editor does not open either
    * `:too_large` - either side
    * `:submodule`, `:symlink`
    * `:absent` - deleted in the working copy. The base is still loaded,
      decorated and in `left.buffer_uuid`, so it can be shown by itself
    * `:path_not_text` - a file name the editor cannot open
    * `:not_the_working_copy` - the target is a revision; there is no pane for
      that side yet

  When only the base revision moves under a file already on show, the state
  stays `:ready` with the old diff until the new one is there, so the layout
  does not blink.

  ## The base document

  A read-only `Quillex.Buffer.Process` with no path, never registered with
  `BufferManager`: a cursor, selection, search and copy, but no tab and no
  save. This store starts and stops it, and tells `PaneStore.Base` to show it.
  """
  use GenServer

  alias Quillex.Buffer.PathIdentity
  alias Quillex.BufferSupervisor
  alias Quillex.Diff
  alias Quillex.Diff.Decorations
  alias Quillex.Files.TextFile
  alias Quillex.RadixCache.{PaneStore, Sources, VcsStore}
  alias Quillex.Structs.BufState
  alias Quillex.VCS.{Change, Error}

  @debounce_ms 60
  @max_bytes 2_000_000
  @max_lines 50_000

  @shown [:path, :state, :left, :right, :sizes]

  @initial %{
    path: nil,
    state: :none,
    left: nil,
    right: nil,
    sizes: nil,
    hunks: [],
    change_starts: [],
    change_count: 0,
    generation: 0
  }

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @doc "The retained snapshot (instant ETS read)."
  def get_state, do: Scenic.PubSub.get(Sources.diff())

  @doc "Block until nothing is loading, comparing or waiting to (tests)."
  def await_idle(timeout \\ 5_000), do: GenServer.call(__MODULE__, :await_idle, timeout)

  # ── GenServer ──

  @impl true
  def init(:ok) do
    for source <- [
          Sources.diff(),
          Sources.diff_shown(),
          Sources.decorations(:main),
          Sources.decorations(:base)
        ],
        do: Scenic.PubSub.register(source)

    Scenic.PubSub.publish(Sources.diff_shown(), Map.take(@initial, @shown))
    Scenic.PubSub.publish(Sources.diff(), @initial)
    Scenic.PubSub.publish(Sources.decorations(:main), nil)
    Scenic.PubSub.publish(Sources.decorations(:base), nil)
    Scenic.PubSub.subscribe(Sources.vcs())

    {:ok,
     %{
       view: @initial,
       # What VcsStore asks for: see wanted/1. nil when that is nothing.
       wanted: nil,
       options: nil,
       # The base document, once read: %{of: wanted, uuid:, lines:, ...}
       base: nil,
       # The main pane's document while it is the wanted file, else nil.
       live: nil,
       # {uuid, source, wanted path} => is it the wanted file; see showing?/2.
       identity: nil,
       loading: nil,
       comparing: nil,
       debounce: nil,
       waiters: []
     }}
  end

  # A crash must not leave a base document running with nobody to stop it.
  @impl true
  def terminate(_reason, %{base: %{uuid: uuid}}), do: BufferSupervisor.stop_buffer(uuid)
  def terminate(_reason, _state), do: :ok

  @impl true
  def handle_call(:await_idle, from, state),
    do: {:noreply, notify_waiters(%{state | waiters: [from | state.waiters]})}

  # The comparison, the selection or an option changed; or nothing we follow did.
  @impl true
  def handle_info({{Scenic.PubSub, :data}, {:radix_vcs, vcs, _ts}}, state) do
    wanted = settled(wanted(vcs), vcs, state.wanted)
    options = VcsStore.diff_options(vcs.options)
    asked_before = {state.wanted, state.options}
    state = %{state | options: options}

    cond do
      # Something failed, and VcsStore has just looked again: so do we.
      wanted != nil and vcs.load == :idle and match?({:error, _}, state.view.state) ->
        {:noreply, load(state, wanted)}

      {wanted, options} == asked_before ->
        {:noreply, state}

      wanted == nil ->
        {:noreply, clear(state)}

      wanted == state.wanted ->
        {:noreply, state |> next_generation() |> compare()}

      true ->
        {:noreply, load(state, wanted)}
    end
  end

  # The main pane's document, on every keystroke and cursor movement.
  def handle_info(
        {{Scenic.PubSub, :data}, {:radix_pane_main, _buf, _ts}},
        %{wanted: nil} = state
      ),
      do: {:noreply, state}

  def handle_info({{Scenic.PubSub, :data}, {:radix_pane_main, buf, _ts}}, state) do
    {showing?, state} = showing?(state, buf)
    live = if showing?, do: %{uuid: buf.uuid, lines: buf.data, line_ending: buf.line_ending}

    cond do
      live == state.live ->
        {:noreply, state}

      # Another document came or went: there is no flicker to avoid by waiting.
      live == nil or state.live == nil or live.uuid != state.live.uuid ->
        {:noreply, %{state | live: live} |> next_generation() |> compare()}

      true ->
        {:noreply, %{state | live: live} |> next_generation() |> debounce()}
    end
  end

  def handle_info({{Scenic.PubSub, :registered}, _}, state), do: {:noreply, state}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, state), do: {:noreply, state}

  def handle_info({:compare, ref}, %{debounce: ref} = state),
    do: {:noreply, compare(%{state | debounce: nil})}

  def handle_info({:compare, _stale}, state), do: {:noreply, state}

  def handle_info({ref, result}, %{loading: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, loaded(%{state | loading: nil}, result)}
  end

  # Only a comparison of the text as it is now is published. An edit since then
  # has moved the generation on, and has a comparison of its own coming.
  def handle_info({ref, {generation, result}}, %{comparing: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    state = %{state | comparing: nil}

    if generation == state.view.generation,
      do: {:noreply, compared(state, result)},
      else: {:noreply, notify_waiters(state)}
  end

  def handle_info({ref, _late_result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{loading: %Task{ref: ref}} = state),
    do: {:noreply, failed(%{state | loading: nil}, crash(reason))}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{comparing: %Task{ref: ref}} = state),
    do: {:noreply, failed(%{state | comparing: nil}, crash(reason))}

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}

  # ── What is asked for ──

  # Everything that decides the content of the two sides, and nothing else: a
  # refresh that changes none of it must not reload the file.
  defp wanted(%{active?: true, selected: path, comparison: %{left: left} = comparison} = vcs)
       when is_binary(path) and left != nil do
    # A file that is not in the list does not differ (any more). It is still
    # there to compare: an edit may have just put it back as it was.
    change = Enum.find(vcs.changes, %Change{path: path, status: :modified}, &(&1.path == path))

    %{
      repo: vcs.repo,
      path: path,
      old_path: change.old_path || path,
      revision: left,
      base: comparison.base,
      mode: comparison.mode,
      deleted?: change.status == :deleted,
      unshowable: unshowable(change, comparison)
    }
  end

  defp wanted(_vcs), do: nil

  # While VcsStore is still comparing, its snapshot names the new base beside
  # the old one's revision. The file on show waits for the two to agree.
  defp settled(%{path: path}, %{load: :loading}, %{path: path} = before), do: before
  defp settled(wanted, _vcs, _before), do: wanted

  defp unshowable(change, comparison) do
    cond do
      Change.submodule?(change) -> :submodule
      Change.symlink?(change) -> :symlink
      change.binary? -> :binary
      not String.valid?(change.path) -> :path_not_text
      comparison.right != nil -> :not_the_working_copy
      true -> nil
    end
  end

  # Is this the wanted file? Asked on every keystroke and answered by reading
  # links on disk, so the answer is kept until either file is another one.
  defp showing?(%{wanted: wanted} = state, buf) do
    question = {buf.uuid, buf.source, wanted.repo.root, wanted.path}

    case state.identity do
      {^question, answer} ->
        {answer, state}

      _another ->
        answer = same_file?(buf.source, wanted)
        {answer, %{state | identity: {question, answer}}}
    end
  end

  defp same_file?(%{filepath: path}, wanted) when is_binary(path),
    do: PathIdentity.same_file?(path, Path.join(wanted.repo.root, wanted.path))

  defp same_file?(_unsaved, _wanted), do: false

  # ── The base document ──

  defp load(state, %{unshowable: reason} = wanted) when reason not in [nil, :binary] do
    state = state |> reset() |> next_generation()

    %{state | wanted: wanted}
    |> publish(%{path: wanted.path, state: {:unshowable, reason}, left: left(wanted)})
    |> notify_waiters()
  end

  defp load(state, wanted) do
    same_file? = state.wanted != nil and state.wanted.path == wanted.path
    # The same file against another revision keeps what is on show till then.
    state = if same_file? and state.base, do: stop_tasks(state), else: reset(state)
    if state.wanted == nil, do: Scenic.PubSub.subscribe(PaneStore.source())

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn -> read_base(wanted) end)

    state = next_generation(%{state | wanted: wanted, loading: task})

    if state.base,
      do: publish(state, %{}),
      else: publish(state, %{path: wanted.path, state: :loading, left: left(wanted)})
  end

  # Runs in the task.
  defp read_base(%{unshowable: :binary} = wanted), do: binary(wanted)

  defp read_base(%{repo: repo, revision: revision, old_path: path} = wanted) do
    case repo.impl.read_file(repo, {:rev, revision.id}, path) do
      {:ok, content} ->
        case TextFile.validate(content) do
          :ok -> {:ok, false, TextFile.split(content)} |> refuse_too_large()
          {:error, :binary_file} -> binary(wanted)
        end

      # A new file: everything in it is an addition to nothing.
      {:error, :absent} ->
        if untracked_binary?(wanted), do: binary(wanted), else: {:ok, true, {[""], :lf}}

      {:error, %Error{} = error} ->
        {:error, error}
    end
  end

  # Nothing in the list says so of a file that git has not been given. The
  # editor will not open it, so nobody else is going to find out.
  defp untracked_binary?(wanted) do
    path = Path.join(wanted.repo.root, wanted.path)

    case File.stat(path) do
      {:ok, %{size: size}} when size <= @max_bytes ->
        TextFile.validate(File.read!(path)) == {:error, :binary_file}

      _too_large_or_gone ->
        false
    end
  end

  # What there is to say about it is how large it is, and was.
  defp binary(%{repo: repo, revision: revision} = wanted) do
    with {:ok, before} <-
           present(repo.impl.file_size(repo, {:rev, revision.id}, wanted.old_path)),
         {:ok, now} <- present(size_on_disk(Path.join(repo.root, wanted.path))),
         do: {:unshowable, :binary, {before, now}}
  end

  defp present({:error, :absent}), do: {:ok, nil}
  defp present(found_or_failed), do: found_or_failed

  defp size_on_disk(path) do
    case File.lstat(path) do
      {:ok, %{size: size}} ->
        {:ok, size}

      {:error, :enoent} ->
        {:error, :absent}

      {:error, reason} ->
        {:error, %Error{kind: :failed, message: "#{:file.format_error(reason)}"}}
    end
  end

  defp refuse_too_large({:ok, _absent?, {lines, _line_ending}} = read),
    do: if(too_large?(lines), do: {:unshowable, :too_large}, else: read)

  defp loaded(state, {:ok, absent?, {lines, line_ending}}) do
    %{wanted: wanted} = state
    base = %{lines: lines, absent?: absent?, line_ending: line_ending}

    state =
      if state.base && state.base.lines == lines do
        # The same text under another revision: its cursor and scroll stay.
        %{state | base: Map.merge(state.base, base)}
      else
        replace_base(state, Map.put(base, :uuid, start_base(wanted, lines, line_ending)))
      end

    compare(state)
  end

  defp loaded(state, {:unshowable, reason}), do: unshowable_now(state, reason)

  defp loaded(state, {:unshowable, reason, sizes}),
    do: without_panes(state, {:unshowable, reason}, sizes)

  defp loaded(state, {:error, %Error{} = error}), do: failed(state, error)

  defp start_base(wanted, lines, line_ending) do
    {:ok, ref} =
      BufferSupervisor.do_start_buffer(
        BufState.new(%{
          name: "#{Path.basename(wanted.old_path)} (#{wanted.revision.short})",
          data: lines,
          line_ending: line_ending,
          read_only?: true
        })
      )

    ref.uuid
  end

  # The pane moves to the new document before the old one goes.
  defp replace_base(state, base) do
    PaneStore.show(PaneStore.Base, base && base.uuid)
    if state.base, do: BufferSupervisor.stop_buffer(state.base.uuid)
    %{state | base: base}
  end

  # ── The comparison ──

  defp debounce(state) do
    ref = make_ref()
    Process.send_after(self(), {:compare, ref}, @debounce_ms)
    %{state | debounce: ref}
  end

  # The base is still on its way, and will come back here when it arrives.
  defp compare(%{loading: %Task{}} = state), do: state
  defp compare(%{base: nil} = state), do: notify_waiters(state)

  defp compare(%{live: nil} = state) do
    # The base stays up: the file may be opened, or its tab returned to.
    {shown, base} =
      if state.wanted.deleted?,
        do: {{:unshowable, :absent}, payload(Diff.all_removed(state.base.lines), state.base)},
        else: {:waiting, nil}

    state
    |> stop_comparing()
    |> decorate(base, nil)
    |> publish(Map.merge(no_changes(), %{state: shown, left: left(state), right: nil}))
    |> notify_waiters()
  end

  defp compare(state) do
    state = stop_comparing(state)
    %{base: base, live: live, options: options, view: %{generation: generation}} = state

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        {generation, diff(base, live.lines, options)}
      end)

    %{state | comparing: task}
  end

  # Runs in the task.
  defp diff(%{absent?: absent?, lines: left}, right, options) do
    cond do
      too_large?(left) or too_large?(right) -> {:unshowable, :too_large}
      # Compared with an empty document, a blank line would match its only one.
      absent? -> {:ok, Diff.all_added(right)}
      true -> Diff.compute(left, right, options)
    end
  end

  defp too_large?(lines),
    do: length(lines) > @max_lines or IO.iodata_length(lines) > @max_bytes

  defp compared(state, {:ok, aligned}) do
    state
    |> decorate(payload(aligned.left, state.base), payload(aligned.right, state.live))
    |> publish(%{
      path: state.wanted.path,
      state: :ready,
      left: left(state),
      right: %{
        label: "Working copy",
        editable?: true,
        buffer_uuid: state.live.uuid,
        line_ending: state.live.line_ending,
        final_newline?: final_newline?(state.live.lines)
      },
      hunks: aligned.hunks,
      change_starts: aligned.change_starts,
      change_count: length(aligned.change_starts)
    })
    |> notify_waiters()
  end

  defp compared(state, {:unshowable, reason}), do: unshowable_now(state, reason)
  defp compared(state, {:error, %Error{} = error}), do: failed(state, error)

  defp payload(decorations, %{uuid: uuid}), do: Decorations.payload(decorations, uuid)

  defp final_newline?(lines), do: List.last(lines) == ""

  # ── What is on show ──

  defp left(%{wanted: wanted, base: base}) do
    %{
      left(wanted)
      | absent?: base.absent?,
        line_ending: base.line_ending,
        final_newline?: final_newline?(base.lines),
        buffer_uuid: base.uuid
    }
  end

  defp left(%{revision: revision} = wanted) do
    %{
      label: "#{revision.short} · #{wanted.base}",
      mode: wanted.mode,
      revision: revision,
      path: wanted.old_path,
      absent?: false,
      line_ending: :lf,
      final_newline?: true,
      buffer_uuid: nil
    }
  end

  defp unshowable_now(state, reason), do: without_panes(state, {:unshowable, reason})
  defp failed(state, error), do: without_panes(state, {:error, error})

  # The file is still the wanted one, so its text is still followed.
  defp without_panes(state, shown, sizes \\ nil) do
    state
    |> stop_tasks()
    |> decorate(nil, nil)
    |> replace_base(nil)
    |> publish(
      Map.merge(no_changes(), %{
        path: state.wanted.path,
        state: shown,
        left: left(state.wanted),
        right: nil,
        sizes: sizes
      })
    )
    |> notify_waiters()
  end

  defp clear(state), do: state |> reset() |> publish(%{}) |> notify_waiters()

  # Back to nothing on show. Not published: what comes next may be another file,
  # and a layout must not close and open again between the two.
  defp reset(state) do
    if state.wanted, do: Scenic.PubSub.unsubscribe(PaneStore.source())
    state = state |> stop_tasks() |> decorate(nil, nil)
    state = if state.base, do: replace_base(state, nil), else: state

    view = %{@initial | generation: state.view.generation}
    %{state | wanted: nil, live: nil, identity: nil, view: view}
  end

  defp no_changes, do: Map.take(@initial, [:hunks, :change_starts, :change_count])

  # ── Internals ──

  defp crash(reason) do
    detail = Exception.format_exit(reason)
    [message | _] = String.split(detail, "\n", parts: 2)
    %Error{kind: :failed, message: message, detail: detail}
  end

  defp next_generation(state),
    do: %{state | view: %{state.view | generation: state.view.generation + 1}}

  defp stop_tasks(state), do: %{stop_comparing(state) | loading: stop(state.loading)}

  defp stop_comparing(state),
    do: %{state | comparing: stop(state.comparing), debounce: nil}

  defp stop(nil), do: nil

  defp stop(%Task{} = task) do
    Task.shutdown(task, :brutal_kill)
    nil
  end

  defp notify_waiters(%{loading: nil, comparing: nil, debounce: nil, waiters: waiters} = state) do
    Enum.each(waiters, &GenServer.reply(&1, :ok))
    %{state | waiters: []}
  end

  defp notify_waiters(state), do: state

  # Always both, one straight after the other.
  defp decorate(state, base, main) do
    Scenic.PubSub.publish(Sources.decorations(:base), base)
    Scenic.PubSub.publish(Sources.decorations(:main), main)
    state
  end

  # The single commit point of the snapshot.
  defp publish(state, fields) do
    view = Map.merge(state.view, fields)
    shown = Map.take(view, @shown)

    # First, so that whoever follows it can read the whole snapshot.
    Scenic.PubSub.publish(Sources.diff(), view)

    if shown != Scenic.PubSub.get(Sources.diff_shown()),
      do: Scenic.PubSub.publish(Sources.diff_shown(), shown)

    %{state | view: view}
  end
end
