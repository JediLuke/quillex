defmodule Quillex.ArrowsCrossLineEndsSpex do
  @moduledoc """
  Left at the start of a line goes to the end of the line above; Right at
  the end of a line goes to the start of the next, and Shift+Left / Shift+Right
  carry the selection across the line break with them.

  They used to stop dead at the line's edge, so a selection could not be
  grown across a line break a character at a time (QA B-068).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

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

  defp open_lines(lines) do
    {:ok, ref} = Quillex.Buffer.new(%{name: "arrows-cross-lines.txt", data: lines})
    :ok = Quillex.Buffer.activate(ref)
    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    Process.sleep(500)
    ref
  end

  defp caret_reaches(ref, pos) do
    assert wait_until(fn -> snapshot(ref).cursor == pos end),
           "the caret is at #{inspect(snapshot(ref).cursor)}, not #{inspect(pos)}"
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Arrow keys cross line ends",
    description: "Left / Right / Shift+Left / Shift+Right at a line's edges",
    tags: [:editing, :caret, :selection, :keyboard] do
    scenario "Left at column 1 and Right at the end of a line" do
      given_ "the lines 'abc' and 'de', caret at the start of 'de'", context do
        ref = open_lines(["abc", "de"])
        RealKeys.chord(:key_end, [:ctrl])
        RealKeys.key(:key_home)
        caret_reaches(ref, {2, 1})
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Left", context do
        RealKeys.key(:key_left)
        {:ok, context}
      end

      then_ "the caret is at the end of 'abc', and Right brings it back", context do
        caret_reaches(context.ref, {1, 4})
        RealKeys.key(:key_right)
        caret_reaches(context.ref, {2, 1})
        {:ok, context}
      end
    end

    scenario "Shift+Right selects across the line break" do
      given_ "the lines 'abc' and 'de', caret before 'c'", context do
        ref = open_lines(["abc", "de"])
        RealKeys.chord(:key_home, [:ctrl])
        RealKeys.key(:key_right)
        RealKeys.key(:key_right)
        caret_reaches(ref, {1, 3})
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Shift+Right three times, then Backspace", context do
        RealKeys.shift(:key_right)
        RealKeys.shift(:key_right)
        RealKeys.shift(:key_right)
        caret_reaches(context.ref, {2, 2})
        RealKeys.key(:key_backspace)
        {:ok, context}
      end

      then_ "'c', the line break and 'd' are gone", context do
        assert wait_until(fn -> snapshot(context.ref).lines == ["abe"] end),
               "the buffer is #{inspect(snapshot(context.ref).lines)}"

        {:ok, context}
      end
    end

    scenario "Shift+Left selects back across the line break" do
      given_ "the lines 'abc' and 'de', caret after 'd'", context do
        ref = open_lines(["abc", "de"])
        RealKeys.chord(:key_end, [:ctrl])
        RealKeys.key(:key_left)
        caret_reaches(ref, {2, 2})
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Shift+Left twice, then Backspace", context do
        RealKeys.shift(:key_left)
        RealKeys.shift(:key_left)
        caret_reaches(context.ref, {1, 4})
        RealKeys.key(:key_backspace)
        {:ok, context}
      end

      then_ "the line break and 'd' are gone", context do
        assert wait_until(fn -> snapshot(context.ref).lines == ["abce"] end),
               "the buffer is #{inspect(snapshot(context.ref).lines)}"

        {:ok, context}
      end
    end
  end
end
