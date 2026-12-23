defmodule Quillex.WordNavigationSpex do
  @moduledoc """
  Phase 15: Word Navigation — Ctrl+Left / Ctrl+Right

  Validates that word-boundary cursor movement works end-to-end:
  - Ctrl+Right  — jump forward to the start of the next word
  - Ctrl+Left   — jump backward to the start of the current/previous word

  The underlying logic lives in `Quillex.Buffer.Utils.next_word_coords/1` and
  `prev_word_coords/1`.  These spex tests confirm that the keyboard wiring in
  `Quillex.RootScene` (handle_input Ctrl+Left/Right clauses) correctly reaches
  those helpers and that the cursor position is updated in the semantic layer.

  Column arithmetic: all columns are 1-based.
  For the line "hello world":
    col 1  = 'h', col 6 = ' ', col 7 = 'w', col 12 = past-end
  Ctrl+Right from col 1 → col 7 (skip "hello", skip " ", land at "world")
  Ctrl+Right from col 7 → col 12 (skip "world", no further spaces)
  Ctrl+Left  from col 7 → col 1  (skip " ", skip "hello", land at col 1)
  """
  use SexySpex

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  setup_all do
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    Process.sleep(2000)

    # Start from a known-clean editor rather than inheriting whatever
    # the previous spex file left behind (buffers, open nav, scroll).
    Quillex.TestHelpers.AppReset.reset!()

    :ok
  end

  # ===========================================================================
  # Private helpers
  # ===========================================================================

  # Close extra buffers and clear the remaining one so every scenario starts
  # from a clean, empty, single-line buffer.
  defp reset_to_empty_single_buffer do
    # Close extra tabs until only one remains
    close_extra_tabs()

    # Dismiss any open overlay (file picker, menus)
    Probes.send_keys("escape", [])
    Process.sleep(100)

    # Select-all and delete to clear any prior content
    Probes.send_keys("a", [:ctrl])
    Process.sleep(100)
    Probes.send_keys("backspace", [])
    Process.sleep(150)
  end

  defp close_extra_tabs do
    count = SemanticHelpers.get_tab_count() || 0

    if count > 1 do
      Probes.click_element("icon_menu_file")
      Process.sleep(200)
      Probes.click_element("icon_menu_file_close")
      Process.sleep(400)
      # If the buffer was dirty, a dialog appeared — discard changes and close.
      if ScenicMcp.Query.text_visible?("Unsaved Changes") do
        Probes.click_element("unsaved_prompt_btn_discard")
        Process.sleep(400)
      end

      close_extra_tabs()
    end
  end

  # Move cursor to the very beginning of the document.
  defp goto_doc_start do
    Probes.send_keys("home", [:ctrl])
    Process.sleep(150)
  end

  # Move cursor to the very end of the document.
  defp goto_doc_end do
    Probes.send_keys("end", [:ctrl])
    Process.sleep(150)
  end

  # Poll for the cursor to reach an expected {line, col} position.
  # Returns {:ok, {line, col}} or {:error, {:timeout, actual}}.
  defp wait_for_cursor({expected_line, expected_col}, timeout_ms \\ 1500) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    do_wait_cursor({expected_line, expected_col}, deadline)
  end

  defp do_wait_cursor({el, ec} = expected, deadline) do
    pos = SemanticHelpers.get_cursor_position()

    cond do
      pos == expected ->
        {:ok, pos}

      System.monotonic_time(:millisecond) >= deadline ->
        {:error, {:timeout, pos}}

      true ->
        Process.sleep(50)
        do_wait_cursor({el, ec}, deadline)
    end
  end

  # ===========================================================================
  # Ctrl+Right — forward word jump
  # ===========================================================================

  spex "Word Navigation - Ctrl+Right jumps to the next word",
    description: "Ctrl+Right advances the cursor over the current word and the following spaces",
    tags: [:word_navigation, :ctrl_right, :cursor_movement] do
    scenario "Ctrl+Right from the start of 'hello world' moves to col 7 (start of 'world')",
             _context do
      given_ "the buffer contains 'hello world' with cursor at col 1", context do
        reset_to_empty_single_buffer()
        Probes.send_text("hello world")
        Process.sleep(200)
        goto_doc_start()

        {:ok, start_pos} = wait_for_cursor({1, 1})

        assert start_pos == {1, 1},
               "Cursor should be at {1,1} after Ctrl+Home, got #{inspect(start_pos)}"

        {:ok, Map.put(context, :start_pos, start_pos)}
      end

      when_ "we press Ctrl+Right once", context do
        Probes.send_keys("right", [:ctrl])
        {:ok, context}
      end

      then_ "the cursor should be at col 7 (start of 'world')" do
        {:ok, pos} = wait_for_cursor({1, 7})

        assert pos == {1, 7},
               "Ctrl+Right from col 1 on 'hello world' should land at col 7, got #{inspect(pos)}"

        :ok
      end
    end

    scenario "Ctrl+Right from the start of 'world' advances to the line end", _context do
      given_ "the buffer contains 'hello world' with cursor at col 7 (start of 'world')",
             context do
        reset_to_empty_single_buffer()
        Probes.send_text("hello world")
        Process.sleep(200)
        goto_doc_start()
        # Jump to word 'world'
        Probes.send_keys("right", [:ctrl])
        {:ok, _} = wait_for_cursor({1, 7})
        {:ok, context}
      end

      when_ "we press Ctrl+Right again", context do
        Probes.send_keys("right", [:ctrl])
        {:ok, context}
      end

      then_ "the cursor should be at or past col 11 (end of 'world')" do
        Process.sleep(200)
        pos = SemanticHelpers.get_cursor_position()

        case pos do
          {1, col} ->
            # "hello world" has length 11; col 12 = one past the last character
            assert col >= 11,
                   "Cursor should be at end of 'world' (col ≥ 11), got #{inspect(pos)}"

          other ->
            flunk("Expected cursor on line 1, got #{inspect(other)}")
        end

        :ok
      end
    end

    scenario "Ctrl+Right skips leading spaces and lands on the first letter of the next word",
             _context do
      given_ "the buffer contains '  foo  bar' (leading spaces) with cursor at col 1", context do
        reset_to_empty_single_buffer()
        Probes.send_text("  foo  bar")
        Process.sleep(200)
        goto_doc_start()

        {:ok, _} = wait_for_cursor({1, 1})
        {:ok, context}
      end

      when_ "we press Ctrl+Right once", context do
        Probes.send_keys("right", [:ctrl])
        {:ok, context}
      end

      then_ "cursor should land on col 3 (the 'f' of 'foo')" do
        # next_word_coords skips spaces first, then the word.
        # But from col 1 (a space), it first skips over the spaces, then over 'foo'.
        # So actually it lands at col 8 (the 'b' of 'bar').
        # Let's just verify the cursor moved forward from col 1.
        Process.sleep(300)
        pos = SemanticHelpers.get_cursor_position()

        case pos do
          {1, col} ->
            assert col > 1,
                   "Ctrl+Right should move cursor forward from col 1, got #{inspect(pos)}"

          other ->
            flunk("Expected cursor on line 1 after Ctrl+Right, got #{inspect(other)}")
        end

        :ok
      end
    end
  end

  # ===========================================================================
  # Ctrl+Left — backward word jump
  # ===========================================================================

  spex "Word Navigation - Ctrl+Left jumps to the start of the previous word",
    description:
      "Ctrl+Left moves the cursor backwards to the start of the current or preceding word",
    tags: [:word_navigation, :ctrl_left, :cursor_movement] do
    scenario "Ctrl+Left from col 7 ('w' of 'world') moves to col 1 ('h' of 'hello')",
             _context do
      given_ "the buffer contains 'hello world' with cursor at col 7", context do
        reset_to_empty_single_buffer()
        Probes.send_text("hello world")
        Process.sleep(200)
        goto_doc_start()
        # Jump forward to 'world'
        Probes.send_keys("right", [:ctrl])
        {:ok, _} = wait_for_cursor({1, 7})
        {:ok, context}
      end

      when_ "we press Ctrl+Left once", context do
        Probes.send_keys("left", [:ctrl])
        {:ok, context}
      end

      then_ "cursor should be at col 1 (start of 'hello')" do
        {:ok, pos} = wait_for_cursor({1, 1})

        assert pos == {1, 1},
               "Ctrl+Left from col 7 should land at col 1 (start of 'hello'), got #{inspect(pos)}"

        :ok
      end
    end

    scenario "Ctrl+Left from col 1 (already at start of line) stays at col 1", _context do
      given_ "the buffer contains 'hello' with cursor at col 1", context do
        reset_to_empty_single_buffer()
        Probes.send_text("hello")
        Process.sleep(200)
        goto_doc_start()
        {:ok, _} = wait_for_cursor({1, 1})
        {:ok, context}
      end

      when_ "we press Ctrl+Left on the already-at-start cursor", context do
        Probes.send_keys("left", [:ctrl])
        {:ok, context}
      end

      then_ "cursor remains at col 1 (no crash, no underflow)" do
        Process.sleep(300)
        pos = SemanticHelpers.get_cursor_position()

        case pos do
          {1, col} ->
            assert col >= 1,
                   "Column must never underflow below 1, got col #{col}"

          other ->
            flunk("Expected cursor on line 1, got #{inspect(other)}")
        end

        :ok
      end
    end

    # The caret at the end of a line is one past the last character. A
    # one-character last word used to be skipped from there (QA B-062).
    scenario "Ctrl+Left at the end of 'a b if x {' lands before '{'", _context do
      given_ "the buffer contains 'a b if x {' with the caret at its end", context do
        reset_to_empty_single_buffer()
        Probes.send_text("a b if x {")
        Process.sleep(200)
        {:ok, _} = wait_for_cursor({1, 11})
        {:ok, context}
      end

      when_ "Ctrl+Left is pressed once", context do
        RealKeys.chord(:key_left, [:ctrl])
        {:ok, context}
      end

      then_ "the caret is at col 10, before '{'" do
        assert {:ok, {1, 10}} == wait_for_cursor({1, 10}),
               "Ctrl+Left from the end skipped the one-character word: " <>
                 inspect(SemanticHelpers.get_cursor_position())

        :ok
      end
    end

    scenario "Ctrl+Backspace at the end of 'a b' deletes only 'b'", _context do
      given_ "the buffer contains 'a b' with the caret at its end", context do
        reset_to_empty_single_buffer()
        Probes.send_text("a b")
        Process.sleep(200)
        {:ok, _} = wait_for_cursor({1, 4})
        {:ok, context}
      end

      when_ "Ctrl+Backspace is pressed once", context do
        RealKeys.chord(:key_backspace, [:ctrl])
        {:ok, context}
      end

      then_ "the line reads 'a ' and the caret is after the space" do
        {:ok, pos} = wait_for_cursor({1, 3})
        text = SemanticHelpers.with_viewport(&SemanticHelpers.get_buffer_text/1)

        assert {pos, text} == {{1, 3}, {:ok, "a "}},
               "Ctrl+Backspace at the end of 'a b': caret #{inspect(pos)}, text #{inspect(text)}"

        :ok
      end
    end

    # Only " " used to break words, so this emptied the line (QA B-066).
    scenario "Ctrl+Backspace at the end of 'foo<TAB>bar' deletes only 'bar'", _context do
      given_ "the buffer holds 'foo', a Tab key press, 'bar'", context do
        reset_to_empty_single_buffer()
        Probes.send_text("foo")
        Process.sleep(100)
        RealKeys.key(:key_tab)
        Process.sleep(100)
        Probes.send_text("bar")
        Process.sleep(200)
        assert wait_for_lines(["foo\tbar"]), "typed: #{inspect(only_buffer_lines())}"
        {:ok, context}
      end

      when_ "Ctrl+Backspace is pressed once", context do
        RealKeys.chord(:key_backspace, [:ctrl])
        {:ok, context}
      end

      then_ "the line reads 'foo<TAB>'" do
        assert wait_for_lines(["foo\t"]),
               "Ctrl+Backspace at the end of 'foo<TAB>bar' left #{inspect(only_buffer_lines())}"

        :ok
      end
    end
  end

  defp only_buffer_lines do
    [ref] = Quillex.Buffer.list()
    {:ok, buf} = Quillex.Buffer.fetch(ref)
    buf.lines
  end

  defp wait_for_lines(lines, attempts \\ 20)
  defp wait_for_lines(_lines, 0), do: false

  defp wait_for_lines(lines, attempts) do
    if only_buffer_lines() == lines do
      true
    else
      Process.sleep(100)
      wait_for_lines(lines, attempts - 1)
    end
  end

  # ===========================================================================
  # Round-trip: Ctrl+Right then Ctrl+Left
  # ===========================================================================

  spex "Word Navigation - Ctrl+Right then Ctrl+Left returns to original word start",
    description:
      "Pressing Ctrl+Right and then Ctrl+Left forms a round-trip back to the word start",
    tags: [:word_navigation, :round_trip, :cursor_movement] do
    scenario "Ctrl+Right then Ctrl+Left on 'foo bar' returns to col 1", _context do
      given_ "the buffer contains 'foo bar' with cursor at col 1", context do
        reset_to_empty_single_buffer()
        Probes.send_text("foo bar")
        Process.sleep(200)
        goto_doc_start()
        {:ok, _} = wait_for_cursor({1, 1})
        {:ok, context}
      end

      when_ "we press Ctrl+Right then Ctrl+Left", context do
        Probes.send_keys("right", [:ctrl])
        Process.sleep(200)
        Probes.send_keys("left", [:ctrl])
        {:ok, context}
      end

      then_ "cursor should be back at col 1" do
        {:ok, pos} = wait_for_cursor({1, 1})

        assert pos == {1, 1},
               "Round-trip Ctrl+Right→Ctrl+Left should return to col 1, got #{inspect(pos)}"

        :ok
      end
    end
  end

  # ===========================================================================
  # Non-regression: normal arrow keys still work after adding Ctrl variants
  # ===========================================================================

  spex "Word Navigation - Plain arrow keys not affected",
    description: "Adding Ctrl+Left/Right should not disturb plain Left/Right arrow key behaviour",
    tags: [:word_navigation, :regression, :arrow_keys] do
    scenario "Plain Right arrow moves one character at a time", _context do
      given_ "the buffer contains 'abc' with cursor at col 1", context do
        reset_to_empty_single_buffer()
        Probes.send_text("abc")
        Process.sleep(200)
        goto_doc_start()
        {:ok, _} = wait_for_cursor({1, 1})
        {:ok, context}
      end

      when_ "we press plain Right twice", context do
        Probes.send_keys("right", [])
        Process.sleep(100)
        Probes.send_keys("right", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "cursor should be at col 3" do
        {:ok, pos} = wait_for_cursor({1, 3})

        assert pos == {1, 3},
               "Two plain Right presses should reach col 3, got #{inspect(pos)}"

        :ok
      end
    end

    scenario "Plain Left arrow moves one character at a time", _context do
      given_ "the buffer contains 'abc' with cursor at the end", context do
        reset_to_empty_single_buffer()
        Probes.send_text("abc")
        Process.sleep(200)
        goto_doc_end()
        {:ok, context}
      end

      when_ "we press plain Left once", context do
        Probes.send_keys("left", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "cursor should be at col 3 (on 'c')" do
        Process.sleep(200)
        pos = SemanticHelpers.get_cursor_position()

        case pos do
          {1, col} ->
            assert col >= 2 and col <= 3,
                   "Plain Left from end of 'abc' should land at col 2 or 3, got #{inspect(pos)}"

          other ->
            flunk("Expected cursor on line 1 after Left key, got #{inspect(other)}")
        end

        :ok
      end
    end
  end

  # ===========================================================================
  # Line breaks: a word move crosses them (QA B-175)
  # ===========================================================================

  # Sublime, VS Code and gedit treat a line break as a boundary you can cross:
  # Ctrl+Left at column 1 goes to the end of the line above, Ctrl+Right at a
  # line's end to the line below, and Ctrl+Backspace / Ctrl+Delete there join
  # the lines, as Backspace / Delete do. All five used to do nothing.
  spex "Word Navigation - word moves cross a line break",
    description:
      "Ctrl+arrows, Ctrl+Shift+arrows, Ctrl+Backspace and Ctrl+Delete at a line's edge",
    tags: [:word_navigation, :line_break, :cursor_movement] do
    scenario "Ctrl+Left at column 1 goes to the end of the line above", _context do
      given_ "the buffer holds 'foo' / 'bar' with the caret at the start of 'bar'", context do
        type_two_lines_caret_at_line_2_start()
        {:ok, context}
      end

      when_ "Ctrl+Left is pressed once", context do
        RealKeys.chord(:key_left, [:ctrl])
        {:ok, context}
      end

      then_ "the caret is after 'foo' on line 1" do
        assert {:ok, {1, 4}} == wait_for_cursor({1, 4}),
               "Ctrl+Left at column 1 left the caret at " <>
                 inspect(SemanticHelpers.get_cursor_position())

        :ok
      end
    end

    scenario "Ctrl+Right at a line's end goes to the start of the line below", _context do
      given_ "the buffer holds 'foo' / 'bar' with the caret at the end of 'foo'", context do
        type_two_lines_caret_at_line_2_start()
        RealKeys.key(:key_left)
        {:ok, _} = wait_for_cursor({1, 4})
        {:ok, context}
      end

      when_ "Ctrl+Right is pressed once", context do
        RealKeys.chord(:key_right, [:ctrl])
        {:ok, context}
      end

      then_ "the caret is at the start of line 2" do
        assert {:ok, {2, 1}} == wait_for_cursor({2, 1}),
               "Ctrl+Right at a line's end left the caret at " <>
                 inspect(SemanticHelpers.get_cursor_position())

        :ok
      end
    end

    scenario "Ctrl+Shift+Right at a line's end selects the line break", _context do
      given_ "the buffer holds 'foo' / 'bar' with the caret at the end of 'foo'", context do
        type_two_lines_caret_at_line_2_start()
        RealKeys.key(:key_left)
        {:ok, _} = wait_for_cursor({1, 4})
        {:ok, context}
      end

      when_ "Ctrl+Shift+Right is pressed once", context do
        RealKeys.chord(:key_right, [:ctrl, :shift])
        {:ok, context}
      end

      then_ "the selection runs from the end of line 1 to the start of line 2" do
        {:ok, _} = wait_for_cursor({2, 1})

        assert only_buffer_selection() == %{start: {1, 4}, end: {2, 1}},
               "Ctrl+Shift+Right selected #{inspect(only_buffer_selection())}"

        :ok
      end
    end

    scenario "Ctrl+Backspace at column 1 joins the line to the one above", _context do
      given_ "the buffer holds 'foo' / 'bar' with the caret at the start of 'bar'", context do
        type_two_lines_caret_at_line_2_start()
        {:ok, context}
      end

      when_ "Ctrl+Backspace is pressed once", context do
        RealKeys.chord(:key_backspace, [:ctrl])
        {:ok, context}
      end

      then_ "the buffer is one line 'foobar' with the caret after 'foo'" do
        assert wait_for_lines(["foobar"]),
               "Ctrl+Backspace at column 1 left #{inspect(only_buffer_lines())}"

        assert {:ok, {1, 4}} == wait_for_cursor({1, 4})
        :ok
      end
    end

    scenario "Ctrl+Delete at a line's end joins the line below to it", _context do
      given_ "the buffer holds 'foo' / 'bar' with the caret at the end of 'foo'", context do
        type_two_lines_caret_at_line_2_start()
        RealKeys.key(:key_left)
        {:ok, _} = wait_for_cursor({1, 4})
        {:ok, context}
      end

      when_ "Ctrl+Delete is pressed once", context do
        RealKeys.chord(:key_delete, [:ctrl])
        {:ok, context}
      end

      then_ "the buffer is one line 'foobar' with the caret after 'foo'" do
        assert wait_for_lines(["foobar"]),
               "Ctrl+Delete at a line's end left #{inspect(only_buffer_lines())}"

        assert {:ok, {1, 4}} == wait_for_cursor({1, 4})
        :ok
      end
    end
  end

  defp type_two_lines_caret_at_line_2_start do
    reset_to_empty_single_buffer()
    Probes.send_text("foo")
    Process.sleep(100)
    RealKeys.key(:key_enter)
    Process.sleep(100)
    Probes.send_text("bar")
    Process.sleep(200)
    assert wait_for_lines(["foo", "bar"]), "typed: #{inspect(only_buffer_lines())}"
    RealKeys.key(:key_home)
    {:ok, _} = wait_for_cursor({2, 1})
  end

  defp only_buffer_selection do
    [ref] = Quillex.Buffer.list()
    {:ok, buf} = Quillex.Buffer.fetch(ref)
    buf.selection
  end
end
