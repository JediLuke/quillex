defmodule Quillex.EscOnSaveAsKeepsTheFindBarSpex do
  @moduledoc """
  Esc on Save As closes Save As, and only Save As: a find bar that was open
  underneath stays open, query and all.

  Before, one Esc closed both (QA B-216). The find bar reads Esc itself even
  when it does not hold the keyboard (so that Esc closes it after a click in
  the document), and the Save As name box does not capture the keyboard, so
  the same Esc that cancelled the dialog also closed the bar.

  Real key events. Asserted on what the screen shows and through
  `Quillex.Buffer`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.{Probes, Query}
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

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

  defp active do
    {:ok, buf} = Quillex.Buffer.fetch(Quillex.Buffer.active_buf())
    buf
  end

  # The bar's query is its own text primitive; the document line is "alpha".
  defp query_drawn?, do: "lph" in ScriptInspector.extract_rendered_text()

  # One round: the bar up with a query, Save As opened over it by the given
  # route, one Esc. True when the dialog went and the bar stayed.
  defp esc_closes_only_save_as?(route) do
    AppReset.reset!()
    Enum.each(~w(a l p h a), &RealKeys.letter(&1, []))
    true = wait_until(fn -> active().lines == ["alpha"] end)
    RealKeys.letter("f", [:ctrl])
    Process.sleep(400)
    Enum.each(~w(l p h), &RealKeys.letter(&1, []))
    true = wait_until(&query_drawn?/0)

    case route do
      :keyboard ->
        RealKeys.letter("s", [:ctrl, :shift])

      :menu ->
        Probes.click_element("icon_menu_file")
        Process.sleep(300)
        Probes.click_element("icon_menu_file_save_as")
    end

    true = wait_until(fn -> Query.text_visible?("File name:") end)
    Process.sleep(600)
    RealKeys.key(:key_esc)
    true = wait_until(fn -> not Query.text_visible?("File name:") end)
    Process.sleep(500)
    query_drawn?()
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "Esc on Save As leaves the find bar open",
    description: "Find bar up, Ctrl+Shift+S, Esc: the dialog closes, the bar stays",
    tags: [:search, :save_as, :keyboard, :escape, :regression] do
    scenario "one Esc closes one layer" do
      given_ "a document, the find bar holding a query, Save As opened over it", context do
        AppReset.reset!()
        Enum.each(~w(a l p h a), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active().lines == ["alpha"] end)

        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        Enum.each(~w(l p h), &RealKeys.letter(&1, []))
        assert wait_until(&query_drawn?/0), "the find bar did not show the query"
        assert active().lines == ["alpha"], "the query was typed into the document"

        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("File name:") end), "Save As did not open"
        Process.sleep(600)
        {:ok, context}
      end

      when_ "we press Esc once", context do
        RealKeys.key(:key_esc)
        {:ok, context}
      end

      then_ "Save As is gone and the find bar is still up; a second Esc closes it", context do
        assert wait_until(fn -> not Query.text_visible?("File name:") end), "Save As stayed up"
        Process.sleep(500)
        assert query_drawn?(), "the same Esc that cancelled Save As closed the find bar too"
        assert active().lines == ["alpha"]

        RealKeys.key(:key_esc)
        assert wait_until(fn -> not query_drawn?() end), "a second Esc did not close the bar"
        {:ok, context}
      end
    end

    # The Esc reaches the dialog and the bar by two processes, and which of
    # their messages the root heard first decided whether the bar survived:
    # one round in five or so lost it (QA B-262). Round after round, by the
    # shortcut and by the File menu, it must survive every time.
    scenario "every round, by keyboard and by the File menu" do
      given_ "the find bar and Save As, round after round", context do
        {:ok, context}
      end

      when_ "Save As is opened over the bar and Esc pressed, ten times each way", context do
        rounds =
          for route <- [:keyboard, :menu],
              _ <- 1..10,
              do: {route, esc_closes_only_save_as?(route)}

        {:ok, Map.put(context, :rounds, rounds)}
      end

      then_ "the bar outlived every one of them", context do
        lost = for {route, false} <- context.rounds, do: route

        assert lost == [],
               "Esc on Save As also closed the find bar in #{length(lost)} of 20 rounds: #{inspect(lost)}"

        {:ok, context}
      end
    end
  end
end
