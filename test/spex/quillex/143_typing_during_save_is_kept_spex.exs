defmodule Quillex.TypingDuringSaveIsKeptSpex do
  @moduledoc """
  Phase 143: a key typed while Ctrl+S is still writing a big file is kept.

  The save marked the buffer clean as of the moment it FINISHED writing, so a
  key that reached the buffer during the write counted as saved without being
  on disk. Half a second later the disk watcher saw disk and buffer differ,
  the buffer "clean", and reloaded the file: the key was gone (QA B-154).

  The window is the length of the write, so the scenario saves a 6 MB file
  and types at several delays after Ctrl+S. Whatever the timing, a key must
  never be lost, and a buffer that says it is clean must match the disk.
  """
  use SexySpex

  alias Quillex.TestHelpers.RealKeys

  @delays_ms [5, 15, 25, 35, 50, 70, 90, 120]

  setup_all do
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    Process.sleep(2000)
    Quillex.TestHelpers.AppReset.reset!()
    :ok
  end

  spex "A key typed while a big file is being saved is kept",
    tags: [:phase_143, :save, :keyboard, :scale] do
    scenario "Ctrl+S, then a key during the write, at several delays" do
      given_ "a 100,000-line file is open with the caret on its last line", context do
        path = Path.join(System.tmp_dir!(), "quillex_b154_big.txt")

        File.write!(
          path,
          Enum.map(1..100_000, &"line #{&1}: the quick brown fox jumps over the lazy dog\n")
        )

        :ok = Quillex.TestHelpers.FileOpener.open_file(path)

        # A fixed 3 s was too short late in a full run: wait until the file
        # is the active buffer, fully loaded, before the keys go to it.
        name = Path.basename(path)

        assert wait_until(fn ->
                 match?(%{name: ^name}, Quillex.Buffer.active()) and
                   length(elem(Quillex.Buffer.fetch(buffer_ref(path)), 1).lines) >= 100_000
               end),
               "setup: the big file never became the active, loaded buffer"

        Process.sleep(500)
        RealKeys.chord(:key_end, [:ctrl])
        RealKeys.letter("a", [])

        assert wait_until(fn -> last_line(path) == "a" end),
               "the setup key did not reach the open file: its last line is " <>
                 "#{inspect(last_line(path))}, the active buffer #{inspect(Quillex.Buffer.active())}"

        {:ok, Map.put(context, :path, path)}
      end

      when_ "each attempt presses Ctrl+S and types k a few ms later", context do
        attempts =
          for delay <- @delays_ms do
            RealKeys.letter("s", [:ctrl])
            Process.sleep(delay)
            RealKeys.letter("k", [])
            # The disk watcher polls every 500 ms; give it time to act.
            Process.sleep(1300)

            {:ok, snapshot} = Quillex.Buffer.fetch(buffer_ref(context.path))
            on_disk = context.path |> File.read!() |> String.split("\n") |> List.last()

            %{
              delay: delay,
              buffer: List.last(snapshot.lines),
              dirty?: snapshot.ref.dirty?,
              disk: on_disk
            }
          end

        {:ok, Map.put(context, :attempts, attempts)}
      end

      then_ "every key is still in the buffer, and a clean buffer matches the disk", context do
        typed = "a" <> String.duplicate("k", length(@delays_ms))

        assert last_line(context.path) == typed,
               "keys typed during a save were lost: #{inspect(context.attempts)}"

        for attempt <- context.attempts, not attempt.dirty? do
          assert attempt.buffer == attempt.disk,
                 "the buffer said it was saved but the disk lacks its text: #{inspect(attempt)}"
        end

        File.rm(context.path)
        {:ok, context}
      end
    end
  end

  defp buffer_ref(path) do
    name = Path.basename(path)
    Enum.find(Quillex.Buffer.list(), &(&1.name == name))
  end

  defp last_line(path) do
    {:ok, snapshot} = Quillex.Buffer.fetch(buffer_ref(path))
    List.last(snapshot.lines)
  end

  defp wait_until(fun, attempts \\ 100) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end
end
