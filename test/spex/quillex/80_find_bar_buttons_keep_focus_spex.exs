defmodule Quillex.FindBarButtonsKeepFocusSpex do
  @moduledoc """
  Clicking one of the find bar's buttons leaves the keyboard where it was.

  The field that had the keyboard treated a click on the bar's own Next,
  Replace or Replace All button as a click outside itself and blurred, while
  the bar went on believing it held the keyboard. The next keys reached
  neither field nor the document (QA B-033). In Sublime Text you can click
  Find Next and carry on typing in the find field.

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

  defp open_bar_on(name, line, chord) do
    AppReset.reset!()
    {:ok, buf} = Quillex.Buffer.new(%{name: name, data: [line]})
    :ok = Quillex.Buffer.activate(buf)
    Process.sleep(500)

    %{x: fx, y: fy} = Quillex.TestHelpers.SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 70), trunc(fy + 16))
    Process.sleep(200)
    RealKeys.letter(chord, [:ctrl])
    Process.sleep(900)
    assert root_state().show_search_bar

    click_widget(:search_field)
    RealKeys.letter("a", [:ctrl])
    type("b")
    assert wait_until(fn -> bar_state().query == "b" end), "setup: #{inspect(bar_state())}"
    assert wait_until(fn -> bar_state().total_matches == 2 end)
    buf
  end

  defp lines(buf) do
    {:ok, snap} = Quillex.Buffer.fetch(buf)
    snap.lines
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "The find bar's buttons leave the keyboard in the field",
    description: "typing after a click on Next or Replace All goes on into the field",
    tags: [:mouse, :search, :find, :replace] do
    scenario "Next, clicked from the query" do
      given_ "the find bar open with query b on a b c b", context do
        {:ok, Map.put(context, :buf, open_bar_on("next_keeps_focus.txt", "a b c b", "f"))}
      end

      when_ "the Next button is clicked, then c typed", context do
        click_widget(:next)
        type("c")
        {:ok, context}
      end

      then_ "c went on into the query, and the document is untouched", context do
        assert wait_until(fn -> bar_state().query == "bc" end),
               "typing after Next should reach the query, it reads " <>
                 inspect(bar_state().query)

        assert lines(context.buf) == ["a b c b"]
        {:ok, context}
      end
    end

    scenario "Replace All, clicked from the replacement" do
      given_ "the replace bar open, query b, x typed as the replacement", context do
        buf = open_bar_on("replace_all_keeps_focus.txt", "a b c b", "h")
        assert bar_state().replace_mode

        click_widget(:replace_field)
        type("x")
        assert wait_until(fn -> bar_state().replace_query == "x" end)
        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "Replace All is clicked, then y typed", context do
        click_widget(:replace_all)
        assert wait_until(fn -> lines(context.buf) == ["a x c x"] end)
        type("y")
        {:ok, context}
      end

      then_ "y went on into the replacement, and the document is untouched", context do
        assert wait_until(fn -> bar_state().replace_query == "xy" end),
               "typing after Replace All should reach the replacement, it reads " <>
                 inspect(bar_state().replace_query)

        assert lines(context.buf) == ["a x c x"]

        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
