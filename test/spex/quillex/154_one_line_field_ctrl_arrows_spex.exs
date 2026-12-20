defmodule Quillex.OneLineFieldCtrlArrowsSpex do
  @moduledoc """
  Ctrl+Left and Ctrl+Right step a word in a one-line field.

  QA B-173: the find bar's fields, like every one-line field, ignored Ctrl on
  the arrows: Ctrl+Left moved one character, and Ctrl+Shift+Left selected
  one. The words are the document's, the ones Ctrl+Backspace already uses.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp rendered?(text), do: text in ScriptInspector.extract_rendered_text()

  defp query_with_q do
    Enum.find(ScriptInspector.extract_rendered_text(), fn text ->
      String.contains?(text, "Q") and
        String.starts_with?(String.replace(text, "Q", ""), "foo bar")
    end)
  end

  # A query typed over whatever the bar opened with (it opens selected).
  defp find_bar_holding(query) do
    RealKeys.letter("f", [:ctrl])
    Process.sleep(800)
    Probes.send_text(query)
    assert wait_until(fn -> rendered?(query) end), "setup: the query never read #{query}"
  end

  defp close_find_bar do
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Ctrl+arrows step a word in the find bar's query",
    description: "type a query, step or select a word with Ctrl(+Shift)+arrows, type",
    tags: [:find, :keyboard, :selection] do
    scenario "Ctrl+Left steps back to the start of the last word" do
      given_ "the find bar holding foo bar baz, the caret at its end", context do
        find_bar_holding("foo bar baz")
        {:ok, context}
      end

      when_ "Ctrl+Left is pressed and Q typed", context do
        RealKeys.chord(:key_left, [:ctrl])
        Process.sleep(200)
        Probes.send_text("Q")
        {:ok, context}
      end

      then_ "Q went in before baz", context do
        assert wait_until(fn -> query_with_q() != nil end), "the typed Q never showed"
        assert query_with_q() == "foo bar Qbaz", "Ctrl+Left did not step a word"
        close_find_bar()
        {:ok, context}
      end
    end

    scenario "Ctrl+Right steps on to the start of the next word" do
      given_ "the find bar holding foo bar baz, the caret at its start", context do
        find_bar_holding("foo bar baz")
        RealKeys.key(:key_home)
        Process.sleep(200)
        {:ok, context}
      end

      when_ "Ctrl+Right is pressed and Q typed", context do
        RealKeys.chord(:key_right, [:ctrl])
        Process.sleep(200)
        Probes.send_text("Q")
        {:ok, context}
      end

      then_ "Q went in before bar", context do
        assert wait_until(fn -> query_with_q() != nil end), "the typed Q never showed"
        assert query_with_q() == "foo Qbar baz", "Ctrl+Right did not step a word"
        close_find_bar()
        {:ok, context}
      end
    end

    scenario "Ctrl+Shift+Left selects the last word" do
      given_ "the find bar holding foo bar baz, the caret at its end", context do
        find_bar_holding("foo bar baz")
        {:ok, context}
      end

      when_ "Ctrl+Shift+Left is pressed and Q typed", context do
        RealKeys.chord(:key_left, [:ctrl, :shift])
        Process.sleep(200)
        Probes.send_text("Q")
        {:ok, context}
      end

      then_ "Q replaced baz", context do
        assert wait_until(fn -> query_with_q() != nil end), "the typed Q never showed"
        assert query_with_q() == "foo bar Q", "Ctrl+Shift+Left did not select a word"
        close_find_bar()
        {:ok, context}
      end
    end
  end
end
