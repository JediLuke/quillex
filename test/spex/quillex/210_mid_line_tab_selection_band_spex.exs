defmodule Quillex.MidLineTabSelectionBandSpex do
  @moduledoc """
  A selection over a tab in the middle of a line is lit exactly as wide as
  the tab is drawn: from the end of the text before it to the next tab stop.

  The band was measured as if the selected text started a line of its own,
  so its tab reached a stop of its own: selecting the one-column tab in
  `tab<TAB>sep` lit ` sep`, four columns, though the selection held only the
  tab (QA B-261).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers
  alias Quillex.TestHelpers.SemanticProbe

  @tab_only %{start: {1, 4}, end: {1, 5}}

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
  defp caret_left do
    %{entry: %{screen_bounds: %{left: left}}} = SemanticProbe.dump(:cursor)
    left
  end

  # The selection band on line 1: {left, right}, or nil when none is drawn.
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
  end

  # `tab<TAB>sep`, typed; the caret's drawn x before and after the tab.
  defp line_with_a_tab do
    RealKeys.letter("a", [:ctrl])
    RealKeys.key(:key_backspace)
    assert wait_until(fn -> snapshot().lines == [""] end), "the buffer did not empty"

    for c <- ~w(t a b), do: RealKeys.letter(c, [])
    RealKeys.key(:key_tab)
    for c <- ~w(s e p), do: RealKeys.letter(c, [])
    assert wait_until(fn -> snapshot().lines == ["tab\tsep"] end), "the line was not typed"

    RealKeys.key(:key_home)
    for _ <- 1..3, do: RealKeys.key(:key_right)
    settle_at({1, 4})
    before_tab = {caret_left(), SemanticProbe.screen_centre(:cursor)}
    RealKeys.key(:key_right)
    settle_at({1, 5})
    after_tab = {caret_left(), SemanticProbe.screen_centre(:cursor)}
    RealKeys.key(:key_home)
    settle_at({1, 1})
    %{before_tab: before_tab, after_tab: after_tab}
  end

  defp assert_band_covers_only_the_tab(context) do
    {tab_left, _} = context.before_tab
    {tab_right, _} = context.after_tab
    assert wait_until(fn -> band() != nil end), "no selection band was drawn"
    {left, right} = band()

    assert abs(left - tab_left) <= 1,
           "the band starts at x #{left}, the tab at #{tab_left}"

    assert abs(right - tab_right) <= 1,
           "the band ends at x #{right}, past the tab's end at #{tab_right} " <>
             "(#{Float.round((right - tab_right) / (tab_right - tab_left), 1)} tab widths over)"
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 120), trunc(fy + 16))
    Process.sleep(500)

    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "A selection over a mid-line tab",
    description: "select just the tab in `tab<TAB>sep`: only the tab's column is lit",
    tags: [:selection, :tabs] do
    scenario "by keyboard: Shift+Right from just after `tab`" do
      given_ "the line `tab<TAB>sep`, the caret before the tab", context do
        context = Map.merge(context, line_with_a_tab())
        for _ <- 1..3, do: RealKeys.key(:key_right)
        settle_at({1, 4})
        {:ok, context}
      end

      when_ "the user presses Shift+Right", context do
        RealKeys.shift(:key_right)
        assert wait_until(fn -> snapshot().selection == @tab_only end), "the tab was not selected"
        {:ok, context}
      end

      then_ "the band covers the tab, and not `sep`", context do
        assert_band_covers_only_the_tab(context)
        {:ok, context}
      end
    end

    scenario "by mouse: a drag from just after `tab` to the start of `sep`" do
      given_ "the line `tab<TAB>sep`", context do
        {:ok, Map.merge(context, line_with_a_tab())}
      end

      when_ "the user drags across the tab", context do
        {_, {:ok, {x1, y}}} = context.before_tab
        {_, {:ok, {x2, _}}} = context.after_tab
        RealKeys.drag(x1 + 1, y, x2 - 1, y, 6)

        assert wait_until(fn -> snapshot().selection == @tab_only end),
               "the drag did not select the tab: #{inspect(snapshot().selection)}"

        {:ok, context}
      end

      then_ "the band covers the tab, and not `sep`", context do
        assert_band_covers_only_the_tab(context)
        {:ok, context}
      end
    end
  end
end
