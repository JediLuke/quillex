defmodule Quillex.DiscoverabilitySpex do
  @moduledoc """
  Part II item 8: *"otherwise how will users know it exists"*.

  The audit made durable. Every keyboard binding Quillex implements is listed
  here with the way a user is expected to find it — a menu row, a line in
  Help → Keyboard Shortcuts, or both. A binding that appears in neither is
  invisible: discoverable only by guessing, or by reading the source.

  The list is deliberately written out rather than derived from the registry,
  because deriving it from the very thing under test would assert nothing. Each
  entry was checked against the code that handles the key.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset

  # {shortcut, where the key is handled}. The right-hand column is the audit
  # trail: it is the answer to "does this binding really exist?".
  @bindings [
    {"Ctrl+N", "RootScene menu/keyboard — new buffer"},
    {"Ctrl+O", "RootScene — file picker"},
    {"Ctrl+P", "RootScene handle_input, key_p with ctrl — Search Filename"},
    {"Ctrl+S", "TextField input_to_buffer_action, key_s"},
    {"Ctrl+Shift+S", "RootScene — save as"},
    {"Ctrl+W", "RootScene handle_input, key_w"},
    {"Ctrl+Z", "TextField input_to_buffer_action, key_z"},
    {"Ctrl+Shift+Z", "TextField input_to_buffer_action, key_z with shift"},
    {"Ctrl+X", "TextField input_to_buffer_action, key_x"},
    {"Ctrl+C", "TextField input_to_buffer_action, key_c"},
    {"Ctrl+V", "TextField input_to_buffer_action, key_v"},
    {"Ctrl+A", "TextField input_to_buffer_action, key_a"},
    {"Ctrl+D", "RootScene handle_input, key_d with ctrl"},
    {"Ctrl+Backspace", "TextField input_to_buffer_action, key_backspace with ctrl"},
    {"Ctrl+Delete", "TextField input_to_buffer_action, key_delete with ctrl"},
    {"Tab", "TextField input_to_buffer_action, key_tab"},
    {"Shift+Tab", "TextField input_to_buffer_action, key_tab with shift"},
    {"Ctrl+F", "TextField input_to_buffer_action, key_f"},
    {"Ctrl+H", "TextField input_to_buffer_action, key_h"},
    {"Ctrl+Shift+F", "RootScene handle_input, key_f with shift"},
    {"Ctrl+Shift+H", "RootScene handle_input, key_h with shift"},
    {"F3", "TextField input_to_buffer_action, key_f3"},
    {"Ctrl+G", "TextField input_to_buffer_action, key_g"},
    {"Ctrl+Left", "TextField input_to_buffer_action, key_left with ctrl"},
    {"Ctrl+Right", "TextField input_to_buffer_action, key_right with ctrl"},
    {"Home", "TextField input_to_buffer_action, key_home"},
    {"End", "TextField input_to_buffer_action, key_end"},
    {"Ctrl+Home", "RootScene handle_input, key_home with ctrl"},
    {"Ctrl+End", "RootScene handle_input, key_end with ctrl"},
    {"PageUp", "RootScene handle_input, key_pageup"},
    {"PageDown", "RootScene handle_input, key_pagedown"},
    {"Shift+Move", "TextField arrows/Home/End with shift; RootScene Ctrl+Shift+Home/End"},
    {"Ctrl+Alt+[", "RootScene — toggle fold"},
    {"Ctrl+Alt+]", "RootScene — unfold all"},
    {"Ctrl++", "RootScene handle_input, key_equal with ctrl"},
    {"Ctrl+-", "RootScene handle_input, key_minus with ctrl"},
    {"Ctrl+0", "RootScene handle_input, key_0 with ctrl"},
    {"Ctrl+Shift+G", "RootScene handle_input, key_g with shift"},
    {"F5", "RootScene handle_input, key_f5 while comparing"},
    {"Escape", "RootScene / SearchBar / dialogs"}
  ]

  # The headings Help → Keyboard Shortcuts groups those bindings under, in the
  # order it prints them.
  @sections [
    "File",
    "Editing",
    "Finding",
    "Moving around",
    "Selecting",
    "Folding",
    "Version Control",
    "Interface"
  ]

  # {menu, the commands that have a row in it}. Written out for the same reason
  # as the bindings: each row was checked against the menu a person opens.
  @menu_rows [
    file: ~w(new open save save_as close),
    edit: ~w(undo redo cut copy paste select_all delete_line find find_replace find_in_project
         replace_in_project find_next search_filename goto_line),
    view: ~w(toggle_fold unfold_all),
    vcs: ~w(vcs_compare vcs_refresh),
    help: ~w(shortcuts)
  ]

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp child_state(id) do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, [pid | _]} = Scenic.Scene.child(root, id)
    :sys.get_state(pid, 30_000).assigns.state
  end

  defp menu_row_ids(menu_id) do
    child_state(:icon_menu).menus
    |> Enum.find(&(&1.id == menu_id))
    |> Map.fetch!(:items)
    |> Enum.map(&ScenicWidgets.IconMenu.State.get_item_id/1)
  end

  # Help → Keyboard Shortcuts as it is drawn: the lines of the dialog's own
  # script, the one that opens with its title and closes with its button. nil
  # until the dialog is on screen.
  defp reference_lines do
    {:ok, %{script_table: table}} = ScenicMcp.Tools.viewport_state()

    found =
      for {_name, ops, _owner} <- :ets.tab2list(table),
          is_list(ops),
          ["Keyboard Shortcuts" | drawn] <- [for({:draw_text, text} <- ops, do: text)],
          do: Enum.drop(drawn, -1)

    List.first(found)
  end

  # "  Ctrl+S          Save" → "Ctrl+S". A heading comes back as itself.
  defp shortcut_column(line) do
    line |> String.trim_leading() |> String.split(~r/\s{2,}/) |> hd()
  end

  defp wait_until(predicate, timeout \\ 3_000) do
    deadline = System.monotonic_time(:millisecond) + timeout
    do_wait(predicate, deadline)
  end

  defp do_wait(predicate, deadline) do
    cond do
      predicate.() -> true
      System.monotonic_time(:millisecond) >= deadline -> false
      true -> Process.sleep(25) && do_wait(predicate, deadline)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    Process.sleep(300)
    :ok
  end

  spex "Every shortcut the editor implements is written down somewhere",
    description: "A binding in no menu and no reference is discoverable only by guessing",
    tags: [:phase_47, :discoverability] do
    scenario "auditing the bindings against Help → Keyboard Shortcuts" do
      when_ "the shortcut reference is opened and read", context do
        Probes.click_element("icon_menu_help")
        Process.sleep(250)
        Probes.click_element("icon_menu_help_shortcuts")
        assert wait_until(fn -> reference_lines() != nil end), "the reference never appeared"
        lines = reference_lines()

        # Closed before anything is asserted, so a failure here cannot leave
        # the dialog over the editor for the spex that follow.
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, Map.put(context, :reference, lines)}
      end

      then_ "each binding has a line of its own in it", context do
        # Whole shortcuts, not substrings: "Tab" is inside "Shift+Tab", and a
        # substring match would find one binding standing in for another.
        listed = MapSet.new(context.reference, &shortcut_column/1)

        missing =
          @bindings
          |> Enum.reject(fn {shortcut, _where} -> MapSet.member?(listed, shortcut) end)

        assert missing == [],
               "these bindings exist but are in no menu and no reference: #{inspect(missing)}"

        {:ok, context}
      end

      then_ "the reference is grouped, so it can be read rather than scanned", context do
        lines = context.reference

        for section <- @sections do
          assert section in lines, "the reference has no #{inspect(section)} section"
        end

        # Headings are flush left, entries indented under them.
        for line <- lines, line not in @sections do
          assert String.starts_with?(line, "  "), "#{inspect(line)} is not under a heading"
        end

        {:ok, context}
      end

      then_ "every command with a menu row has it in that menu", context do
        for {menu, rows} <- @menu_rows, row <- rows do
          assert row in menu_row_ids(menu), "#{row} should have a row in the #{menu} menu"
        end

        {:ok, context}
      end
    end
  end

  spex "Select All is reachable with the mouse",
    description: "The one clipboard-adjacent command that had no menu row now has one",
    tags: [:phase_47, :discoverability] do
    scenario "choosing Edit → Select All" do
      given_ "a buffer with some text", context do
        {:ok, buf} =
          Quillex.Buffer.new(%{name: "discover.txt", data: ["alpha", "beta", "gamma"]})

        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(400)
        Probes.click(800, 300)
        Process.sleep(150)
        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "Edit → Select All is chosen", context do
        Probes.click_element("icon_menu_edit")
        Process.sleep(250)
        Probes.click_element("icon_menu_edit_select_all")
        Process.sleep(350)
        {:ok, context}
      end

      then_ "the whole buffer is selected", context do
        assert wait_until(fn ->
                 {:ok, snapshot} = Quillex.Buffer.fetch(context.buf)
                 snapshot.selection != nil
               end),
               "Edit → Select All did not select anything"

        {:ok, snapshot} = Quillex.Buffer.fetch(context.buf)
        assert snapshot.selection.start == {1, 1}
        assert snapshot.selection.end == {3, 6}
        {:ok, context}
      end
    end
  end

  spex "The Keyboard Shortcuts window fits on screen",
    description: "A reference you cannot read the bottom of is not a reference",
    tags: [:phase_47, :discoverability] do
    scenario "opening Help → Keyboard Shortcuts" do
      when_ "the shortcuts dialog is opened", context do
        Probes.click_element("icon_menu_help")
        Process.sleep(250)
        Probes.click_element("icon_menu_help_shortcuts")
        Process.sleep(500)
        assert wait_until(fn -> root_state().show_shortcuts end)
        {:ok, context}
      end

      then_ "its panel is inside the window", context do
        %{y: y, height: height, columns: columns} = panel_bounds()
        window_height = root_state().frame.size.height

        assert columns >= 2,
               "the reference is short enough to be one column now; if that is " <>
                 "deliberate, relax this — it is here because the list outgrew the window"

        assert y >= 0 and y + height <= window_height,
               "the shortcuts panel runs from #{trunc(y)} to #{trunc(y + height)} in a " <>
                 "#{trunc(window_height)}px window"

        Probes.take_screenshot("47_keyboard_shortcuts")
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end

  # The widget's own layout, not the test's arithmetic about it.
  defp panel_bounds do
    ScenicWidgets.PopupModal.panel_bounds(child_state(:shortcuts_dialog))
  end
end
