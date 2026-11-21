defmodule Quillex.ClosingABackgroundTabKeepsTheBarSpex do
  @moduledoc """
  Closing a background tab leaves the tab bar where it is.

  With more tabs than fit, scroll the bar back to the start and click a
  background tab's ×. The tab closed, and the bar jumped to the active tab at
  the far end (QA B-238): every change to the tab set scrolled the selection
  into view, though the selection had not changed. The next click at the same
  spot then landed on a different tab.

  Real wheel scroll and a real click on the ×. Asserted on where the first
  tab is drawn.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, SemanticProbe}

  @extra_tabs 19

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

  defp tab_x(uuid) do
    case SemanticProbe.screen_centre("tab_bar_" <> uuid) do
      {:ok, {x, _y}} -> x
      _ -> nil
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn -> AppReset.reset!() end)

    :ok
  end

  spex "Closing a background tab keeps the tab bar where it is",
    description: "20 tabs, bar scrolled to the start, × on the 2nd tab: the 1st stays put",
    tags: [:tabs, :mouse, :regression] do
    scenario "close the second tab with the bar scrolled to the start" do
      given_ "more tabs than fit, the last one active, the bar scrolled back to the start",
             context do
        for _ <- 1..@extra_tabs, do: {:ok, _} = Quillex.Buffer.new(%{})
        assert wait_until(fn -> length(Quillex.Buffer.list()) == @extra_tabs + 1 end)
        Process.sleep(500)

        [first, second | _] = Quillex.Buffer.list()

        for _ <- 1..10 do
          Probes.send_scroll(0, 3, 300, 18)
          Process.sleep(50)
        end

        assert wait_until(fn -> (x = tab_x(first.uuid)) && x < 150 end),
               "setup: the bar never scrolled back to the first tab (its centre: #{inspect(tab_x(first.uuid))})"

        {:ok, Map.merge(context, %{first: first, second: second, first_x: tab_x(first.uuid)})}
      end

      when_ "the second tab's × is clicked", context do
        Probes.click_element("tab_bar_close_" <> context.second.uuid)

        assert wait_until(fn ->
                 context.second.uuid not in Enum.map(Quillex.Buffer.list(), & &1.uuid)
               end),
               "setup: the second tab never closed"

        Process.sleep(500)
        {:ok, context}
      end

      then_ "the first tab is still drawn where it was", context do
        assert tab_x(context.first.uuid) == context.first_x,
               "the bar moved: the first tab was at x #{context.first_x}, now #{inspect(tab_x(context.first.uuid))}"

        {:ok, context}
      end
    end
  end
end
