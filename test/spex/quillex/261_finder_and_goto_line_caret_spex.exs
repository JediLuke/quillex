defmodule Quillex.FinderAndGotoLineCaretSpex do
  @moduledoc """
  The Ctrl+P file finder and Go to Line have a caret: Left/Right/Home/End
  move it, typing goes in at it and Delete takes the character after it.

  QA B-348: both boxes are drawn by the root scene, which kept only the
  query string, so every one of those keys was dropped: `mx.exs`, Left ×5,
  `i` searched for `mx.exsi`, and Go to Line's `12`, Left, `3` went to
  line 123. In Sublime's Goto Anything and Goto Line, as in every TextField
  in Quillex, the arrows move a caret.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  # The test environment's clipboard is this file (config/test.exs).
  @clipboard "/tmp/quillex_test_clipboard"
  @long_query "headstart_" <> String.duplicate("averyveryverylongfilenamequery_", 5) <> "tailend"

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

  defp taps(key, n), do: Enum.each(1..n, fn _ -> RealKeys.key(key) end)

  defp caret_line do
    {:ok, snapshot} = Quillex.Buffer.fetch(active())
    elem(snapshot.cursor, 0)
  end

  spex "A caret in the file finder and Go to Line",
    tags: [:phase_261, :keyboard, :file_finder, :goto_line] do
    scenario "Ctrl+P: a letter typed after Left goes in at the caret; Home then Delete takes the first" do
      when_ "Ctrl+P, mx.exs, Left ×5, i and Enter are pressed", context do
        RealKeys.letter("p", [:ctrl])
        Process.sleep(600)
        type("mx.exs")
        taps(:key_left, 5)
        type("i")
        Process.sleep(400)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "mix.exs is the active buffer", context do
        assert wait_until(fn -> match?(%{name: "mix.exs"}, active()) end),
               "the i did not go in after the m: the active buffer is #{inspect(active())}"

        {:ok, context}
      end

      when_ "Ctrl+P, zmix.lock, Home, Delete and Enter are pressed", context do
        RealKeys.letter("p", [:ctrl])
        Process.sleep(600)
        type("zmix.lock")
        RealKeys.key(:key_home)
        RealKeys.key(:key_delete)
        Process.sleep(400)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "mix.lock is the active buffer", context do
        assert wait_until(fn -> match?(%{name: "mix.lock"}, active()) end),
               "Home + Delete did not take the z: the active buffer is #{inspect(active())}"

        {:ok, context}
      end
    end

    scenario "Go to Line: Left, Home, End and Delete edit the number where the caret is" do
      given_ "a 300-line buffer", context do
        {:ok, _ref} =
          Quillex.Buffer.new(%{name: "caret-goto.txt", data: Enum.map(1..300, &"line #{&1}")})

        assert wait_until(fn -> match?(%{name: "caret-goto.txt"}, active()) end),
               "setup: the new buffer never became active"

        Process.sleep(400)
        {:ok, context}
      end

      when_ "Ctrl+G, 12, Left, 3 and Enter are pressed", context do
        RealKeys.letter("g", [:ctrl])
        Process.sleep(500)
        digits("12")
        RealKeys.key(:key_left)
        digits("3")
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the caret is on line 132", context do
        assert wait_until(fn -> caret_line() == 132 end),
               "the 3 did not go in before the 2: the caret is on line #{caret_line()}"

        {:ok, context}
      end

      when_ "Ctrl+G, 7, Home, 1, End, 9 and Enter are pressed", context do
        RealKeys.letter("g", [:ctrl])
        Process.sleep(500)
        digits("7")
        RealKeys.key(:key_home)
        digits("1")
        RealKeys.key(:key_end)
        digits("9")
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the caret is on line 179", context do
        assert wait_until(fn -> caret_line() == 179 end),
               "Home/End did not move the caret: the caret is on line #{caret_line()}"

        {:ok, context}
      end

      when_ "Ctrl+G, 45, Home, Delete and Enter are pressed", context do
        RealKeys.letter("g", [:ctrl])
        Process.sleep(500)
        digits("45")
        RealKeys.key(:key_home)
        RealKeys.key(:key_delete)
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the caret is on line 5", context do
        assert wait_until(fn -> caret_line() == 5 end),
               "Delete did not take the 4: the caret is on line #{caret_line()}"

        {:ok, context}
      end
    end

    scenario "Ctrl+P: in a query longer than the field, Home then a letter shows the letter" do
      when_ "a long query is pasted into Ctrl+P, then Home and q are pressed", context do
        File.write!(@clipboard, @long_query)
        RealKeys.letter("p", [:ctrl])
        Process.sleep(600)
        RealKeys.letter("v", [:ctrl])
        Process.sleep(300)
        RealKeys.key(:key_home)
        RealKeys.letter("q", [])
        {:ok, context}
      end

      then_ "the field shows the query's start with the q in front", context do
        drawn = fn ->
          Enum.find(ScriptInspector.extract_rendered_text(), &String.contains?(&1, "veryvery"))
        end

        assert wait_until(fn -> match?("qheadstart_" <> _, drawn.()) end),
               "the field does not show the q typed at the start: it shows #{inspect(drawn.())}"

        RealKeys.key(:key_esc)
        {:ok, context}
      end
    end
  end
end
