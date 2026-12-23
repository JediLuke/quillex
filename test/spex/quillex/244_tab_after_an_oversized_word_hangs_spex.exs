defmodule Quillex.TabAfterAnOversizedWordHangsSpex do
  @moduledoc """
  With word wrap on, a word wider than the row is cut between characters,
  and a tab typed right after it still hangs off the word's last row.

  The cut used to take the tab along with the word's characters: when the
  word's last piece filled its row, the tab did not fit, so it started the
  next row and the text after it was drawn a tab stop in from the left edge
  (QA B-326). B-325 made a tab at a break hang for a word that fits a row;
  this is the same rule for one that does not.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers
  alias Quillex.TestHelpers.SemanticProbe

  # Two full rows: a wrapped row holds 132 columns at 2000 px wide.
  @word String.duplicate("a", 264)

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

  # Wait until the pane has drawn the buffer's cursor at `col`, then read it.
  defp drawn_caret_at(col) do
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

  spex "A tab after a word wider than the row hangs off the word's last row",
    description: "264 a's, Tab, b with word wrap on: b starts its row at the left edge",
    tags: [:keyboard, :word_wrap, :tabs] do
    scenario "the text after the tab is not pushed a tab stop in" do
      given_ "an empty buffer with word wrap on and the default tab stops", context do
        RealKeys.letter("a", [:ctrl])
        RealKeys.key(:key_backspace)
        assert wait_until(fn -> snapshot().lines == [""] end), "the buffer did not empty"
        {:ok, context}
      end

      when_ "the user types a word two rows long, then Tab, then `b`", context do
        for _ <- 1..String.length(@word), do: RealKeys.letter("a", [])
        RealKeys.key(:key_tab)
        RealKeys.letter("b", [])

        assert wait_until(fn -> snapshot().lines == [@word <> "\tb"] end),
               "the buffer holds #{inspect(snapshot().lines)}"

        {:ok, context}
      end

      then_ "the caret after `b` is drawn one column in, below row 1, like one `a` in", context do
        {b_left, b_top} = drawn_caret_at(String.length(@word) + 3)

        RealKeys.chord(:key_home, [:ctrl])
        RealKeys.key(:key_right)
        {first_left, row_one_top} = drawn_caret_at(2)

        assert b_top > row_one_top, "the line was drawn on one row: wrap is off"

        assert abs(b_left - first_left) < 1,
               "after `b` the caret is drawn at x #{b_left}, after row 1's first `a` at " <>
                 "#{first_left}: the tab started b's row and pushed it a tab stop in"

        {:ok, context}
      end
    end
  end
end
