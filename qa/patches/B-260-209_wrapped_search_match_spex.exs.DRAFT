defmodule Quillex.WrappedSearchMatchSpex do
  @moduledoc """
  With word wrap on, a search match that the wrap breaks over two rows is lit
  on both rows, where its text is drawn.

  The highlight was one rect the width of the whole match, starting on the
  match's first row: it ran past the end of that row (and the pane), and the
  rest of the match, on the next row, was not lit at all (QA B-260).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers
  alias Quillex.TestHelpers.SemanticProbe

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

  # Where the caret is DRAWN: its rect on screen, not the buffer's cursor.
  defp caret do
    %{entry: %{screen_bounds: %{left: left, top: top}}} = SemanticProbe.dump(:cursor)
    {left, top}
  end

  defp snapshot do
    [ref] = Quillex.Buffer.list()
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot
  end

  # A highlight rect: {left, right, top}, or nil when none is drawn. Bounds
  # from the same dump as `caret/0`'s, so the two compare in one frame (a
  # component's bounds are local to it: `screen_centre/1` projects them).
  defp highlight(id) do
    case SemanticProbe.dump(id) do
      %{entry: %{screen_bounds: %{left: left, width: w, top: top}}} -> {left, left + w, top}
      _ -> nil
    end
  end

  defp press(fun) do
    before = caret()
    fun.()
    wait_until(fn -> caret() != before end, 20)

    assert wait_until(fn -> SemanticHelpers.get_cursor_position() == snapshot().cursor end),
           "the pane never caught up with the buffer"

    caret()
  end

  # Type `a` until the caret drops to the next row, then take the last one
  # back: the line is then exactly one row of a's (as spex 208 does).
  defp fill_one_row do
    RealKeys.letter("a", [:ctrl])
    RealKeys.key(:key_backspace)
    assert wait_until(fn -> snapshot().lines == [""] end), "the buffer did not empty"
    {_left, row_one_top} = press(fn -> RealKeys.letter("a", []) end)
    count = type_until_wrap(1, row_one_top)
    press(fn -> RealKeys.key(:key_backspace) end)
    assert snapshot().lines == [String.duplicate("a", count)]
    count
  end

  defp type_until_wrap(count, row_one_top) when count < 400 do
    case press(fn -> RealKeys.letter("a", []) end) do
      {_left, ^row_one_top} -> type_until_wrap(count + 1, row_one_top)
      {_left, _next_row} -> count
    end
  end

  defp type_words(text) do
    for char <- String.graphemes(text) do
      if char == " ", do: RealKeys.key(:key_space, " "), else: RealKeys.letter(char, [])
    end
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
      RealKeys.key(:key_esc)
      # Wrap must not leak into the next spex (QA B-169).
      AppReset.reset!()
    end)

    :ok
  end

  spex "A search match broken by word wrap",
    description: "find a two-word phrase the wrap splits: both rows of it are lit",
    tags: [:search, :word_wrap] do
    scenario "the phrase's first word ends row 1, its second starts row 2" do
      given_ "a line that wraps between `foo` and `bar`", context do
        count = fill_one_row()
        row_end = caret()
        for _ <- 1..6, do: RealKeys.key(:key_backspace)
        type_words(" foo bar baz")

        line = String.duplicate("a", count - 6) <> " foo bar baz"
        assert wait_until(fn -> snapshot().lines == [line] end)

        {:ok, Map.merge(context, %{row_end: row_end})}
      end

      when_ "the user finds `foo bar` with Ctrl+F and typing", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(300)
        Probes.send_text("foo bar")
        # "f", "fo" and "foo" match once too: let the whole query land.
        Process.sleep(1_000)

        assert wait_until(fn -> highlight({:search_match, 0}) != nil end),
               "no match highlight was drawn"

        {:ok, context}
      end

      then_ "row 1's part of the highlight stops at that row's end", context do
        {_left, right, _top} = highlight({:search_match, 0})
        {row_end_left, _top} = context.row_end

        assert right <= row_end_left,
               "the highlight runs to x #{right}, past the row's end at #{row_end_left}"

        {:ok, context}
      end

      then_ "`bar`, at the start of row 2, is lit too", context do
        {first_left, _right, first_top} = highlight({:search_match, 0})
        second = highlight({:search_match, 0, 1})

        assert second != nil, "nothing is lit on row 2, where `bar` is drawn"
        {left, _right, top} = second
        assert top > first_top and left < first_left, "row 2's highlight is at #{inspect(second)}"

        {:ok, context}
      end
    end
  end
end
