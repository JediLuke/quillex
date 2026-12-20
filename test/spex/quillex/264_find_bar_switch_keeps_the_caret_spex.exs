defmodule Quillex.FindBarSwitchKeepsTheCaretSpex do
  @moduledoc """
  Switching tabs with the find bar open counts the arriving buffer's matches
  but leaves its caret where it was.

  The bar's query ran again on the arriving buffer as a fresh search, which
  moves the caret onto the next match: a click on a tab threw that tab's
  caret from line 1 to the `foo` on line 3, and its view with it (QA B-358,
  a side effect of B-357). Only typing in the bar, Enter or F3 move the caret.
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
      Quillex.Buffer.new(%{name: "b358-searched.txt", data: ["alpha foo", "beta"]})

    {:ok, arriving} =
      Quillex.Buffer.new(%{name: "b358-arriving.txt", data: ["one", "two", "three foo", "four"]})

    :ok = Quillex.Buffer.activate(searched)
    Process.sleep(700)

    on_exit(fn ->
      for ref <- [searched, arriving],
          ref in Quillex.Buffer.list(),
          do: Quillex.Buffer.close(ref, :discard)
    end)

    {:ok, searched: searched, arriving: arriving}
  end

  spex "A tab switch under the find bar",
    description: "Search `foo` in one buffer, then go to another tab: by a click, then by Ctrl+W",
    tags: [:search, :find_bar, :tabs, :mouse, :keyboard] do
    scenario "the arriving buffer is counted, its caret stays put" do
      given_ "the find bar holds `foo`, and the other buffer's caret is on line 1", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        Probes.send_text("foo")

        assert wait_until(fn -> total() == 1 end),
               "setup: the bar never counted 1, it shows #{inspect(total())}"

        assert cursor(context.arriving) == {1, 1},
               "setup: the other buffer's caret is at #{inspect(cursor(context.arriving))}"

        {:ok, context}
      end

      when_ "its tab is clicked", context do
        {:ok, {x, y}} = SemanticProbe.screen_centre("tab_bar_#{context.arriving.uuid}")
        Probes.click(x, y)

        assert wait_until(fn -> Quillex.Buffer.active() == context.arriving end),
               "the click did not switch to the tab"

        Process.sleep(500)
        {:ok, context}
      end

      then_ "the bar counts its match, and its caret is still on line 1", context do
        assert wait_until(fn -> total() == 1 end),
               "the bar shows #{inspect(total())} over a buffer holding one `foo`"

        assert cursor(context.arriving) == {1, 1},
               "the tab switch moved the caret to #{inspect(cursor(context.arriving))}"

        {:ok, context}
      end

      when_ "the first tab is clicked, and Ctrl+W closes it", context do
        {:ok, {x, y}} = SemanticProbe.screen_centre("tab_bar_#{context.searched.uuid}")
        Probes.click(x, y)

        assert wait_until(fn -> Quillex.Buffer.active() == context.searched end),
               "setup: the click did not switch back"

        Process.sleep(400)
        RealKeys.letter("w", [:ctrl])

        assert wait_until(fn -> Quillex.Buffer.active() == context.arriving end),
               "Ctrl+W did not close the searched buffer"

        Process.sleep(500)
        {:ok, context}
      end

      then_ "the caret the close arrives at is still on line 1", context do
        assert cursor(context.arriving) == {1, 1},
               "closing the tab moved the next one's caret to #{inspect(cursor(context.arriving))}"

        {:ok, context}
      end
    end
  end
end
