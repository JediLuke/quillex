defmodule Quillex.FileNavOperationsSpex do
  @moduledoc """
  The assembled file navigator keeps three ideas deliberately separate:

  * blue `active_id` follows the active editor buffer;
  * neutral `selected_ids` are the files an operation will affect;
  * expanded directories survive live tree refreshes.

  These spex also drive modifier clicks, drag-to-move, and the right-click
  delete confirmation through Scenic's real viewport input path. The disk is
  the assertion boundary: a convincing highlight is not enough if the file
  operation itself did not happen.
  """
  use SexySpex
  # One test holds every scenario; past 60 s once B-119's was added.
  @moduletag timeout: 180_000

  alias Quillex.RadixCache.ViewStore
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.ScriptInspector
  alias Quillex.TestHelpers.SemanticProbe

  setup_all do
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    Process.sleep(1_500)
    Quillex.TestHelpers.AppReset.reset!()

    root = Path.join(System.tmp_dir!(), "quillex_nav_spex_#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(root, "destination"))
    File.mkdir_p!(Path.join(root, "opened"))
    File.mkdir_p!(Path.join(root, "nest/inner"))
    File.write!(Path.join(root, "alpha.txt"), "alpha")
    File.write!(Path.join(root, "beta.txt"), "beta")
    File.write!(Path.join(root, "gamma.txt"), "gamma")
    File.write!(Path.join(root, "opened/child.txt"), "child")
    File.write!(Path.join(root, "nest/inner/deep.txt"), "deep")

    # Spex share one running app. Pointing the navigator at a temp directory and
    # then deleting it out from under itself leaves every later spex looking at
    # an empty tree, so put the path back where it was found.
    previous_nav_path = ViewStore.get_state().file_nav_path

    on_exit(fn ->
      if previous_nav_path, do: ViewStore.set_file_nav_path(previous_nav_path)
      ViewStore.sync()
      File.rm_rf(root)
    end)

    ViewStore.set_file_nav_path(root)
    ViewStore.open_file_nav()
    ViewStore.sync()
    Process.sleep(700)

    {:ok, root: root}
  end

  defp nav_scene do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, child} = Scenic.Scene.child(root, :file_nav)
    pid = if is_list(child), do: List.first(child), else: child
    :sys.get_state(pid)
  end

  defp nav_state, do: nav_scene().assigns.state

  # Process identity is the assertion when the question is "did this survive?" —
  # a recreated SideNav looks identical from the outside until you notice every
  # folder has closed.
  defp nav_pid do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, child} = Scenic.Scene.child(root, :file_nav)
    if is_list(child), do: List.first(child), else: child
  end

  defp row_background(path) do
    [primitive] = Scenic.Graph.get(nav_scene().assigns.graph, String.to_atom("item_bg_#{path}"))

    case Scenic.Primitive.get_style(primitive, :fill) do
      {:color, {:color_rgba, {r, g, b, _alpha}}} -> {r, g, b}
      color -> color
    end
  end

  defp root_state do
    :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state
  end

  defp row_center(path) do
    id = String.to_atom("row_#{path}")

    %{entry: %{screen_bounds: %{left: left, top: top, width: width, height: height}}} =
      SemanticProbe.dump(id)

    # SideNav publishes child-local row bounds in this Scenic version. Project
    # them through the component frame before injecting viewport input.
    frame = nav_state().frame

    {frame.pin.x + left + min(width / 2, 100), frame.pin.y + top + height / 2}
  end

  defp pointer(button, action, mods, {x, y}) do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    Scenic.ViewPort.Input.send(viewport, {:cursor_button, {button, action, mods, {x, y}}})
  end

  defp click(path, mods \\ []) do
    point = row_center(path)
    pointer(:btn_left, 1, mods, point)
    pointer(:btn_left, 0, mods, point)
    Process.sleep(350)
  end

  defp right_click(path) do
    point = row_center(path)
    pointer(:btn_right, 1, [], point)
    pointer(:btn_right, 0, [], point)
    Process.sleep(250)
  end

  defp choose_context_action(row) do
    %{context_menu: %{x: x, y: y}, frame: frame} = nav_state()
    left = min(x, max(frame.size.width - 150 - 4, 4))
    top = min(y, max(frame.size.height - 60 - 4, 4))
    point = {frame.pin.x + left + 30, frame.pin.y + top + row * 30 + 15}
    pointer(:btn_left, 1, [], point)
    pointer(:btn_left, 0, [], point)
    Process.sleep(200)
  end

  defp type_codepoints(text) do
    text
    |> String.graphemes()
    |> Enum.each(&ScenicMcp.Probes.send_codepoint(&1, []))
  end

  defp drag(source, target) do
    from = row_center(source)
    to = row_center(target)
    pointer(:btn_left, 1, [], from)
    Process.sleep(100)
    assert nav_state().drag_source == source
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    Scenic.ViewPort.Input.send(viewport, {:cursor_pos, to})
    Process.sleep(100)
    state = nav_state()
    assert state.dragging

    local_target = {elem(to, 0) - state.frame.pin.x, elem(to, 1) - state.frame.pin.y}
    assert {^target, _region} = ScenicWidgets.SideNav.State.hit_test(state, local_target)

    pointer(:btn_left, 0, [], to)
    Process.sleep(500)
    assert nav_state().drag_source == nil
  end

  # The viewport point at the vertical middle of a row.
  #
  # NOT row_center/1: semantic screen_bounds come back zero-sized for nav rows,
  # so the "centre" it computes is really the row's top-left corner — which is
  # exactly the boundary between two rows, and hit_test's bounds are inclusive
  # at both ends, so either neighbour can match. item_bounds is the map hit_test
  # itself reads, which makes it the honest source for a coordinate.
  defp row_point(path) do
    state = nav_state()
    %{y: y, height: height} = Map.fetch!(state.item_bounds, path)

    {state.frame.pin.x + 40, state.frame.pin.y + y + height / 2 - state.scroll.offset_y}
  end

  # Press and move, but do NOT release — the drag is left in flight so a
  # scenario can assert on what the navigator does while it is being held.
  defp drag_hold(source, {x, y}) do
    pointer(:btn_left, 1, [], row_point(source))
    Process.sleep(100)
    assert nav_state().drag_source == source

    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    # Two moves: the first crosses the drag threshold, the second is the one
    # that lands where we want with `dragging` already true.
    Scenic.ViewPort.Input.send(viewport, {:cursor_pos, {x, y}})
    Process.sleep(60)
    Scenic.ViewPort.Input.send(viewport, {:cursor_pos, {x, y}})
    Process.sleep(60)
    assert nav_state().dragging
  end

  defp drag_release({x, y}) do
    pointer(:btn_left, 0, [], {x, y})
    Process.sleep(500)
    assert nav_state().drag_source == nil
  end

  # A point in the pane below every row — the empty space that means "the
  # navigator root".
  defp empty_space_below_tree do
    state = nav_state()

    lowest =
      state.item_bounds
      |> Map.values()
      |> Enum.map(&(&1.y + &1.height))
      |> Enum.max()

    y = lowest - state.scroll.offset_y + 30
    assert y < state.frame.size.height, "the tree fills the pane; no empty space to drop into"
    {state.frame.pin.x + 40, state.frame.pin.y + y}
  end

  # The tree follows the disk by itself, polling it every half second. A row
  # that should appear or go is waited for by its name being drawn. After the
  # tree's own moves, drops and renames there is nothing new to look for, so
  # that wait just outlasts a couple of polls and the redraw after them.
  defp wait_for_row(path) do
    name = Path.basename(path)

    assert wait_until(fn -> name in ScenicMcp.Query.rendered_text_list() end),
           "the tree should draw #{name} once it is on disk"
  end

  defp wait_for_no_row(path) do
    name = Path.basename(path)

    assert wait_until(fn -> name not in ScenicMcp.Query.rendered_text_list() end),
           "the tree should stop drawing #{name} once it is gone from disk"
  end

  defp let_tree_poll, do: Process.sleep(1_200)

  # The scenarios from B-032 on were written against a refresh_tree/0 that
  # kicked the tree's poller. Like everything above, it now waits the poller
  # out instead.
  defp refresh_tree, do: let_tree_poll()

  defp wait_until(fun, attempts \\ 30) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  # B-092: a fresh folder (one file inside) clicked open, so the tree holds
  # the keyboard with its row cursor on the folder: a Down that reaches the
  # tree lands on the file. Returns the active buffer's path before.
  defp focus_tree_on_new_folder(root, name) do
    dir = Path.join(root, name)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "child.txt"), "child")
    refresh_tree()

    {:ok, before} = Quillex.Buffer.fetch(root_state().active_buf)
    click(dir)
    Process.sleep(300)
    assert root_state().keyboard_owner == :side_pane
    before.ref.path
  end

  # `open` raises the popup; `shown` is the root-state flag proving it did, so
  # the scenario cannot pass by the popup never appearing.
  defp esc_popup_then_down_enter(open, shown) do
    open.()
    Process.sleep(600)
    assert Map.fetch!(root_state(), shown), "the popup (#{shown}) never opened"
    RealKeys.key(:key_esc)
    Process.sleep(600)

    RealKeys.key(:key_down)
    RealKeys.key(:key_enter)
    Process.sleep(700)
  end

  # Ctrl+G belongs to the document's TextField, so it does nothing while the
  # tree holds the keyboard (B-093); Go to Line is reached from the tree by
  # clicking the caret position in the status bar.
  defp click_caret_position do
    %{entry: %{screen_bounds: label}} = SemanticProbe.dump(:cursor_pos_label)
    %{entry: %{screen_bounds: backdrop}} = SemanticProbe.dump(:cursor_pos_background)
    point = {label.left + backdrop.width / 2, label.top + backdrop.height / 2}
    pointer(:btn_left, 1, [], point)
    pointer(:btn_left, 0, [], point)
  end

  defp click_id(id) do
    %{entry: %{screen_bounds: b}} = SemanticProbe.dump(id)
    point = {b.left + b.width / 2, b.top + b.height / 2}
    pointer(:btn_left, 1, [], point)
    pointer(:btn_left, 0, [], point)
  end

  spex "Navigator selection and filesystem operations",
    description: "Active, selected, and expanded state stay distinct while the tree changes",
    tags: [:phase_33, :file_nav, :selection, :filesystem] do
    scenario "Active buffer is blue-state while Ctrl/Shift build neutral operation selection" do
      given_ "three files are visible", context do
        {:ok,
         Map.merge(context, %{
           alpha: Path.join(context.root, "alpha.txt"),
           beta: Path.join(context.root, "beta.txt"),
           gamma: Path.join(context.root, "gamma.txt")
         })}
      end

      when_ "one file is opened and another is Ctrl-selected", context do
        click(context.alpha)
        # A synchronous call to the buffer store: the click's activation has
        # landed by the time it returns.
        _ = Quillex.Buffer.list()
        Process.sleep(300)
        click(context.beta, [:ctrl])
        {:ok, context}
      end

      then_ "blue active state remains on the open buffer while selection contains both",
            context do
        state = nav_state()
        assert state.active_id == context.alpha
        assert state.selected_ids == MapSet.new([context.alpha, context.beta])
        assert row_background(context.alpha) == {60, 80, 120}
        assert row_background(context.beta) == {48, 51, 62}

        active = Quillex.Buffer.active_buf()
        assert active.path == context.alpha
        {:ok, context}
      end

      when_ "Shift extends from the Ctrl-click anchor", context do
        click(context.gamma, [:shift])
        {:ok, context}
      end

      then_ "only the operation range changes; the active buffer does not", context do
        state = nav_state()
        assert state.active_id == context.alpha
        assert state.selected_ids == MapSet.new([context.beta, context.gamma])
        {:ok, context}
      end
    end

    scenario "Live disk refresh preserves expansion and selection" do
      given_ "a directory is expanded and a file selected", context do
        opened = Path.join(context.root, "opened")
        alpha = Path.join(context.root, "alpha.txt")
        click(opened)
        click(alpha, [:ctrl])
        assert MapSet.member?(nav_state().expanded, opened)
        {:ok, Map.merge(context, %{opened: opened, alpha: alpha})}
      end

      when_ "a new file appears on disk", context do
        fresh = Path.join(context.opened, "fresh.txt")
        File.write!(fresh, "fresh")
        wait_for_row(fresh)
        {:ok, Map.put(context, :fresh, fresh)}
      end

      then_ "the open tree updates without losing expansion or selection", context do
        state = nav_state()
        assert Map.has_key?(state.item_bounds, context.fresh)
        assert MapSet.member?(state.expanded, context.opened)
        assert MapSet.member?(state.selected_ids, context.alpha)
        {:ok, context}
      end
    end

    # The navigator used to collapse to its roots twice for every file
    # operation. A status message appearing or disappearing changes the buffer
    # pane's geometry, which put the root scene on its z-order rebuild path,
    # and that path deleted :file_nav outright — killing the SideNav process
    # along with its expanded set, selection and scroll offset. Since every
    # move/rename/delete raises a toast that clears itself 8s later, the tree
    # reset once on the way in and once on the way out, seconds after the user
    # had moved on. The side pane's own frame is carved before the status strip
    # is split off, so it never needed rebuilding at all.
    scenario "A status message does not reset the tree" do
      given_ "a directory is expanded and a file selected with no status showing", context do
        opened = Path.join(context.root, "opened")
        gamma = Path.join(context.root, "gamma.txt")
        # A row click TOGGLES a directory, and earlier scenarios in this spex
        # share the tree — clicking unconditionally would collapse it here.
        unless MapSet.member?(nav_state().expanded, opened), do: click(opened)
        click(gamma, [:ctrl])

        state = nav_state()
        assert MapSet.member?(state.expanded, opened)
        assert MapSet.member?(state.selected_ids, gamma)

        # A status left by an earlier file ("Renamed to …") clears itself 8 s
        # after it was shown; this scenario starts with none showing (QA B-201).
        assert wait_until(fn -> is_nil(root_state().status_message) end, 100),
               "setup: a status stayed up: #{inspect(root_state().status_message)}"

        {:ok, Map.merge(context, %{opened: opened, gamma: gamma, nav_pid: nav_pid()})}
      end

      when_ "an operation raises a status message", context do
        refute root_state().status_message
        ViewStore.show_status("Moved 2 entries to destination", :info)
        ViewStore.sync()
        Process.sleep(400)
        assert root_state().status_message
        {:ok, context}
      end

      then_ "the same SideNav is still alive with its expansion intact", context do
        assert nav_pid() == context.nav_pid,
               "the navigator was recreated; expansion and scroll are lost with it"

        state = nav_state()
        assert MapSet.member?(state.expanded, context.opened)
        assert MapSet.member?(state.selected_ids, context.gamma)
        {:ok, context}
      end
    end

    scenario "Clicking a binary file is rejected before it reaches the editor" do
      given_ "an executable-like file is visible", context do
        binary = Path.join(context.root, "window_pinner")
        File.write!(binary, <<0x7F, "ELF", 2, 1, 1, 0, 0, 0xFF, 0xFE>>)
        wait_for_row(binary)

        {:ok,
         Map.merge(context, %{
           binary: binary,
           buffer_count: length(Quillex.Buffer.list())
         })}
      end

      when_ "the binary row is clicked", context do
        click(context.binary)
        ViewStore.sync()
        {:ok, context}
      end

      then_ "no buffer is created and the status bar explains the rejection", context do
        assert length(Quillex.Buffer.list()) == context.buffer_count
        assert ViewStore.get_state().status_message =~ "not UTF-8 text"
        {:ok, context}
      end
    end

    scenario "Selected files drag into a directory" do
      given_ "two files are selected for an operation", context do
        alpha = Path.join(context.root, "alpha.txt")
        beta = Path.join(context.root, "beta.txt")
        destination = Path.join(context.root, "destination")
        # Start from a known single selection; prior scenarios deliberately
        # leave a range selected to prove live refresh preserves it.
        click(destination)
        click(alpha)
        click(beta, [:ctrl])
        {:ok, Map.merge(context, %{alpha: alpha, beta: beta, destination: destination})}
      end

      when_ "the selection is dragged onto a directory", context do
        drag(context.alpha, context.destination)
        let_tree_poll()
        {:ok, context}
      end

      then_ "both selected files have moved on disk", context do
        assert String.starts_with?(ViewStore.get_state().status_message, "Moved"),
               "drop produced status #{inspect(ViewStore.get_state().status_message)}; selection #{inspect(nav_state().selected_ids)}"

        refute File.exists?(context.alpha)
        refute File.exists?(context.beta)
        assert File.regular?(Path.join(context.destination, "alpha.txt"))
        assert File.regular?(Path.join(context.destination, "beta.txt"))
        {:ok, context}
      end
    end

    # A drag can only ever drop onto what is already on screen. Both of these
    # exist so that the tree the drag started in is not the only tree it can
    # finish in: a collapsed folder opens when you rest on it, and the space
    # below the last row means the navigator root — the one destination that
    # has no row of its own to aim at.
    scenario "Resting a drag on a collapsed directory springs it open" do
      given_ "a collapsed directory and something to drag", context do
        nest = Path.join(context.root, "nest")
        gamma = Path.join(context.root, "gamma.txt")
        let_tree_poll()

        if MapSet.member?(nav_state().expanded, nest), do: click(nest)
        refute MapSet.member?(nav_state().expanded, nest)

        click(gamma)
        {:ok, Map.merge(context, %{nest: nest, gamma: gamma})}
      end

      when_ "the drag hovers over it without dropping", context do
        target = row_point(context.nest)
        drag_hold(context.gamma, target)

        # The ghost only exists while a drag is in flight, so this is also the
        # only moment it can be asserted on.
        assert [_ghost] = Scenic.Graph.get(nav_scene().assigns.graph, :side_nav_drag_ghost)
        assert nav_state().drag_target == context.nest

        # Longer than the spring-load delay, which the component owns.
        Process.sleep(900)
        {:ok, Map.put(context, :target, target)}
      end

      then_ "it opens and its contents become droppable", context do
        assert MapSet.member?(nav_state().expanded, context.nest),
               "the directory did not spring open under a resting drag"

        assert Map.has_key?(nav_state().item_bounds, Path.join(context.nest, "inner"))

        drag_release(context.target)
        refute Scenic.Graph.get(nav_scene().assigns.graph, :side_nav_drag_ghost) != []
        {:ok, context}
      end
    end

    scenario "Dropping on empty space moves to the navigator root" do
      given_ "a file nested inside a subdirectory", context do
        nest = Path.join(context.root, "nest")
        inner = Path.join(nest, "inner")
        deep = Path.join(inner, "deep.txt")

        let_tree_poll()
        unless MapSet.member?(nav_state().expanded, nest), do: click(nest)
        unless MapSet.member?(nav_state().expanded, inner), do: click(inner)
        assert Map.has_key?(nav_state().item_bounds, deep)

        click(deep)
        {:ok, Map.merge(context, %{deep: deep, moved: Path.join(context.root, "deep.txt")})}
      end

      when_ "it is dragged below the last row and dropped", context do
        empty = empty_space_below_tree()
        drag_hold(context.deep, empty)

        # The root has no row, so the pane border is the drop affordance.
        assert nav_state().drag_target == context.root
        assert nav_state().drop_valid

        assert [_outline] =
                 Scenic.Graph.get(nav_scene().assigns.graph, :side_nav_root_drop_target)

        drag_release(empty)
        let_tree_poll()
        {:ok, context}
      end

      then_ "the file now sits at the top level", context do
        refute File.exists?(context.deep)
        assert File.regular?(context.moved)
        {:ok, context}
      end
    end

    scenario "Right-click delete is confirmed before touching disk" do
      given_ "a disposable file is visible", context do
        doomed = Path.join(context.root, "doomed.txt")
        File.write!(doomed, "doomed")
        wait_for_row(doomed)
        {:ok, Map.put(context, :doomed, doomed)}
      end

      when_ "Delete is chosen from its context menu", context do
        right_click(context.doomed)

        ScenicMcp.Probes.send_keys("escape", [])
        Process.sleep(200)
        assert nav_state().context_menu == nil

        right_click(context.doomed)
        %{frame: frame} = nav_state()
        ScenicMcp.Probes.send_mouse_move(frame.pin.x + frame.size.width - 5, frame.pin.y + 5)
        Process.sleep(200)
        assert nav_state().context_menu == nil

        right_click(context.doomed)
        choose_context_action(1)
        {:ok, context}
      end

      then_ "a confirmation naming the file is shown and the file still exists", context do
        assert root_state().show_nav_delete_prompt
        assert File.regular?(context.doomed)

        # B-010: the prompt said only "Delete 1 entry?", so a right-click
        # that hit the wrong row deleted the wrong file unseen.
        assert ScriptInspector.rendered_text_contains?("\"doomed.txt\""),
               "the Delete prompt does not name the file it deletes"

        {:ok, context}
      end

      when_ "the destructive action is confirmed", context do
        ScenicMcp.Probes.click_element("nav_delete_prompt_btn_discard")
        Process.sleep(500)
        wait_for_no_row(context.doomed)
        {:ok, context}
      end

      then_ "the file is removed and the prompt closes", context do
        refute File.exists?(context.doomed)
        refute root_state().show_nav_delete_prompt
        {:ok, context}
      end
    end

    # The rename box used to be a picture of a text field: the name was seeded
    # into it, a "|" was painted after it, and then the first character typed
    # replaced the lot. Left-arrow did not move a caret — there was none — it
    # moved the tree's selection out from under the open box.
    scenario "The rename box opens on the existing name, ready to edit" do
      given_ "a file whose name is worth keeping", context do
        file = Path.join(context.root, "edit-me.txt")
        File.write!(file, "contents")
        wait_for_row(file)
        {:ok, Map.put(context, :edit_file, file)}
      end

      when_ "the caret is walked back off the extension and text is typed",
            context do
        right_click(context.edit_file)
        choose_context_action(0)

        state = nav_state()
        assert state.renaming_id == context.edit_file
        assert state.rename_value == "edit-me.txt"
        assert state.rename_caret == String.length("edit-me.txt")

        for _ <- 1..4, do: ScenicMcp.Probes.send_keys("left", [])
        Process.sleep(200)
        assert nav_state().rename_caret == String.length("edit-me")

        type_codepoints("-v2")
        Process.sleep(200)
        {:ok, context}
      end

      then_ "the original name is still there with the insertion in place",
            context do
        state = nav_state()

        assert state.rename_value == "edit-me-v2.txt",
               "the rename box holds #{inspect(state.rename_value)}"

        assert state.rename_caret == String.length("edit-me-v2")
        assert state.renaming_id == context.edit_file
        {:ok, context}
      end

      when_ "the edit is committed", context do
        ScenicMcp.Probes.send_keys("enter", [])
        Process.sleep(700)
        let_tree_poll()
        {:ok, context}
      end

      then_ "the file on disk carries the edited name", context do
        renamed = Path.join(context.root, "edit-me-v2.txt")

        refute File.exists?(context.edit_file)
        assert File.read!(renamed) == "contents"
        assert nav_state().renaming_id == nil
        {:ok, context}
      end
    end

    scenario "A directory is renamed inline from its row" do
      given_ "a directory is visible", context do
        directory = Path.join(context.root, "rename-me")
        File.mkdir_p!(directory)
        File.write!(Path.join(directory, "child.txt"), "child")
        wait_for_row(directory)
        {:ok, Map.put(context, :rename_directory, directory)}
      end

      when_ "Rename is chosen and a new name is entered", context do
        right_click(context.rename_directory)
        choose_context_action(0)
        assert nav_state().renaming_id == context.rename_directory

        # The box opens holding the name, so replacing it outright means
        # clearing it first — exactly as it would in any other text field.
        for _ <- 1..String.length("rename-me"), do: ScenicMcp.Probes.send_keys("backspace", [])
        Process.sleep(200)
        assert nav_state().rename_value == ""

        type_codepoints("renamed-directory")
        ScenicMcp.Probes.send_keys("enter", [])
        Process.sleep(700)
        {:ok, Map.put(context, :renamed_directory, Path.join(context.root, "renamed-directory"))}
      end

      then_ "the row and its contents move to the new path", context do
        refute File.exists?(context.rename_directory)
        assert File.read!(Path.join(context.renamed_directory, "child.txt")) == "child"
        assert String.starts_with?(ViewStore.get_state().status_message, "Renamed")
        {:ok, context}
      end
    end

    # B-032: the rename box had no selection, so Ctrl+A did nothing and the
    # new name was typed onto the end of the old one ("notes.txtrenamed.txt").
    # Real key sequences here: the key event and its codepoint, as a keyboard
    # sends them, so a key that both selects and types would show up too.
    scenario "Ctrl+A in the rename box selects the name, so typing replaces it" do
      given_ "a file to rename", context do
        file = Path.join(context.root, "old-name.txt")
        File.write!(file, "kept")
        refresh_tree()
        {:ok, Map.put(context, :select_all_file, file)}
      end

      when_ "Rename is chosen, Ctrl+A pressed and a new name typed", context do
        right_click(context.select_all_file)
        choose_context_action(0)
        assert nav_state().renaming_id == context.select_all_file

        RealKeys.letter("a", [:ctrl])
        Process.sleep(200)
        assert nav_state().rename_value == "old-name.txt"

        for letter <- String.graphemes("fresh"), do: RealKeys.letter(letter, [])
        RealKeys.key(:key_dot, ".")
        for letter <- String.graphemes("md"), do: RealKeys.letter(letter, [])
        Process.sleep(200)
        {:ok, context}
      end

      then_ "the box holds only the new name", context do
        state = nav_state()

        assert state.rename_value == "fresh.md",
               "the rename box holds #{inspect(state.rename_value)}"

        assert state.rename_caret == String.length("fresh.md")
        {:ok, context}
      end

      when_ "the rename is committed with Enter", context do
        RealKeys.key(:key_enter)
        Process.sleep(700)
        refresh_tree()
        {:ok, context}
      end

      then_ "the file on disk carries only the new name", context do
        refute File.exists?(context.select_all_file)
        assert File.read!(Path.join(context.root, "fresh.md")) == "kept"
        refute File.exists?(Path.join(context.root, "old-name.txtfresh.md"))
        {:ok, context}
      end
    end

    # B-075: the rename box had no paste. Ctrl+V did nothing, so a name could
    # only be typed, key by key. Real key sequences, as in B-032's scenario.
    scenario "Ctrl+V in the rename box pastes the clipboard into the name" do
      given_ "a file to rename and a name on the clipboard", context do
        file = Path.join(context.root, "paste-me.txt")
        File.write!(file, "pasted")
        refresh_tree()
        # The test environment's clipboard is this file (config/test.exs).
        File.write!("/tmp/quillex_test_clipboard", "from-clip.md")
        {:ok, Map.put(context, :paste_file, file)}
      end

      when_ "Rename is chosen, the name selected with Ctrl+A, Ctrl+V and Enter pressed",
            context do
        right_click(context.paste_file)
        choose_context_action(0)
        Process.sleep(200)
        RealKeys.letter("a", [:ctrl])
        RealKeys.letter("v", [:ctrl])
        Process.sleep(200)
        RealKeys.key(:key_enter)
        Process.sleep(700)
        refresh_tree()
        {:ok, context}
      end

      then_ "the file on disk carries the pasted name", context do
        refute File.exists?(context.paste_file), "paste-me.txt was not renamed"
        assert File.read!(Path.join(context.root, "from-clip.md")) == "pasted"
        {:ok, context}
      end
    end

    # B-074: a paste the rename box refused (bytes that are not UTF-8) left the
    # name alone and said nothing; the document says "Paste failed: …".
    scenario "Ctrl+V of bytes that are not UTF-8 in the rename box says why nothing was pasted" do
      given_ "a file to rename and a clipboard holding invalid UTF-8", context do
        file = Path.join(context.root, "bad-clip.txt")
        File.write!(file, "kept")
        refresh_tree()
        File.write!("/tmp/quillex_test_clipboard", <<"caf", 0xE9, " ", 0xFF, 0xFE>>)
        {:ok, Map.put(context, :bad_clip_file, file)}
      end

      when_ "Rename is chosen and Ctrl+V pressed", context do
        right_click(context.bad_clip_file)
        choose_context_action(0)
        Process.sleep(200)
        RealKeys.letter("v", [:ctrl])
        {:ok, context}
      end

      then_ "the status line says the paste failed, and why; Esc leaves the file", context do
        words = "Paste failed: the clipboard does not hold UTF-8 text"

        assert wait_until(fn -> ScenicMcp.Query.text_visible?(words) end),
               "the rename box refused the paste silently"

        RealKeys.key(:key_esc)
        Process.sleep(300)
        assert File.read!(context.bad_clip_file) == "kept"
        {:ok, context}
      end
    end

    # B-036: clicking the document mid-rename left the rename box holding the
    # keyboard, so the keys meant for the document went into the name and
    # Enter renamed the file to it.
    scenario "Clicking the document mid-rename ends the rename and the keys reach the document" do
      given_ "a file to rename", context do
        file = Path.join(context.root, "click-away.txt")
        File.write!(file, "kept")
        refresh_tree()
        {:ok, Map.put(context, :click_away_file, file)}
      end

      # Opening it from the tree gives the document the keyboard, the usual
      # place a rename starts from.
      when_ "the file is opened, then Rename chosen, a name typed, then the document clicked and typed into",
            context do
        click(context.click_away_file)
        Process.sleep(300)
        right_click(context.click_away_file)
        choose_context_action(0)
        assert nav_state().renaming_id == context.click_away_file

        for letter <- String.graphemes("zzz"), do: RealKeys.letter(letter, [])
        Process.sleep(200)

        %{x: fx, y: fy} = Quillex.TestHelpers.SemanticHelpers.get_buffer_frame()
        ScenicMcp.Probes.click(trunc(fx + 70), trunc(fy + 16))
        Process.sleep(300)

        for letter <- String.graphemes("qq"), do: RealKeys.letter(letter, [:shift])
        RealKeys.key(:key_enter)
        Process.sleep(700)
        refresh_tree()
        {:ok, context}
      end

      then_ "the rename is gone, the file keeps its name, and the document got the keys",
            context do
        assert nav_state().renaming_id == nil,
               "the rename box is still open, holding #{inspect(nav_state().rename_value)}"

        assert File.read!(context.click_away_file) == "kept"
        refute File.exists?(Path.join(context.root, "click-away.txtzzzQQ"))

        root = :sys.get_state(Process.whereis(Quillex.RootScene))
        {:ok, buffer} = Quillex.Buffer.fetch(root.assigns.state.active_buf)

        assert Enum.any?(buffer.lines, &String.contains?(&1, "QQ")),
               "the document holds #{inspect(buffer.lines)}"

        {:ok, context}
      end
    end

    # B-119: the rename box has no hit area; a click on it reached the row
    # under it, which opened the file, ended the rename and sent the keys
    # meant for the name into the document.
    scenario "A click on the rename box keeps the rename going" do
      given_ "a file to rename", context do
        file = Path.join(context.root, "click-in.txt")
        File.write!(file, "kept")
        refresh_tree()
        {:ok, Map.put(context, :click_in_file, file)}
      end

      when_ "Rename is chosen, the name clicked, `q` typed and Enter pressed", context do
        right_click(context.click_in_file)
        choose_context_action(0)
        Process.sleep(300)
        click(context.click_in_file)
        Process.sleep(300)
        RealKeys.letter("q", [])
        RealKeys.key(:key_enter)
        Process.sleep(700)
        refresh_tree()
        {:ok, context}
      end

      then_ "the file is renamed with the `q`, and it was never opened", context do
        # The click places the caret (B-197), so the `q` goes where it fell.
        renamed =
          Enum.find(File.ls!(context.root), fn name ->
            name != "click-in.txt" and
              String.replace(name, "q", "", global: false) == "click-in.txt"
          end)

        assert renamed,
               "not renamed: the click on the box ended the rename " <>
                 "(open: #{inspect(Enum.map(Quillex.Buffer.list(), & &1.name))})"

        assert File.read!(Path.join(context.root, renamed)) == "kept"
        refute Enum.any?(Quillex.Buffer.list(), &(&1.name =~ "click-in"))
        {:ok, context}
      end
    end

    # B-037: closing the Delete prompt focused the document directly, leaving
    # the tree focused too, so Down moved both and Enter both typed a newline
    # and opened the file under the tree's (undrawn) cursor.
    scenario "After Esc on the Delete prompt, the keys go to the document only" do
      given_ "two files, the first open from the tree", context do
        first = Path.join(context.root, "del-a.txt")
        second = Path.join(context.root, "del-b.txt")
        File.write!(first, "first")
        File.write!(second, "second")
        refresh_tree()
        click(first)
        Process.sleep(300)
        {:ok, Map.merge(context, %{del_first: first, del_second: second})}
      end

      when_ "Delete is chosen for the open file, the prompt cancelled with Esc, then Down and Enter pressed",
            context do
        right_click(context.del_first)
        choose_context_action(1)
        assert root_state().show_nav_delete_prompt

        RealKeys.key(:key_esc)
        Process.sleep(300)
        refute root_state().show_nav_delete_prompt

        RealKeys.key(:key_down)
        RealKeys.key(:key_enter)
        Process.sleep(700)
        {:ok, context}
      end

      then_ "the open file is still the active tab and nothing else was opened", context do
        assert File.regular?(context.del_first)
        {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)

        assert snapshot.ref.path == context.del_first,
               "Enter opened #{inspect(snapshot.ref.path)} from the tree"

        {:ok, context}
      end
    end

    # B-038: the document hears every click (it requests :cursor_button
    # globally), and the Delete prompt never told it a dialog was on top, so
    # clicking Cancel also placed the caret on the line under the button.
    scenario "Clicking Cancel on the Delete prompt leaves the document's caret alone" do
      given_ "a three-line file open from the tree, caret at the start", context do
        lines = Path.join(context.root, "del-lines.txt")
        File.write!(lines, "one\ntwo\nthree\n")
        refresh_tree()
        click(lines)
        Process.sleep(300)

        {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)
        assert snapshot.cursor == {1, 1}, "setup: the caret is at #{inspect(snapshot.cursor)}"
        {:ok, Map.put(context, :del_lines, lines)}
      end

      when_ "Delete is chosen for it and the prompt's Cancel button clicked", context do
        right_click(context.del_lines)
        choose_context_action(1)
        assert root_state().show_nav_delete_prompt

        ScenicMcp.Probes.click_element("nav_delete_prompt_btn_cancel")
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the prompt is gone, the file kept, and the caret has not moved", context do
        refute root_state().show_nav_delete_prompt
        assert File.regular?(context.del_lines)

        {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)
        assert snapshot.ref.path == context.del_lines

        assert snapshot.cursor == {1, 1},
               "the Cancel click reached the document: caret at #{inspect(snapshot.cursor)}"

        {:ok, context}
      end
    end

    # B-092: B-037's sibling. Ctrl+P's popup handed the keyboard back to the
    # document without taking it off the tree, so both moved on Down and
    # Enter opened the tree's row on top of the file just picked.
    scenario "After Ctrl+P opens a file from a focused tree, the keys go to the document only" do
      given_ "a folder holding one file, clicked open, so the tree holds the keyboard", context do
        target = Path.join(context.root, "picktarget.txt")
        File.write!(target, "target")
        focus_tree_on_new_folder(context.root, "pickdir")
        {:ok, Map.put(context, :pick_target, target)}
      end

      when_ "Ctrl+P picks picktarget.txt by name, then Down and Enter are pressed", context do
        RealKeys.letter("p", [:ctrl])
        Process.sleep(500)
        "picktarget" |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))
        Process.sleep(500)
        RealKeys.key(:key_enter)
        Process.sleep(700)

        RealKeys.key(:key_down)
        RealKeys.key(:key_enter)
        Process.sleep(700)
        {:ok, context}
      end

      then_ "picktarget.txt is still the active tab and nothing else was opened", context do
        {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)

        assert snapshot.ref.path == context.pick_target,
               "Enter opened #{inspect(snapshot.ref.path)} from the tree"

        {:ok, context}
      end
    end

    # B-092, the other two popups: Go to Line and the Open picker.
    scenario "After Esc on Go to Line from a focused tree, the keys go to the document only" do
      given_ "a folder holding one file, clicked open, so the tree holds the keyboard", context do
        {:ok, Map.put(context, :before_path, focus_tree_on_new_folder(context.root, "gotodir"))}
      end

      when_ "Go to Line is opened from the status bar, dismissed with Esc, then Down and Enter pressed",
            context do
        esc_popup_then_down_enter(&click_caret_position/0, :show_goto_line)
        {:ok, context}
      end

      then_ "the active tab is unchanged and nothing was opened from the tree", context do
        {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)

        assert snapshot.ref.path == context.before_path,
               "Enter opened #{inspect(snapshot.ref.path)} from the tree"

        {:ok, context}
      end
    end

    scenario "After Esc on Ctrl+O from a focused tree, the keys go to the document only" do
      given_ "a folder holding one file, clicked open, so the tree holds the keyboard", context do
        {:ok, Map.put(context, :before_path, focus_tree_on_new_folder(context.root, "opendir"))}
      end

      when_ "Ctrl+O is opened and dismissed with Esc, then Down and Enter pressed", context do
        esc_popup_then_down_enter(fn -> RealKeys.letter("o", [:ctrl]) end, :show_file_picker)
        {:ok, context}
      end

      then_ "the active tab is unchanged and nothing was opened from the tree", context do
        {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)

        assert snapshot.ref.path == context.before_path,
               "Enter opened #{inspect(snapshot.ref.path)} from the tree"

        {:ok, context}
      end
    end

    # B-094: the dialogs (About, Shortcuts, the close prompts) refocused the
    # document by hand the same way. A menu click leaves the tree focused.
    scenario "After the About box from a focused tree is closed, the keys go to the document only" do
      given_ "a folder holding one file, clicked open, so the tree holds the keyboard", context do
        {:ok, Map.put(context, :before_path, focus_tree_on_new_folder(context.root, "aboutdir"))}
      end

      when_ "Help ▸ About is clicked, dismissed with Esc, then Down and Enter pressed", context do
        open_about = fn ->
          click_id(:icon_menu_help)
          Process.sleep(300)
          click_id(:icon_menu_help_about)
        end

        esc_popup_then_down_enter(open_about, :show_about)
        {:ok, context}
      end

      then_ "the active tab is unchanged and nothing was opened from the tree", context do
        {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)

        assert snapshot.ref.path == context.before_path,
               "Enter opened #{inspect(snapshot.ref.path)} from the tree"

        {:ok, context}
      end
    end

    # B-093: Ctrl+G / Ctrl+F / Ctrl+H are raised by the document's TextField,
    # so with the tree holding the keyboard nothing heard them.
    scenario "Ctrl+G, Ctrl+F and Ctrl+H from a focused tree act on the document" do
      given_ "the tree holds the keyboard", context do
        {:ok, Map.put(context, :before_path, focus_tree_on_new_folder(context.root, "keysdir"))}
      end

      then_ "each chord opens its prompt and takes the keyboard off the tree", context do
        for {letter, shown, owner, folder} <- [
              {"g", :show_goto_line, :goto_line, "keysg"},
              {"f", :show_search_bar, :search_bar, "keysf"},
              {"h", :show_replace, :search_bar, "keysh"}
            ] do
          focus_tree_on_new_folder(context.root, folder)
          RealKeys.letter(letter, [:ctrl])
          Process.sleep(600)
          state = root_state()
          assert Map.fetch!(state, shown), "Ctrl+#{letter} from the tree did nothing"
          assert state.keyboard_owner == owner
          RealKeys.key(:key_esc)
          Process.sleep(500)
        end

        {:ok, context}
      end
    end

    # Last, because it fills the pane with enough rows to overflow it and every
    # earlier scenario locates its rows by position.
    scenario "Holding a drag at the bottom edge scrolls the tree" do
      given_ "a tree taller than the pane", context do
        bulk = Path.join(context.root, "bulk")
        File.mkdir_p!(bulk)
        for n <- 1..80, do: File.write!(Path.join(bulk, "file_#{n}.txt"), "x")
        wait_for_row(bulk)

        unless MapSet.member?(nav_state().expanded, bulk), do: click(bulk)

        state = nav_state()

        assert state.scroll.content_height > state.frame.size.height,
               "the tree still fits the pane; there would be nothing to scroll"

        {:ok, Map.merge(context, %{bulk: bulk, offset_before: state.scroll.offset_y})}
      end

      when_ "a drag is held in the bottom edge strip", context do
        state = nav_state()
        # Inside the pane, a few pixels from its bottom edge — where the wheel
        # is unavailable because the button is still down.
        edge = {state.frame.pin.x + 40, state.frame.pin.y + state.frame.size.height - 6}

        drag_hold(Path.join(context.bulk, "file_1.txt"), edge)
        Process.sleep(600)
        {:ok, Map.put(context, :edge, edge)}
      end

      then_ "the tree scrolls under the stationary pointer", context do
        scrolled = nav_state().scroll.offset_y

        assert scrolled > context.offset_before,
               "the tree did not scroll (offset #{scrolled} vs #{context.offset_before})"

        drag_release(context.edge)

        # And it stops as soon as the drag does.
        settled = nav_state().scroll.offset_y
        Process.sleep(300)
        assert nav_state().scroll.offset_y == settled

        File.rm_rf!(context.bulk)
        wait_for_no_row(context.bulk)
        {:ok, context}
      end
    end
  end
end
