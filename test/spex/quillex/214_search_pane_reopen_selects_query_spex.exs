defmodule Quillex.SearchPaneReopenSelectsQuerySpex do
  @moduledoc """
  Ctrl+Shift+F with the project search pane already open selects the query,
  as it does when the pane first opens and as Ctrl+F does in the find bar.

  The pane dropped the seed as an echo of its own query, so the field kept
  the caret at the end and the next key was appended: `values` + `k`
  searched for `valuesk` (QA B-266).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  defp token, do: "qsf#{:persistent_term.get({__MODULE__, :n})}"
  defp second, do: "w" <> token()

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

  # The pane open on the run's token, typed over whatever the field was
  # seeded with.
  defp open_pane_on_token do
    RealKeys.letter("f", [:ctrl, :shift])
    assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
    Process.sleep(300)
    RealKeys.letter("a", [:ctrl])
    Probes.send_text(token())
    assert wait_until(fn -> Query.text_visible?(token()) end), "the query was not typed"
    Process.sleep(400)
  end

  defp assert_query_replaced do
    assert wait_until(fn -> Query.text_visible?(second()) end),
           "the query does not read #{second()}: #{Query.rendered_text()}"

    refute Query.text_visible?(token() <> second()),
           "the key was appended to the old query: #{token() <> second()}"
  end

  spex "Ctrl+Shift+F into an open pane selects the query",
    description:
      "Pressed again, from the document or the replacement, the next key starts a new search",
    tags: [:project_search, :keyboard, :mouse, :regression] do
    scenario "from the document, clicked while the pane is open" do
      given_ "the pane open on a query, the document clicked", context do
        open_pane_on_token()
        Probes.click(1000, 400)
        Process.sleep(300)
        {:ok, context}
      end

      when_ "the user presses Ctrl+Shift+F and types", context do
        RealKeys.letter("f", [:ctrl, :shift])
        Process.sleep(400)
        Probes.send_text(second())
        {:ok, context}
      end

      then_ "the query is what was typed, not the old query plus it", context do
        assert_query_replaced()
        {:ok, context}
      end
    end

    scenario "from the replacement field" do
      given_ "the pane open on a query, the keyboard in the replacement", context do
        open_pane_on_token()
        RealKeys.letter("h", [:ctrl, :shift])

        assert wait_until(fn -> Query.text_visible?("Replace with") end),
               "the replace row did not open"

        Process.sleep(300)
        {:ok, context}
      end

      when_ "the user presses Ctrl+Shift+F and types", context do
        RealKeys.letter("f", [:ctrl, :shift])
        Process.sleep(400)
        Probes.send_text(second())
        {:ok, context}
      end

      then_ "the query is what was typed, not the old query plus it", context do
        assert_query_replaced()
        # Close the replace row again: the pane's toggles outlive a reset.
        Probes.click_element("search_pane_replace_caret")
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
