defmodule Quillex.RadixCache.PaneStoreTest do
  use ExUnit.Case, async: false

  alias Quillex.BufferSupervisor
  alias Quillex.RadixCache.{PaneStore, Sources}
  alias Quillex.Structs.BufState

  setup do
    on_exit(fn -> PaneStore.show(PaneStore.Base, nil) end)
  end

  defp unlisted_buffer(lines, opts \\ %{}) do
    {:ok, ref} =
      BufferSupervisor.do_start_buffer(
        BufState.new(Map.merge(%{name: "base", data: lines, read_only?: true}, opts))
      )

    ref.uuid
  end

  test "the main pane keeps its name, its source and the active buffer" do
    assert PaneStore.source() == :radix_pane_main
    {:ok, ref} = Quillex.Buffer.BufferManager.new_buffer(%{name: "active", data: ["hello"]})
    on_exit(fn -> Quillex.Buffer.BufferManager.close_buffer(ref) end)

    Scenic.PubSub.subscribe(PaneStore.source())
    uuid = ref.uuid

    assert_receive {{Scenic.PubSub, :data}, {:radix_pane_main, %{uuid: ^uuid} = document, _}},
                   1_000

    assert document.data == ["hello"]
    assert document.pane_view.viewed? == false
  end

  test "an explicit pane shows the buffer it is told to, at once, and only that" do
    one = unlisted_buffer(["one"])
    two = unlisted_buffer(["two"])
    Scenic.PubSub.subscribe(PaneStore.source(:base))

    :ok = PaneStore.show(PaneStore.Base, one)
    assert_receive {{Scenic.PubSub, :data}, {:radix_pane_base, %{uuid: ^one, data: ["one"]}, _}}

    :ok = PaneStore.show(PaneStore.Base, two)
    assert_receive {{Scenic.PubSub, :data}, {:radix_pane_base, %{uuid: ^two}, _}}

    # The first buffer is no longer followed.
    flush()
    GenServer.cast(buffer(one), {:action, {:move_cursor, :right, 1}})
    :ok = PaneStore.show(PaneStore.Base, nil)
    refute_receive {{Scenic.PubSub, :data}, {:radix_pane_base, %{uuid: ^one}, _}}, 50
    BufferSupervisor.stop_buffer(one)
    BufferSupervisor.stop_buffer(two)
    assert :sys.get_state(PaneStore.Base).buffer_uuid == nil
  end

  test "a read-only buffer takes a cursor through its pane, and no edits" do
    uuid = unlisted_buffer(["abc"])
    :ok = PaneStore.show(PaneStore.Base, uuid)
    Scenic.PubSub.subscribe(PaneStore.source(:base))

    ExUnit.CaptureLog.capture_log(fn ->
      GenServer.cast(PaneStore.Base, {:action, [{:insert, "x", :at_cursor}]})
      GenServer.cast(PaneStore.Base, {:action, [{:set_cursor, {1, 3}}]})
      assert_receive {{Scenic.PubSub, :data}, {_, %{cursor: %{col: 3}, data: ["abc"]}, _}}, 1_000
    end)

    :ok = PaneStore.show(PaneStore.Base, nil)
    BufferSupervisor.stop_buffer(uuid)
  end

  test "a stopped buffer is gone, with its source" do
    uuid = unlisted_buffer(["abc"])
    pid = GenServer.whereis(buffer(uuid))
    :ok = BufferSupervisor.stop_buffer(uuid)
    refute Process.alive?(pid)
    # Its source goes too, once Scenic.PubSub has seen the process exit.
    Scenic.PubSub.subscribe(Sources.buffer(uuid))
    assert Scenic.PubSub.get(Sources.buffer(uuid)) == nil
  end

  test "a buffer started for a pane is in no buffer list" do
    uuid = unlisted_buffer(["abc"])
    refute Enum.any?(Quillex.Buffer.list(), &(&1.uuid == uuid))
    refute Enum.any?(Quillex.Buffer.BufferManager.get_state().buffers, &(&1.uuid == uuid))
    :ok = BufferSupervisor.stop_buffer(uuid)
  end

  defp flush do
    receive do
      _message -> flush()
    after
      50 -> :ok
    end
  end

  defp buffer(uuid),
    do: {:via, Registry, {Quillex.BufferRegistry, {uuid, Quillex.Buffer.Process}}}
end
