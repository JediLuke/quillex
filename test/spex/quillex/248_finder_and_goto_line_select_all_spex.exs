defmodule Quillex.FinderAndGotoLineSelectAllSpex do
  @moduledoc """
  Ctrl+A selects the query of the Ctrl+P file finder and of Go to Line, so
  the next key replaces it; Ctrl+Backspace there takes a word.

  QA B-334: both boxes are drawn by the root scene, not TextFields. Ctrl+A
  did nothing, so a name or number typed after it was APPENDED to the old
  one (`zzzzmix.exs`, `924`), and Ctrl+Backspace took one character. In
  Sublime, and in every TextField in Quillex, Ctrl+A selects all and
  Ctrl+Backspace deletes a word.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, RealKeys}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp active, do: Quillex.Buffer.active()

  # A digit as a keyboard sends it: the key, then its codepoint.
  defp digits(text) do
    text
    |> String.graphemes()
    |> Enum.each(&RealKeys.key(String.to_atom("key_" <> &1), &1))
  end

  defp type(text), do: text |> String.graphemes() |> Enum.each(&type_char/1)
  defp type_char("."), do: RealKeys.key(:key_dot, ".")
  defp type_char(c), do: RealKeys.letter(c, [])

  defp caret_line do
    {:ok, snapshot} = Quillex.Buffer.fetch(active())
    elem(snapshot.cursor, 0)
  end

  spex "Ctrl+A and Ctrl+Backspace in the file finder and Go to Line",
    tags: [:phase_248, :keyboard, :file_finder, :goto_line] do
    scenario "Ctrl+P: a name typed after Ctrl+A replaces the old query" do
      when_ "Ctrl+P, zzzz, Ctrl+A, mix.exs and Enter are pressed", context do
        RealKeys.letter("p", [:ctrl])
        Process.sleep(600)
        type("zzzz")
        RealKeys.letter("a", [:ctrl])
        type("mix.exs")
        Process.sleep(400)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "mix.exs is the active buffer", context do
        assert wait_until(fn -> match?(%{name: "mix.exs"}, active()) end),
               "the query was not replaced: the active buffer is #{inspect(active())}"

        {:ok, context}
      end
    end

    scenario "Go to Line: Ctrl+A then a number, and Ctrl+Backspace, start the number again" do
      given_ "a 30-line buffer with the caret on line 1", context do
        {:ok, _ref} =
          Quillex.Buffer.new(%{name: "select-goto.txt", data: Enum.map(1..30, &"line #{&1}")})

        assert wait_until(fn -> match?(%{name: "select-goto.txt"}, active()) end),
               "setup: the new buffer never became active"

        Process.sleep(400)
        {:ok, context}
      end

      when_ "Ctrl+G, 9, Ctrl+A, 24 and Enter are pressed", context do
        RealKeys.letter("g", [:ctrl])
        Process.sleep(500)
        digits("9")
        RealKeys.letter("a", [:ctrl])
        digits("24")
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the caret is on line 24", context do
        assert wait_until(fn -> caret_line() == 24 end),
               "Ctrl+A did not select the 9: the caret is on line #{caret_line()}"

        {:ok, context}
      end

      when_ "Ctrl+G, 1999, Ctrl+Backspace, 7 and Enter are pressed", context do
        RealKeys.letter("g", [:ctrl])
        Process.sleep(500)
        digits("1999")
        RealKeys.chord(:key_backspace, [:ctrl])
        digits("7")
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the caret is on line 7", context do
        assert wait_until(fn -> caret_line() == 7 end),
               "Ctrl+Backspace did not take the word: the caret is on line #{caret_line()}"

        {:ok, context}
      end
    end
  end
end
