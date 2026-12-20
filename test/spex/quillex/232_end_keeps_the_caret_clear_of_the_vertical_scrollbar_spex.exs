defmodule Quillex.EndKeepsTheCaretClearOfTheVerticalScrollbarSpex do
  @moduledoc """
  End on a line wider than the view scrolls far enough to draw the caret
  left of the editor's vertical scrollbar.

  Following the caret right stopped 10 px short of the editor's right
  edge, but a document taller than the view has a vertical scrollbar over
  the last 12 px: End on a long line left the caret inside the bar, where
  it could not be seen (QA B-309).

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
  defp caret_right do
    %{entry: %{screen_bounds: %{left: left, width: width}}} = SemanticProbe.dump(:cursor)
    left + width
  end

  defp track_left do
    %{entry: %{screen_bounds: %{left: left}}} = SemanticProbe.dump(:scrollbar_y_track)
    left
  end

  defp caret_clear_of_the_bar(context, label) do
    # The caret is drawn at once when it moves (QA B-310); give the view's
    # scroll a moment to land.
    Process.sleep(300)
    right = caret_right()
    left = track_left()

    assert right <= left,
           "#{label}: the caret is drawn up to #{right}, inside the vertical " <>
             "scrollbar (its left edge at #{left})"

    {:ok, context}
  end

  spex "End keeps the caret clear of the vertical scrollbar",
    description: "Spinoza (taller and wider than the view), End on a long line, then Ctrl+End",
    tags: [:scroll, :scrollbar, :cursor, :keyboard, :regression] do
    scenario "End on a long line near the top, then Ctrl+End" do
      given_ "Spinoza open, the caret on line 6 (303 characters)", context do
        :ok = FileOpener.open_file(Path.expand("biblio/spinozas_ethics_p1.txt"))
        Process.sleep(800)

        frame = SemanticHelpers.get_buffer_frame()
        assert frame != nil, "setup: buffer pane semantic frame not available"

        Probes.click(frame.x + trunc(frame.width * 0.3), frame.y + trunc(frame.height * 0.3))
        Process.sleep(200)
        RealKeys.chord(:key_home, [:ctrl])

        assert wait_for_cursor({1, 1}, 2_000) == {1, 1},
               "setup: Ctrl+Home did not put the caret at 1:1"

        for _ <- 1..5, do: RealKeys.key(:key_down)
        assert wait_for_cursor({6, 1}, 2_000) == {6, 1}, "setup: Down ×5 did not reach line 6"

        %{entry: %{screen_bounds: _}} = SemanticProbe.dump(:scrollbar_y_track)
        {:ok, context}
      end

      when_ "End is pressed", context do
        RealKeys.key(:key_end)
        assert wait_for_cursor({6, 304}, 2_000) == {6, 304}, "End did not reach 6:304"

        {x, _y} = SemanticHelpers.get_scroll_offset()
        assert x != 0, "End on a 303-character line did not scroll the view sideways"
        {:ok, context}
      end

      then_ "the caret is drawn left of the scrollbar", context do
        caret_clear_of_the_bar(context, "End on line 6")
      end

      when_ "Ctrl+End is pressed", context do
        RealKeys.chord(:key_end, [:ctrl])

        assert wait_for_cursor({340, 179}, 2_000) == {340, 179},
               "Ctrl+End did not reach 340:179"

        {:ok, context}
      end

      then_ "the caret at the end of the file is drawn left of the scrollbar", context do
        caret_clear_of_the_bar(context, "Ctrl+End")
      end
    end
  end
end
