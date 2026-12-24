defmodule Quillex.VcsUnmodifiedFilesCostSpex do
  @moduledoc """
  "Show unmodified files" in a project of 20,000 files: how long the list takes to
  come, a folder of it to open, and a filter to find what it is for; and for how
  long the editor does not answer meanwhile. The numbers are printed; the limits
  asserted are loose, for a machine that is busy.
  """
  use SexySpex
  @moduletag timeout: 300_000

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{TreeStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo

  setup_all do
    scratch = start!()

    for folder <- 1..190 do
      path = ScratchRepo.path(scratch, "app/part_#{folder}")
      File.mkdir_p!(path)
      for n <- 1..100, do: File.write!(Path.join(path, "file_#{n}.ex"), "#{n}\n")
    end

    # And a folder that is large by itself.
    File.mkdir_p!(ScratchRepo.path(scratch, "many"))
    for n <- 1..1_000, do: File.write!(ScratchRepo.path(scratch, "many/#{n}.ex"), "#{n}\n")
    ScratchRepo.add_all(scratch)
    ScratchRepo.commit(scratch, "All of it")
    for n <- 1..190//10, do: ScratchRepo.write(scratch, "app/part_#{n}/file_7.ex", "changed\n")
    enter!()
    {:ok, scratch: scratch}
  end

  defp now, do: System.monotonic_time(:microsecond)

  # How long until `there?`, and the longest that the scene and the list were not to be
  # spoken to on the way, in ms.
  defp measure(label, act, there?) do
    started = now()
    act.()
    longest = wait(there?, 0)
    ms = Float.round((now() - started) / 1_000, 1)
    IO.puts("LATENCY #{label}: #{ms} ms, not answering for #{Float.round(longest, 1)} ms")
    settle()
    %{ms: ms, longest: longest}
  end

  defp wait(there?, longest) do
    asked = now()
    root_state()
    done? = there?.()
    longest = max(longest, (now() - asked) / 1_000)
    if done?, do: longest, else: wait(there?, longest)
  end

  defp set(field, value), do: fn -> VcsStore.set_view(field, value) end

  spex "What every file costs" do
    scenario "in 20,000 of them" do
      then_ "the list comes, and the editor goes on answering", context do
        runs = [
          measure("the tree", set(:show_unmodified?, true), fn -> length(rows()) > 2_000 end),
          measure(
            "a folder of 1,000 more",
            set(:opened, MapSet.new([{:unstaged, "many/"}])),
            fn -> length(rows()) > 3_000 end
          ),
          measure("a filter that finds 190", set(:filter, "file_77."), fn ->
            match?(%{found: %{paths: [_ | _]}}, TreeStore.get_state()) and
              Enum.any?(row_ids(), &(&1 == {:unstaged, "app/part_1/file_77.ex"}))
          end),
          measure("another that finds too many", set(:filter, "file"), fn ->
            List.last(rows()).id == {:note, :found}
          end),
          measure("no filter", set(:filter, ""), fn -> length(rows()) > 3_000 end),
          measure("the tree gone", set(:show_unmodified?, false), fn -> length(rows()) < 50 end)
        ]

        assert Enum.max(Enum.map(runs, & &1.ms)) < 3_000
        assert Enum.max(Enum.map(runs, & &1.longest)) < 500
        leave!()
        {:ok, context}
      end
    end
  end
end
