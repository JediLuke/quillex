defmodule Quillex.FileNavigatorSpex do
  @moduledoc """
  Phase 10: File Navigator (File Tree Sidebar)

  Validates through the UI:
  - File navigator toggle via View menu
  - File navigator visibility
  - File tree display
  - File selection and opening

  This phase tests the SideNav-based file explorer sidebar.
  """
  use SexySpex

  alias ScenicMcp.Query
  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.SemanticHelpers

  setup_all do
    # Start Quillex application
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    # Wait for scene to fully initialize
    Process.sleep(2000)

    # Known LAYOUT to start from (overlays dismissed, file navigator
    # closed) without touching buffers — an open navigator shifts the
    # editor pane 250px right and makes fixed-x clicks miss it.
    Quillex.TestHelpers.AppReset.reset_layout!()
    :ok
  end

  # ===========================================================================
  # UI-Based Helpers
  # ===========================================================================

  # Toggle file navigator via View menu (black-box UI interaction).
  # Uses the same pattern as other view settings: click View, then the item.
  defp toggle_file_nav do
    # A toggle row leaves the View menu open, and the sidebar appearing
    # rebuilds the chrome with the menu handed back open. Clicking "View"
    # then would CLOSE it, and the row click would land on nothing. Start
    # from closed.
    close_menus()
    Probes.click_element("icon_menu_view")
    Process.sleep(200)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(500)
  end

  defp close_menus do
    if child_assigns(:icon_menu).state.active_menu do
      Probes.send_keys("esc", [])
      Process.sleep(200)
    end
  end

  # Whether the navigator is open, from where the editor pane is drawn: the
  # sidebar pushes it right. A drawn "mix.exs" could not tell, because a
  # `mix.exs` TAB left open by an earlier spex draws the same name (QA B-366).
  # (The project search pane would push it too; this file never opens it.)
  defp pane_left, do: SemanticHelpers.get_buffer_frame().x

  defp file_nav_visible?, do: pane_left() > 0

  # Polls up to 2 s for the navigator to be `open?`; returns the pane's left
  # edge it last saw, so a failing assert shows it.
  defp wait_for_nav(open?, deadline \\ System.monotonic_time(:millisecond) + 2_000) do
    left = pane_left()

    cond do
      left > 0 == open? ->
        left

      System.monotonic_time(:millisecond) >= deadline ->
        left

      true ->
        Process.sleep(50)
        wait_for_nav(open?, deadline)
    end
  end

  # Broader visibility check via rendered text (used by file_nav_shows_files?)
  defp file_nav_shows_files? do
    rendered = Query.rendered_text()

    String.contains?(rendered, "mix.exs") or
      String.contains?(rendered, "mix.lock")
  end

  # Get tab count from semantic viewport
  defp tab_count do
    SemanticHelpers.get_tab_count() || 0
  end

  defp child_assigns(id) do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, [pid | _]} = Scenic.Scene.child(root, id)
    :sys.get_state(pid, 30_000).assigns
  end

  # Close active buffer via File menu
  defp close_active_buffer do
    Probes.click_element("icon_menu_file")
    Process.sleep(300)
    Probes.click_element("icon_menu_file_close")
    Process.sleep(400)
    # If the buffer was dirty, a dialog appeared — discard changes and close.
    if Query.text_visible?("Unsaved Changes") do
      Probes.click_element("unsaved_prompt_btn_discard")
      Process.sleep(400)
    end
  end

  # Close buffers until only one remains
  defp close_buffers_until_one_remains do
    if tab_count() > 1 do
      close_active_buffer()
      close_buffers_until_one_remains()
    end
  end

  # Ensure file nav is hidden
  defp ensure_file_nav_hidden do
    if file_nav_visible?() do
      toggle_file_nav()
    end

    assert wait_for_nav(false) == 0, "the navigator would not close"
  end

  # Ensure file nav is visible
  defp ensure_file_nav_visible do
    unless file_nav_visible?() do
      toggle_file_nav()
    end

    assert wait_for_nav(true) > 0, "the navigator would not open"
  end

  spex "File Navigator - Toggle Visibility",
    description: "Validates that file navigator can be toggled on and off via View menu",
    tags: [:phase_10, :file_navigator, :toggle] do
    # =========================================================================
    # 1. FILE NAVIGATOR INITIALLY HIDDEN
    # =========================================================================

    scenario "File navigator is initially hidden" do
      given_ "Quillex has launched", context do
        close_buffers_until_one_remains()
        # Ensure file nav starts hidden
        ensure_file_nav_hidden()
        Process.sleep(300)
        {:ok, context}
      end

      then_ "file navigator should not be visible" do
        refute file_nav_visible?(),
               "File navigator should be hidden by default"

        :ok
      end
    end

    # =========================================================================
    # 2. TOGGLING FILE NAVIGATOR SHOWS IT
    # =========================================================================

    scenario "Toggling file navigator shows the file tree" do
      given_ "file navigator is hidden", context do
        ensure_file_nav_hidden()
        {:ok, context}
      end

      when_ "we toggle file navigator on", context do
        toggle_file_nav()
        {:ok, context}
      end

      then_ "file navigator should be visible" do
        assert file_nav_visible?(),
               "File navigator should be visible after toggle"

        :ok
      end

      then_ "file tree should show project files" do
        # Wait a moment for rendering
        Process.sleep(300)
        # The file tree should show some recognizable project structure
        assert file_nav_shows_files?(),
               "File navigator should display project files (lib, test, mix.exs)"

        :ok
      end
    end

    # =========================================================================
    # 3. TOGGLING AGAIN HIDES FILE NAVIGATOR
    # =========================================================================

    scenario "Toggling file navigator again hides it" do
      given_ "file navigator is visible", context do
        ensure_file_nav_visible()
        {:ok, context}
      end

      when_ "we toggle file navigator off", context do
        toggle_file_nav()
        {:ok, context}
      end

      then_ "file navigator should be hidden" do
        refute file_nav_visible?(),
               "File navigator should be hidden after second toggle"

        :ok
      end
    end
  end

  spex "File Navigator - View Menu Integration",
    description: "Validates that file navigator toggle is available in View menu",
    tags: [:phase_10, :file_navigator, :menu] do
    # =========================================================================
    # FILE NAVIGATOR MENU ITEM
    # =========================================================================

    scenario "View menu shows File Navigator toggle" do
      given_ "Quillex has launched", context do
        # Ensure we start fresh
        ensure_file_nav_hidden()
        {:ok, context}
      end

      then_ "View menu should contain 'File Navigator' option" do
        # Check rendered text for menu item
        # Note: The menu might not be visible until clicked
        # We verify by toggling via action which uses the menu system
        toggle_file_nav()
        Process.sleep(200)
        assert file_nav_visible?(), "File Navigator toggle should work"
        # Toggle back
        toggle_file_nav()
        :ok
      end
    end
  end

  spex "File Navigator - Buffer Pane Layout",
    description: "Validates that buffer pane resizes correctly when file navigator is toggled",
    tags: [:phase_10, :file_navigator, :layout] do
    # =========================================================================
    # BUFFER PANE RESIZES WITH FILE NAV
    # =========================================================================

    scenario "Buffer pane adjusts when file nav is shown" do
      given_ "we have content in the buffer", context do
        ensure_file_nav_hidden()
        close_buffers_until_one_remains()
        # Click in editor area to ensure focus (menu interactions may leave focus
        # on the icon menu or file nav; without this click typing goes nowhere)
        Probes.click(400, 200)
        Process.sleep(100)
        # Type some content
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(100)
        Probes.send_text("Hello from buffer")
        Process.sleep(200)
        {:ok, context}
      end

      then_ "buffer content should be visible" do
        assert Query.text_visible?("Hello from buffer"),
               "Buffer content should be visible"

        :ok
      end

      when_ "we show the file navigator", context do
        toggle_file_nav()
        {:ok, context}
      end

      then_ "the buffer pane moves right of the navigator, its content still visible" do
        left = wait_for_nav(true)
        assert left > 0, "the buffer pane did not move: the navigator never opened (left #{left})"

        assert Query.text_visible?("Hello from buffer"),
               "Buffer content should remain visible when file nav is shown"

        :ok
      end

      when_ "we hide the file navigator", context do
        toggle_file_nav()
        {:ok, context}
      end

      then_ "the buffer pane is back at the left edge, its content still visible" do
        left = wait_for_nav(false)

        assert left == 0,
               "the buffer pane did not move back: the navigator never closed (left #{left})"

        assert Query.text_visible?("Hello from buffer"),
               "Buffer content should remain visible when file nav is hidden"

        :ok
      end
    end
  end

  spex "File Navigator - Project Path Header",
    description:
      "Shows the active project path above the tree and scrolls long paths independently",
    tags: [:phase_10, :file_navigator, :path_header] do
    scenario "the current project path is a separate horizontally scrollable header" do
      given_ "the file navigator is visible", context do
        ensure_file_nav_visible()
        Process.sleep(300)
        {:ok, context}
      end

      then_ "the full current project path is rendered above the tree", context do
        header = child_assigns(:file_nav_path_header)
        nav = child_assigns(:file_nav).state

        assert header.path == File.cwd!()
        assert header.offset == header.max_offset
        assert header.frame.pin.y < nav.frame.pin.y
        assert header.frame.pin.y + header.frame.size.height == nav.frame.pin.y
        {:ok, context}
      end

      when_ "the wheel is turned over the path header", context do
        header = child_assigns(:file_nav_path_header)
        nav_before = child_assigns(:file_nav).state.scroll.offset_y
        {x, y} = header.frame.pin.point
        Probes.send_scroll(0, 1, x + 20, y + header.frame.size.height / 2)
        Process.sleep(200)
        {:ok, Map.put(context, :nav_before, nav_before)}
      end

      then_ "only the path moves toward its left-hand end", context do
        header = child_assigns(:file_nav_path_header)
        nav_after = child_assigns(:file_nav).state.scroll.offset_y

        assert header.offset < header.max_offset
        assert nav_after == context.nav_before
        {:ok, context}
      end
    end
  end
end
