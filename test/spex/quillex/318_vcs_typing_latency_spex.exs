defmodule Quillex.VcsTypingLatencySpex do
  @moduledoc """
  Typing in a 5,000-line file with 80 changes, without a comparison and with
  one on show: what a key costs until the pane has drawn it, and how long the
  marks take to follow. The numbers are printed; the limits asserted are loose,
  for a machine that is busy.
  """
  use SexySpex
  @moduletag timeout: 300_000

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{PaneStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo

  @keys 60

  setup_all do
    scratch = start!()
    line = &"line #{&1}: the quick brown fox jumps over the lazy dog"
    ScratchRepo.commit_files(scratch, %{"big.txt" => Enum.map_join(1..5_000, "\n", line)}, "Big")

    changed =
      Enum.map_join(1..5_000, "\n", fn n ->
        if rem(n, 62) == 0, do: "changed #{n}\nand one more", else: line.(n)
      end)

    ScratchRepo.write(scratch, "big.txt", changed)
    {:ok, scratch: scratch}
  end

  defp now, do: System.monotonic_time(:microsecond)

  # From the key's action being sent, as the pane sends it, to the pane having
  # built the picture with it in: asked for its state, it answers after that.
  defp key_ms do
    {line, col} = working().cursor
    pane = child_pid(:buffer_pane)
    started = now()
    GenServer.cast(PaneStore, {:action, {:insert, "x", :at_cursor}})
    wait_for(pane, &(&1.cursor == {line, col + 1}))
    (now() - started) / 1_000
  end

  defp wait_for(pane, done?) do
    if not done?.(:sys.get_state(pane).assigns.state), do: wait_for(pane, done?)
  end

  # From Enter to the base pane having the blank row that faces the new line.
  defp marks_ms(ref) do
    base = child_pid(:base_pane)
    fill = fn state -> state.decorations.fill |> Map.values() |> Enum.sum() end
    before = fill.(base())
    started = now()
    {:ok, _} = Quillex.Buffer.dispatch(ref, {:newline, :at_cursor})
    wait_for(base, &(fill.(&1) == before + 1))
    ms = (now() - started) / 1_000
    settle()
    ms
  end

  defp summary(times) do
    sorted = Enum.sort(times)
    at = &(sorted |> Enum.at(trunc(&1 * (length(sorted) - 1))) |> Float.round(1))
    %{median: at.(0.5), p95: at.(0.95), max: at.(1.0)}
  end

  defp type(count) do
    for(_ <- 1..count, do: key_ms()) |> summary()
  end

  spex "What a comparison costs the typing" do
    scenario "in 5,000 lines" do
      then_ "a key costs what it did, and the marks follow", context do
        {:ok, ref} =
          Quillex.Buffer.open(%{filepath: ScratchRepo.path(context.scratch, "big.txt")})

        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {2_500, 1}})
        assert wait_until(fn -> working().cursor == {2_500, 1} end)
        settle()
        _warm = type(10)
        alone = type(@keys)

        enter!()
        VcsStore.set_base("HEAD")
        await_split!("big.txt")
        _warm = type(10)
        settle()
        beside = type(@keys)
        settle()
        marks = summary(for _ <- 1..15, do: marks_ms(ref))

        IO.puts("LATENCY key alone, ms: #{inspect(alone)}")
        IO.puts("LATENCY key with a comparison, ms: #{inspect(beside)}")
        IO.puts("LATENCY key to marks, ms: #{inspect(marks)}")

        assert beside.median < alone.median + 25, inspect({alone, beside})
        assert marks.median < 500, inspect(marks)
        {:ok, context}
      end
    end
  end
end
