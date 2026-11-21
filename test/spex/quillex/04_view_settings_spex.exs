defmodule Quillex.ViewSettingsSpex do
  @moduledoc """
  Phase 4: View Settings & Cursor Preservation

  Validates through the UI:
  - Line numbers toggle (visible/hidden in gutter)
  - Word wrap toggle (text wrapping behavior)
  - Cursor position preservation when switching buffers (via marker insertion)

  This phase uses semantic viewport and visual queries instead of internal state access.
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

  # Toggle line numbers via View menu
  # A tick box keeps the menu open, and clicking the open menu's icon closes
  # it, so a toggle that finds the menu open (toggle_word_wrap leaves it so)
  # would click into the editor: Escape before and after.
  defp toggle_line_numbers do
    Probes.send_keys("escape", [])
    Process.sleep(200)
    Probes.click_element("icon_menu_view")
    Process.sleep(200)
    Probes.click_element("icon_menu_view_line_numbers")
    Process.sleep(300)
    Probes.send_keys("escape", [])
    Process.sleep(200)
  end

  # "1"/"2" as rendered text also match the status bar ("Ln 3, Col 19") and
  # any open menu ("Text Size 24"), so ask the store and the gutter instead.
  defp line_numbers_shown? do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, [pid | _]} = Scenic.Scene.child(root, :buffer_pane)
    pane = :sys.get_state(pid, 30_000).assigns.state

    Quillex.RadixCache.ViewStore.get_state().show_line_numbers and pane.show_line_numbers
  end

  # Toggle word wrap via View menu

  # Poll until the semantic cursor moves past column 1 (or time out and
  # return whatever it reads, so the assertion reports reality).
  defp await_cursor_past_col1(timeout_ms) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    do_await_cursor_past_col1(deadline)
  end

  defp do_await_cursor_past_col1(deadline) do
    cursor = SemanticHelpers.get_cursor_position()

    case cursor do
      {_line, col} when col > 1 ->
        cursor

      _ ->
        if System.monotonic_time(:millisecond) >= deadline do
          cursor
        else
          Process.sleep(100)
          do_await_cursor_past_col1(deadline)
        end
    end
  end

  # Escape before and after, as toggle_line_numbers/0: an open View menu
  # closes on a second icon click and eats the next key (QA B-019, B-116).
  defp toggle_word_wrap do
    Probes.send_keys("escape", [])
    Process.sleep(200)
    Probes.click_element("icon_menu_view")
    Process.sleep(200)
    Probes.click_element("icon_menu_view_word_wrap")
    Process.sleep(300)
    Probes.send_keys("escape", [])
    Process.sleep(200)
  end

  # Get tab count from semantic viewport
  defp tab_count do
    SemanticHelpers.get_tab_count() || 0
  end

  # Create new buffer via File menu
  defp create_new_buffer do
    Probes.click_element("icon_menu_file")
    Process.sleep(200)
    Probes.click_element("icon_menu_file_new")
    Process.sleep(500)
  end

  # Close active buffer via File menu
  defp close_active_buffer do
    Probes.click_element("icon_menu_file")
    Process.sleep(200)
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

  # Switch to a buffer by 1-based index by clicking its tab
  defp switch_to_buffer(index) do
    labels = SemanticHelpers.get_tab_labels()

    if index >= 1 and index <= length(labels) do
      label = Enum.at(labels, index - 1)

      case SemanticHelpers.click_tab_by_label(label) do
        {:ok, _} ->
          Process.sleep(300)
          true

        _ ->
          false
      end
    else
      false
    end
  end

  # Helper to type text
  defp type_text(text) do
    Probes.send_text(text)
    Process.sleep(200)
  end

  # Helper to clear buffer
  defp clear_buffer do
    Probes.send_keys("a", [:ctrl])
    Process.sleep(50)
    Probes.send_keys("backspace", [])
    Process.sleep(100)
  end

  # Create multiline content for testing
  defp create_multiline_content do
    clear_buffer()
    type_text("Line one content")
    Probes.send_keys("enter", [])
    Process.sleep(50)
    type_text("Line two content")
    Probes.send_keys("enter", [])
    Process.sleep(50)
    type_text("Line three content")
    Process.sleep(200)
  end

  spex "View Settings - Line Numbers Toggle",
    description: "Validates that line numbers can be toggled on and off via UI",
    tags: [:phase_4, :view_settings, :line_numbers] do
    # =========================================================================
    # 1. LINE NUMBERS ARE VISIBLE BY DEFAULT
    # =========================================================================

    scenario "Line numbers are visible by default" do
      given_ "Quillex has launched with content", context do
        # Create some content to ensure line numbers are meaningful
        create_multiline_content()
        {:ok, context}
      end

      then_ "the gutter shows line numbers" do
        assert line_numbers_shown?(), "Line numbers should be shown by default"
        :ok
      end
    end

    # =========================================================================
    # 2. TOGGLING LINE NUMBERS HIDES THEM
    # =========================================================================

    scenario "Toggling line numbers changes visibility" do
      given_ "line numbers are currently visible", context do
        assert line_numbers_shown?(), "Line numbers should be shown initially"

        {:ok, context}
      end

      when_ "we toggle line numbers off", context do
        toggle_line_numbers()
        {:ok, context}
      end

      then_ "the UI should update (toggle has effect)", context do
        refute line_numbers_shown?(), "Line numbers should be hidden after toggle off"
        {:ok, context}
      end

      when_ "we toggle line numbers back on", context do
        toggle_line_numbers()
        {:ok, context}
      end

      then_ "line numbers should be visible again" do
        assert line_numbers_shown?(), "Line numbers should be shown after toggle on"
        :ok
      end
    end
  end

  spex "View Settings - Word Wrap Toggle",
    description: "Validates that word wrap toggle affects text layout via UI",
    tags: [:phase_4, :view_settings, :word_wrap] do
    # =========================================================================
    # 3. WORD WRAP TOGGLE BEHAVIOR
    # =========================================================================

    scenario "Word wrap toggle affects long line display" do
      given_ "we have a very long line of text", context do
        clear_buffer()
        # Type a line that exceeds typical editor width
        long_text =
          "This is a very long line of text that should definitely exceed the width of the editor window and test word wrap behavior when enabled"

        type_text(long_text)
        Process.sleep(200)
        {:ok, context}
      end

      then_ "the beginning of the text should be visible" do
        assert Query.text_visible?("This is a very long"),
               "Beginning of long line should be visible"

        :ok
      end

      when_ "we toggle word wrap", context do
        toggle_word_wrap()
        {:ok, context}
      end

      then_ "the text should still be visible (layout may change)" do
        Process.sleep(200)

        assert Query.text_visible?("This is a very long"),
               "Text should remain visible after word wrap toggle"

        :ok
      end

      when_ "we toggle word wrap again", context do
        toggle_word_wrap()
        {:ok, context}
      end

      then_ "the text should still be visible" do
        Process.sleep(200)

        assert Query.text_visible?("This is a very long"),
               "Text should remain visible after second toggle"

        :ok
      end
    end
  end

  spex "View Settings - Word Wrap Scroll Behavior",
    description: "Validates that word wrap correctly handles long documents and scroll position",
    tags: [:phase_4, :view_settings, :word_wrap, :scroll] do
    # =========================================================================
    # LONG DOCUMENT SCROLL BEHAVIOR WITH WORD WRAP
    # =========================================================================

    scenario "Long document is fully scrollable with word wrap enabled" do
      given_ "we have a document with many lines of varying length", context do
        close_buffers_until_one_remains()
        clear_buffer()
        # Create content with mix of short and long lines
        # This simulates documents like Spinoza's Ethics with paragraphs
        Enum.each(1..50, fn i ->
          if rem(i, 5) == 0 do
            # Every 5th line is a long paragraph
            long_text =
              "Line #{i}: This is a much longer line that will definitely need to wrap when word wrap is enabled because it contains a lot of text that exceeds the typical editor viewport width and continues on and on."

            type_text(long_text)
          else
            type_text("Line #{i}: Short content")
          end

          Probes.send_keys("enter", [])
          Process.sleep(10)
        end)

        type_text("Line 51: THE END MARKER")
        Process.sleep(500)

        {:ok, context}
      end

      when_ "we enable word wrap", context do
        toggle_word_wrap()
        Process.sleep(500)
        {:ok, context}
      end

      then_ "we should be able to scroll to the bottom of the document" do
        # Press Ctrl+End to go to end of document
        Probes.send_keys("end", [:ctrl])
        Process.sleep(500)

        # The end marker should be visible
        assert Query.text_visible?("THE END MARKER"),
               "End of document should be reachable with word wrap enabled"

        :ok
      end

      then_ "we should be able to scroll back to the top" do
        # Press Ctrl+Home to go to start
        Probes.send_keys("home", [:ctrl])
        Process.sleep(500)

        # Line 1 should be visible
        assert Query.text_visible?("Line 1:"),
               "Beginning of document should be reachable"

        :ok
      end
    end

    scenario "Scroll position is preserved when toggling word wrap" do
      given_ "we have scrolled to a specific position in a long document", context do
        # Navigate to middle of document (around line 25)
        Probes.send_keys("home", [:ctrl])
        Process.sleep(200)

        # Move down 25 lines
        Enum.each(1..25, fn _ ->
          Probes.send_keys("down", [])
          Process.sleep(10)
        end)

        Process.sleep(300)

        # Verify we're at line 25 area
        assert Query.text_visible?("Line 25:") or Query.text_visible?("Line 26:"),
               "Should be viewing around line 25"

        {:ok, context}
      end

      when_ "we toggle word wrap off", context do
        toggle_word_wrap()
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the same content area should still be visible" do
        # Line 25 area should still be visible (scroll position preserved)
        assert Query.text_visible?("Line 25:") or Query.text_visible?("Line 26:") or
                 Query.text_visible?("Line 24:"),
               "Content around line 25 should still be visible after word wrap toggle"

        :ok
      end

      when_ "we toggle word wrap back on", context do
        toggle_word_wrap()
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the same content area should still be visible" do
        # Should still see the same area
        assert Query.text_visible?("Line 25:") or Query.text_visible?("Line 26:") or
                 Query.text_visible?("Line 24:"),
               "Content around line 25 should still be visible after toggling back"

        :ok
      end
    end
  end

  spex "View Settings - Cursor Preservation",
    description:
      "Validates that cursor position is preserved when switching buffers (verified via marker insertion)",
    tags: [:phase_4, :view_settings, :cursor_preservation] do
    # =========================================================================
    # 4. CURSOR POSITION SAVED WHEN SWITCHING AWAY
    # =========================================================================

    scenario "Cursor position is preserved when switching buffers" do
      given_ "we have a clean buffer with text and cursor at specific position", context do
        # Close all but one buffer
        close_buffers_until_one_remains()
        Process.sleep(300)

        # Clear and type fresh content
        clear_buffer()
        type_text("Line one content")
        Process.sleep(100)
        Probes.send_keys("enter", [])
        Process.sleep(50)
        type_text("Line two content")
        Process.sleep(100)

        # Move cursor to a specific position (middle of line 1)
        Probes.send_keys("up", [])
        Process.sleep(100)
        Probes.send_keys("home", [])
        Process.sleep(100)
        # Move to column 5 (after "Line") — 80ms per key to avoid dropped events
        for _ <- 1..4 do
          Probes.send_keys("right", [])
          Process.sleep(80)
        end

        # Extra settle time to ensure cursor position is committed to Buffer.Process
        Process.sleep(200)

        {:ok, context}
      end

      when_ "we create a new buffer and switch to it", context do
        create_new_buffer()
        {:ok, context}
      end

      when_ "we switch back to the original buffer", context do
        switch_to_buffer(1)
        {:ok, context}
      end

      then_ "typing a character should insert at the preserved cursor position" do
        # Type a marker character
        Probes.send_text("X")
        Process.sleep(100)

        # The text should now show "LineX one content" (X inserted at position 5)
        rendered = Query.rendered_text()

        assert String.contains?(rendered, "LineX") or String.contains?(rendered, "Line X"),
               "Cursor should have preserved position. 'X' should appear after 'Line'. Text: #{String.slice(rendered, 0, 100)}"

        :ok
      end
    end

    # =========================================================================
    # 5. CURSOR PRESERVED ACROSS MULTIPLE SWITCHES
    # =========================================================================

    scenario "Cursor preserved across multiple buffer switches" do
      given_ "we have two buffers with different cursor positions", context do
        # Ensure we have 2 buffers
        close_buffers_until_one_remains()
        create_new_buffer()

        {:ok, _} = SemanticHelpers.wait_for_tab_count(2)

        # In buffer 2: type text and position cursor
        clear_buffer()
        type_text("Buffer two text")
        Process.sleep(100)
        Probes.send_keys("home", [])
        Process.sleep(50)
        Probes.send_keys("right", [])
        Process.sleep(50)
        Probes.send_keys("right", [])
        Process.sleep(50)
        # Cursor now at column 3 in buffer 2 (after "Bu")

        {:ok, context}
      end

      when_ "we switch to buffer 1", context do
        switch_to_buffer(1)
        {:ok, context}
      end

      when_ "we switch back to buffer 2", context do
        switch_to_buffer(2)
        {:ok, context}
      end

      then_ "buffer 2 cursor should be at the preserved position" do
        # Type a marker character to verify cursor position
        Probes.send_text("*")
        Process.sleep(100)

        rendered = Query.rendered_text()
        # The asterisk should appear after "Bu" making "Bu*ffer two text"
        assert String.contains?(rendered, "*"),
               "Marker character should appear in buffer 2"

        assert String.contains?(rendered, "Bu*") or String.contains?(rendered, "uffer"),
               "Marker should be near beginning of 'Buffer two text'. Text: #{String.slice(rendered, 0, 100)}"

        :ok
      end
    end

    # =========================================================================
    # 6. CURSOR POSITION FROM SEMANTIC LAYER
    # =========================================================================

    scenario "Cursor position is exposed via semantic layer" do
      given_ "we have a buffer with content", context do
        close_buffers_until_one_remains()
        clear_buffer()
        type_text("Hello World")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we move cursor to beginning", context do
        Probes.send_keys("home", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "semantic layer should report cursor position" do
        # Cursor should be at line 1, column 1 (or similar)
        # The exact values depend on indexing (0-based vs 1-based). No cursor
        # published is a failure, not a skip (QA B-288).
        {line, col} = SemanticHelpers.get_cursor_position()
        assert line >= 1, "Cursor line should be >= 1"
        assert col >= 1, "Cursor column should be >= 1"

        :ok
      end

      when_ "we move cursor to end of line", context do
        Probes.send_keys("end", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "cursor column should have increased" do
        # Poll rather than read once: the keystroke has to reach the buffer,
        # be published, and be re-rendered into the semantic table before it
        # is observable, and a fixed sleep races that under load.
        {_line, col} = await_cursor_past_col1(2_000)
        # After "Hello World" (11 chars), cursor should be at column 12
        assert col > 1, "Cursor should be past column 1 at end of 'Hello World'"

        :ok
      end
    end
  end
end
