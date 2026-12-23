defmodule Quillex.TreeWheelKeepsUpInBigFolderSpex do
  @moduledoc """
  QA B-291: in a folder of 3,000 files every scroll step cost the file tree
  ~210 ms, because re-registering the rows looked each one up with a walk of
  the whole tree (O(rows²)). Ten wheel notches, sent in 0.17 s, took 2.3 s to
  reach the screen; a scrollbar drag trailed the hand by seconds.

  The oracle is where the tree itself says the first file's row is. With
  6,000 rows, in a spex (its tree root is the whole worktree, which costs
  more than the QA display's), the fastest of three bursts of ten notches
  lands ~3.9 s after its first notch with the fix and ~11.7 s without it.
  What is left is linear (every row is drawn and registered on each step):
  the bound guards the quadratic blow-up, not the remaining lag.
  """
  use SexySpex
  @moduletag timeout: 180_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  @files 6_000
  @nav_x 125
  @nav_y 600
  @bound_ms 7_000

  defp wait_until(fun, attempts \\ 100) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    dir = Path.join(File.cwd!(), "000_b291_#{System.os_time(:microsecond)}")
    File.mkdir_p!(dir)

    for i <- 0..(@files - 1) do
      File.write!(Path.join(dir, "f#{String.pad_leading("#{i}", 4, "0")}.txt"), "file #{i}\n")
    end

    on_exit(fn ->
      File.rm_rf!(dir)
      AppReset.reset!()
    end)

    {:ok, dir: dir}
  end

  defp shown?(path), do: Path.basename(path) in ScriptInspector.extract_rendered_text()

  defp row_y(path) do
    {:ok, {_x, y}} = SemanticProbe.screen_centre("item_text_#{path}")
    y
  end

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  spex "The file tree keeps up with the wheel in a folder of 6,000 files",
    tags: [:file_tree, :mouse, :scale] do
    scenario "ten wheel notches over an open 6,000-file folder" do
      given_ "the folder open in the tree, and the size of one notch measured", context do
        toggle_file_nav()

        assert wait_until(fn -> shown?(context.dir) end),
               "setup: the tree never showed the folder"

        Probes.click_element("item_text_#{context.dir}")
        first = Path.join(context.dir, "f0000.txt")
        assert wait_until(fn -> shown?(first) end), "setup: the click did not open the folder"
        Process.sleep(500)

        y0 = row_y(first)
        Probes.send_scroll(0, -1, @nav_x, @nav_y)
        assert wait_until(fn -> row_y(first) < y0 end), "setup: one wheel notch did not scroll"
        Process.sleep(1_000)
        y1 = row_y(first)
        {:ok, Map.merge(context, %{first: first, y1: y1, step: y0 - y1})}
      end

      when_ "bursts of ten notches are sent, 16 ms apart: down, up, down", context do
        # Three bursts, the fastest counts: the host's load can slow one, but
        # before the fix every burst took over 2 s.
        burst = fn y_from, dy ->
          started = System.monotonic_time(:millisecond)

          for _ <- 1..10 do
            Probes.send_scroll(0, dy, @nav_x, @nav_y)
            Process.sleep(16)
          end

          target = y_from + 10 * dy * context.step
          landed? = fn -> abs(row_y(context.first) - target) < 1 end
          assert wait_until(landed?, 300), "the tree never reached the tenth notch"
          Process.sleep(500)
          {System.monotonic_time(:millisecond) - started, target}
        end

        {down, y2} = burst.(context.y1, -1)
        {up, y3} = burst.(y2, 1)
        {again, _} = burst.(y3, -1)
        {:ok, Map.put(context, :bursts, [down, up, again])}
      end

      then_ "the tree is at the tenth notch within #{@bound_ms} ms of the first", context do
        IO.puts("B-291: bursts of ten wheel notches landed in #{inspect(context.bursts)} ms")
        fastest = Enum.min(context.bursts)

        assert fastest < @bound_ms,
               "ten wheel notches took at best #{fastest} ms to reach the tree " <>
                 "(one notch = #{context.step} px, #{@files} rows): it trails the mouse"

        {:ok, context}
      end
    end
  end
end
