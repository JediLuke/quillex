defmodule Quillex.Buffer.CallBufferGoneTest do
  use ExUnit.Case, async: false

  alias Quillex.Buffer.BufferManager

  # The Registry forgets a dead process in its partition processes, some
  # time after the death, and `Registry.lookup/2` does not check that a pid
  # is alive. Holding the partitions keeps that window open: a buffer closed
  # a moment ago is still found, and a call to it finds no process. Rapid
  # Ctrl+W hit it and crashed the root scene (QA B-322).
  test "a buffer that has died but is still registered is :not_found" do
    uuid = "b322-#{System.unique_integer([:positive])}"
    key = {uuid, Quillex.Buffer.Process}
    parent = self()

    pid =
      spawn(fn ->
        {:ok, _} = Registry.register(Quillex.BufferRegistry, key, nil)
        send(parent, :registered)

        receive do
          :stop -> :ok
        end
      end)

    assert_receive :registered

    partitions =
      for {_id, p, _type, _mods} <- Supervisor.which_children(Quillex.BufferRegistry),
          is_pid(p),
          do: p

    Enum.each(partitions, &:sys.suspend/1)
    on_exit(fn -> Enum.each(partitions, &:sys.resume/1) end)

    ref = Process.monitor(pid)
    send(pid, :stop)
    assert_receive {:DOWN, ^ref, :process, ^pid, _}

    assert [{^pid, _}] = Registry.lookup(Quillex.BufferRegistry, key)
    assert {:error, :not_found} = BufferManager.call_buffer(%{uuid: uuid}, :get_state)
  end
end
