defmodule Quillex.ReplaceSpex do
  @moduledoc """
  Phase 12: Replace Functionality

  Validates find & replace behavior:
  - Ctrl+H opens the replace bar (search bar in replace mode)
  - Replace field accepts typed text
  - Enter in replace field replaces the current match
  - Replace All replaces every occurrence
  - Escape closes the replace bar
  - Replace operations are undoable via Ctrl+Z

  This phase tests the replace functionality within the full Quillex application context.
  """
  use SexySpex

  alias ScenicMcp.Query
  alias ScenicMcp.Probes

  # Asserts read the BUFFER, not the screen (QA B-299): `Query.text_visible?`
  # is a substring test over all drawn text, and the bar's own fields draw the
  # query and the replacement, so "bird" was visible whether All replaced or not.
  defp active_lines do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot.lines
  end

  defp wait_for_lines(expected, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    lines = active_lines()

    cond do
      lines == expected -> lines
      System.monotonic_time(:millisecond) >= deadline -> lines
      true -> wait_again(fn -> wait_for_lines(expected, deadline) end)
    end
  end

  defp wait_for_buffer_letter(letter, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    cond do
      active_lines() |> Enum.join("\n") |> String.contains?(letter) -> true
      System.monotonic_time(:millisecond) >= deadline -> false
      true -> wait_again(fn -> wait_for_buffer_letter(letter, deadline) end)
    end
  end

  # The bar's "Aa" Match Case toggle is drawn by nothing else while the
  # project pane is closed (setup_all closes it).
  defp wait_for_bar(drawn?, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    cond do
      Query.text_visible?("Aa") == drawn? -> drawn?
      System.monotonic_time(:millisecond) >= deadline -> not drawn?
      true -> wait_again(fn -> wait_for_bar(drawn?, deadline) end)
    end
  end

  defp wait_again(retry) do
    Process.sleep(50)
    retry.()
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

  spex "Ctrl+H Opens Replace Bar",
    description: "Validates that Ctrl+H opens the search bar with the replace row visible",
    tags: [:phase_12, :replace, :keyboard] do
    # =========================================================================
    # 1. CTRL+H OPENS REPLACE BAR
    # =========================================================================

    scenario "Ctrl+H opens the search bar with replace row" do
      given_ "Quillex has launched with some text", context do
        {:ok, buf} =
          Quillex.Buffer.new(%{name: "replace_all.txt", data: ["cat dog cat fish cat"]})

        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        # And close whatever the scenario before left open: the editor cannot
        # take the keyboard while the bar still holds it.
        Quillex.TestHelpers.Integration.close_search_bar_if_open()
        Quillex.TestHelpers.Integration.ensure_editor_focused()
        Process.sleep(200)
        # Open replace bar
        Probes.send_keys("h", [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      when_ "we type a search query, tab to replace field, type 'bird', and click All", context do
        # Clear any pre-filled search query from word_at_cursor (spam backspace)
        for _ <- 1..20, do: Probes.send_keys("backspace", [])
        Process.sleep(100)
        # Type the search query explicitly
        Probes.send_text("cat")
        Process.sleep(500)
        # Tab to switch to replace field
        Probes.send_keys("tab", [])
        Process.sleep(100)
        # Type replacement
        Probes.send_text("bird")
        Process.sleep(100)
        # Click the "All" button via semantic ID (registered in ETS on replace_mode init)
        Probes.click_element("replace_all_btn_bg")
        Process.sleep(500)
        {:ok, context}
      end

      then_ "every 'cat' in the buffer is now 'bird'" do
        assert wait_for_lines(["bird dog bird fish bird"]) == ["bird dog bird fish bird"]
        :ok
      end
    end
  end

  spex "Escape Closes Replace Bar",
    description: "Validates that Escape dismisses the replace/search bar",
    tags: [:phase_12, :replace, :close] do
    # =========================================================================
    # 4. ESCAPE CLOSES REPLACE BAR
    # =========================================================================

    scenario "Escape closes the replace bar and returns focus to editor" do
      given_ "the replace bar is open", context do
        {:ok, buf} = Quillex.Buffer.new(%{name: "escape.txt", data: ["abc"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        # The block before leaves its bar open: Esc it, then click the editor.
        Probes.send_keys("escape", [])
        assert wait_for_bar(false) == false
        Probes.click(400, 200)
        Process.sleep(200)
        Probes.send_keys("h", [:ctrl])
        assert wait_for_bar(true), "Ctrl+H drew no bar (\"Aa\")"
        {:ok, context}
      end

      when_ "we press Escape", context do
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end

      then_ "the replace bar should close and typing goes to the editor" do
        assert wait_for_bar(false) == false, "the replace bar is still drawn (\"Aa\")"
        # With the bar still open the letter would go into its query, which is
        # drawn text too (B-287): count it in the BUFFER.
        Probes.send_text("Z")

        assert wait_for_buffer_letter("Z"),
               "'Z' did not reach the buffer: the bar may still hold the keyboard"

        :ok
      end
    end
  end

  spex "Replace Preserves Undo",
    description: "Validates that a replace operation can be undone with Ctrl+Z",
    tags: [:phase_12, :replace, :undo] do
    # =========================================================================
    # 5. REPLACE + UNDO
    # =========================================================================

    scenario "Replace operation can be undone with Ctrl+Z" do
      given_ "editor has 'hello world' and we open the replace bar", context do
        # Set the document up through the store rather than by typing into
        # whatever happens to hold the keyboard. The bar's fields are real
        # TextFields now, so a Ctrl+A meant for the document lands in the
        # query field if the bar is still open from the scenario before —
        # and then the "document" being tested is a search box.
        {:ok, buf} = Quillex.Buffer.new(%{name: "undo.txt", data: ["hello world"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        # And close whatever the scenario before left open: the editor cannot
        # take the keyboard while the bar still holds it.
        Quillex.TestHelpers.Integration.close_search_bar_if_open()
        Quillex.TestHelpers.Integration.ensure_editor_focused()
        Process.sleep(200)
        # Open replace bar
        Probes.send_keys("h", [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      when_ "we search for 'hello', tab to replace, type 'goodbye', and press Enter", context do
        # Clear any pre-filled search query from word_at_cursor (spam backspace)
        for _ <- 1..20, do: Probes.send_keys("backspace", [])
        Process.sleep(100)
        # Type the search query explicitly so we match "hello", not the cursor word
        Probes.send_text("hello")
        Process.sleep(500)
        # Tab to replace field
        Probes.send_keys("tab", [])
        Process.sleep(100)
        # Type replacement
        Probes.send_text("goodbye")
        Process.sleep(100)
        # Enter to replace current match
        Probes.send_keys("enter", [])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "Ctrl+Z should undo the replace and restore original text" do
        # First verify the replacement happened: an Enter that replaced
        # nothing would leave "hello world" for the undo check to find.
        assert wait_for_lines(["goodbye world"]) == ["goodbye world"]

        # Close the search bar before undoing
        Probes.send_keys("escape", [])
        Process.sleep(200)

        # Undo the replace — QuillEx uses the canonical Ctrl+Z binding
        Probes.send_keys("z", [:ctrl])
        Process.sleep(500)

        assert wait_for_lines(["hello world"]) == ["hello world"],
               "'hello world' should be restored after undo"

        :ok
      end
    end
  end
end
