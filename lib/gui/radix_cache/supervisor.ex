defmodule Quillex.RadixCache.Supervisor do
  @moduledoc """
  RadixCache — the persistent frontend state tree (merlinex pattern).

  Boots with the app, survives all component lifecycle. Organized by data
  domain (buffers, view), NOT by UI layout. Components read from RadixCache
  stores via Scenic.PubSub (ETS-backed, O(1) reads) and subscribe for pushes.

  Store bus: `Scenic.PubSub` — stores → components: retained snapshots,
  instant `get/1`, retained value delivered on subscribe.

  If data isn't loaded yet, stores publish nil and components render loading
  states. The GUI thread never blocks.
  """

  use Supervisor

  alias Quillex.RadixCache.{HighlightStore, PaneStore}

  def start_link(opts) do
    Supervisor.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl Supervisor
  def init(_opts) do
    # Start Scenic.PubSub here so RadixCache stores can register before Scenic
    # boots. The scenic fork's Scenic.init skips its own start when one is
    # already running.
    ensure_scenic_pubsub()

    # Buffer state is published by Quillex.Buffer.Process / BufferManager,
    # which live under the Buffers supervision tree.
    children = [
      {Quillex.RadixCache.ViewStore, []},
      {PaneStore, pane: :main, follow: :active_buffer, name: PaneStore},
      # Project searches run off-process so typing never waits on ripgrep.
      {Task.Supervisor, name: Quillex.Search.TaskSupervisor},
      {Quillex.RadixCache.ProjectSearchStore, []},
      # Follows the pane; must start after PaneStore has registered its source.
      {HighlightStore, pane: :main, name: HighlightStore},
      # Every git command, and the store tasks that wait for them. Nothing is
      # started under it until Version Control is entered.
      {Task.Supervisor, name: Quillex.VCS.TaskSupervisor},
      # The left side of a comparison.
      {PaneStore, pane: :base, follow: :explicit, name: PaneStore.Base},
      {HighlightStore, pane: :base, name: HighlightStore.Base},
      {Quillex.RadixCache.VcsStore, []},
      # Follows VcsStore and the main pane, and drives the base pane.
      {Quillex.RadixCache.DiffStore, []},
      # Follows VcsStore, and lists the files it does not.
      {Quillex.RadixCache.TreeStore, []},
      # Follows VcsStore, and says what is compared while a bisect is going on.
      {Quillex.RadixCache.BisectStore, []},
      # Follows both, and a pane while blame is shown in it.
      {Quillex.RadixCache.BlameStore, []}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  defp ensure_scenic_pubsub do
    case GenServer.whereis(Scenic.PubSub) do
      nil -> Scenic.PubSub.start_link([])
      _pid -> :ok
    end
  end
end
