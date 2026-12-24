defmodule Quillex.VcsBlameCostSpex do
  @moduledoc """
  What blame costs in a file of 10,000 lines that 2,000 commits have made: once
  to read it, and with every key. The numbers are printed; the limits asserted
  are loose, for a machine that is busy.
  """
  use SexySpex
  @moduletag timeout: 300_000

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{BlameStore, PaneStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.Git.Exec

  @lines 10_000
  @commits 2_000
  @keys 60

  setup_all do
    scratch = start!()
    Exec.assert_writable!(scratch.path)
    head = ScratchRepo.head(scratch)
    stream = Path.join(scratch.path, ".git/history")
    File.write!(stream, history(head))

    # The scratch repository's own, and quicker than 2,000 commits one by one.
    {_, 0} =
      System.cmd(
        "sh",
        ["-c", "git fast-import --quiet < .git/history && git reset --hard --quiet"],
        cd: scratch.path,
        stderr_to_stdout: true
      )

    {:ok, scratch: scratch}
  end

  # Each commit writes five lines of its own.
  defp history(head) do
    lines = :array.from_list(for n <- 1..@lines, do: line(n, 0))

    {commits, _lines} =
      Enum.map_reduce(1..@commits, lines, fn commit, lines ->
        lines =
          for n <- 0..4, reduce: lines do
            lines ->
              at = rem(commit * 7_919 + n * 2_003, @lines)
              :array.set(at, line(at + 1, commit), lines)
          end

        {commit(commit, head, Enum.join(:array.to_list(lines), "\n") <> "\n"), lines}
      end)

    commits
  end

  defp line(n, commit), do: "line #{n}: written by commit #{commit}, and nobody since"

  defp commit(number, head, text) do
    message = "Commit #{number}\n\nIt says why, at some length."

    [
      "commit refs/heads/work\n",
      "committer Author #{rem(number, 9)} <a@example.invalid> #{1_600_000_000 + number * 3_600} +0000\n",
      "data #{byte_size(message)}\n#{message}\n",
      if(number == 1, do: "from #{head}\n", else: ""),
      "M 100644 inline long.txt\ndata #{byte_size(text)}\n#{text}\n"
    ]
  end

  defp now, do: System.monotonic_time(:microsecond)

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

  defp summary(times) do
    sorted = Enum.sort(times)
    at = &(sorted |> Enum.at(trunc(&1 * (length(sorted) - 1))) |> Float.round(1))
    %{median: at.(0.5), p95: at.(0.95), max: at.(1.0)}
  end

  defp type(ref, line) do
    {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {line, 1}})
    assert wait_until(fn -> working().cursor == {line, 1} end)
    settle()
    for _ <- 1..5, do: key_ms()
    for _ <- 1..@keys, do: key_ms()
  end

  defp blame(pane) do
    VcsStore.set_blame(:pane, pane)
    assert wait_until(fn -> working().annotations != nil == (pane != nil) end)
    BlameStore.await_idle()
    settle()
  end

  spex "What blame costs" do
    scenario "in 10,000 lines and 2,000 commits" do
      then_ "it is read once, off to the side, and a key costs about what it did", context do
        path = ScratchRepo.path(context.scratch, "long.txt")
        {:ok, ref} = Quillex.Buffer.open(%{filepath: path})
        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        enter_branches!()

        started = now()
        VcsStore.set_blame(:pane, :main)
        assert wait_until(fn -> working().annotations != nil end)
        said = (now() - started) / 1_000

        # Meanwhile the editor is there to be typed in.
        first = working().annotations.runs
        key = key_ms()
        assert wait_until(fn -> length(working().annotations.runs) > 1_000 end, 60_000)
        read = (now() - started) / 1_000
        BlameStore.await_idle()
        IO.puts("BLAME column there after #{round(said)} ms, blame after #{round(read)} ms")
        IO.puts("BLAME a key while it is read (#{inspect(first)}): #{Float.round(key, 1)} ms")

        runs =
          for line <- [5_000, 5_100, 5_200] do
            blame(nil)
            off = type(ref, line)
            blame(:main)
            [off, type(ref, line + 5)]
          end

        [off, on] = Enum.zip_with(runs, &summary(List.flatten(&1)))
        IO.puts("BLAME LATENCY key without, ms: #{inspect(off)}")
        IO.puts("BLAME LATENCY key with, ms: #{inspect(on)}")

        follows =
          for _ <- 1..10 do
            before = :sys.get_state(BlameStore).laid
            started = now()
            {:ok, _} = Quillex.Buffer.dispatch(ref, {:newline, :at_cursor})
            assert wait_until(fn -> :sys.get_state(BlameStore).laid != before end)
            BlameStore.await_idle()
            (now() - started) / 1_000
          end

        IO.puts("BLAME key to a fresh blame, ms: #{inspect(summary(follows))}")
        assert said < 2_000
        assert read < 60_000
        assert on.median < off.median + 25, inspect({off, on})
        leave!()
        {:ok, context}
      end
    end
  end
end
