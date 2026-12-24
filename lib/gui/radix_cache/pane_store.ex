defmodule Quillex.RadixCache.PaneStore do
  @moduledoc """
  The pane store — the control plane for a store-backed text surface.

  Owns the retained `:radix_pane_main` source and presents a STABLE contract
  to the TextField: one source to subscribe, one dispatch target for actions,
  fixed for the widget's whole life. Which buffer the pane displays is a
  backend concern:

  - subscribes to `:radix_buffers` to learn the active buffer
  - on change, does the subscription-switching itself: unsubscribe the old
    buffer's source, hydrate from the new one's retained snapshot, subscribe
    for its pushes — and republishes everything on the pane source
  - forwards `{:action, [...]}` casts to the active buffer's process

  So a buffer switch is invisible to the GUI: the TextField just receives a
  different document on the same source and re-renders. No component
  recreation, no cursor smuggling, no widget lifecycle choreography.

  The pane source never publishes nil — before any buffer exists there is
  simply no retained value yet, which the TextField's hydrate path already
  treats as "render from init params".

  ## Instances

  Each pane is one PaneStore, with its own source and its own way of choosing a
  buffer:

    * `pane: :main, follow: :active_buffer` — the editor, as described above,
      registered under this module's name.
    * `pane: :base, follow: :explicit` — shows whatever `show/2` says and
      ignores the buffer list. Registered as `PaneStore.Base`; it holds the
      left side of a comparison, whose buffer is in no list.

  The widget contract is the same for both.
  """
  use GenServer
  require Logger

  alias Quillex.RadixCache.Sources

  @type follow :: :active_buffer | :explicit

  def child_spec(opts) do
    %{id: Keyword.fetch!(opts, :name), start: {__MODULE__, :start_link, [opts]}}
  end

  @doc "Start one pane's store: `:pane`, `:follow` and `:name` are all required."
  @spec start_link(pane: atom(), follow: follow(), name: atom()) :: GenServer.on_start()
  def start_link(opts) do
    pane = Keyword.fetch!(opts, :pane)
    follow = Keyword.fetch!(opts, :follow)
    GenServer.start_link(__MODULE__, {pane, follow}, name: Keyword.fetch!(opts, :name))
  end

  @doc "The pane's Scenic.PubSub source — what a TextField subscribes to."
  def source(pane \\ :main), do: Sources.pane(pane)

  @doc """
  Show a buffer in a `follow: :explicit` pane, or nothing. When this returns
  the buffer's document has been published on the pane's source. `nil` stops
  following and leaves the last document there, since a source never publishes
  nil; whoever draws the pane stops drawing it.
  """
  @spec show(GenServer.server(), String.t() | nil) :: :ok
  def show(server, uuid) when is_binary(uuid) or is_nil(uuid),
    do: GenServer.call(server, {:show, uuid})

  # ── GenServer ──

  def init({pane, follow}) when follow in [:active_buffer, :explicit] do
    Scenic.PubSub.register(Sources.pane(pane))
    # Subscribe before the buffer tree boots; the first :radix_buffers
    # publish tells us which buffer to follow.
    if follow == :active_buffer, do: Scenic.PubSub.subscribe(Sources.buffers())
    {:ok, %{pane: pane, follow: follow, buffer_uuid: nil, last_action_at: nil, views: %{}}}
  end

  def handle_call({:show, uuid}, _from, %{follow: :explicit, buffer_uuid: uuid} = state),
    do: {:reply, :ok, state}

  def handle_call({:show, uuid}, _from, %{follow: :explicit} = state) do
    unsubscribe_buffer(state.buffer_uuid)
    # A buffer shown this way is not coming back, so its viewport is forgotten.
    state = %{state | buffer_uuid: uuid, views: Map.delete(state.views, state.buffer_uuid)}

    if uuid do
      # Subscribed first: that waits for everything the buffer has published,
      # so there is a snapshot to read.
      Scenic.PubSub.subscribe(Sources.buffer(uuid))
      buf = Scenic.PubSub.get!(Sources.buffer(uuid))
      Scenic.PubSub.publish(Sources.pane(state.pane), pane_snapshot(buf, state, uuid))
    end

    {:reply, :ok, state}
  end

  # Action dispatch from the TextField — forward to the active buffer's store.
  def handle_cast({:action, actions}, %{buffer_uuid: nil} = state) do
    Logger.warning("PaneStore: dropping #{inspect(actions)} — no active buffer")
    {:noreply, state}
  end

  def handle_cast({:action, actions}, %{buffer_uuid: uuid} = state) do
    GenServer.cast(buffer_via(uuid), {:action, actions})
    # Dispatch-latency telemetry: stamp the forward; the next republish
    # closes the loop (see handle_info below). Costs one Map.put when
    # healthy; logs only when the pipeline stalls.
    {:noreply, %{state | last_action_at: System.monotonic_time(:millisecond)}}
  end

  def handle_cast({:view_state, view}, %{buffer_uuid: uuid} = state)
      when not is_nil(uuid) and is_map(view) do
    views = Map.put(state.views, uuid, Map.take(view, [:offset_x, :offset_y, :top, :folds]))
    {:noreply, %{state | views: views}}
  end

  # Buffer-list snapshots: retarget when the active buffer changes.
  def handle_info(
        {{Scenic.PubSub, :data}, {:radix_buffers, %{active_buf: active}, _ts}},
        state
      ) do
    new_uuid = active && active.uuid

    cond do
      new_uuid == state.buffer_uuid ->
        {:noreply, state}

      is_nil(new_uuid) ->
        # Cannot happen while the last-buffer guard holds, but stay honest:
        # stop following the old buffer; the pane retains its last snapshot.
        unsubscribe_buffer(state.buffer_uuid)
        {:noreply, %{state | buffer_uuid: nil}}

      true ->
        unsubscribe_buffer(state.buffer_uuid)

        # Hydrate the pane immediately from the retained snapshot, then
        # subscribe for pushes. Subscribe re-delivers the retained value,
        # so nothing published in between can be missed (republishing the
        # same snapshot twice is an idempotent render).
        case Scenic.PubSub.get(Sources.buffer(new_uuid)) do
          nil ->
            :ok

          buf ->
            Scenic.PubSub.publish(Sources.pane(state.pane), pane_snapshot(buf, state, new_uuid))
        end

        Scenic.PubSub.subscribe(Sources.buffer(new_uuid))
        {:noreply, %{state | buffer_uuid: new_uuid}}
    end
  end

  # The followed buffer's snapshots: republish on the pane source. Snapshots
  # from a source we already switched away from are dropped.
  def handle_info({{Scenic.PubSub, :data}, {source, buf, _ts}}, %{buffer_uuid: uuid} = state) do
    if uuid && source == Sources.buffer(uuid) do
      Scenic.PubSub.publish(Sources.pane(state.pane), pane_snapshot(buf, state, uuid))
    end

    # Dispatch-latency telemetry: how long from the last action forward to
    # this republish? Intermittent multi-hundred-ms stalls here are the
    # prime suspect for both the shifting spex-timing failures and the
    # "pane updating very slowly" QA report (A8). Log only on stall.
    state =
      case state.last_action_at do
        nil ->
          state

        t0 ->
          delta = System.monotonic_time(:millisecond) - t0

          if delta > 100 do
            Logger.warning("[pane-latency] action -> republish took #{delta}ms (stall)")
          end

          %{state | last_action_at: nil}
      end

    {:noreply, state}
  end

  def handle_info({{Scenic.PubSub, :registered}, _}, state), do: {:noreply, state}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, state), do: {:noreply, state}

  # ── Internals ──

  defp unsubscribe_buffer(nil), do: :ok
  defp unsubscribe_buffer(uuid), do: Scenic.PubSub.unsubscribe(Sources.buffer(uuid))

  # A buffer nobody has looked at yet has no remembered viewport; `viewed?:
  # false` lets the pane bring the cursor on screen instead of restoring an
  # origin that was never chosen (opening a file AT a search match).
  defp pane_snapshot(buf, state, uuid) do
    Map.put(
      buf,
      :pane_view,
      Map.get(state.views, uuid, %{offset_x: 0, offset_y: 0, folds: [], viewed?: false})
    )
  end

  defp buffer_via(uuid),
    do: {:via, Registry, {Quillex.BufferRegistry, {uuid, Quillex.Buffer.Process}}}
end
