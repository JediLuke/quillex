defmodule Quillex.FindBarClosedForEveryTabSpex do
  @moduledoc """
  Closing the find bar unmarks every buffer it searched, not only the one
  under it.

  With the bar open, a tab switch marks the bar's query in the buffer
  arrived at (B-357, B-358). The buffer left behind kept its marks: close the
  bar from the second tab, and the first still drew its `foo` highlights,
  and its F3 still jumped along a search nobody could see (QA B-359).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  # The bar draws its count as one text, "current/total" (spex 06, QA B-284).
  defp total do
    Enum.find_value(ScriptInspector.extract_rendered_text(), fn text ->
      case Regex.run(~r/^\d+\/(\d+)$/, text) do
        [_, total] -> String.to_integer(total)
        nil -> nil
      end
    end)
  end

  defp cursor(ref) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot.cursor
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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    {:ok, searched} =
      Quillex.Buffer.new(%{name: "b359-searched.txt", data: ["alpha foo", "beta", "foo gamma"]})

    {:ok, other} = Quillex.Buffer.new(%{name: "b359-other.txt", data: ["one", "two"]})

    :ok = Quillex.Buffer.activate(searched)
    Process.sleep(700)

    on_exit(fn ->
      for ref <- [searched, other],
          ref in Quillex.Buffer.list(),
          do: Quillex.Buffer.close(ref, :discard)
    end)

    {:ok, searched: searched, other: other}
  end

  defp click_tab(ref) do
    {:ok, {x, y}} = SemanticProbe.screen_centre("tab_bar_#{ref.uuid}")
    Probes.click(x, y)
    assert wait_until(fn -> Quillex.Buffer.active() == ref end), "the click did not switch tabs"
    Process.sleep(500)
  end

  spex "The find bar closed from another tab",
    description: "Search `foo`, click the other tab, Esc, click back, F3",
    tags: [:search, :find_bar, :tabs, :mouse, :keyboard] do
    scenario "the first buffer is unmarked too" do
      given_ "the find bar counts two `foo`s in the first buffer", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        Probes.send_text("foo")

        assert wait_until(fn -> total() == 2 end),
               "setup: the bar never counted 2, it shows #{inspect(total())}"

        {:ok, context}
      end

      when_ "the other tab is clicked, Esc closes the bar, and the first tab is clicked",
            context do
        click_tab(context.other)
        RealKeys.key(:key_esc)

        assert wait_until(fn -> total() == nil end), "setup: Esc did not close the find bar"

        click_tab(context.searched)
        {:ok, Map.put(context, :caret, cursor(context.searched))}
      end

      then_ "the first buffer holds no search, and F3 does not move its caret", context do
        {:ok, snapshot} = Quillex.Buffer.fetch(context.searched)

        assert snapshot.search.matches == [],
               "the closed bar's matches are still marked: #{inspect(snapshot.search)}"

        RealKeys.key(:key_f3)
        Process.sleep(500)

        assert cursor(context.searched) == context.caret,
               "F3 with the bar closed moved the caret from #{inspect(context.caret)} " <>
                 "to #{inspect(cursor(context.searched))}"

        {:ok, context}
      end
    end
  end
end
