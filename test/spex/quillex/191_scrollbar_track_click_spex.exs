defmodule Quillex.ScrollbarTrackClickSpex do
  @moduledoc """
  A click on the editor's scrollbar track pages the view and leaves the
  caret alone (QA B-227).

  The scrollbar's hit test answered only for the THUMB, so a click
  anywhere else on the bar was taken as a click in the text: the caret
  jumped to the line under the pointer, the view stayed put, and a
  press-drag on the track selected text.

  Real pointer events; coordinates from the buffer pane's rendered frame,
  as spex 22 does. Asserted on the caret, selection and scroll offset the
  editor reports.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, FileOpener, RealKeys, SemanticHelpers}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  # Spinoza open, focused, caret and view at the top of the file.
  defp at_top_of_spinoza(context) do
    :ok = FileOpener.open_file(Path.expand("biblio/spinozas_ethics_p1.txt"))
    Process.sleep(800)

    frame = SemanticHelpers.get_buffer_frame()
    assert frame != nil, "setup: buffer pane semantic frame not available"

    Probes.click(frame.x + trunc(frame.width * 0.3), frame.y + trunc(frame.height * 0.3))
    Process.sleep(200)
    RealKeys.chord(:key_home, [:ctrl])
    position = wait_for_cursor({1, 1}, 2_000)

    assert position == {1, 1},
           "setup: Ctrl+Home did not put the caret at 1:1 (it is at #{inspect(position)})"

    {:ok, Map.merge(context, %{frame: frame, offset: SemanticHelpers.get_scroll_offset()})}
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

  spex "A click on the scrollbar track pages the view and leaves the caret",
    description: "Long file, caret at the top, clicks and a drag on the tracks off the thumbs",
    tags: [:scroll, :scrollbar, :mouse, :regression] do
    scenario "the vertical track is clicked well below the thumb" do
      given_ "Spinoza open, the caret at the start of the file", context do
        at_top_of_spinoza(context)
      end

      when_ "the vertical track is clicked three quarters of the way down", context do
        # At the top of a long file the thumb is short, at pane-local y 0-28
        # (spex 22); the bar hugs the pane's right edge, ~10 px wide.
        frame = context.frame
        Probes.click(frame.x + frame.width - 7, frame.y + trunc(frame.height * 0.75))
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the caret has not moved and the view scrolled down", context do
        position = SemanticHelpers.get_cursor_position()

        assert position == {1, 1},
               "a click on the scrollbar track moved the caret to #{inspect(position)}"

        {_x0, y0} = context.offset
        {_x1, y1} = SemanticHelpers.get_scroll_offset()
        assert y1 > y0, "a click below the thumb did not scroll the view (#{y0} -> #{y1})"

        {:ok, context}
      end
    end

    scenario "the horizontal track is clicked right of the thumb" do
      given_ "Spinoza open, the caret at the start of the file", context do
        at_top_of_spinoza(context)
      end

      when_ "the bottom track is clicked at 60 % of the pane's width", context do
        # The horizontal bar runs along the pane's bottom edge (2-12 px up);
        # scrolled fully left, its thumb sits at the gutter end.
        frame = context.frame
        Probes.click(frame.x + trunc(frame.width * 0.6), frame.y + frame.height - 7)
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the caret has not moved and the view scrolled right", context do
        position = SemanticHelpers.get_cursor_position()

        assert position == {1, 1},
               "a click on the horizontal scrollbar track moved the caret to #{inspect(position)}"

        {x0, _y0} = context.offset
        {x1, _y1} = SemanticHelpers.get_scroll_offset()
        assert x1 > x0, "a click right of the thumb did not scroll the view (#{x0} -> #{x1})"

        {:ok, context}
      end
    end

    scenario "a press-drag along the vertical track selects nothing" do
      given_ "Spinoza open, the caret at the start of the file", context do
        at_top_of_spinoza(context)
      end

      when_ "the track is pressed halfway down and dragged further down", context do
        frame = context.frame
        x = frame.x + frame.width - 7

        Probes.mouse_down(x, frame.y + trunc(frame.height * 0.5))
        Process.sleep(100)
        Probes.send_mouse_move(x, frame.y + trunc(frame.height * 0.6))
        Process.sleep(50)
        Probes.send_mouse_move(x, frame.y + trunc(frame.height * 0.7))
        Process.sleep(100)
        Probes.mouse_up(x, frame.y + trunc(frame.height * 0.7))
        Process.sleep(400)
        {:ok, context}
      end

      then_ "there is no selection and the caret is still at 1:1", context do
        selection = SemanticHelpers.get_selection()
        assert selection == nil, "a drag on the scrollbar track selected #{inspect(selection)}"

        position = SemanticHelpers.get_cursor_position()

        assert position == {1, 1},
               "a drag on the scrollbar track moved the caret to #{inspect(position)}"

        {:ok, context}
      end
    end
  end
end
