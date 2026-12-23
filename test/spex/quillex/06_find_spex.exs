defmodule Quillex.FindSpex do
  @moduledoc """
  Phase 6: Find Functionality

  Validates find/search behavior:
  - Ctrl+F opens the search bar
  - Typing in search bar finds matches
  - Enter navigates to next match
  - Shift+Enter navigates to previous match
  - Escape closes the search bar
  - Match count is displayed correctly

  This phase tests the find functionality within the full Quillex application context.
  """
  use SexySpex

  alias ScenicMcp.Query
  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.ScriptInspector

  defp pane_pid do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, child} = Scenic.Scene.child(root, :buffer_pane)
    if is_list(child), do: List.first(child), else: child
  end

  # "Closed" is checked on two sides (QA B-287): the bar stops drawing (its
  # "Aa" Match Case toggle is drawn by nothing else), and a letter typed next
  # lands in the BUFFER. Typing alone proved nothing: with the bar still open
  # the letter goes into its query, which is drawn text too.
  defp wait_for_bar_gone(deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    cond do
      not Query.text_visible?("Aa") -> :gone
      System.monotonic_time(:millisecond) >= deadline -> :still_drawn
      true -> wait_again(fn -> wait_for_bar_gone(deadline) end)
    end
  end

  defp wait_for_bar_drawn(deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    cond do
      Query.text_visible?("Aa") -> :drawn
      System.monotonic_time(:millisecond) >= deadline -> :not_drawn
      true -> wait_again(fn -> wait_for_bar_drawn(deadline) end)
    end
  end

  defp active_lines do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot.lines
  end

  defp wait_for_lines(lines, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    current = active_lines()

    cond do
      current == lines -> current
      System.monotonic_time(:millisecond) >= deadline -> current
      true -> wait_again(fn -> wait_for_lines(lines, deadline) end)
    end
  end

  defp letter_count(letter) do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot.lines |> Enum.join("\n") |> String.graphemes() |> Enum.count(&(&1 == letter))
  end

  defp wait_for_letter_count(letter, n, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    count = letter_count(letter)

    cond do
      count == n -> count
      System.monotonic_time(:millisecond) >= deadline -> count
      true -> wait_again(fn -> wait_for_letter_count(letter, n, deadline) end)
    end
  end

  defp wait_again(retry) do
    Process.sleep(50)
    retry.()
  end

  # The bar draws its match count as one text primitive, "current/total".
  # Read it whole (QA B-284): `Query.text_visible?` is a substring test over
  # ALL drawn text, so "3" passed on the gutter's line 3 and "1" on "Ln 1",
  # whatever the bar said.
  defp match_count do
    Enum.find_value(ScriptInspector.extract_rendered_text(), fn text ->
      case Regex.run(~r/^(\d+)\/(\d+)$/, text) do
        [_, current, total] -> {String.to_integer(current), String.to_integer(total)}
        nil -> nil
      end
    end)
  end

  defp wait_for_match_count(ok?, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    count = match_count()

    cond do
      count != nil and ok?.(count) -> count
      System.monotonic_time(:millisecond) >= deadline -> count
      true -> wait_again(fn -> wait_for_match_count(ok?, deadline) end)
    end
  end

  defp total_of(total), do: &match?({_, ^total}, &1)

  defp assert_closed_and_typing_reaches_buffer(letter) do
    assert wait_for_bar_gone() == :gone, "the find bar is still drawn (\"Aa\")"
    before = letter_count(letter)
    Probes.send_text(letter)

    assert wait_for_letter_count(letter, before + 1) == before + 1,
           "#{inspect(letter)} did not reach the buffer: the bar may still hold the keyboard"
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
    :ok
  end

  spex "Find opens as an overlay without rebuilding the editor",
    description: "Protects the low-latency popup architecture",
    tags: [:phase_6, :find, :performance, :regression] do
    scenario "Ctrl+F preserves the live TextField process" do
      given_ "the editor pane is active", context do
        Probes.send_keys("escape", [])
        Process.sleep(100)
        {:ok, Map.put(context, :pane_pid, pane_pid())}
      end

      when_ "find is opened", context do
        Probes.send_keys("f", [:ctrl])
        Process.sleep(250)
        {:ok, context}
      end

      then_ "the same pane process remains alive and the popup is visible", context do
        assert pane_pid() == context.pane_pid
        assert Process.alive?(context.pane_pid)
        assert :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state.show_search_bar
        {:ok, context}
      end
    end
  end

  spex "Open Search Bar - Ctrl+F",
    description: "Validates that Ctrl+F opens the search bar",
    tags: [:phase_6, :find, :keyboard] do
    # =========================================================================
    # 1. OPEN SEARCH BAR
    # =========================================================================

    scenario "Ctrl+F opens the search bar" do
      given_ "Quillex has launched with some text", context do
        Process.sleep(300)
        # Close a bar an earlier test left open (QA B-365): a document click
        # only moves focus, and with the bar still drawn the then_ passed
        # whatever Ctrl+F did. Ctrl+F first puts the keyboard in the bar
        # (opening it if it was closed), so the Escape always closes it.
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(100)
        # Click in editor area to ensure focus
        Probes.click(400, 200)
        Process.sleep(100)
        # Clear any existing text
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        # Type some test content
        Probes.send_text("Hello World")
        Process.sleep(50)
        Probes.send_keys("enter", [])
        Process.sleep(50)
        Probes.send_text("Hello Again")
        Process.sleep(50)
        Probes.send_keys("enter", [])
        Process.sleep(50)
        Probes.send_text("Goodbye World")
        Process.sleep(100)
        assert wait_for_bar_gone() == :gone, "setup: the find bar was still drawn before Ctrl+F"
        {:ok, context}
      end

      when_ "we press Ctrl+F", context do
        Probes.send_keys("f", [:ctrl])
        # Increased wait time for search bar to render
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the search bar should be visible" do
        # Take screenshot to see what's actually visible
        path = Probes.take_screenshot("01_search_bar_open")
        IO.puts("📸 Screenshot saved to: #{path}")

        # The search bar renders: < prev, match count (0/0), > next
        # Also check for "Search..." placeholder
        # The navigation arrows are drawn glyphs now rather than "<" and ">"
        # text, so the bar is recognised by the things it still says in words:
        # its match count and its placeholder.
        visible_check =
          Query.text_visible?("Aa") or
            Query.text_visible?("0/0") or
            Query.text_visible?("Find")

        assert visible_check,
               "Search bar should be visible (nav buttons, match count, or placeholder)"

        :ok
      end
    end
  end

  spex "Search Bar Text Entry",
    description: "Validates typing in the search bar",
    tags: [:phase_6, :find, :input] do
    # =========================================================================
    # 2. TYPE IN SEARCH BAR
    # =========================================================================

    scenario "Can type search query in search bar" do
      given_ "search bar is open with test content", context do
        Process.sleep(300)
        # Close any bar left open first (QA B-365): one holding "apple" from
        # the match-count scenario passed the then_ with no Ctrl+F here.
        # Ctrl+F puts the keyboard in the bar, so the Escape always closes it.
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(100)
        assert wait_for_bar_gone() == :gone, "setup: a find bar left open did not close"
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        # Text with 3 occurrences of "apple", cursor at end
        Probes.send_text("apple banana apple cherry apple")
        Process.sleep(100)
        # Open search bar - will pre-fill with "apple" from word under cursor
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        {:ok, context}
      end

      when_ "we type 'apple' in the search bar", context do
        # Search bar already has "apple" pre-filled, so we just verify it's there
        # No need to type - the pre-fill already set it
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the search query should be visible" do
        # The pre-filled text should be visible in the search bar. Read the
        # query whole and the bar's own count (QA B-365): "apple" is in the
        # buffer line too, so a substring test passed with no query at all.
        assert "apple" in ScriptInspector.extract_rendered_text(),
               "'apple' should be visible in search bar"

        assert match?({_, 3}, wait_for_match_count(total_of(3))),
               "the bar should count the 3 apples, got #{inspect(match_count())}"

        :ok
      end
    end

    # =========================================================================
    # 3. MATCH COUNT DISPLAY
    # =========================================================================

    scenario "Match count is displayed" do
      given_ "we have searched for 'apple' which appears 3 times", context do
        # Set up fresh - don't rely on previous scenario
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(100)
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        # Text with 3 occurrences of "apple"
        Probes.send_text("apple banana apple cherry apple")
        Process.sleep(100)
        # Open search bar - will pre-fill with "apple"
        Probes.send_keys("f", [:ctrl])
        # Wait for search to complete
        Process.sleep(400)
        {:ok, context}
      end

      when_ "we look at the search bar", context do
        Process.sleep(200)
        {:ok, context}
      end

      then_ "match count should show '1/3' or similar" do
        # Format is "1/3" for first of three matches
        count = wait_for_match_count(total_of(3))
        assert match?({_, 3}, count), "the bar should count 3 matches, it shows #{inspect(count)}"

        :ok
      end
    end
  end

  spex "Navigate Matches - Enter",
    description: "Validates Enter navigates to next match",
    tags: [:phase_6, :find, :navigation] do
    # =========================================================================
    # 4. NEXT MATCH WITH ENTER
    # =========================================================================

    scenario "Enter moves to next match" do
      given_ "we have found matches for 'apple'", context do
        Process.sleep(300)
        # Set up fresh content
        Probes.send_keys("escape", [])
        Process.sleep(100)
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text("first apple here")
        Process.sleep(50)
        Probes.send_keys("enter", [])
        Process.sleep(50)
        Probes.send_text("second apple here")
        Process.sleep(50)
        Probes.send_keys("enter", [])
        Process.sleep(50)
        Probes.send_text("third apple here")
        Process.sleep(100)
        # Open search and type query
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        Probes.send_text("apple")
        Process.sleep(200)
        {:ok, context}
      end

      when_ "we press Enter twice", context do
        before = wait_for_match_count(total_of(3))

        assert match?({_, 3}, before),
               "the bar should count 3 matches, it shows #{inspect(before)}"

        Probes.send_keys("enter", [])
        Process.sleep(100)
        Probes.send_keys("enter", [])
        Process.sleep(100)
        {:ok, Map.put(context, :count_before, before)}
      end

      then_ "match counter should update", context do
        # Two steps forward from match n, wrapping after the last.
        {current, 3} = context.count_before
        expected = {rem(current + 1, 3) + 1, 3}
        count = wait_for_match_count(&(&1 == expected))

        assert count == expected,
               "from #{current}/3, Enter twice should show #{inspect(expected)}, it shows #{inspect(count)}"

        {:ok, context}
      end
    end
  end

  spex "Navigate Matches - Shift+Enter",
    description: "Validates Shift+Enter navigates to previous match",
    tags: [:phase_6, :find, :navigation] do
    # =========================================================================
    # 5. PREVIOUS MATCH WITH SHIFT+ENTER
    # =========================================================================

    scenario "Shift+Enter moves to previous match" do
      given_ "we have found matches for 'apple'", context do
        Process.sleep(300)
        # Set up fresh content with 3 "apple" occurrences
        Probes.send_keys("escape", [])
        Process.sleep(100)
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text("apple one")
        Process.sleep(50)
        Probes.send_keys("enter", [])
        Process.sleep(50)
        Probes.send_text("apple two")
        Process.sleep(50)
        Probes.send_keys("enter", [])
        Process.sleep(50)
        Probes.send_text("apple three")
        Process.sleep(100)
        # Open search and type "apple"
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        Probes.send_text("apple")
        Process.sleep(300)
        {:ok, context}
      end

      when_ "we press Shift+Enter", context do
        before = wait_for_match_count(total_of(3))

        assert match?({_, 3}, before),
               "the bar should count 3 matches, it shows #{inspect(before)}"

        Probes.send_keys("enter", [:shift])
        Process.sleep(200)
        {:ok, Map.put(context, :count_before, before)}
      end

      then_ "we should move to previous match", context do
        # One step back from match n, wrapping before the first (one back
        # is two forward, mod 3).
        {current, 3} = context.count_before
        expected = {rem(current + 1, 3) + 1, 3}
        count = wait_for_match_count(&(&1 == expected))

        assert count == expected,
               "from #{current}/3, Shift+Enter should show #{inspect(expected)}, it shows #{inspect(count)}"

        {:ok, context}
      end
    end
  end

  spex "Close Search Bar - Escape",
    description: "Validates Escape closes the search bar",
    tags: [:phase_6, :find, :close] do
    # =========================================================================
    # 6. CLOSE WITH ESCAPE
    # =========================================================================

    scenario "Escape closes the search bar" do
      given_ "search bar is open", context do
        Process.sleep(300)
        # Make sure search bar is open
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        # Checked (QA B-365): run first, or after a test that closed it, the
        # bar was never open, and the then_ passed with Escape doing nothing.
        assert wait_for_bar_drawn() == :drawn, "setup: Ctrl+F did not draw the find bar"
        {:ok, context}
      end

      when_ "we press Escape", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        {:ok, context}
      end

      then_ "the search bar should be closed" do
        # The close button X should no longer be visible in search bar context
        # (Note: X might still be visible if it's part of regular content)
        # We verify the search bar is closed by checking we can type normally
        assert_closed_and_typing_reaches_buffer("Z")
        :ok
      end
    end

    # =========================================================================
    # 7. CLOSE WITH BUTTON CLICK
    # =========================================================================

    scenario "Click X closes the search bar" do
      given_ "search bar is open", context do
        # Clean up and re-open
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text("Test content")
        Process.sleep(100)
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        {:ok, context}
      end

      when_ "we click the close button", context do
        # Ask the bar where its close button is rather than guessing at a
        # coordinate. It used to be on the left; it is on the right now, and a
        # guess of {16, 50} lands on the disclosure caret instead — which
        # opens the replace row, the opposite of closing.
        root = :sys.get_state(Process.whereis(Quillex.RootScene))
        {:ok, child} = Scenic.Scene.child(root, :search_bar)
        bar = :sys.get_state(if(is_list(child), do: List.first(child), else: child)).assigns.state

        w = Enum.find(ScenicWidgets.SearchBar.State.widgets(bar), &(&1.id == :close))
        {fx, fy} = bar.frame.pin.point

        Probes.click(trunc(fx + w.x + w.w / 2), trunc(fy + w.y + w.h / 2))
        Process.sleep(300)
        {:ok, context}
      end

      then_ "the search bar should be closed" do
        # Verify by typing - should go to main editor
        assert_closed_and_typing_reaches_buffer("Q")
        :ok
      end
    end
  end

  spex "Search Bar Backspace",
    description: "Validates backspace works in search bar",
    tags: [:phase_6, :find, :input] do
    # =========================================================================
    # 8. BACKSPACE IN SEARCH BAR
    # =========================================================================

    scenario "Backspace deletes characters in search query" do
      given_ "search bar is open with query 'test'", context do
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(100)
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text("testing the test")
        Process.sleep(100)
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        Probes.send_text("test")
        Process.sleep(200)
        {:ok, context}
      end

      when_ "we press Backspace twice", context do
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the query should be 'te'" do
        # This step used to be a bare sleep (QA B-282). The query field is
        # its own drawn text, so "te" must be drawn whole; the count alone
        # can't tell "te" from "test" (each matches "testing" and "test").
        count = wait_for_match_count(total_of(2))
        assert match?({_, 2}, count), "the bar should count 2 matches, it shows #{inspect(count)}"

        shown = ScriptInspector.extract_rendered_text()
        assert "te" in shown, "the query should read \"te\"; drawn: #{inspect(shown)}"
        :ok
      end
    end
  end

  spex "Re-open Search Bar",
    description: "Validates Ctrl+F reopens search bar after closing",
    tags: [:phase_6, :find, :reopen] do
    # =========================================================================
    # 9. REOPEN SEARCH BAR
    # =========================================================================

    scenario "Ctrl+F reopens after Escape" do
      given_ "search bar was closed", context do
        Process.sleep(300)
        # Ensure closed
        Probes.send_keys("escape", [])
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we press Ctrl+F again", context do
        Probes.send_keys("f", [:ctrl])
        # Increased wait time
        Process.sleep(500)
        {:ok, context}
      end

      then_ "search bar should reopen" do
        # The scene's own flag first: it is the truth, and it says whether the
        # bar reopened even when what it happens to be DRAWING depends on what
        # the previous scenario left in the query.
        assert :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state.show_search_bar,
               "Ctrl+F should reopen the search bar"

        # And then that it is actually drawn. "Aa" is the Match Case toggle,
        # which is on screen whenever the bar is, however the query field and
        # the match count happen to read.
        visible_check =
          Query.text_visible?("Aa") or
            Query.text_visible?("0/0") or
            Query.text_visible?("Find")

        assert visible_check,
               "Search bar should be visible (nav buttons, match count, or placeholder)"

        :ok
      end
    end
  end

  spex "Find No Matches",
    description: "Validates behavior when no matches found",
    tags: [:phase_6, :find, :no_match] do
    # =========================================================================
    # 10. NO MATCHES FOUND
    # =========================================================================

    scenario "Search for non-existent text shows 0 matches" do
      given_ "we have some text", context do
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(100)
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text("Hello World")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we search for 'xyz123'", context do
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        Probes.send_text("xyz123")
        # More time for search to complete and update
        Process.sleep(500)
        {:ok, context}
      end

      then_ "match count should show 0" do
        # Should show 0/0 for no matches
        # The pre-fill means query is "Worldxyz123", not just "xyz123"
        visible = Query.text_visible?("0/0")
        assert visible, "Should show 0/0 matches (search bar may show '0/0')"
        :ok
      end
    end
  end

  spex "Find Case Sensitivity",
    description: "Validates that a plain find ignores case (Match Case is spex 51)",
    tags: [:phase_6, :find, :case] do
    # =========================================================================
    # 11. CASE-INSENSITIVE BY DEFAULT
    # =========================================================================

    # This claimed "case-sensitive" and passed on any drawn "1" (QA B-284),
    # while the bar showed 1/3: Match Case starts OFF, as in Sublime. The
    # toggle itself is driven by mouse in 51_find_options_spex.exs.
    scenario "Search ignores case until Match Case is on" do
      given_ "we have 'Hello' and 'hello' in text", context do
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(100)
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text("Hello hello HELLO")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we search for 'hello' (lowercase)", context do
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        Probes.send_text("hello")
        Process.sleep(200)
        {:ok, context}
      end

      then_ "Hello, hello and HELLO should all match" do
        count = wait_for_match_count(total_of(3))

        assert match?({_, 3}, count),
               "a plain find should match all three cases, the bar shows #{inspect(count)}"

        :ok
      end
    end
  end

  spex "Search Bar Focus",
    description: "Validates search bar receives keyboard focus",
    tags: [:phase_6, :find, :focus] do
    # =========================================================================
    # 12. SEARCH BAR HAS FOCUS
    # =========================================================================

    scenario "Search bar receives focus when opened" do
      given_ "we have text in the editor", context do
        Process.sleep(300)
        Probes.send_keys("escape", [])
        Process.sleep(100)
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text("Original text")
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we open search bar and type 'search'", context do
        Probes.send_keys("f", [:ctrl])
        Process.sleep(300)
        Probes.send_text("search")
        Process.sleep(100)
        {:ok, context}
      end

      then_ "'search' should be in search bar, not in editor" do
        # Close search and check editor content
        Probes.send_keys("escape", [])
        Process.sleep(100)
        # Editor should still have "Original text", not "searchOriginal text".
        # Exact lines (QA B-365): a leaked "search" lands at the END, as
        # "Original textsearch", which both substring checks let through.
        lines = wait_for_lines(["Original text"])

        assert lines == ["Original text"],
               "Typed text should not have gone to editor: #{inspect(lines)}"

        :ok
      end
    end
  end
end
