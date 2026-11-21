defmodule Quillex.FinderLongQueryStaysInItsFieldSpex do
  @moduledoc """
  A query longer than the Ctrl+P finder's field shows its END inside the
  field, as a text field scrolled to its caret does.

  QA B-335: the query was drawn whole, so a long paste ran past the field and
  the popup and over the editor.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  # The test environment's clipboard is this file (config/test.exs).
  @clipboard "/tmp/quillex_test_clipboard"
  @query String.duplicate("averyveryverylongfilenamequery_", 5) <> "tailend"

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

  defp drawn_query do
    Enum.find(ScriptInspector.extract_rendered_text(), &String.ends_with?(&1, "tailend"))
  end

  spex "A long query stays inside the file finder's field",
    tags: [:phase_249, :file_finder, :layout] do
    scenario "a 162-character name pasted into Ctrl+P" do
      when_ "Ctrl+P and Ctrl+V paste it", context do
        File.write!(@clipboard, @query)
        RealKeys.letter("p", [:ctrl])
        Process.sleep(600)
        RealKeys.letter("v", [:ctrl])
        {:ok, context}
      end

      then_ "the field shows the query's end, not all of it", context do
        assert wait_until(fn -> drawn_query() != nil end),
               "setup: the pasted query's end is not drawn at all"

        shown = drawn_query()

        assert String.length(shown) < String.length(@query),
               "the whole #{String.length(@query)}-character query is drawn: it runs past the field"

        assert String.length(shown) > 20,
               "only #{inspect(shown)} is drawn: the field should hold far more of the query"

        RealKeys.key(:key_esc)
        {:ok, context}
      end
    end
  end
end
