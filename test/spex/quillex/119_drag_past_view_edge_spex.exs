defmodule Quillex.DragPastViewEdgeSpex do
  @moduledoc """
  A drag-select that leaves the view scrolls the view after it. The pointer
  held below (or above) the text maps to lines outside the view, so the
  selection ended there, but the view never moved: the end of the selection
  and the caret were on lines that were never shown (QA B-081).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @line_height 24

  defp snapshot(ref) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot
  end

  defp wait_until(fun, attempts \\ 30)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  # Line 1's middle row is 16 px below the frame top; rows are 24 px apart.
  defp point(line, dx) do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    {fx + dx, fy + 16 + (line - 1) * @line_height}
  end

  # The selection's moving end is on a row the view shows whole.
  defp row_visible?(line) do
    %{offset_y: oy, viewport_height: vh} = SemanticHelpers.get_scroll_info()
    (line - 1) * @line_height >= oy and line * @line_height <= oy + vh
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Drag-select past the bottom of the view",
    description: "Press on line 5, drag to below the window, release there",
    tags: [:mouse, :selection, :scroll] do
    scenario "The view follows the selection's end down" do
      given_ "a document three times as tall as the view, scrolled to the top", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{
            name: "drag-edge.txt",
            data: Enum.map(1..150, &"line #{&1} of a document taller than the view")
          })

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user presses on line 5 and drags to below the window", context do
        %{y: fy, height: fh} = SemanticHelpers.get_buffer_frame()
        {x5, y5} = point(5, 150)

        # Prime the pane with a click on another line, long enough before the
        # press that the press is not the second half of a double-click (111).
        {x1, y1} = point(1, 150)
        Probes.click(x1, y1)
        Process.sleep(700)
        Probes.mouse_down(x5, y5)
        Process.sleep(120)

        below = fy + fh + 60

        for y <- [y5 + 200, fy + fh - 10, fy + fh + 30, below, below, below] do
          Probes.send_mouse_move(x5, y)
          Process.sleep(80)
        end

        Probes.mouse_up(x5, below)
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the selection reaches below the first screen and its end is on screen", context do
        assert wait_until(fn ->
                 case snapshot(context.ref).selection do
                   %{start: {5, _}, end: {line, _}} -> line > 48 and row_visible?(line)
                   _ -> false
                 end
               end),
               "selection #{inspect(snapshot(context.ref).selection)}, " <>
                 "view #{inspect(SemanticHelpers.get_scroll_info())}"

        {:ok, context}
      end
    end

    # QA B-115: the view followed only while the pointer MOVED; a drag held
    # still below the view stopped scrolling.
    scenario "A drag held still below the view keeps scrolling" do
      given_ "a document many screens tall, scrolled to the top", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{
            name: "drag-hold.txt",
            data: Enum.map(1..400, &"line #{&1} of a document taller than the view")
          })

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user drags from line 5 to below the window and holds still there", context do
        %{y: fy, height: fh} = SemanticHelpers.get_buffer_frame()
        {x5, y5} = point(5, 150)
        {x1, y1} = point(1, 150)
        Probes.click(x1, y1)
        Process.sleep(700)
        Probes.mouse_down(x5, y5)
        Process.sleep(120)

        below = fy + fh + 60
        Probes.send_mouse_move(x5, y5 + 200)
        Process.sleep(80)
        Probes.send_mouse_move(x5, below)
        Process.sleep(1_500)
        Probes.mouse_up(x5, below)
        Process.sleep(400)
        {:ok, Map.put(context, :rows, div(fh, @line_height))}
      end

      then_ "the selection kept growing while the pointer was still", context do
        # One move below the view reaches about one screen down; holding
        # still for 1.5 s must take it well past that.
        assert wait_until(fn ->
                 case snapshot(context.ref).selection do
                   %{start: {5, _}, end: {line, _}} -> line > context.rows + 25
                   _ -> false
                 end
               end),
               "selection #{inspect(snapshot(context.ref).selection)} (#{context.rows} rows), " <>
                 "view #{inspect(SemanticHelpers.get_scroll_info())}"

        {:ok, context}
      end
    end

    # QA B-164: with no side pane the editor's left edge is the window's, so
    # the pointer can't get left of the view; held in the gutter, a drag back
    # along a long line stopped at the first visible column.
    scenario "A drag held still in the gutter keeps scrolling a long line left" do
      given_ "one long line, the caret at its end, the view scrolled right", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{
            name: "drag-hold-left.txt",
            data: [Enum.map_join(1..400, "  ", &"word#{&1}")]
          })

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)
        {x1, y1} = point(1, 150)
        Probes.click(x1, y1)
        Process.sleep(300)
        RealKeys.key(:key_end)
        Process.sleep(500)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user drags from the line into the gutter and holds still there", context do
        %{x: fx} = SemanticHelpers.get_buffer_frame()
        {x, y} = point(1, 900)
        Probes.mouse_down(x, y)
        Process.sleep(120)
        Probes.send_mouse_move(x - 400, y)
        Process.sleep(80)
        Probes.send_mouse_move(fx + 5, y)
        Process.sleep(250)
        %{end: {1, reached}} = snapshot(context.ref).selection
        Process.sleep(1_500)
        Probes.mouse_up(fx + 5, y)
        Process.sleep(400)
        {:ok, Map.put(context, :reached, reached)}
      end

      then_ "the selection kept growing left while the pointer was still", context do
        assert wait_until(fn ->
                 case snapshot(context.ref).selection do
                   %{end: {1, col}} -> col < context.reached - 20
                   _ -> false
                 end
               end),
               "selection #{inspect(snapshot(context.ref).selection)} stayed near column " <>
                 "#{context.reached}, view #{inspect(SemanticHelpers.get_scroll_info())}"

        {:ok, context}
      end
    end
  end

  # QA B-352: a held drag's tick took ~90 ms in a 100,000-line file (each
  # snapshot's fresh copy of the lines was compared element by element in
  # every render step, and every selected row walked the document again), so
  # the view crawled up at a third of the speed it does in a short file.
  # The rest of the gap (a handful of whole-document walks per render) needs
  # an indexed display cache: until then this holds the line at half.
  spex "A held drag scrolls at least half as fast in a 100,000-line file as in a short one",
    tags: [:selection, :mouse, :scale] do
    scenario "Held past the top for two seconds, both files scroll about as far" do
      given_ "how far a held drag scrolls a 2,000-line file", context do
        {:ok, Map.put(context, :short, held_drag_travel(2_000))}
      end

      when_ "the same drag is held in a 100,000-line file", context do
        {:ok, Map.put(context, :long, held_drag_travel(100_000))}
      end

      then_ "it scrolls at least half as far", context do
        assert context.short > 30,
               "the held drag barely scrolled the short file: #{context.short}"

        assert context.long * 2 >= context.short,
               "100,000 lines: #{context.long} lines in 2 s; 2,000 lines: #{context.short}"

        {:ok, context}
      end
    end
  end

  # Ctrl+End, press mid-view, drag above the text, hold 2 s, let go without a
  # move: how many lines above the view's first line the selection ended.
  defp held_drag_travel(count) do
    {:ok, ref} =
      Quillex.Buffer.new(%{
        name: "held-drag-#{count}.txt",
        data: Enum.map(1..count, &"line #{&1} of a document taller than the view")
      })

    :ok = Quillex.Buffer.activate(ref)
    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    Process.sleep(1_500)
    RealKeys.chord(:key_end, [:ctrl])
    Process.sleep(800)

    %{offset_y: oy} = SemanticHelpers.get_scroll_info()
    top = div(oy, @line_height) + 1
    %{x: fx, y: fy, height: fh} = SemanticHelpers.get_buffer_frame()
    {x, y} = {fx + 150, fy + div(fh, 2)}
    Probes.mouse_down(x, y)
    Process.sleep(120)
    Probes.send_mouse_move(x, fy - 30)
    Process.sleep(2_000)
    RealKeys.release(x, fy - 30)
    Process.sleep(1_000)

    %{end: {line, _}} = snapshot(ref).selection
    top - line
  end
end
