defmodule Quillex.BasicTextEditingSpex do
  @moduledoc """
  Phase 2: Basic Text Editing

  Validates core text editing functionality:
  - Typing characters
  - Cursor movement with arrow keys
  - Backspace and Delete keys
  - Enter key for new lines
  - Line numbers updating

  This phase builds on Phase 1 (app launch) and tests the TextField component
  within the full Quillex application context.
  """
  use SexySpex

  alias ScenicMcp.Query
  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.ScriptInspector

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

  # The spex blocks run in seed order with no buffer reset between them, so a
  # scenario that relies on "whatever the last one left" can be satisfied by a
  # different block's text. Each exact check below starts from text it set
  # itself and reads the buffer's lines, not a substring of the screen (QA B-283).
  defp replace_buffer_text(text) do
    Probes.send_keys("a", [:ctrl])
    Process.sleep(50)
    Probes.send_keys("backspace", [])
    Process.sleep(50)
    if text != "", do: Probes.send_text(text)
    assert wait_for_lines([text]) == [text], "could not set the buffer to #{inspect(text)}"
  end

  # Polls up to 1.5 s for the active buffer to hold `expected`; returns the
  # lines it last saw, so a failing assert shows them.
  defp wait_for_lines(expected, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())

    cond do
      snapshot.lines == expected -> snapshot.lines
      System.monotonic_time(:millisecond) >= deadline -> snapshot.lines
      true -> wait_again(expected, deadline)
    end
  end

  defp wait_again(expected, deadline) do
    Process.sleep(50)
    wait_for_lines(expected, deadline)
  end

  spex "Basic Text Editing - Character Input",
    description: "Validates that typing characters works correctly",
    tags: [:phase_2, :text_editing, :input] do
    # =========================================================================
    # 1. TYPING SINGLE CHARACTERS
    # =========================================================================

    scenario "Typing single characters appears at cursor" do
      given_ "Quillex has launched with empty buffer", context do
        Process.sleep(300)
        replace_buffer_text("")
        {:ok, context}
      end

      when_ "we type the character 'H'", context do
        Probes.send_text("H")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the character 'H' should appear in the text" do
        assert Query.text_visible?("H"), "Character 'H' should be visible after typing"
        assert wait_for_lines(["H"]) == ["H"]
        :ok
      end
    end

    # =========================================================================
    # 2. TYPING MULTIPLE CHARACTERS
    # =========================================================================

    scenario "Typing multiple characters in sequence works" do
      given_ "we have typed 'H' already", context do
        # Continue from previous state
        {:ok, context}
      end

      when_ "we type 'ello World'", context do
        Probes.send_text("ello World")
        Process.sleep(200)
        {:ok, context}
      end

      then_ "the full text 'Hello World' should be visible" do
        assert Query.text_visible?("Hello World"),
               "Full text 'Hello World' should be visible"

        :ok
      end
    end

    # =========================================================================
    # 3. CURSOR MOVEMENT - LEFT ARROW
    # =========================================================================

    scenario "Left arrow moves cursor left" do
      given_ "we have text 'Hello World' in the buffer", context do
        # Continue from previous state - cursor should be at end of 'Hello World'
        {:ok, context}
      end

      when_ "we press Left arrow 3 times and type 'X'", context do
        Probes.send_keys("left", [])
        Process.sleep(50)
        Probes.send_keys("left", [])
        Process.sleep(50)
        Probes.send_keys("left", [])
        Process.sleep(50)
        Probes.send_text("X")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the text should show 'Hello WoXrld'" do
        assert Query.text_visible?("Hello WoXrld"),
               "X should be inserted where cursor moved to"

        :ok
      end
    end

    # =========================================================================
    # 4. BACKSPACE KEY
    # =========================================================================

    scenario "Backspace deletes character before cursor" do
      given_ "we have text with 'X' in it", context do
        # Cursor is right after the 'X' we just typed
        {:ok, context}
      end

      when_ "we press Backspace", context do
        Probes.send_keys("backspace", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the 'X' should be deleted" do
        assert Query.text_visible?("Hello World"),
               "Text should be back to 'Hello World' after backspace"

        :ok
      end
    end
  end

  spex "Basic Text Editing - Newlines and Lines",
    description: "Validates that Enter key and line numbers work correctly",
    tags: [:phase_2, :text_editing, :lines] do
    # =========================================================================
    # 5. ENTER KEY - NEW LINE
    # =========================================================================

    scenario "Enter creates new line and moves cursor" do
      given_ "Quillex has launched", context do
        Process.sleep(300)
        replace_buffer_text("")
        {:ok, context}
      end

      when_ "we type 'Line1' then press Enter then type 'Line2'", context do
        Probes.send_text("Line1")
        Process.sleep(100)
        Probes.send_keys("enter", [])
        Process.sleep(100)
        Probes.send_text("Line2")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "both lines should be visible" do
        assert Query.text_visible?("Line1"), "First line should be visible"
        assert Query.text_visible?("Line2"), "Second line should be visible"
        assert wait_for_lines(["Line1", "Line2"]) == ["Line1", "Line2"]
        :ok
      end

      then_ "line number 2 should be visible" do
        # With 2 lines, line number 2 should now appear. The gutter draws
        # each number as its own text; a substring "2" is in "Line2" itself.
        assert "2" in ScriptInspector.extract_rendered_text(), "Line number 2 should be visible"
        :ok
      end
    end

    # =========================================================================
    # 6. CURSOR MOVEMENT - DOWN ARROW
    # =========================================================================

    scenario "Down arrow moves cursor to next line" do
      given_ "we have two lines of text", context do
        # Continue from previous state
        # Cursor is at end of Line2
        {:ok, context}
      end

      when_ "we press Up arrow to go to Line1 and add text", context do
        Probes.send_keys("up", [])
        Process.sleep(50)
        # Go to end of Line1
        Probes.send_keys("end", [])
        Process.sleep(50)
        Probes.send_text("_modified")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "Line1 should show the modification" do
        assert Query.text_visible?("Line1_modified"),
               "First line should show '_modified' appended"

        :ok
      end
    end

    # =========================================================================
    # 7. CURSOR MOVEMENT - RIGHT ARROW
    # =========================================================================

    scenario "Right arrow moves cursor right" do
      given_ "cursor is somewhere in text", context do
        replace_buffer_text("Line1_modified")
        # Move to start of line first
        Probes.send_keys("home", [])
        Process.sleep(50)
        {:ok, context}
      end

      when_ "we press Right arrow 4 times and type 'X'", context do
        for _ <- 1..4 do
          Probes.send_keys("right", [])
          Process.sleep(30)
        end

        Probes.send_text("X")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the text should show the insertion at correct position" do
        # Starting from "Line1_modified", moving right 4 times puts cursor after "Line"
        # Then typing X gives us "LineX1_modified"
        assert wait_for_lines(["LineX1_modified"]) == ["LineX1_modified"]
        :ok
      end
    end

    # =========================================================================
    # 8. DELETE KEY
    # =========================================================================

    scenario "Delete key removes character at cursor" do
      given_ "cursor is positioned in text", context do
        replace_buffer_text("Line1_modified")
        # Move to start of current line
        Probes.send_keys("home", [])
        Process.sleep(50)
        {:ok, context}
      end

      when_ "we press Delete key", context do
        Probes.send_keys("delete", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the character at cursor should be deleted" do
        # Delete at Home of "Line1_modified" removes the "L" under the caret.
        assert wait_for_lines(["ine1_modified"]) == ["ine1_modified"]
        :ok
      end
    end
  end

  spex "Basic Text Editing - Line Splitting",
    description: "Validates that Enter in middle of line splits the line",
    tags: [:phase_2, :text_editing, :line_split] do
    # =========================================================================
    # 9. ENTER IN MIDDLE OF LINE
    # =========================================================================

    scenario "Enter in middle of line splits the line" do
      given_ "Quillex has launched with empty buffer", context do
        Process.sleep(300)
        {:ok, context}
      end

      when_ "we type 'HelloWorld' (no space)", context do
        Probes.send_text("HelloWorld")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "'HelloWorld' should be visible", context do
        assert Query.text_visible?("HelloWorld"), "Initial text should be visible"
        {:ok, context}
      end

      when_ "we move cursor to middle and press Enter", context do
        # Move left 5 characters (to be between Hello and World)
        for _ <- 1..5 do
          Probes.send_keys("left", [])
          Process.sleep(30)
        end

        Probes.send_keys("enter", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "text should be split into 'Hello' and 'World' on separate lines" do
        assert Query.text_visible?("Hello"), "'Hello' should be on first line"
        assert Query.text_visible?("World"), "'World' should be on second line"
        # They should no longer be joined
        refute Query.text_visible?("HelloWorld"),
               "'HelloWorld' should no longer appear as single word"

        :ok
      end
    end

    # =========================================================================
    # 10. BACKSPACE AT LINE START JOINS LINES
    # =========================================================================

    scenario "Backspace at line start joins with previous line" do
      given_ "we have 'Hello' and 'World' on separate lines", context do
        # Continue from previous state
        # Cursor should be at start of "World" line after the Enter
        {:ok, context}
      end

      when_ "cursor is at start of second line and we press Backspace", context do
        # Make sure we're at start of "World" line
        Probes.send_keys("home", [])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the lines should be joined back to 'HelloWorld'" do
        assert Query.text_visible?("HelloWorld"),
               "Lines should be joined back together"

        :ok
      end
    end
  end
end
