defmodule Quillex.RadixCache.HighlightStore do
  @moduledoc """
  The highlighting RadixCache store: token spans for the document a pane
  shows, published on the pane's retained source (`source/1`) as
  `%{buffer_id: uuid, lines: Quillex.Highlight.lines() | nil}`.

  There is one for each pane: the editor's, registered under this module's
  name, and `HighlightStore.Base` for the left side of a comparison. The same
  text is therefore given the same spans on both sides.

  Follows the pane source (`Quillex.RadixCache.PaneStore`), so it sees the
  same document the TextField does. Text changes are lexed off-process
  after a short debounce; results are cached per buffer by content hash, so
  switching back to a document is instant. `lines: nil` means "no lexer for
  this file" and the pane draws plain text. A document that is of no file but a
  revision of one (`source: %{revision_of: path}`) is lexed as that file.
  """
  use GenServer

  alias Quillex.RadixCache.{PaneStore, Sources}
  alias Quillex.Highlight

  @debounce_ms 120

  def child_spec(opts),
    do: %{id: Keyword.fetch!(opts, :name), start: {__MODULE__, :start_link, [opts]}}

  @doc "Start one pane's store: `:pane` and `:name` are required."
  def start_link(opts) do
    GenServer.start_link(__MODULE__, Keyword.fetch!(opts, :pane),
      name: Keyword.fetch!(opts, :name)
    )
  end

  @doc "The retained source — what a TextField passes as `highlight_source`."
  def source(pane \\ :main), do: Sources.highlights(pane)

  @doc "Synchronous heartbeat for tests: returns once no lex is pending or running."
  def await_idle(server \\ __MODULE__, timeout \\ 5_000),
    do: GenServer.call(server, :await_idle, timeout)

  # ── GenServer ──

  def init(pane) when is_atom(pane) do
    Scenic.PubSub.register(Sources.highlights(pane))
    Scenic.PubSub.subscribe(PaneStore.source(pane))

    {:ok,
     %{
       pane: pane,
       buffer_id: nil,
       lexer: nil,
       lines: [],
       hash: nil,
       cache: %{},
       task: nil,
       debounce: nil,
       waiters: []
     }}
  end

  def handle_call(:await_idle, _from, %{task: nil, debounce: nil} = state),
    do: {:reply, :ok, state}

  def handle_call(:await_idle, from, state),
    do: {:noreply, %{state | waiters: [from | state.waiters]}}

  # The pane's document: (re)lex when its text or file changes.
  def handle_info({{Scenic.PubSub, :data}, {_pane_source, buf, _ts}}, state) do
    uuid = buf.uuid
    lines = buf.data
    lexer = Highlight.lexer_for_path(source_path(buf.source))
    hash = :erlang.phash2({lexer, lines})

    cond do
      uuid == state.buffer_id and hash == state.hash ->
        {:noreply, state}

      lexer == nil ->
        state = state |> cancel_debounce() |> cancel_task()
        publish(state, uuid, nil)
        {:noreply, %{state | buffer_id: uuid, lexer: nil, lines: lines, hash: hash}}

      true ->
        state = %{state | buffer_id: uuid, lexer: lexer, lines: lines, hash: hash}

        case Map.get(state.cache, uuid) do
          {^hash, spans} ->
            publish(state, uuid, spans)
            {:noreply, state}

          _ ->
            {:noreply, schedule(state)}
        end
    end
  end

  def handle_info({:lex, ref}, %{debounce: ref} = state) do
    state = cancel_task(%{state | debounce: nil})
    %{buffer_id: uuid, lexer: lexer, lines: lines, hash: hash} = state

    task =
      Task.Supervisor.async_nolink(Quillex.Search.TaskSupervisor, fn ->
        {uuid, hash, Highlight.spans(lines, lexer)}
      end)

    {:noreply, %{state | task: task}}
  end

  def handle_info({:lex, _stale}, state), do: {:noreply, state}

  def handle_info({ref, {uuid, hash, spans}}, %{task: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    publish(state, uuid, spans)
    {:noreply, notify_waiters(%{state | task: nil, cache: remember(state, uuid, {hash, spans})})}
  end

  def handle_info({ref, _late}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{task: %Task{ref: ref}} = state) do
    # A lexer that raised on this text: draw it plain rather than retry forever.
    publish(state, state.buffer_id, nil)
    {:noreply, notify_waiters(%{state | task: nil})}
  end

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}
  def handle_info({{Scenic.PubSub, :registered}, _}, state), do: {:noreply, state}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, state), do: {:noreply, state}

  # ── Internals ──

  defp schedule(state) do
    state = cancel_debounce(state)
    ref = make_ref()
    Process.send_after(self(), {:lex, ref}, @debounce_ms)
    %{state | debounce: ref}
  end

  defp cancel_debounce(%{debounce: nil} = state), do: state
  defp cancel_debounce(state), do: %{state | debounce: nil}

  defp cancel_task(%{task: nil} = state), do: state

  defp cancel_task(%{task: task} = state) do
    Task.shutdown(task, :brutal_kill)
    %{state | task: nil}
  end

  defp notify_waiters(%{task: nil, debounce: nil, waiters: waiters} = state) do
    Enum.each(waiters, &GenServer.reply(&1, :ok))
    %{state | waiters: []}
  end

  defp notify_waiters(state), do: state

  # A base document is not coming back once another is shown: PaneStore.show/2.
  defp remember(%{pane: :base}, _uuid, _found), do: %{}
  defp remember(%{cache: cache}, uuid, found), do: Map.put(cache, uuid, found)

  defp source_path(%{filepath: path}) when is_binary(path), do: path
  defp source_path(%{revision_of: path}), do: path
  defp source_path(_), do: nil

  # The single commit point.
  defp publish(%{pane: pane}, uuid, lines),
    do: Scenic.PubSub.publish(Sources.highlights(pane), %{buffer_id: uuid, lines: lines})
end
