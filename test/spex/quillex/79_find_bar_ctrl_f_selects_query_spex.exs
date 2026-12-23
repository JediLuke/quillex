defmodule Quillex.FindBarCtrlFSelectsQuerySpex do
  @moduledoc """
  Ctrl+F inside the find bar goes back to the query with its text selected.

  From the document, Ctrl+F seeds the query and selects it, so the next
  character typed starts a new search. From inside the bar (the replacement
  field, or the query itself) the bar only moved the caret back to the query
  and left it where it was, so typing was appended to the old query: "b"
  then Ctrl+F, c gave "bc" (QA B-030). Sublime Text selects the find field's
  text on Ctrl+F wherever the caret is.

  The keys are sent the way a keyboard sends them (`RealKeys`).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias ScenicWidgets.SearchBar.State, as: BarState

  defp root_scene, do: :sys.get_state(Process.whereis(Quillex.RootScene))
  defp root_state, do: root_scene().assigns.state

  defp child!(id) do
    {:ok, child} = Scenic.Scene.child(root_scene(), id)
    if is_list(child), do: List.first(child), else: child
  end

  defp bar_state, do: :sys.get_state(child!(:search_bar)).assigns.state

  defp wait_until(predicate, timeout \\ 4_000) do
    deadline = System.monotonic_time(:millisecond) + timeout
    do_wait(predicate, deadline)
  end

  defp do_wait(predicate, deadline) do
    cond do
      predicate.() -> true
      System.monotonic_time(:millisecond) >= deadline -> false
      true -> Process.sleep(50) && do_wait(predicate, deadline)
    end
  end

  defp click_widget(id) do
    state = bar_state()
    w = Enum.find(BarState.widgets(state), &(&1.id == id))
    {fx, fy} = state.frame.pin.point

    Probes.click(trunc(fx + w.x + w.w / 2), trunc(fy + w.y + w.h / 2))
    Process.sleep(600)
  end

  defp type(text) do
    text |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))
    Process.sleep(400)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Ctrl+F from inside the find bar selects the query",
    description: "typing after Ctrl+F replaces the query wherever the caret was",
    tags: [:keyboard, :search, :find] do
    scenario "from the replacement field, then from the query itself" do
      given_ "the replace bar open, query b, x typed as the replacement", context do
        AppReset.reset!()
        {:ok, buf} = Quillex.Buffer.new(%{name: "ctrl_f_bar.txt", data: ["a b c b"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)

        %{x: fx, y: fy} = Quillex.TestHelpers.SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 70), trunc(fy + 16))
        Process.sleep(200)
        RealKeys.letter("h", [:ctrl])
        Process.sleep(900)
        assert root_state().show_search_bar and bar_state().replace_mode

        click_widget(:search_field)
        RealKeys.letter("a", [:ctrl])
        type("b")
        assert wait_until(fn -> bar_state().query == "b" end), "setup: #{inspect(bar_state())}"
        assert wait_until(fn -> bar_state().total_matches == 2 end)

        click_widget(:replace_field)
        type("x")

        assert wait_until(fn -> bar_state().replace_query == "x" end),
               "setup: the replacement should read x, got #{inspect(bar_state().replace_query)}"

        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "Ctrl+F is pressed in the replacement field, then c typed", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        type("c")
        {:ok, context}
      end

      then_ "the query is c, not bc, and the replacement is untouched", context do
        assert wait_until(fn -> bar_state().query == "c" end),
               "typing after Ctrl+F should replace the query, it reads " <>
                 inspect(bar_state().query)

        assert bar_state().focused_field == :search
        assert bar_state().replace_query == "x"
        {:ok, context}
      end

      when_ "Ctrl+F is pressed again in the query, then b typed", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        type("b")
        {:ok, context}
      end

      then_ "the query is b again, and the document is untouched", context do
        assert wait_until(fn -> bar_state().query == "b" end),
               "Ctrl+F in the query should select it, it reads #{inspect(bar_state().query)}"

        assert wait_until(fn -> bar_state().total_matches == 2 end)
        {:ok, snap} = Quillex.Buffer.fetch(context.buf)
        assert snap.lines == ["a b c b"], "the document: #{inspect(snap.lines)}"

        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
