defmodule Quillex.WrappedIndentClickSpex do
  @moduledoc """
  With Word Wrap on, an indented line long enough to wrap keeps its indent on
  screen, and a click on it lands on the character under the pointer.
  TextField's word wrap folded the leading spaces away, so the row was drawn
  unindented while the click (and the caret) were mapped as if it started at
  column 1: a click put the caret one indent-width to the LEFT of where it
  was aimed, and typing went there (QA B-095).

  The row is checked as DRAWN (a click maps X to the same column either
  way; what was wrong is which character is drawn there). Then, with no
  pixel knowledge of the gutter: line 1 has the same indent and first words
  as line 2 but is too short to wrap, so a click at the same X on both must
  give the same column, and a typed letter lands there.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.ScriptInspector
  alias Quillex.TestHelpers.SemanticHelpers

  @indent "        "
  @short @indent <> "word00 word01 word02 word03"
  @long @indent <> Enum.map_join(0..59, " ", &"word#{String.pad_leading("#{&1}", 2, "0")}")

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

  # Display row n's middle is 16 px below the frame top; rows are 24 px apart.
  defp click_row(row, dx) do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(fx + dx, fy + 16 + (row - 1) * 24)
    # Far enough apart that the next click is never a double-click.
    Process.sleep(700)
  end

  defp toggle_word_wrap do
    Probes.click_element("icon_menu_view")
    Process.sleep(150)
    Probes.click_element("icon_menu_view_word_wrap")
    Process.sleep(400)
    Probes.send_keys("escape", [])
    Process.sleep(200)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "A click on a wrapped, indented line lands where it was aimed",
    description: "Word Wrap on; click the first row of an indented line that wraps",
    tags: [:mouse, :word_wrap, :cursor] do
    scenario "The caret and the typed letter land under the pointer" do
      given_ "an indented line that wraps, under a short line with the same indent", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{name: "wrapped-indent.txt", data: [@short, @long, "end"]})

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)

        # Word Wrap is on when display row 3 still belongs to line 2. The
        # setting outlives AppReset, so turn it on only if it is off, and put
        # it back afterwards.
        click_row(3, 200)

        if match?({3, _}, snapshot(ref).cursor) do
          toggle_word_wrap()
          on_exit(&toggle_word_wrap/0)
          click_row(3, 200)
        end

        assert {2, _} = snapshot(ref).cursor, "Word Wrap did not come on: row 3 is not line 2"
        {:ok, Map.put(context, :ref, ref)}
      end

      then_ "the wrapped line's first row is drawn as far in as line 1", context do
        # The indent is drawn as an x offset, so compare where the two rows'
        # text starts: line 1 (never wraps) and line 2's first row.
        drawn_x = fn prefix, exact? ->
          Enum.find_value(ScriptInspector.extract_rendered_text_with_positions(), fn {text,
                                                                                      {x, _}} ->
            if (exact? and text == prefix) or (not exact? and String.starts_with?(text, prefix)),
              do: x
          end)
        end

        assert wait_until(fn ->
                 drawn_x.("word00 word01 word02 word03", true) != nil and
                   drawn_x.("word00 word01 word02 word03 word04", false) != nil
               end),
               "both rows should be on screen"

        short_x = drawn_x.("word00 word01 word02 word03", true)
        long_x = drawn_x.("word00 word01 word02 word03 word04", false)

        assert long_x == short_x,
               "line 2's first row is drawn at x=#{long_x}, line 1 at x=#{short_x}: the indent was dropped"

        {:ok, context}
      end

      when_ "line 1 is clicked, then line 2's first row at the same X", context do
        click_row(1, 300)
        {1, col} = snapshot(context.ref).cursor
        click_row(2, 300)
        {:ok, Map.put(context, :col, col)}
      end

      then_ "the caret is in the same column on both lines", context do
        assert wait_until(fn -> snapshot(context.ref).cursor == {2, context.col} end),
               "clicked over column #{context.col} of the indented row, " <>
                 "the caret went to #{inspect(snapshot(context.ref).cursor)}"

        {:ok, context}
      end

      then_ "a typed letter lands under the pointer", context do
        RealKeys.letter("x", [])
        expected = String.slice(@long, 0, context.col - 1) <> "x"

        assert wait_until(fn ->
                 String.starts_with?(Enum.at(snapshot(context.ref).lines, 1), expected)
               end),
               "line 2 reads #{inspect(String.slice(Enum.at(snapshot(context.ref).lines, 1), 0, 40))}"

        {:ok, context}
      end
    end
  end
end
