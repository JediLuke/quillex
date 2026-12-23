defmodule Quillex.CLITargetTest do
  use ExUnit.Case, async: false

  # QA B-330: `qlx some.bin` matched the open as `{:ok, _}` inside a supervised
  # start_link, so a file Quillex cannot open stopped the editor from starting.
  setup do
    dir = Path.join(System.tmp_dir!(), "qlx_cli_target_#{System.os_time(:microsecond)}")
    File.mkdir_p!(dir)
    previous = System.get_env("QLX_TARGET")

    on_exit(fn ->
      if previous,
        do: System.put_env("QLX_TARGET", previous),
        else: System.delete_env("QLX_TARGET")

      File.rm_rf!(dir)
    end)

    {:ok, dir: dir}
  end

  test "a target that cannot be opened starts the editor with the reason shown", %{dir: dir} do
    path = Path.join(dir, "blob.bin")
    File.write!(path, <<0xFF, 0xFE, 0x00, 0x01>>)
    System.put_env("QLX_TARGET", path)
    # The status is one shared slot other tests write too: watch what is
    # published rather than read what is left.
    Scenic.PubSub.subscribe(Quillex.RadixCache.Sources.view())

    assert Quillex.CLI.start_link() == :ignore
    assert status_named?("blob.bin"), "no status message named the file"
  end

  defp status_named?(name) do
    receive do
      {{Scenic.PubSub, :data}, {_source, %{status_message: message}, _}}
      when is_binary(message) ->
        String.contains?(message, name) or status_named?(name)

      {{Scenic.PubSub, _}, _} ->
        status_named?(name)
    after
      2_000 -> false
    end
  end
end
