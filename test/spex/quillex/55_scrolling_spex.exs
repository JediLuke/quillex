defmodule Quillex.ScrollingIntegrationSpex do
  @moduledoc """
  Scrolling a long document, with word wrap off and on.

  Split out of `07_integration_v1_spex.exs` (roadmap Part II item 9).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.SemanticHelpers
  alias Quillex.TestHelpers.SemanticProbe
  import Quillex.TestHelpers.Integration

  setup_all do
    fresh_editor!()
    assert File.exists?(spinoza_path()), "fixture missing: #{spinoza_path()}"
    :ok
  end

  # These scenarios used to assert nothing ("if no crash occurred, scrolling
  # works"; QA B-282). What a person sees is whether the view followed the
  # caret: the caret as DRAWN must sit inside the text area on screen.
  defp caret_in_view? do
    %{y: fy, height: fh} = SemanticHelpers.get_buffer_frame()
    %{entry: %{screen_bounds: %{top: top, height: h}}} = SemanticProbe.dump(:cursor)
    top >= fy and top + h <= fy + fh
  end

  defp wait_until(fun, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    cond do
      fun.() ->
        true

      System.monotonic_time(:millisecond) >= deadline ->
        false

      true ->
        Process.sleep(50)
        wait_until(fun, deadline)
    end
  end

  defp line_count_with(line) do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    Enum.count(snapshot.lines, &(&1 == line))
  end

  defp cursor do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot.cursor
  end

  # SPEX 10: SCROLLING
  # =========================================================================

  spex "V1 Integration - Scrolling",
    description: "Validates scrolling works in large files",
    tags: [:v1, :integration, :scroll] do
    scenario "Scroll down in large file" do
      given_ "Spinoza's Ethics is open (340 lines)", context do
        open_file(spinoza_path())
        Process.sleep(500)
        switch_to_buffer("spinozas_ethics_p1.txt")
        Process.sleep(300)
        Probes.send_keys("home", [:ctrl])

        assert wait_until(fn -> SemanticHelpers.get_scroll_offset() == {0, 0} end),
               "Ctrl+Home should show the top"

        {:ok, context}
      end

      when_ "we scroll down using arrow keys", context do
        # Arrow down moves the caret and the view follows it. 30 presses
        # never left the first screen (about 45 rows at 1200 px), so 80.
        Enum.each(1..80, fn _ ->
          Probes.send_keys("down", [])
          Process.sleep(30)
        end)

        Process.sleep(300)
        {:ok, context}
      end

      then_ "viewport should have scrolled", context do
        assert wait_until(fn -> match?({81, _}, cursor()) end),
               "80 Downs from line 1 (wrap off) should reach line 81, the caret is at #{inspect(cursor())}"

        assert wait_until(fn -> elem(SemanticHelpers.get_scroll_offset(), 1) > 0 end),
               "the view did not scroll: offset #{inspect(SemanticHelpers.get_scroll_offset())}"

        assert caret_in_view?(), "the caret on line 81 is drawn outside the text area"
        {:ok, context}
      end
    end

    # NOTE: the Shift+Scroll horizontal scenario was extracted to
    # 22_scrollbar_drag_spex.exs — shift tracking is gated on keyboard focus,
    # which the shared-state monolith cannot guarantee at this point.

    # NOTE: the scrollbar-thumb drag scenario was extracted to
    # 22_scrollbar_drag_spex.exs — it needs a self-contained, focus-guaranteed
    # setup and viewport-size-relative coordinates (the WM may grant a
    # smaller window than requested, and the layout reflows to match).
  end

  # =========================================================================
  # SPEX 10B: WORD WRAP SCROLL LIMITS
  # =========================================================================

  spex "V1 Integration - Word Wrap Scroll",
    description: "Validates scroll limits are recalculated when word wrap toggles",
    tags: [:v1, :integration, :scroll, :wordwrap] do
    scenario "Word wrap ON allows scrolling to wrapped content" do
      given_ "Spinoza's Ethics is open with word wrap OFF", context do
        open_file(spinoza_path())
        Process.sleep(500)
        switch_to_buffer("spinozas_ethics_p1.txt")
        Process.sleep(300)

        # Toggle word wrap twice to ensure it's OFF (unknown initial state)
        # First toggle puts it in known state, second ensures OFF
        Probes.send_keys("w", [:ctrl, :shift])
        Process.sleep(200)
        Probes.send_keys("w", [:ctrl, :shift])
        Process.sleep(200)
        # (Two trigger_action toggles here cancelled out; dropped. Wrap is
        # OFF: every scenario that turns it on turns it off again.)

        {:ok, context}
      end

      when_ "we navigate to the last line and toggle word wrap ON", context do
        # Go to end of document
        Probes.send_keys("end", [:ctrl])
        Process.sleep(300)

        # Record scroll position before word wrap
        {_x, y_before} = get_scroll_offset()

        # Toggle word wrap ON
        trigger_action(:toggle_word_wrap)
        Process.sleep(500)

        {:ok, Map.put(context, :scroll_y_before_wrap, y_before)}
      end

      then_ "we should still be able to view the last line content", context do
        # With word wrap ON, content is longer (more visual lines)
        # We should be able to scroll to see all wrapped content

        # Try scrolling down to ensure we can reach end of wrapped content
        Enum.each(1..10, fn _ ->
          Probes.send_keys("down", [])
          Process.sleep(30)
        end)

        Process.sleep(300)

        assert wait_until(&caret_in_view?/0),
               "with wrap on, the caret at the end is drawn outside the text area"

        # Toggle word wrap back OFF for cleanup
        trigger_action(:toggle_word_wrap)
        Process.sleep(300)

        {:ok, context}
      end
    end

    scenario "Scroll position adjusts when word wrap changes content height" do
      given_ "we have a buffer with very long lines", context do
        new_empty_buffer()

        # Create content with multiple very long lines
        # ~250 chars per line
        long_line = String.duplicate("word ", 50)

        # Each line lands before the next Enter: sent back to back, they
        # did not always give three lines (QA B-282).
        for n <- 1..3 do
          if n > 1, do: Probes.send_keys("enter", [])
          Probes.send_text(long_line)
          assert wait_until(fn -> line_count_with(long_line) == n end), "line #{n} never landed"
        end

        # Ensure word wrap is in known state (toggle twice to get back to original)
        trigger_action(:toggle_word_wrap)
        Process.sleep(200)
        trigger_action(:toggle_word_wrap)
        Process.sleep(200)

        {:ok, context}
      end

      when_ "we toggle word wrap ON", context do
        trigger_action(:toggle_word_wrap)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "scroll area should accommodate wrapped lines", context do
        # With word wrap toggled, we can verify by navigating
        # The scroll content height should be different

        # Scroll to bottom to verify we can reach all content
        Probes.send_keys("end", [:ctrl])
        Process.sleep(200)

        # Navigate down a few times - should work without issues
        Enum.each(1..5, fn _ ->
          Probes.send_keys("down", [])
          Process.sleep(30)
        end)

        assert {3, _} = cursor()

        assert wait_until(&caret_in_view?/0),
               "the caret on the last wrapped row is drawn outside the text area"

        # Wrap back OFF: spex order is random, and scenario 1 counts lines.
        trigger_action(:toggle_word_wrap)
        {:ok, context}
      end
    end
  end

  # =========================================================================
end
