defmodule Quillex.TabSeparatedLineWrapsAtATabSpex do
  @moduledoc """
  With word wrap on, a long tab-separated line breaks after a tab, never in
  the middle of a word.

  Wrap split words at spaces only, so a line with no space was one giant
  token and fell back to character wrapping: `words⇥` ×20 broke as `word` on
  row 1 and `s` on row 2 (QA B-325). A tab is now a break point; it stays on
  the end of the row before the break.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers
  alias Quillex.TestHelpers.SemanticProbe

  @token "words\t"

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

  # Put the caret at a column by Ctrl+Home and Right presses, then wait until
  # the pane has drawn the buffer's cursor.
  defp caret_at(col) do
    RealKeys.chord(:key_home, [:ctrl])
    for _ <- 1..(col - 1)//1, do: RealKeys.key(:key_right)

    assert wait_until(fn -> snapshot().cursor == {1, col} end),
           "the caret never reached column #{col}"

    assert wait_until(fn -> SemanticHelpers.get_cursor_position() == {1, col} end),
           "the pane never caught up with the buffer"

    Process.sleep(100)
    caret()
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

  spex "A tab-separated line wraps at a tab",
    description: "words⇥ typed twenty times with word wrap on breaks between words",
    tags: [:keyboard, :word_wrap, :tabs] do
    scenario "the row breaks after a tab, not inside the next word" do
      given_ "an empty buffer with word wrap on and the default tab stops", context do
        RealKeys.letter("a", [:ctrl])
        RealKeys.key(:key_backspace)
        assert wait_until(fn -> snapshot().lines == [""] end), "the buffer did not empty"
        {:ok, context}
      end

      when_ "the user types `words` and Tab twenty times", context do
        for _ <- 1..20 do
          for letter <- ["w", "o", "r", "d", "s"], do: RealKeys.letter(letter, [])
          RealKeys.key(:key_tab)
        end

        assert wait_until(fn -> snapshot().lines == [String.duplicate(@token, 20)] end),
               "the buffer holds #{inspect(snapshot().lines)}"

        {:ok, context}
      end

      then_ "the line takes two rows: the caret drops a row before the last token", context do
        {_left, row_one_top} = caret_at(2)
        {_left, last_top} = caret_at(String.length(String.duplicate(@token, 19)) + 2)
        assert last_top > row_one_top, "the whole line was drawn on one row"
        {:ok, Map.put(context, :row_one_top, row_one_top)}
      end

      then_ "one step into the first word of row 2 is drawn at row 2's second column", context do
        {first_left, row_one_top} = caret_at(2)

        # Row 1 holds 16 tokens at 2000 px (128 of its ~132 columns); the 17th
        # `words` does not fit whole, so it must open row 2.
        {left, top} = caret_at(String.length(String.duplicate(@token, 16)) + 2)

        assert top > row_one_top and left == first_left,
               "after the 17th word's `w` the caret is drawn at #{inspect({left, top})}; " <>
                 "after row 1's first `w` it is at #{inspect({first_left, row_one_top})}: " <>
                 "the word was split across the break"

        {:ok, context}
      end
    end
  end
end
