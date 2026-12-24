defmodule Quillex.VcsFocusSpex do
  @moduledoc """
  Which side the keyboard is in, and what each side does with it. The base is
  read, never written; everything else acts on the working copy.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    {:ok, scratch: start!()}
  end

  defp click_in(pane, shift \\ {0, 0}) do
    {x, y} = point_in(pane, shift)
    Probes.click(x, y)
    settle()
  end

  defp clipboard, do: File.read!("/tmp/quillex_test_clipboard")

  spex "Two sides, one keyboard" do
    scenario "moving it" do
      given_ "a changed file side by side", context do
        enter_branches!()
        show!("lib/calc.ex")
        assert working().focused
        {:ok, context}
      end

      then_ "a click gives it to the side clicked, and takes it from the other", context do
        click_in(:base_pane)
        assert {base().focused, working().focused} == {true, false}
        assert root_state().keyboard_owner == :base_pane
        click_in(:buffer_pane)
        assert {base().focused, working().focused} == {false, true}
        {:ok, context}
      end

      then_ "F6 goes back and forth, and the menu has it", context do
        Probes.send_keys("f6", [])
        assert wait_until(fn -> base().focused and not working().focused end)
        Probes.send_keys("f6", [])
        assert wait_until(fn -> working().focused and not base().focused end)
        assert menu_item(:vcs, "vcs_other_side").shortcut == "F6"
        assert menu_item(:vcs, "vcs_other_side").enabled?
        {:ok, context}
      end
    end

    scenario "in the base" do
      then_ "the caret moves and the working copy's does not", context do
        click_in(:base_pane)
        {line, _} = base().cursor
        still = working().cursor
        Probes.send_keys("down", [])
        assert wait_until(fn -> elem(base().cursor, 0) == line + 1 end)
        Probes.send_keys("home", ["ctrl"])
        assert wait_until(fn -> base().cursor == {1, 1} end)
        assert working().cursor == still
        {:ok, context}
      end

      then_ "a line is selected with the keyboard and copied", context do
        {:ok, ref} = {:ok, %{uuid: Quillex.RadixCache.DiffStore.get_state().left.buffer_uuid}}
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {100, 1}})
        assert wait_until(fn -> base().cursor == {100, 1} end)
        Probes.send_keys("end", ["shift"])
        assert wait_until(fn -> base().selection != nil end)
        Probes.send_keys("c", ["ctrl"])
        assert wait_until(fn -> clipboard() == "line 100" end), inspect(clipboard())
        {:ok, context}
      end

      then_ "a drag selects, and only there", context do
        {x, y} = point_in(:base_pane)
        Probes.mouse_down(x - 60, y)
        Probes.send_mouse_move(x - 60, y + 48)
        assert wait_until(fn -> base().selection != nil end)
        Probes.mouse_up(x - 60, y + 48)
        settle()
        assert working().selection == nil
        {:ok, context}
      end

      then_ "typing changes neither side and says why", context do
        lines = {base().lines, working().lines}
        Probes.send_text("x")
        assert wait_until(fn -> Query.text_visible?("and cannot be edited") end)
        assert root_state().status_message =~ ~r/^This side is main as of [0-9a-f]{7}/
        settle()
        assert {base().lines, working().lines} == lines
        assert base().focused
        {:ok, context}
      end
    end

    scenario "what is asked for from the base is done to the working copy" do
      then_ "find searches the working side only", context do
        click_in(:base_pane)
        Probes.send_keys("f", ["ctrl"])
        assert wait_until(fn -> child_state(:search_bar) != nil end)
        Probes.send_text("one more")
        assert wait_until(fn -> root_state().search_total_matches == 1 end)
        assert working().search_matches != []
        assert base().search_matches == []
        settle()
        # Its clicks are its own, over whichever side it lies.
        Probes.send_keys("escape", [])
        assert wait_until(fn -> child_state(:search_bar) == nil end)
        settle()
        assert working().focused
        {:ok, context}
      end

      then_ "undo and save too", context do
        click_in(:buffer_pane)
        before = working().lines
        Probes.send_text("z")
        assert wait_until(fn -> working().lines != before end)
        Probes.send_keys("f6", [])
        assert wait_until(fn -> base().focused end)
        settle()
        Probes.send_keys("s", ["ctrl"])
        file = ScratchRepo.path(context.scratch, "lib/calc.ex")
        assert wait_until(fn -> File.read!(file) == Enum.join(working().lines, "\n") end)
        Probes.send_keys("z", ["ctrl"])
        assert wait_until(fn -> working().lines == before end)
        {:ok, context}
      end
    end

    scenario "under a dialog" do
      then_ "neither side hears a click or a key", context do
        click_in(:base_pane)
        before = {base().cursor, working().cursor, working().lines}
        Probes.send_keys("g", ["ctrl"])
        assert wait_until(fn -> root_state().show_goto_line end)
        settle()
        assert {base().focused, working().focused} == {false, false}
        assert base().overlay_open == true and working().overlay_open == true
        Probes.send_text("7")
        settle()
        assert {base().cursor, working().cursor, working().lines} == before
        Probes.send_keys("escape", [])
        assert wait_until(fn -> not root_state().show_goto_line end)
        settle()
        refute base().overlay_open
        {:ok, context}
      end
    end
  end
end
