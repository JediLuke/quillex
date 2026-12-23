defmodule Quillex.CtrlNFromAFieldTypesIntoTheNewBufferSpex do
  @moduledoc """
  QA B-339: Ctrl+N pressed while the find bar or the project search pane
  held the keyboard opened a new empty tab, but the keyboard stayed in the
  field: the next keys went on into the query (`ell` + `abc` → `ellabc`) and
  the new document stayed empty, so a Save As right after wrote an empty
  file. In Sublime the new file takes the keyboard. Real keys throughout.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  defp type(text), do: text |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))

  defp active_lines do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot.lines
  end

  defp wait_for_lines(expected, attempts \\ 30) do
    cond do
      active_lines() == expected -> true
      attempts == 0 -> false
      true -> Process.sleep(50) && wait_for_lines(expected, attempts - 1)
    end
  end

  defp new_buffer_then_type(context) do
    before = Quillex.Buffer.active()
    RealKeys.letter("n", [:ctrl])
    Process.sleep(500)
    refute Quillex.Buffer.active() == before, "Ctrl+N opened no new buffer"
    type("abc")
    {:ok, context}
  end

  spex "Ctrl+N from a field hands the keyboard to the new document",
    tags: [:phase_251, :keyboard, :tabs, :search, :focus, :regression] do
    scenario "from the find bar" do
      given_ "the find bar holds the keyboard with a query typed", context do
        AppReset.reset!()
        Process.sleep(300)
        type("hello")
        RealKeys.letter("f", [:ctrl])
        Process.sleep(500)
        type("ell")
        Process.sleep(300)
        assert Query.text_visible?("Aa"), "setup: the find bar did not open"
        {:ok, context}
      end

      when_ "Ctrl+N is pressed and abc typed", context do
        new_buffer_then_type(context)
      end

      then_ "abc is in the new document, not the query", context do
        assert wait_for_lines(["abc"]),
               "the new buffer holds #{inspect(active_lines())}: the keys stayed in the find bar"

        refute Query.text_visible?("ellabc"), "abc was typed into the find query"
        {:ok, context}
      end
    end

    scenario "from the project search pane" do
      given_ "the project pane holds the keyboard with a query typed", context do
        RealKeys.key(:key_esc)
        AppReset.reset_layout!()
        AppReset.reset!()
        Process.sleep(300)
        RealKeys.letter("f", [:ctrl, :shift])
        Process.sleep(700)
        RealKeys.letter("a", [:ctrl])
        type("zqx")
        Process.sleep(300)
        assert Query.text_visible?("zqx"), "setup: the project query was not typed"
        {:ok, context}
      end

      when_ "Ctrl+N is pressed and abc typed", context do
        new_buffer_then_type(context)
      end

      then_ "abc is in the new document, not the query", context do
        assert wait_for_lines(["abc"]),
               "the new buffer holds #{inspect(active_lines())}: the keys stayed in the pane"

        # In two parts, or the search for zqx finds this line and draws it.
        refute Query.text_visible?("zqx" <> "abc"), "abc was typed into the project query"
        {:ok, context}
      end
    end
  end
end
