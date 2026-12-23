defmodule Quillex.EnterOverSelectionSpex do
  @moduledoc """
  Enter over a selection replaces it, as typing a character does.

  It used to break the line at the caret and leave both the selected text
  and the selection standing. The selection then pointed at shifted text,
  and the next key replaced THAT range, on another line from the caret
  (QA B-061). Selected by mouse (double-click) and by keyboard
  (Shift+Right), since the user drives the editor by both.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @line "foo bar baz"
  @letters "a b c d e f g h i j k l m n o p q r s t u v w x y z"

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

  defp open_line(line \\ @line) do
    {:ok, ref} = Quillex.Buffer.new(%{name: "enter-over-selection.txt", data: [line]})
    :ok = Quillex.Buffer.activate(ref)
    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    Process.sleep(500)
    ref
  end

  defp line_one_point(dx) do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    {fx + dx, fy + 16}
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Enter over a selection replaces it",
    description: "Enter, then a key, after selecting a word by mouse or keyboard",
    tags: [:editing, :selection, :keyboard, :mouse] do
    scenario "A word double-clicked, Enter, then 'x'" do
      given_ "a line of one-letter words with one double-clicked, mid-line", context do
        ref = open_line(@letters)
        # Mid-line on purpose: a selection from column 1 leaves the next
        # word's space at the start of the line, and where Enter puts the
        # caret then is an open question (Q-016), not this bug.
        {x, y} = line_one_point(250)
        Probes.click(x, y)
        Probes.click(x, y)

        assert wait_until(fn -> snapshot(ref).selection != nil end),
               "the double-click selected nothing"

        %{start: a, end: b} = snapshot(ref).selection
        [{1, from}, {1, to}] = Enum.sort([a, b])
        assert from > 1, "setup: the double-click selected from column 1"
        {:ok, Map.merge(context, %{ref: ref, from: from, to: to})}
      end

      when_ "Enter is pressed, then 'x'", context do
        RealKeys.key(:key_enter)
        Process.sleep(200)
        RealKeys.letter("x", [])
        {:ok, context}
      end

      then_ "the word is gone and 'x' starts the new line", context do
        before = String.slice(@letters, 0, context.from - 1)
        rest = String.slice(@letters, (context.to - 1)..-1//1)

        assert wait_until(fn -> snapshot(context.ref).lines == [before, "x" <> rest] end),
               "expected #{inspect([before, "x" <> rest])}, " <>
                 "got #{inspect(snapshot(context.ref).lines)}"

        assert snapshot(context.ref).selection == nil
        {:ok, context}
      end
    end

    scenario "'bar' selected with Shift+Right, Enter, then 'x'" do
      given_ "'foo bar baz' with 'bar' selected from the keyboard", context do
        ref = open_line()
        {x, y} = line_one_point(1_500)
        Probes.click(x, y)
        Process.sleep(300)
        Probes.send_keys("home", [])
        Enum.each(1..4, fn _ -> Probes.send_keys("right", []) end)
        Enum.each(1..3, fn _ -> Probes.send_keys("right", [:shift]) end)

        assert wait_until(fn -> snapshot(ref).selection == %{start: {1, 5}, end: {1, 8}} end),
               "setup: selection #{inspect(snapshot(ref).selection)}"

        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Enter is pressed, then 'x'", context do
        RealKeys.key(:key_enter)
        Process.sleep(200)
        RealKeys.letter("x", [])
        {:ok, context}
      end

      then_ "'bar' is gone and 'x' starts the new line", context do
        assert wait_until(fn -> snapshot(context.ref).lines == ["foo ", "x baz"] end),
               "got #{inspect(snapshot(context.ref).lines)}, " <>
                 "caret #{inspect(snapshot(context.ref).cursor)}"

        assert snapshot(context.ref).cursor == {2, 2}
        {:ok, context}
      end
    end
  end
end
