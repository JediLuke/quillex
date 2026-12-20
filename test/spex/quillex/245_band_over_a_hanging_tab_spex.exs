defmodule Quillex.BandOverAHangingTabSpex do
  @moduledoc """
  With word wrap on, a selection over the tab that ends a wrapped row is lit
  only as far as a caret after that tab is drawn.

  A tab at a wrap break hangs off its row and stops at the wrap width (QA
  B-325), as the spaces swallowed at a break do. The band over it was
  measured to the tab's next stop instead, past the wrap width, and painted
  to the window's edge (QA B-327).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers
  alias Quillex.TestHelpers.SemanticProbe

  # One full row: a wrapped row holds 132 columns at 2000 px wide.
  @word String.duplicate("a", 132)
  @line @word <> "\tb"
  # The column just after the tab, where `b` starts.
  @after_tab String.length(@word) + 2

  defp wait_until(fun, attempts \\ 50)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(50)
      wait_until(fun, attempts - 1)
    end
  end

  defp snapshot do
    [ref] = Quillex.Buffer.list()
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot
  end

  # Where the caret is DRAWN, in the pane's own frame (as the band's bounds).
  defp caret do
    %{entry: %{screen_bounds: %{left: left, top: top}}} = SemanticProbe.dump(:cursor)
    {left, top}
  end

  # The selection band on display row 1: {left, right}, or nil when none is drawn.
  defp band do
    case SemanticProbe.dump({:selection_highlight, 1}) do
      %{entry: %{screen_bounds: %{left: left, width: w}}} -> {left, left + w}
      _ -> nil
    end
  end

  defp settle_at(cursor) do
    assert wait_until(fn ->
             snapshot().cursor == cursor and SemanticHelpers.get_cursor_position() == cursor
           end),
           "the caret never settled at #{inspect(cursor)}"

    Process.sleep(100)
  end

  # The line, typed; where the caret after the tab is drawn, by keyboard.
  defp line_with_a_hanging_tab do
    RealKeys.letter("a", [:ctrl])
    RealKeys.key(:key_backspace)
    assert wait_until(fn -> snapshot().lines == [""] end), "the buffer did not empty"

    for _ <- 1..String.length(@word), do: RealKeys.letter("a", [])
    RealKeys.key(:key_tab)
    RealKeys.letter("b", [])
    assert wait_until(fn -> snapshot().lines == [@line] end), "the line was not typed"

    RealKeys.chord(:key_home, [:ctrl])
    settle_at({1, 1})
    {row_one_left, row_one_top} = caret()
    for _ <- 2..@after_tab, do: RealKeys.key(:key_right)
    settle_at({1, @after_tab})
    {after_tab_left, after_tab_top} = caret()

    assert after_tab_top == row_one_top,
           "the caret after the tab is drawn on another row: wrap is off, or the tab did not hang"

    %{row_one_left: row_one_left, after_tab_left: after_tab_left, row_one_top: row_one_top}
  end

  defp assert_band_ends_at_the_caret(context) do
    assert wait_until(fn -> band() != nil end), "no selection band was drawn on row 1"
    {left, right} = band()

    assert abs(left - context.row_one_left) <= 1,
           "the band starts at x #{left}, row 1 at #{context.row_one_left}"

    assert right <= context.after_tab_left + 1,
           "the band ends at x #{right}, #{Float.round(right - context.after_tab_left, 1)} px " <>
             "past the caret after the hanging tab (x #{context.after_tab_left})"
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    # AppReset turned wrap off; the View menu turns it on, as a user would.
    Probes.click_element("icon_menu_view")
    Process.sleep(200)
    Probes.click_element("icon_menu_view_word_wrap")
    Process.sleep(500)
    # The View menu stays open after a checkbox and holds the keyboard.
    RealKeys.key(:key_esc)
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 120), trunc(fy + 16))
    Process.sleep(500)

    on_exit(fn ->
      # Wrap must not leak into the next spex (QA B-169).
      AppReset.reset!()
    end)

    :ok
  end

  spex "A selection over a wrapped row's hanging tab",
    description:
      "132 a's, Tab, b with word wrap on: row 1's band stops where the caret after the tab does",
    tags: [:selection, :word_wrap, :tabs] do
    scenario "by keyboard: Ctrl+A" do
      given_ "the line typed, word wrap on", context do
        {:ok, Map.merge(context, line_with_a_hanging_tab())}
      end

      when_ "the user presses Ctrl+A", context do
        RealKeys.letter("a", [:ctrl])

        assert wait_until(fn -> snapshot().selection != nil end),
               "Ctrl+A selected nothing"

        {:ok, context}
      end

      then_ "row 1's band ends at the caret after the tab, not at the window's edge", context do
        assert_band_ends_at_the_caret(context)
        {:ok, context}
      end
    end

    scenario "by mouse: a drag from row 1's start to past its end" do
      given_ "the line typed, word wrap on", context do
        context = Map.merge(context, line_with_a_hanging_tab())
        RealKeys.chord(:key_home, [:ctrl])
        settle_at({1, 1})
        {:ok, context}
      end

      when_ "the user drags along row 1 to the pane's right edge", context do
        {:ok, {x1, y}} = SemanticProbe.screen_centre(:cursor)
        %{x: fx, width: fw} = SemanticHelpers.get_buffer_frame()
        RealKeys.drag(x1 + 2, y, trunc(fx + fw - 10), y, 8)

        assert wait_until(fn ->
                 snapshot().selection == %{start: {1, 1}, end: {1, @after_tab}}
               end),
               "the drag did not select row 1 through the tab: #{inspect(snapshot().selection)}"

        {:ok, context}
      end

      then_ "row 1's band ends at the caret after the tab, not at the window's edge", context do
        assert_band_ends_at_the_caret(context)
        {:ok, context}
      end
    end
  end
end
