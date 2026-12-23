defmodule Quillex.TabHandlingSpex do
  @moduledoc """
  Phase 4: Tab Character Handling

  Validates tab insertion and rendering:
  - Tab key inserts actual tab character
  - Tab expands to correct visual width based on column position
  - Tab width setting affects rendering
  - Cursor position correct after tab insertion
  - Tabs work correctly mid-word and at line start
  - Dynamic tab width changes preserve cursor context

  This phase builds on Phase 2 (basic text editing) and tests the tab-specific
  functionality within the full Quillex application context.
  """
  use SexySpex

  alias ScenicMcp.Query
  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.SemanticProbe
  alias Quillex.TestHelpers.ScriptInspector

  # Helper to change tab width dynamically
  defp change_tab_width(new_width) when new_width in 2..12 do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)

    %{entry: %{screen_bounds: %{left: left, top: top, width: width, height: height}}} =
      SemanticProbe.dump(:icon_menu_view_tab_width)

    ratio = (new_width - 2) / 10
    x = left + 10 + ratio * (width - 20)
    y = top + height / 2
    Probes.mouse_down(x, y)
    Probes.mouse_up(x, y)
    Process.sleep(200)
    Probes.click_element("icon_menu_view")
    :ok
  end

  # Substring checks of the screen ("X" is visible) pass whether the tab went
  # in or not, so the Tab scenarios read the buffer's lines (QA B-285).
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

  # The scenarios that count columns assume Tab Stops = 4, but others in this
  # file move the slider and ExUnit runs them in any order: set it by the
  # same slider first.
  defp tab_stops_4! do
    change_tab_width(4)
    Process.sleep(200)
  end

  # Where the caret is DRAWN (x of its rect), not the buffer's cursor.
  defp caret_x do
    %{entry: %{screen_bounds: %{left: left}}} = SemanticProbe.dump(:cursor)
    left
  end

  defp wait_for_caret_x(x, deadline) do
    now = caret_x()

    cond do
      now == x ->
        now

      System.monotonic_time(:millisecond) >= deadline ->
        now

      true ->
        Process.sleep(50)
        wait_for_caret_x(x, deadline)
    end
  end

  # A line with a tab mid-way is drawn as ONE text, the tab expanded to
  # spaces: "A   B" says B starts at the stop. (The drawn caret can lag a
  # fast Tab + letter in a spex; the drawn text does not.)
  defp assert_drawn_line(text, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    drawn = ScriptInspector.extract_rendered_text()

    cond do
      text in drawn ->
        :ok

      System.monotonic_time(:millisecond) >= deadline ->
        flunk("#{inspect(text)} is not drawn as a line: #{inspect(Enum.take(drawn, 12))}")

      true ->
        Process.sleep(50)
        assert_drawn_line(text, deadline)
    end
  end

  # A "\t" in the buffer says nothing about the tab STOP it reaches, and
  # "B is visible" passes wherever B is drawn. So: the caret after the tabbed
  # text must be drawn where `cells` plain characters put it.
  defp assert_caret_at_cell(cells) do
    Process.sleep(150)
    tabbed = caret_x()
    replace_buffer_text(String.duplicate("x", cells))
    plain = wait_for_caret_x(tabbed, System.monotonic_time(:millisecond) + 1_500)

    assert plain == tabbed,
           "the caret after the tab is drawn at x #{tabbed}; #{cells} plain " <>
             "characters draw it at x #{plain}, so the tab stopped at the wrong column"
  end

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

    # Tab Stops is a saved setting: hand the next file the default back,
    # whichever scenario here moved the slider last.
    on_exit(fn -> tab_stops_4!() end)
    :ok
  end

  spex "Tab Insertion - Basic",
    description: "Validates that pressing Tab inserts a tab character",
    tags: [:phase_4, :tabs, :input] do
    # =========================================================================
    # 1. TAB AT END OF LINE
    # =========================================================================

    scenario "Tab at end of line inserts tab character" do
      given_ "Quillex has launched with empty buffer", context do
        Process.sleep(300)
        tab_stops_4!()
        replace_buffer_text("")
        {:ok, context}
      end

      when_ "we type 'Test' and press Tab", context do
        Probes.send_text("Test")
        Process.sleep(100)
        Probes.send_keys("tab", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the cursor should move to the next tab stop (column 8 with default tab width 4)" do
        # 'Test' is 4 chars, tab at column 5 should expand to column 8 (next tab stop)
        # When we type more text, it should appear at that position
        Probes.send_text("X")
        Process.sleep(100)
        # The X should appear after the tab space, not immediately after 'Test'
        assert Query.text_visible?("Test"), "Original text should still be visible"
        assert Query.text_visible?("X"), "Character after tab should be visible"
        assert wait_for_lines(["Test\tX"]) == ["Test\tX"]
        :ok
      end
    end

    # =========================================================================
    # 2. TAB AT START OF LINE
    # =========================================================================

    scenario "Tab at start of line creates indentation" do
      given_ "we press Enter to start a new line", context do
        Probes.send_keys("enter", [])
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we press Tab then type 'Indented'", context do
        Probes.send_keys("tab", [])
        Process.sleep(100)
        Probes.send_text("Indented")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "'Indented' should appear with visible indentation" do
        assert Query.text_visible?("Indented"), "Indented text should be visible"
        # The indentation should be visually apparent (not at column 1)
        assert wait_for_lines(["Test\tX", "\tIndented"]) == ["Test\tX", "\tIndented"]
        assert_caret_at_cell(4 + String.length("Indented"))
        :ok
      end
    end

    # =========================================================================
    # 3. TAB MID-WORD
    # =========================================================================

    scenario "Tab mid-word inserts tab at cursor position" do
      given_ "we start fresh with 'HelloWorld'", context do
        tab_stops_4!()
        # Clear and type new text
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("HelloWorld")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we move cursor between 'Hello' and 'World' and press Tab", context do
        # Move left 5 characters to position between Hello and World
        for _ <- 1..5 do
          Probes.send_keys("left", [])
          Process.sleep(30)
        end

        Probes.send_keys("tab", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the tab should split the text with visible space" do
        # HelloWorld should no longer appear as a single word
        refute Query.text_visible?("HelloWorld"),
               "'HelloWorld' should not appear as single word after tab insertion"

        assert wait_for_lines(["Hello\tWorld"]) == ["Hello\tWorld"]
        # "Hello" ends at column 5, so the tab reaches the stop at 9.
        assert_drawn_line("Hello   World")
        :ok
      end
    end
  end

  spex "Tab Width - Rendering",
    description: "Validates that tab width setting affects rendering",
    tags: [:phase_4, :tabs, :settings] do
    # =========================================================================
    # 4. MULTIPLE TABS ALIGNMENT
    # =========================================================================

    scenario "Multiple tabs create aligned columns" do
      given_ "Quillex has launched", context do
        Process.sleep(300)
        tab_stops_4!()
        replace_buffer_text("")
        {:ok, context}
      end

      when_ "we type text with multiple tabs for column alignment", context do
        # Create a simple table-like structure
        Probes.send_text("Name")
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("Age")
        Probes.send_keys("enter", [])
        Process.sleep(50)
        Probes.send_text("Alice")
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("30")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the columns should be aligned" do
        assert Query.text_visible?("Name"), "Header 'Name' should be visible"
        assert Query.text_visible?("Age"), "Header 'Age' should be visible"
        assert Query.text_visible?("Alice"), "Data 'Alice' should be visible"
        assert Query.text_visible?("30"), "Data '30' should be visible"
        assert wait_for_lines(["Name\tAge", "Alice\t30"]) == ["Name\tAge", "Alice\t30"]

        # Each line is drawn as ONE text with its tab expanded: "Age" and "30"
        # both start at column 9 only if the two tabs reach the same stop.
        drawn = ScriptInspector.extract_rendered_text()

        assert "Name    Age" in drawn and "Alice   30" in drawn,
               "the columns are not aligned: #{inspect(Enum.filter(drawn, &(&1 =~ ~r/Name|Alice/)))}"

        :ok
      end
    end

    # =========================================================================
    # 5. CONSECUTIVE TABS
    # =========================================================================

    scenario "Consecutive tabs create increasing indentation" do
      given_ "we start a new line", context do
        tab_stops_4!()
        # Ctrl+A alone left a selection, which Tab INDENTS instead of replacing.
        replace_buffer_text("")
        {:ok, context}
      end

      when_ "we press Tab three times then type text", context do
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("Deeply indented")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "text should be deeply indented" do
        assert Query.text_visible?("Deeply indented"), "Deeply indented text should be visible"
        # Cursor should be at column 12+ (3 tabs * 4 spaces = 12 columns of indentation)
        assert wait_for_lines(["\t\t\tDeeply indented"]) == ["\t\t\tDeeply indented"]
        assert_caret_at_cell(12 + String.length("Deeply indented"))
        :ok
      end
    end
  end

  spex "Tab Cursor Positioning",
    description: "Validates cursor position is correct after tab operations",
    tags: [:phase_4, :tabs, :cursor] do
    # =========================================================================
    # 6. CURSOR AFTER TAB INSERTION
    # =========================================================================

    scenario "Cursor moves to correct position after tab" do
      given_ "we start with 'AB' at column 1", context do
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("AB")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we move between A and B, press Tab, then type 'X'", context do
        # Move cursor between A and B
        Probes.send_keys("left", [])
        Process.sleep(50)
        # Insert tab
        Probes.send_keys("tab", [])
        Process.sleep(50)
        # Type X at cursor position
        Probes.send_text("X")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "X should appear after the tab, before B" do
        # Result should be "A<tab>XB"
        # Visually: "A   XB" (tab expands to column 4, X at 5, B at 6)
        assert Query.text_visible?("A"), "'A' should be visible"
        assert Query.text_visible?("X"), "'X' should be visible"
        assert Query.text_visible?("B"), "'B' should be visible"
        assert wait_for_lines(["A\tXB"]) == ["A\tXB"]
        :ok
      end
    end

    # =========================================================================
    # 7. BACKSPACE AFTER TAB
    # =========================================================================

    scenario "Backspace removes entire tab character" do
      given_ "we have text with a tab", context do
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("Start")
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("End")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we move cursor after tab and press Backspace", context do
        # Move to end of "Start" + tab (before "End")
        Probes.send_keys("left", [])
        Process.sleep(30)
        Probes.send_keys("left", [])
        Process.sleep(30)
        Probes.send_keys("left", [])
        Process.sleep(30)
        # Now cursor is right after the tab
        Probes.send_keys("backspace", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the tab should be removed (single backspace)" do
        # After removing tab, "Start" and "End" should be adjacent
        assert Query.text_visible?("Start"), "'Start' should be visible"
        assert Query.text_visible?("End"), "'End' should be visible"
        # One Backspace takes the whole tab, nothing else.
        assert wait_for_lines(["StartEnd"]) == ["StartEnd"]
        :ok
      end
    end
  end

  spex "Tab Width Changes",
    description: "Validates behavior when tab width setting changes",
    tags: [:phase_4, :tabs, :settings_change] do
    # =========================================================================
    # 8. EXISTING TABS RE-RENDER ON WIDTH CHANGE
    # =========================================================================

    scenario "Tab width change re-renders existing tabs" do
      given_ "we have text with tabs", context do
        tab_stops_4!()
        replace_buffer_text("")
        Probes.send_keys("tab", [])
        Probes.send_text("Indented")
        Process.sleep(100)
        assert wait_for_lines(["\tIndented"]) == ["\tIndented"]
        {:ok, context}
      end

      when_ "Tab Stops is moved from 4 to 2", context do
        change_tab_width(2)
        Process.sleep(200)
        {:ok, context}
      end

      then_ "tabs should render with new width when setting changes" do
        # When tab width changes from 4 to 2:
        # - Tab at column 1 should expand to 2 spaces instead of 4
        # - Text should shift left accordingly
        # - Cursor position should remain logically correct
        assert Query.text_visible?("Indented"), "Text should remain visible after width change"
        assert wait_for_lines(["\tIndented"]) == ["\tIndented"]
        assert_caret_at_cell(2 + String.length("Indented"))
        :ok
      end
    end
  end

  spex "Tab Stop Alignment - Bug Regression",
    description: "Validates tabs go to proper tab stops regardless of column parity",
    tags: [:phase_4, :tabs, :regression, :bug] do
    # =========================================================================
    # BUG: Tab from odd column should go to next tab stop, not just even column
    # =========================================================================

    scenario "Tab from column 1 goes to tab stop (column 5 with tab_width=4)" do
      given_ "Quillex has launched with empty buffer", context do
        Process.sleep(300)
        tab_stops_4!()
        replace_buffer_text("")
        {:ok, context}
      end

      when_ "we type nothing and press Tab immediately", context do
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("X")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "X should appear at column 5 (after 4 spaces of indentation)" do
        # Tab at column 1 with tab_width=4 should go to column 5
        # Visual: "    X" (4 spaces then X)
        assert wait_for_lines(["\tX"]) == ["\tX"]
        assert_caret_at_cell(5)
        :ok
      end
    end

    scenario "Tab from column 2 (odd position) goes to column 5" do
      given_ "we have single character 'A' at column 1", context do
        tab_stops_4!()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("A")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we press Tab after 'A' (cursor at column 2)", context do
        # Cursor is now at column 2 (after A)
        # Tab should advance to column 5 (next tab stop)
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("B")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "B should appear at column 5, not column 2" do
        # Result: "A   B" (A at col 1, tab fills 3 spaces, B at col 5)
        # NOT: "A B" (only 1 space to reach even column 2)
        assert wait_for_lines(["A\tB"]) == ["A\tB"]
        assert_drawn_line("A   B")
        :ok
      end
    end

    scenario "Tab from column 3 (odd position) goes to column 5" do
      given_ "we have 'AB' at columns 1-2", context do
        tab_stops_4!()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("AB")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we press Tab after 'AB' (cursor at column 3)", context do
        # Cursor is now at column 3 (after AB)
        # Tab should advance to column 5 (next tab stop = 4 - (3-1)%4 = 4-2 = 2 spaces)
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("C")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "C should appear at column 5" do
        # Result: "AB  C" (AB at cols 1-2, tab fills 2 spaces, C at col 5)
        assert wait_for_lines(["AB\tC"]) == ["AB\tC"]
        assert_drawn_line("AB  C")
        :ok
      end
    end

    scenario "Tab from column 4 (even position) goes to column 5" do
      given_ "we have 'ABC' at columns 1-3", context do
        tab_stops_4!()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("ABC")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we press Tab after 'ABC' (cursor at column 4)", context do
        # Cursor is now at column 4 (after ABC)
        # Tab should advance to column 5 (next tab stop = 4 - (4-1)%4 = 4-3 = 1 space)
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("D")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "D should appear at column 5" do
        # Result: "ABC D" (ABC at cols 1-3, tab fills 1 space, D at col 5)
        assert wait_for_lines(["ABC\tD"]) == ["ABC\tD"]
        assert_drawn_line("ABC D")
        :ok
      end
    end

    scenario "Tab from column 5 goes to column 9 (next tab stop)" do
      given_ "we have 'ABCD' at columns 1-4", context do
        tab_stops_4!()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("ABCD")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we press Tab after 'ABCD' (cursor at column 5)", context do
        # Cursor is now at column 5 (after ABCD)
        # Tab should advance to column 9 (next tab stop = 4 spaces)
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("E")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "E should appear at column 9" do
        # Result: "ABCD    E" (ABCD at cols 1-4, tab fills 4 spaces, E at col 9)
        assert wait_for_lines(["ABCD\tE"]) == ["ABCD\tE"]
        assert_drawn_line("ABCD    E")
        :ok
      end
    end
  end

  spex "Dynamic Tab Width Changes",
    description:
      "Validates cursor position stays relative to surrounding text when tab width changes",
    tags: [:phase_4, :tabs, :dynamic, :regression, :bug] do
    # =========================================================================
    # BUG: When tab width changes, cursor should stay between same characters
    # =========================================================================

    scenario "Cursor stays between same characters after tab width change" do
      given_ "we have 'A<tab>B' with cursor between tab and B", context do
        tab_stops_4!()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("A")
        Probes.send_keys("tab", [])
        Process.sleep(50)
        Probes.send_text("B")
        Process.sleep(50)
        # Move cursor left to be between tab and B
        Probes.send_keys("left", [])
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we change tab width from 4 to 2", context do
        assert_drawn_line("A   B")
        change_tab_width(2)
        # The tab now reaches the stop at 2: one cell.
        assert_drawn_line("A B")
        {:ok, context}
      end

      then_ "cursor should still be between tab and B (typing X gives A<tab>XB)" do
        Probes.send_text("X")
        Process.sleep(100)
        # X should appear between tab and B, not on a different line
        assert wait_for_lines(["A\tXB"]) == ["A\tXB"]
        :ok
      end
    end

    scenario "Cursor stays at correct line after tab width shrink" do
      given_ "we have text with multiple tabs on one line", context do
        tab_stops_4!()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("Col1")
        Probes.send_keys("tab", [])
        Probes.send_text("Col2")
        Probes.send_keys("tab", [])
        Probes.send_text("Col3")
        Process.sleep(100)
        # Cursor is at end of "Col3"
        {:ok, context}
      end

      when_ "we change tab width from 4 to 8 (wider tabs)", context do
        change_tab_width(8)
        Process.sleep(200)
        {:ok, context}
      end

      then_ "text should still be on one line and cursor should be at end" do
        # Type to verify cursor position
        Probes.send_text("!")
        Process.sleep(100)

        assert wait_for_lines(["Col1\tCol2\tCol3!"]) == ["Col1\tCol2\tCol3!"],
               "Col3! should end the one line (cursor was at end)"

        :ok
      end
    end

    scenario "Tab width change with cursor mid-line preserves relative position" do
      given_ "we have 'Start<tab>Middle<tab>End' with cursor in 'Middle'", context do
        tab_stops_4!()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("Start")
        Probes.send_keys("tab", [])
        Probes.send_text("Middle")
        Probes.send_keys("tab", [])
        Probes.send_text("End")
        Process.sleep(50)
        # Move cursor to be inside "Middle" - move left 7 times (End + tab + 3 chars)
        for _ <- 1..7 do
          Probes.send_keys("left", [])
          Process.sleep(20)
        end

        Process.sleep(100)
        {:ok, context}
      end

      when_ "we change tab width from 4 to 3", context do
        assert_drawn_line("Start   Middle  End")
        change_tab_width(3)
        # Stops at 6 and 15 instead of 8 and 16.
        assert_drawn_line("Start Middle   End")
        {:ok, context}
      end

      then_ "cursor should still be inside 'Middle', typing X gives 'MidXdle'" do
        Probes.send_text("X")
        Process.sleep(100)
        # Cursor was inside "Middle", X should be inserted there
        assert Query.text_visible?("Start"), "Start should be visible"
        assert Query.text_visible?("End"), "End should be visible"
        # Left ×7 from the end crosses "End", the tab and "dle".
        assert wait_for_lines(["Start\tMidXdle\tEnd"]) == ["Start\tMidXdle\tEnd"],
               "X should be inserted in Middle, where the cursor was"

        :ok
      end
    end

    scenario "Tab width change doesn't move cursor to different line" do
      given_ "we have multiple lines with tabs", context do
        tab_stops_4!()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        # Line 1: indented text
        Probes.send_keys("tab", [])
        Probes.send_text("Line1")
        Probes.send_keys("enter", [])
        # Line 2: double indented
        Probes.send_keys("tab", [])
        Probes.send_keys("tab", [])
        Probes.send_text("Line2")
        Process.sleep(100)
        # Cursor is at end of Line2
        {:ok, context}
      end

      when_ "we change tab width from 4 to 2 and back to 4", context do
        change_tab_width(2)
        Process.sleep(150)
        change_tab_width(4)
        Process.sleep(150)
        {:ok, context}
      end

      then_ "cursor should still be at end of Line2" do
        Probes.send_text("!")
        Process.sleep(100)
        # ! should appear after Line2, not on Line1 or a new line
        assert Query.text_visible?("Line2!"), "Line2! should be visible (cursor stayed on line 2)"

        # Enter may auto-indent line 2, so only its END is pinned.
        {:ok, %{lines: lines}} = Quillex.Buffer.fetch(Quillex.Buffer.active())
        assert length(lines) == 2, "the buffer should hold two lines: #{inspect(lines)}"
        [first, second] = lines
        assert first == "\tLine1"
        assert String.ends_with?(second, "\tLine2!"), "line 2: #{inspect(second)}"
        :ok
      end
    end
  end
end
