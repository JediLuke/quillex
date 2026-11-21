defmodule Quillex.FieldCtrlHomeEndSpex do
  @moduledoc """
  Ctrl+Home / Ctrl+End move to the start / end of a one-line field.

  In the find bar's query (and Save As's name, the rename box) Ctrl+Home and
  Ctrl+End matched no key clause and did nothing: a letter typed after
  Ctrl+Home went to the end (QA B-192). In the document they go to the
  start / end of the text; a one-line field's text is its one line.
  """
  use SexySpex

  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  defp drawn, do: ScriptInspector.extract_rendered_text()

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

  defp type(word), do: for(<<c <- word>>, do: RealKeys.letter(<<c>>, []))

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> RealKeys.key(:key_esc) end)
    :ok
  end

  spex "Ctrl+Home and Ctrl+End in the find bar's query",
    description: "Type a query, Ctrl+Home, a letter, Ctrl+End, a letter, Ctrl+Shift+Home",
    tags: [:search, :keyboard, :one_line_field] do
    scenario "The caret goes to the query's start and end" do
      given_ "the find bar holds the query \"abcdef\"", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(600)
        type("abcdef")

        assert wait_until(fn -> "abcdef" in drawn() end),
               "the query is not drawn: #{inspect(drawn())}"

        {:ok, context}
      end

      when_ "Ctrl+Home, then x", context do
        RealKeys.chord(:key_home, [:ctrl])
        type("x")
        {:ok, context}
      end

      then_ "x is at the start", context do
        assert wait_until(fn -> "xabcdef" in drawn() end),
               "Ctrl+Home did not move to the start: #{inspect(drawn())}"

        {:ok, context}
      end

      when_ "Ctrl+End, then y", context do
        RealKeys.chord(:key_end, [:ctrl])
        type("y")
        {:ok, context}
      end

      then_ "y is at the end", context do
        assert wait_until(fn -> "xabcdefy" in drawn() end),
               "Ctrl+End did not move to the end: #{inspect(drawn())}"

        {:ok, context}
      end

      when_ "Ctrl+Shift+Home, then q", context do
        RealKeys.chord(:key_home, [:ctrl, :shift])
        type("q")
        {:ok, context}
      end

      then_ "the whole query was selected and q replaced it", context do
        assert wait_until(fn -> "q" in drawn() and "xabcdefy" not in drawn() end),
               "Ctrl+Shift+Home did not select to the start: #{inspect(drawn())}"

        {:ok, context}
      end
    end
  end
end
