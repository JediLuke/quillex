defmodule Quillex.ScrollbarTrackClickSpex do
  @moduledoc """
  A click on the editor's scrollbar track does not move the caret.

  The scrollbar's hit test answers only for the THUMB
  (`State.scrollbar_hit_test/2` in contrib's TextField): a click anywhere
  else on the bar is taken as a click in the text, so the caret jumps to
  the end of the visible line under the pointer (QA C-11 lead, shift
  20261017-145501; reproduce by hand and file it before applying this).

  Real pointer events; coordinates from the buffer pane's rendered frame,
  as spex 22 does. Asserted on the caret the editor draws.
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

  spex "A click on the scrollbar track leaves the caret where it was",
    description: "Long file, caret at the top, one click on the track far below the thumb",
    tags: [:scroll, :scrollbar, :mouse, :regression] do
    scenario "the vertical track is clicked well below the thumb" do
      given_ "Spinoza open, focused, the caret at the start of the file", context do
        :ok = FileOpener.open_file(Path.expand("biblio/spinozas_ethics_p1.txt"))
        Process.sleep(800)

        frame = SemanticHelpers.get_buffer_frame()
        assert frame != nil, "setup: buffer pane semantic frame not available"

        Probes.click(frame.x + trunc(frame.width * 0.3), frame.y + trunc(frame.height * 0.3))
        Process.sleep(200)
        RealKeys.chord(:key_home, [:ctrl])
        Process.sleep(300)

        assert SemanticHelpers.get_cursor_position() == {1, 1},
               "setup: Ctrl+Home did not put the caret at 1:1"

        {:ok, Map.put(context, :frame, frame)}
      end

      when_ "the scrollbar track is clicked three quarters of the way down", context do
        # At the top of a long file the thumb is short, at pane-local y 0-28
        # (spex 22); the bar hugs the pane's right edge, ~10 px wide.
        frame = context.frame
        Probes.click(frame.x + frame.width - 10, frame.y + trunc(frame.height * 0.75))
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the caret has not moved", context do
        position = SemanticHelpers.get_cursor_position()

        assert position == {1, 1},
               "a click on the scrollbar track moved the caret to #{inspect(position)}"

        {:ok, context}
      end
    end
  end
end
