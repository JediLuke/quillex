defmodule Quillex.VcsTypingLatencySpex do
  @moduledoc """
  Typing in a 5,000-line file with 80 changes, without a comparison, with one on
  show, with its unchanged lines collapsed, and with half of it staged: what a key
  costs until the pane has drawn it, and how long the marks take to follow. The numbers are printed; the limits asserted are loose,
  for a machine that is busy.
  """
  use SexySpex
  @moduletag timeout: 300_000

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, PaneStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo

  @keys 60

  setup_all do
    scratch = start!()
    line = &"line #{&1}: the quick brown fox jumps over the lazy dog"
    ScratchRepo.commit_files(scratch, %{"big.txt" => Enum.map_join(1..5_000, "\n", line)}, "Big")

    changed =
      Enum.map_join(1..5_000, "\n", fn n ->
        if rem(n, 62) == 0,
          do: String.replace(line.(n), "brown", "red") <> "\nand one more",
          else: line.(n)
      end)

    ScratchRepo.write(scratch, "big.txt", changed)

    # Every other change of those, for the index.
    half =
      changed
      |> String.split("\n")
      |> Enum.chunk_every(126)
      |> Enum.map_join("\n", fn lines ->
        lines
        |> Enum.map(&String.replace(&1, "red", "brown"))
        |> Enum.zip_with(lines, fn plain, line -> {plain, line} end)
        |> Enum.with_index()
        |> Enum.map_join("\n", fn {{plain, line}, i} -> if i < 63, do: line, else: plain end)
      end)

    {:ok, scratch: scratch, half: half}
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

  # Each run on a line of its own: a key costs more the longer its line is, and
  # on one line whatever is measured last is the slowest.
  defp type(ref, line) do
    {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {line, 1}})
    assert wait_until(fn -> working().cursor == {line, 1} end)
    settle()
    for _ <- 1..5, do: key_ms()
    for _ <- 1..@keys, do: key_ms()
  end

  defp collapse(on?) do
    VcsStore.set_option(:collapse_unchanged, on?)
    settle()
    assert map_size(working().decorations.collapsed) > 70 == on?
  end

  spex "What a comparison costs the typing" do
    scenario "in 5,000 lines" do
      then_ "a key costs what it did, and the marks follow", context do
        {:ok, ref} =
          Quillex.Buffer.open(%{filepath: ScratchRepo.path(context.scratch, "big.txt")})

        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        type(ref, 2_490)

        # In turn, for a machine that gets slower or faster meanwhile.
        runs =
          for line <- [2_500, 2_510, 2_520] do
            alone = type(ref, line)
            enter!()
            await_split!("big.txt")
            assert map_size(working().decorations.ranges) > 70
            beside = type(ref, line + 5)
            collapse(true)
            collapsed = type(ref, line + 7)
            collapse(false)
            leave!()
            [alone, beside, collapsed]
          end

        [alone, beside, collapsed] = Enum.zip_with(runs, &summary(List.flatten(&1)))
        enter!()
        await_split!("big.txt")
        marks = summary(for _ <- 1..15, do: marks_ms(ref))
        collapse(true)
        collapsed_marks = summary(for _ <- 1..15, do: marks_ms(ref))
        collapse(false)

        ScratchRepo.write(context.scratch, ".git/half", context.half)
        id = ScratchRepo.git!(context.scratch, ["hash-object", "-w", ".git/half"])
        entry = "100644,#{String.trim(id)},big.txt"
        ScratchRepo.git!(context.scratch, ["update-index", "--cacheinfo", entry])

        assert wait_until(fn ->
                 Enum.count(DiffStore.get_state().areas, &(&1 == :staged)) > 30
               end)

        settle()
        staged = summary(type(ref, 2_535))
        staged_marks = summary(for _ <- 1..15, do: marks_ms(ref))

        IO.puts("LATENCY key alone, ms: #{inspect(alone)}")
        IO.puts("LATENCY key with a comparison, ms: #{inspect(beside)}")
        IO.puts("LATENCY key with unchanged lines collapsed, ms: #{inspect(collapsed)}")
        IO.puts("LATENCY key to marks, ms: #{inspect(marks)}")
        IO.puts("LATENCY key to marks, collapsed, ms: #{inspect(collapsed_marks)}")
        IO.puts("LATENCY key with half of it staged, ms: #{inspect(staged)}")
        IO.puts("LATENCY key to marks, half of it staged, ms: #{inspect(staged_marks)}")

        assert beside.median < alone.median + 25, inspect({alone, beside})
        assert collapsed.median < alone.median + 25, inspect({alone, collapsed})
        assert marks.median < 500, inspect(marks)
        assert collapsed_marks.median < 500, inspect(collapsed_marks)
        assert staged.median < alone.median + 25, inspect({alone, staged})
        assert staged_marks.median < 500, inspect(staged_marks)
        {:ok, context}
      end
    end
  end
end
