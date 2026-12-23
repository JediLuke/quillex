defmodule Quillex.MotionRevealsCaretSpex do
  @moduledoc """
  A caret-motion key shows the caret even when the caret does not move.

  With the caret at the end of the file and the view wheel-scrolled to the
  top, Ctrl+End (and End) did nothing: the buffer's answer had the same
  caret, and the editor only followed the caret when it moved. Sublime
  shows the caret on every motion command (QA B-126).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.SemanticHelpers

  @marker "LAST ROW MARKER"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  defp wheel_to_top do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    {x, y} = {trunc(fx + 400), trunc(fy + 300)}
    Probes.send_mouse_move(x, y)
    Enum.each(1..10, fn _ -> Probes.send_scroll(0, 30, x, y) end)
    Process.sleep(600)
  end

  spex "A motion key that leaves the caret in place still scrolls to it",
    description: "Ctrl+End / End at the end of the file bring a wheel-scrolled view back",
    tags: [:keyboard, :scroll, :regression] do
    scenario "The caret at the end of the file, the view wheel-scrolled to the top" do
      given_ "a 150-line file with the caret on its last line, then wheeled to the top",
             context do
        data = Enum.map(1..149, &"row #{&1}") ++ [@marker]
        {:ok, buf} = Quillex.Buffer.new(%{name: "reveal126.txt", data: data})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 120), trunc(fy + 16))
        Process.sleep(300)
        Probes.send_keys("end", [:ctrl])
        Process.sleep(600)
        assert Query.text_visible?(@marker), "Ctrl+End from line 1 should show the last row"

        wheel_to_top()
        assert Query.text_visible?("row 1")
        refute Query.text_visible?(@marker), "the wheel should have scrolled the end out of view"
        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "Ctrl+End is pressed with the caret already at the end", context do
        Probes.send_keys("end", [:ctrl])
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the view scrolls back to the caret", context do
        assert Query.text_visible?(@marker),
               "Ctrl+End with the caret already at the end left the view at the top"

        {:ok, context}
      end

      when_ "the view is wheeled away again and End is pressed (caret at the line end)",
            context do
        wheel_to_top()
        refute Query.text_visible?(@marker)
        Probes.send_keys("end", [])
        Process.sleep(600)
        {:ok, context}
      end

      then_ "End brings the caret back into view as well", context do
        assert Query.text_visible?(@marker),
               "End with the caret already at the line end left the view at the top"

        {:ok, snapshot} = Quillex.Buffer.fetch(context.buf)
        assert snapshot.cursor == {150, String.length(@marker) + 1}
        {:ok, context}
      end
    end
  end
end
