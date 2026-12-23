defmodule Quillex.SearchPaneReplaceRowKeepsCaretSpex do
  @moduledoc """
  Opening the project search pane's replace row leaves the query's caret
  where the user put it.

  The ▸ rebuilt the pane's fields, and the query's new field started with the
  query selected, as when the pane first opens on a seeded query: after End,
  a click on ▸ selected the query again and the next key replaced it, so
  `values` + `x` became `x` (QA B-265).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  defp token, do: "qrc#{:persistent_term.get({__MODULE__, :n})}"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    # The clock, not `unique_integer`: that restarts small in every VM, and an
    # earlier run's log (inside the project being searched) holds its token.
    :persistent_term.put({__MODULE__, :n}, System.os_time(:microsecond))

    on_exit(fn ->
      RealKeys.key(:key_esc)
      AppReset.reset!()
    end)

    :ok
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

  spex "The replace row keeps the query's caret",
    description: "End in the query, click ▸, type: the key extends the query",
    tags: [:project_search, :mouse, :keyboard, :regression] do
    scenario "the caret after the query, then the replace row opened by mouse" do
      given_ "the pane open with a typed query, the caret moved to its end", context do
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        # The field is seeded with the last query: replace it.
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(token())
        assert wait_until(fn -> Query.text_visible?(token()) end), "the query was not typed"
        Process.sleep(300)
        RealKeys.key(:key_end)
        Process.sleep(200)
        {:ok, context}
      end

      when_ "the user clicks ▸ and types `x`", context do
        Probes.click_element("search_pane_replace_caret")

        assert wait_until(fn -> Query.text_visible?("Replace with") end),
               "the replace row did not open"

        Process.sleep(400)
        RealKeys.letter("x", [])
        {:ok, context}
      end

      then_ "the query reads `<token>x`: the key extended it", context do
        assert wait_until(fn -> Query.text_visible?(token() <> "x") end),
               "the query is not #{token()}x: the key replaced it? #{Query.rendered_text()}"

        {:ok, context}
      end
    end
  end
end
