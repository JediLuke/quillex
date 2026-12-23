defmodule Quillex.OneLineFieldShiftHomeEndSpex do
  @moduledoc """
  Shift+Home and Shift+End select in a one-line field.

  QA B-172: the find bar's fields, like every one-line field, took Home and
  End only with no modifier held. With Shift nothing happened: no selection,
  the caret where it was, and the next key typed beside the query instead of
  replacing it. The document always did it right.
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

  spex "Shift+Home and Shift+End select in the find bar's query",
    description: "type a query, select to one end with Shift+Home/End, type over it",
    tags: [:find, :keyboard, :selection] do
    scenario "Shift+Home selects back to the start of the query" do
      given_ "the find bar holding abcd, the caret at its end", context do
        find_bar_holding("abcd")
        {:ok, context}
      end

      when_ "Shift+Home is pressed and W typed", context do
        RealKeys.shift(:key_home)
        Process.sleep(200)
        Probes.send_text("W")
        {:ok, context}
      end

      then_ "W replaced the whole query", context do
        assert wait_until(fn -> rendered?("W") or rendered?("abcdW") end),
               "the typed W never showed"

        refute rendered?("abcdW"), "Shift+Home selected nothing: W was appended (abcdW)"
        close_find_bar()
        {:ok, context}
      end
    end

    scenario "Shift+End selects on to the end of the query" do
      given_ "the find bar holding abcd, the caret moved to its start", context do
        find_bar_holding("abcd")
        RealKeys.key(:key_home)
        Process.sleep(200)
        {:ok, context}
      end

      when_ "Shift+End is pressed and V typed", context do
        RealKeys.shift(:key_end)
        Process.sleep(200)
        Probes.send_text("V")
        {:ok, context}
      end

      then_ "V replaced the whole query", context do
        assert wait_until(fn -> rendered?("V") or rendered?("Vabcd") end),
               "the typed V never showed"

        refute rendered?("Vabcd"), "Shift+End selected nothing: V went in first (Vabcd)"
        close_find_bar()
        {:ok, context}
      end
    end
  end
end
