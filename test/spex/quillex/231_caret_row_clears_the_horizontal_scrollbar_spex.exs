defmodule Quillex.CaretRowClearsTheHorizontalScrollbarSpex do
  @moduledoc """
  The caret's row is drawn whole above the editor's horizontal scrollbar.

  A document with a line wider than the view gets a horizontal scrollbar
  drawn over the bottom 12 px of the editor. Following the caret down
  kept half a line of air under its row (QA B-114), and the scrollbar ate
  that air: the bottom row's descenders and the caret's foot sat under the
  bar, and at Ctrl+End the view could not scroll any further (QA B-307).

  Real key events; asserted on where the caret and the scrollbar are drawn
  (both in the editor's own coordinates).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, FileOpener, RealKeys, SemanticHelpers, SemanticProbe}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  defp wait_for_cursor(expected, timeout) do
    position = SemanticHelpers.get_cursor_position()

    if position == expected or timeout <= 0 do
      position
    else
      Process.sleep(100)
      wait_for_cursor(expected, timeout - 100)
    end
  end

  # Where the caret is DRAWN, not the buffer's cursor.
  defp caret_bottom do
    %{entry: %{screen_bounds: %{top: top, height: height}}} = SemanticProbe.dump(:cursor)
    top + height
  end

  defp track_top do
    %{entry: %{screen_bounds: %{top: top}}} = SemanticProbe.dump(:scrollbar_x_track)
    top
  end

  defp caret_clear_of_the_bar(context, label) do
    # The caret is drawn at once when it moves (QA B-310); give the view's
    # scroll a moment to land.
    Process.sleep(300)
    bottom = caret_bottom()
    top = track_top()

    assert bottom <= top,
           "#{label}: the caret's foot is drawn at #{bottom}, under the horizontal " <>
             "scrollbar (its top at #{top})"

    {:ok, context}
  end

  spex "The caret row clears the horizontal scrollbar",
    description:
      "Spinoza (lines wider than the view), the caret followed down by Down and Ctrl+End",
    tags: [:scroll, :scrollbar, :cursor, :keyboard, :regression] do
    scenario "the caret is followed down past the bottom of the view, then to the end" do
      given_ "Spinoza open, the caret at the start of the file", context do
        :ok = FileOpener.open_file(Path.expand("biblio/spinozas_ethics_p1.txt"))
        Process.sleep(800)

        frame = SemanticHelpers.get_buffer_frame()
        assert frame != nil, "setup: buffer pane semantic frame not available"

        Probes.click(frame.x + trunc(frame.width * 0.3), frame.y + trunc(frame.height * 0.3))
        Process.sleep(200)
        RealKeys.chord(:key_home, [:ctrl])

        assert wait_for_cursor({1, 1}, 2_000) == {1, 1},
               "setup: Ctrl+Home did not put the caret at 1:1"

        %{entry: %{screen_bounds: _}} = SemanticProbe.dump(:scrollbar_x_track)
        {:ok, context}
      end

      when_ "Down is pressed until the view has scrolled", context do
        {_x, y0} = SemanticHelpers.get_scroll_offset()
        for _ <- 1..70, do: RealKeys.key(:key_down)

        assert wait_for_cursor({71, 1}, 2_000) == {71, 1},
               "Down ×70 did not reach line 71"

        {_x, y1} = SemanticHelpers.get_scroll_offset()
        assert y1 > y0, "Down ×70 did not scroll the view (#{y0} -> #{y1})"
        {:ok, context}
      end

      then_ "the caret's row is drawn above the scrollbar", context do
        caret_clear_of_the_bar(context, "Down ×70")
      end

      when_ "Ctrl+End is pressed", context do
        RealKeys.chord(:key_end, [:ctrl])
        {line, _col} = wait_for_cursor({340, 179}, 2_000)
        assert line == 340, "Ctrl+End did not reach the last line (at line #{line})"
        {:ok, context}
      end

      then_ "the last line is drawn above the scrollbar", context do
        caret_clear_of_the_bar(context, "Ctrl+End")
      end
    end
  end
end
