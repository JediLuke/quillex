defmodule Quillex.WrapPointSpacesCaretSpex do
  @moduledoc """
  With word wrap on, the caret is drawn where the next keystroke lands, even
  among the spaces that word wrap swallows at a row break.

  A break eats the spaces between two words. The caret after a space typed
  right at the wrap point was drawn at row 1's SECOND column, a whole row
  away from where typing went; and with two spaces swallowed, the caret
  between them was drawn on the next row's first column, so one Left press
  showed no movement at all (QA B-256). The spaces now hang past the row's
  end, as in Sublime Text.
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

  # One key press, then wait until the pane has drawn it: the caret moves (or
  # a second passes, for the press under test that may not move it) and the
  # pane's cursor is the buffer's.
  defp press(fun) do
    before = caret()
    fun.()
    wait_until(fn -> caret() != before end, 20)

    assert wait_until(fn -> SemanticHelpers.get_cursor_position() == snapshot().cursor end),
           "the pane never caught up with the buffer"

    caret()
  end

  # Type `a` until the caret drops to the next row, then take the last one
  # back: the line is then exactly one row of a's. Returns the row's column
  # count and the caret's top on row 1.
  defp fill_one_row do
    RealKeys.letter("a", [:ctrl])
    RealKeys.key(:key_backspace)
    assert wait_until(fn -> snapshot().lines == [""] end), "the buffer did not empty"
    {_left, row_one_top} = press(fn -> RealKeys.letter("a", []) end)
    count = type_until_wrap(1, row_one_top)
    press(fn -> RealKeys.key(:key_backspace) end)
    assert snapshot().lines == [String.duplicate("a", count)]
    {count, row_one_top}
  end

  defp type_until_wrap(count, row_one_top) when count < 400 do
    case press(fn -> RealKeys.letter("a", []) end) do
      {_left, ^row_one_top} -> type_until_wrap(count + 1, row_one_top)
      {_left, _next_row} -> count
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
      # Wrap must not leak into the next spex (QA B-169).
      AppReset.reset!()
    end)

    :ok
  end

  spex "The caret among spaces swallowed at a wrap point",
    description: "a space typed at the wrap point, and Left through two swallowed spaces",
    tags: [:keyboard, :word_wrap, :cursor] do
    scenario "a space typed at the wrap point keeps the caret at row 1's end" do
      given_ "one full row of a's, the caret at its end", context do
        {count, row_one_top} = fill_one_row()
        {:ok, Map.merge(context, %{count: count, row_one_top: row_one_top, end_of_row: caret()})}
      end

      when_ "a space is typed", context do
        {:ok, Map.put(context, :after_space, press(fn -> RealKeys.key(:key_space, " ") end))}
      end

      then_ "the caret is drawn one column past row 1's end, where typing goes", context do
        assert snapshot().cursor == {1, context.count + 2}
        {end_left, _top} = context.end_of_row
        {left, top} = context.after_space

        assert top == context.row_one_top and left > end_left,
               "caret drawn at #{inspect(context.after_space)}; row 1 ends at #{inspect(context.end_of_row)}"

        {:ok, context}
      end
    end

    scenario "every Left press through two swallowed spaces moves the caret" do
      given_ "one full row of a's, then two spaces and a word", context do
        {count, row_one_top} = fill_one_row()
        RealKeys.key(:key_space, " ")
        RealKeys.key(:key_space, " ")
        for letter <- ["d", "e", "f"], do: RealKeys.letter(letter, [])

        assert wait_until(fn ->
                 snapshot().lines == [String.duplicate("a", count) <> "  def"]
               end)

        {:ok, Map.merge(context, %{count: count, row_one_top: row_one_top})}
      end

      when_ "the caret steps Left from before `def` to row 1's end", context do
        press(fn -> RealKeys.key(:key_end) end)
        for _ <- 1..2, do: press(fn -> RealKeys.key(:key_left) end)
        before_def = press(fn -> RealKeys.key(:key_left) end)
        assert snapshot().cursor == {1, context.count + 3}
        between = press(fn -> RealKeys.key(:key_left) end)
        assert snapshot().cursor == {1, context.count + 2}
        row_end = press(fn -> RealKeys.key(:key_left) end)
        assert snapshot().cursor == {1, context.count + 1}

        {:ok, Map.merge(context, %{before_def: before_def, between: between, row_end: row_end})}
      end

      then_ "the caret between the two spaces hangs past row 1's end", context do
        {between_left, between_top} = context.between
        {end_left, _top} = context.row_end

        assert context.between != context.before_def,
               "Left from before `def` showed no movement: both drawn at #{inspect(context.between)}"

        assert between_top == context.row_one_top and between_left > end_left,
               "caret between the spaces drawn at #{inspect(context.between)}; row 1 ends at #{inspect(context.row_end)}"

        {:ok, context}
      end

      then_ "a click on the hanging space puts the caret there (QA B-259)", context do
        {between_left, _top} = context.between
        %{y: fy} = SemanticHelpers.get_buffer_frame()
        press(fn -> Probes.click(trunc(between_left + 3), trunc(fy + 16)) end)

        assert snapshot().cursor == {1, context.count + 2},
               "the click landed at #{inspect(snapshot().cursor)}"

        {:ok, context}
      end

      then_ "Down then Up from the hanging space comes back to it (QA B-259)", context do
        press(fn -> RealKeys.key(:key_down) end)
        press(fn -> RealKeys.key(:key_up) end)

        assert snapshot().cursor == {1, context.count + 2},
               "Down then Up came back to #{inspect(snapshot().cursor)}"

        {:ok, context}
      end
    end
  end
end
