defmodule Quillex.VcsMovingSpex do
  @moduledoc """
  Going through the changes with Alt and the arrows, on from one file into the
  next, and through the files with Alt and the page keys.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    scratch = start!(:list)
    path = ScratchRepo.path(scratch, "lib/calc.ex")
    File.write!(path, String.replace(File.read!(path), "line 20\n", "line twenty\n"))
    {:ok, scratch: scratch}
  end

  # In the file, at the line, with the keyboard in the working copy.
  defp at?(path, line) do
    match?(%{path: ^path, state: :ready}, DiffStore.get_state()) and
      match?({^line, 1}, working().cursor)
  end

  defp assert_at(path, line) do
    assert wait_until(fn -> at?(path, line) end),
           inspect({VcsStore.get_state().selected, working().cursor})

    settle()
    assert at?(path, line)
    assert working().focused
    assert child_state(:changes_pane).selected_id == path
    assert level?()
  end

  defp centred? do
    middle = working().frame.size.height / 2
    abs(caret_height(working()) - middle) <= 2 * working().font.size
  end

  spex "Moving between changes" do
    scenario "in one file" do
      then_ "a file opened from the list is at its first change", context do
        enter_branches!()
        show!("lib/calc.ex")
        assert_at("lib/calc.ex", 20)
        assert says(:working_header) =~ "change 1 of 2"
        {:ok, context}
      end

      then_ "Alt+Down goes to the next, in the middle of both panes", context do
        Probes.send_keys("down", ["alt"])
        assert_at("lib/calc.ex", 100)
        assert centred?(), inspect(caret_height(working()))
        assert says(:working_header) =~ "change 2 of 2"
        {:ok, context}
      end

      then_ "Alt+Up goes back, and the text is what it was", context do
        lines = working().lines
        Probes.send_keys("up", ["alt"])
        assert_at("lib/calc.ex", 20)
        assert working().lines == lines
        {:ok, context}
      end

      then_ "from the base side too, and the keyboard follows", context do
        Probes.send_keys("f6", [])
        assert wait_until(fn -> base().focused end)
        Probes.send_keys("down", ["alt"])
        assert_at("lib/calc.ex", 100)
        {:ok, context}
      end

      then_ "the header follows the caret when it is moved by hand", context do
        Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {40, 1}})
        assert wait_until(fn -> says(:working_header) =~ "change 1 of 2" end)
        Probes.send_keys("down", ["alt"])
        assert_at("lib/calc.ex", 100)
        {:ok, context}
      end
    end

    scenario "on into the next file" do
      then_ "past the last change is the next file, and the status line names it", context do
        Probes.send_keys("down", ["alt"])
        assert wait_until(fn -> VcsStore.get_state().selected == "lib/gui/new_name.ex" end)
        assert wait_until(fn -> root_state().active_buf.name == "new_name.ex" end)
        settle()
        assert Query.text_visible?("lib/gui/new_name.ex")
        assert root_state().status_message =~ "lib/gui/new_name.ex"
        {:ok, context}
      end

      then_ "through a deleted file and on, to the first change of an added one", context do
        Probes.send_keys("down", ["alt"])
        assert wait_until(fn -> root_state().compare == :base_only end)
        settle()
        Probes.send_keys("down", ["alt"])
        assert_at("lib/vcs/added.ex", 1)
        {:ok, context}
      end

      then_ "back past the first change is the last one of the file before", context do
        Probes.send_keys("page_up", ["alt"])
        assert wait_until(fn -> root_state().compare == :base_only end)
        settle()
        Probes.send_keys("page_up", ["alt"])
        assert wait_until(fn -> root_state().active_buf.name == "new_name.ex" end)
        settle()
        Probes.send_keys("up", ["alt"])
        assert_at("lib/calc.ex", 100)
        {:ok, context}
      end

      then_ "there is nothing before the first file, and it says so", context do
        Probes.send_keys("page_up", ["alt"])
        assert wait_until(fn -> Query.text_visible?("There is no previous changed file") end)
        assert_at("lib/calc.ex", 100)
        {:ok, context}
      end
    end

    scenario "by the menu" do
      then_ "it has all four, and they do the same", context do
        for {row, path, line} <- [
              {"vcs_previous_change", "lib/calc.ex", 20},
              {"vcs_next_change", "lib/calc.ex", 100}
            ] do
          open_menu()
          assert menu_item(:vcs, row).enabled?
          Probes.click_element("icon_menu_vcs_#{row}")
          assert_at(path, line)
        end

        open_menu()
        Probes.click_element("icon_menu_vcs_vcs_next_file")
        assert wait_until(fn -> VcsStore.get_state().selected == "lib/gui/new_name.ex" end)
        settle()
        open_menu()
        Probes.click_element("icon_menu_vcs_vcs_previous_file")
        assert_at("lib/calc.ex", 20)
        {:ok, context}
      end

      then_ "outside the mode the keys are the editor's own", context do
        leave!()
        refute Enum.any?(~w(vcs_next_change vcs_next_file), &menu_item(:vcs, &1).enabled?)
        cursor = working().cursor
        selected = VcsStore.get_state().selected
        Probes.send_keys("down", ["alt"])
        settle()
        assert VcsStore.get_state().selected == selected
        assert working().cursor != cursor
        {:ok, context}
      end
    end
  end
end
