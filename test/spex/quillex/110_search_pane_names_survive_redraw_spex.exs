defmodule Quillex.SearchPaneNamesSurviveRedrawSpex do
  @moduledoc """
  The project search pane publishes its buttons by name in the semantic
  layer, which is what a test (or any tool) clicks them by. Every redraw
  cleared all of them and then wrote them back one by one, so a lookup in
  between found no Aa toggle although it never left the screen. Spex 41's
  "The pane's header steers the search" failed on exactly that, now and
  then (QA B-086).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # Looks the toggle up by name, as fast as it can, until told to stop, and
  # reports how many lookups came back empty.
  defp start_finder do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    parent = self()

    spawn_link(fn -> find_loop(viewport, parent, 0, 0) end)
  end

  defp find_loop(viewport, parent, lookups, misses) do
    receive do
      :stop -> send(parent, {:finder, lookups, misses})
    after
      0 ->
        found? =
          match?(
            {:ok, _},
            Scenic.ViewPort.Semantic.find_element(viewport, :search_pane_toggle_case_sensitive)
          )

        find_loop(viewport, parent, lookups + 1, if(found?, do: misses, else: misses + 1))
    end
  end

  defp type_word(word) do
    for <<c <- word>>, do: RealKeys.letter(<<c>>, [])
    :ok
  end

  defp erase(n) do
    for _ <- 1..n, do: RealKeys.key(:key_backspace)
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

  defp toggle_found? do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)

    match?(
      {:ok, _},
      Scenic.ViewPort.Semantic.find_element(viewport, :search_pane_toggle_case_sensitive)
    )
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "The search pane's buttons keep their names while it redraws",
    description: "Type and erase a query in the pane while a tool looks up the Aa toggle",
    tags: [:project_search, :spex_honesty] do
    scenario "Every lookup finds the toggle" do
      given_ "the project search pane is open", context do
        RealKeys.letter("f", [:ctrl, :shift])

        assert wait_until(&toggle_found?/0), "Ctrl+Shift+F should open the search pane"
        {:ok, context}
      end

      when_ "a query is typed and erased while the toggle is looked up", context do
        finder = start_finder()

        for _ <- 1..3 do
          :ok = type_word("needle")
          Process.sleep(300)
          :ok = erase(6)
          Process.sleep(300)
        end

        send(finder, :stop)
        assert_receive {:finder, lookups, misses}, 5_000
        {:ok, Map.merge(context, %{lookups: lookups, misses: misses})}
      end

      then_ "the toggle was there for every lookup", context do
        assert context.lookups > 1_000, "the finder hardly ran: #{context.lookups} lookups"

        assert context.misses == 0,
               "the Aa toggle was missing for #{context.misses} of #{context.lookups} lookups " <>
                 "while the pane redrew"

        {:ok, context}
      end
    end
  end
end
