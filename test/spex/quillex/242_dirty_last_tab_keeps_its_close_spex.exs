defmodule Quillex.DirtyLastTabKeepsItsCloseSpex do
  @moduledoc """
  With more tabs than fit, the active tab at the far end is scrolled into
  full view. Typing into it adds its unsaved `*`, which makes the tab wider.
  The bar kept its scroll offset, so the wider tab ran past the bar's edge
  and its × was cut in half, drawn as a `›` (QA B-324).

  Real keystrokes. Asserted on the drawn bounds of the active tab's ×.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, SemanticProbe}

  @extra_tabs 32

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

  # A × the bar has scrolled (even partly) out of view is registered with
  # no size; a whole one is 16 px wide.
  defp close_width(uuid) do
    SemanticProbe.dump("tab_bar_close_" <> uuid).entry.screen_bounds.width
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn -> AppReset.reset!() end)

    :ok
  end

  spex "Typing into the last of many tabs keeps its × in view",
    description: "33 tabs, the last active: type, its * appears, its × stays whole",
    tags: [:tabs, :keyboard, :regression] do
    scenario "the active last tab turns dirty" do
      given_ "more tabs than fit, the last one active and wholly in view", context do
        for _ <- 1..@extra_tabs, do: {:ok, _} = Quillex.Buffer.new(%{})
        assert wait_until(fn -> length(Quillex.Buffer.list()) == @extra_tabs + 1 end)
        Process.sleep(800)
        %{uuid: uuid} = Quillex.Buffer.active()
        assert wait_until(fn -> close_width(uuid) > 0 end), "the active tab's × is not in view"
        {:ok, Map.put(context, :uuid, uuid)}
      end

      when_ "a letter is typed into it", context do
        Probes.send_text("q")
        assert wait_until(fn -> Quillex.Buffer.unsaved?(Quillex.Buffer.active()) end)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "its × is still drawn whole", context do
        assert wait_until(fn -> close_width(context.uuid) > 0 end),
               "the dirty tab's × ran off the bar's edge"

        {:ok, context}
      end
    end
  end
end
