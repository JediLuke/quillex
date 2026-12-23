defmodule Quillex.ScrollbarDragSpex do
  @moduledoc """
  Phase 22: Scroll interactions (extracted from the 07 monolith — Roadmap 3.5)

  Two scenarios that were flaky inside `07_integration_v1_spex.exs`, each for
  a structural reason this file fixes:

  1. **Scrollbar-thumb drag** hardcoded window-size-dependent coordinates
     (scrollbar x = 1990), but the WM may grant a smaller window than the
     requested 2000x1200 and the layout reflows to match — AND
     `Scenic.ViewPort.info/1` still reports the configured size, so it can't
     be used either. Coordinates here come from the buffer pane's *semantic
     frame* (its actual rendered bounds).

  2. **Shift+Scroll horizontal** depends on the Shift keypress reaching the
     TextField, which is gated on keyboard focus — after ~20 stateful
     monolith scenarios, focus could be anywhere. Here the setup clicks
     into the pane first and asserts the typed text landed.
  """
  use SexySpex

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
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

  spex "Dragging the vertical scrollbar thumb scrolls the buffer",
    description: "Grab the thumb near the top, drag down, verify the visible text changed",
    tags: [:phase_22, :scroll, :mouse] do
    scenario "Thumb drag scrolls a large file" do
      given_ "Spinoza is open, focused, showing its first line", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)

        :ok =
          Quillex.TestHelpers.FileOpener.open_file(Path.expand("biblio/spinozas_ethics_p1.txt"))

        Process.sleep(800)

        # Click into the pane to guarantee focus
        frame = SemanticHelpers.get_buffer_frame()
        assert frame != nil, "buffer pane semantic frame not available"
        Probes.click(frame.x + trunc(frame.width * 0.3), frame.y + trunc(frame.height * 0.3))
        Process.sleep(200)

        # NOTE: must use ScriptInspector (actually-DRAWN text), not
        # Query.text_visible? — the semantic table contains the whole
        # document regardless of scroll, so it cannot detect scrolling.
        assert Quillex.TestHelpers.ScriptInspector.rendered_text_contains?("CONCERNING GOD"),
               "expected the top of the Ethics to be on screen after opening it"

        {:ok, Map.put(context, :frame, frame)}
      end

      when_ "the thumb is grabbed near the top and dragged down", context do
        {_x0, initial_y} = SemanticHelpers.get_scroll_offset()

        # All coordinates derived from the pane's ACTUAL rendered frame.
        # The vertical scrollbar hugs the pane's right edge (~10px wide);
        # with a large file the thumb is short, at pane-local y 0-28.
        frame = context.frame
        x = frame.x + frame.width - 10
        grab_y = frame.y + 15
        drop_y = frame.y + trunc(frame.height * 0.6)

        Probes.mouse_down(x, grab_y)
        Process.sleep(100)
        Probes.send_mouse_move(x, frame.y + trunc(frame.height * 0.3))
        Process.sleep(50)
        Probes.send_mouse_move(x, drop_y)
        Process.sleep(100)
        Probes.mouse_up(x, drop_y)
        Process.sleep(400)

        {:ok, Map.put(context, :initial_y, initial_y)}
      end

      then_ "the vertical scroll offset has moved", context do
        # NOTE: asserted via the semantic scroll offset. Text-presence
        # assertions CANNOT detect scrolling: the semantic table holds the
        # whole document, and ScriptInspector reads script-table runs
        # without applying group transforms/scissor, so drawn-but-offscreen
        # text still "exists". Transform-aware ScriptInspector is a
        # Roadmap 4b (render invariants) prerequisite.
        {_x, final_y} = SemanticHelpers.get_scroll_offset()

        assert final_y > context.initial_y,
               "vertical scroll offset did not increase (#{context.initial_y} -> #{final_y}) — thumb drag had no effect"

        Quillex.TestHelpers.Invariants.assert_invariants!()
        {:ok, context}
      end
    end
  end

  # In a 100,000-line file each drawn scroll step took ~0.3 s, and every
  # queued pointer move of a thumb drag was drawn in turn: a half-second
  # drag arrived four seconds later (QA B-120).
  spex "A thumb drag in a 100,000-line file keeps up with the pointer",
    tags: [:phase_22, :scroll, :mouse, :scale] do
    scenario "The view settles soon after the thumb is let go" do
      given_ "a 100,000-line file is open", context do
        path = Path.join(System.tmp_dir!(), "quillex_b120_big.txt")

        File.write!(
          path,
          Enum.map(1..100_000, &"line #{&1}: the quick brown fox jumps over the lazy dog\n")
        )

        :ok = Quillex.TestHelpers.FileOpener.open_file(path)
        Process.sleep(3000)

        frame = SemanticHelpers.get_buffer_frame()
        assert frame != nil, "buffer pane semantic frame not available"
        {_x, 0} = SemanticHelpers.get_scroll_offset()
        {:ok, Map.put(context, :frame, frame)}
      end

      when_ "the thumb is dragged from the top to mid-track in 12 quick moves", context do
        frame = context.frame
        x = frame.x + frame.width - 10
        grab_y = frame.y + 12
        drop_y = frame.y + trunc(frame.height * 0.5)

        Probes.mouse_down(x, grab_y)
        Process.sleep(50)

        for step <- 1..12 do
          Probes.send_mouse_move(x, grab_y + div((drop_y - grab_y) * step, 12))
          Process.sleep(30)
        end

        Probes.mouse_up(x, drop_y)
        {:ok, context}
      end

      then_ "1.5 s after the release the view is where it stays", context do
        Process.sleep(1500)
        {_x, soon} = SemanticHelpers.get_scroll_offset()
        Process.sleep(4000)
        {_x, settled} = SemanticHelpers.get_scroll_offset()

        assert settled > 0, "the thumb drag did not scroll at all"

        assert soon == settled,
               "the view was still catching up 1.5 s after the release (offset #{soon}, later #{settled})"

        {:ok, context}
      end
    end
  end

  # B-120's twin in the text: every queued pointer move of a drag-select was
  # mapped and drawn in turn, ~90 ms each in a 100,000-line file, so a
  # one-second drag kept growing the selection for ~5 s after the release
  # (QA B-351).
  spex "A drag-select in a 100,000-line file keeps up with the pointer",
    tags: [:phase_22, :selection, :mouse, :scale] do
    scenario "The selection settles soon after the button is let go" do
      given_ "a 100,000-line file is open", context do
        path = Path.join(System.tmp_dir!(), "quillex_b351_big.txt")

        File.write!(
          path,
          Enum.map(1..100_000, &"line #{&1}: the quick brown fox jumps over the lazy dog\n")
        )

        :ok = Quillex.TestHelpers.FileOpener.open_file(path)
        Process.sleep(3000)

        frame = SemanticHelpers.get_buffer_frame()
        assert frame != nil, "buffer pane semantic frame not available"
        {:ok, Map.put(context, :frame, frame)}
      end

      when_ "the text is drag-selected from line 1 down 40 rows in 60 quick moves", context do
        frame = context.frame
        x0 = frame.x + 300
        y0 = frame.y + 12
        y1 = frame.y + 12 + 40 * 24

        Probes.mouse_down(x0, y0)
        Process.sleep(50)

        for step <- 1..60 do
          Probes.send_mouse_move(x0 + div(300 * step, 60), y0 + div((y1 - y0) * step, 60))
          Process.sleep(16)
        end

        Probes.mouse_up(x0 + 300, y1)
        {:ok, context}
      end

      then_ "1.5 s after the release the selection is where it stays", context do
        Process.sleep(1500)
        soon = selection()
        Process.sleep(4000)
        settled = selection()

        assert %{start: {1, _}, end: {end_line, _}} = settled
        assert end_line > 30, "the drag selected too little: #{inspect(settled)}"

        assert soon == settled,
               "the selection was still catching up 1.5 s after the release (#{inspect(soon)}, later #{inspect(settled)})"

        {:ok, context}
      end
    end
  end

  defp selection do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot.selection
  end

  spex "Shift+Scroll scrolls horizontally",
    description: "With a long unwrapped line, holding Shift converts wheel scroll to horizontal",
    tags: [:phase_22, :scroll, :horizontal] do
    scenario "Shift+wheel moves the horizontal offset" do
      given_ "a fresh focused buffer with one very long line", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)

        # Fresh buffer via File → New (UI-based)
        Probes.click_element("icon_menu_file")
        Process.sleep(200)
        Probes.click_element("icon_menu_file_new")
        Process.sleep(500)

        # Guarantee pane focus, then type — and PROVE the typing landed
        frame = SemanticHelpers.get_buffer_frame()
        assert frame != nil, "buffer pane semantic frame not available"
        cx = frame.x + trunc(frame.width * 0.3)
        cy = frame.y + trunc(frame.height * 0.3)
        Probes.click(cx, cy)
        Process.sleep(200)

        Probes.send_text("marker_start_" <> String.duplicate("x", 200))
        Process.sleep(300)

        assert Query.text_visible?("marker_start_"),
               "typed text is not on screen — pane was not focused"

        Probes.send_keys("home", [])
        Process.sleep(100)

        {initial_x, _y} = SemanticHelpers.get_scroll_offset()
        {:ok, context |> Map.put(:initial_x, initial_x) |> Map.put(:pane_point, {cx, cy})}
      end

      when_ "Shift is held while scrolling the wheel over the pane", context do
        {cx, cy} = context.pane_point
        Probes.key_press("shift")
        Process.sleep(50)

        for _ <- 1..5 do
          Probes.send_scroll(0, -1, cx, cy)
          Process.sleep(30)
        end

        Process.sleep(100)
        Probes.key_release("shift")
        Process.sleep(50)
        {:ok, context}
      end

      then_ "the horizontal scroll offset has changed", context do
        {final_x, _y} = SemanticHelpers.get_scroll_offset()

        assert final_x != context.initial_x,
               "horizontal scroll offset did not change (#{context.initial_x} -> #{final_x})"

        Quillex.TestHelpers.Invariants.assert_invariants!()
        {:ok, context}
      end
    end
  end
end
