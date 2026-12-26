defmodule Quillex.VcsLinkedScrollSpex do
  @moduledoc "The two sides of a comparison scroll as one, whichever is scrolled."
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.TestHelpers.{RealKeys, ScratchRepo}
  alias ScenicMcp.Probes

  setup_all do
    scratch = start!()
    wide = String.duplicate("wide ", 80)

    for {name, count} <- [{"wide.txt", 120}] do
      ScratchRepo.write(scratch, name, Enum.map_join(1..count, "\n", &"#{&1} #{wide}"))
    end

    {:ok, scratch: scratch}
  end

  defp wheel(pane, dx, dy) do
    {x, y} = point_in(pane)
    before = offsets(child_state(pane))
    Probes.send_scroll(dx, dy, x, y)
    assert wait_until(fn -> offsets(child_state(pane)) != before end), "#{pane} did not scroll"
    settle()
  end

  spex "Linked scrolling" do
    scenario "down and up" do
      given_ "a changed file side by side", context do
        enter_branches!()
        show!("lib/calc.ex")
        {:ok, Map.put(context, :state, root_state())}
      end

      then_ "the wheel over the right side moves the left", context do
        wheel(:buffer_pane, 0, -3)
        assert working().scroll.offset_y > 0
        assert level?()
        {:ok, context}
      end

      then_ "the wheel over the left side moves the right", context do
        wheel(:base_pane, 0, -4)
        assert level?()
        wheel(:base_pane, 0, 2)
        assert level?()
        {:ok, context}
      end

      then_ "past the change, lines that match are still level", context do
        Stream.repeatedly(fn -> wheel(:base_pane, 0, -6) end)
        |> Enum.find(fn _ -> top_line(working()) > 101 end)

        assert top_line(working()) > 101
        assert top_line(working()) == top_line(base()) + 1
        assert display_row(base(), 180) == display_row(working(), 181)
        {:ok, context}
      end

      then_ "so do keys: the end of one is the end of both", context do
        {x, y} = point_in(:buffer_pane)
        Probes.click(x, y)
        Probes.send_keys("end", ["ctrl"])
        assert wait_until(fn -> elem(working().cursor, 0) == 201 end)
        settle()
        assert level?()
        {:ok, context}
      end

      then_ "the scene that passes it on has kept nothing of it", context do
        kept = [:vcs, :compare, :frame, :keyboard_owner]
        now = root_state()
        assert Map.take(now, [:compare, :frame]) == Map.take(context.state, [:compare, :frame])
        assert Map.keys(now) == Map.keys(context.state), inspect(kept)
        {:ok, context}
      end
    end

    scenario "sideways" do
      then_ "the longer side takes the other with it", context do
        assert wait_until(fn -> "wide.txt" in row_ids() end, 10_000)
        show!("wide.txt")
        wheel(:buffer_pane, -6, 0)
        assert working().scroll.offset_x > 0
        # The left side is one empty line: it cannot follow, nor hold it back.
        wheel(:buffer_pane, 0, -3)
        assert working().scroll.offset_x > 0
        {:ok, context}
      end

      then_ "and with long lines on both sides, both go", context do
        long = String.duplicate("long ", 80)
        ScratchRepo.git!(context.scratch, ["checkout", "--quiet", "-B", "again", "work"])
        ScratchRepo.commit_files(context.scratch, %{"both.txt" => "a #{long}\nb #{long}\n"}, "b")
        Quillex.RadixCache.VcsStore.set_mode(:direct)
        Quillex.RadixCache.VcsStore.set_base("again")
        ScratchRepo.write(context.scratch, "both.txt", "a #{long}\nc #{long}\n")
        Quillex.RadixCache.VcsStore.refresh()
        assert wait_until(fn -> "both.txt" in row_ids() end, 10_000)
        show!("both.txt")
        wheel(:base_pane, -6, 0)
        assert working().scroll.offset_x > 0
        assert level?()
        {:ok, context}
      end

      then_ "Shift and the wheel go sideways over either side, whichever has the keyboard",
            context do
        for typed_in <- [:buffer_pane, :base_pane], over <- [:base_pane, :buffer_pane] do
          {x, y} = point_in(typed_in)
          Probes.click(x, y)
          assert wait_until(fn -> child_state(typed_in).focused end)
          {x, y} = point_in(over)
          Probes.send_scroll(60, 0, x, y)
          assert wait_until(fn -> child_state(over).scroll.offset_x == 0 end)
          settle()

          RealKeys.send!({:key, {:key_leftshift, 1, []}})
          Probes.send_scroll(0, -3, x, y)

          assert wait_until(fn -> child_state(over).scroll.offset_x > 0 end, 2_000),
                 "#{over}, typing in #{typed_in}"

          RealKeys.send!({:key, {:key_leftshift, 0, []}})
          settle()
          assert level?()
        end

        {:ok, context}
      end

      then_ "and once Shift is up again the wheel goes down, on both", context do
        for pane <- [:base_pane, :buffer_pane], do: refute(child_state(pane).scroll.shift_held)
        {:ok, context}
      end
    end
  end
end
