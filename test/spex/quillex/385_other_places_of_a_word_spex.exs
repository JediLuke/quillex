defmodule Quillex.OtherPlacesOfAWordSpex do
  @moduledoc """
  A word that is selected is lit faintly wherever else it is on the screen; in a
  comparison on the other side too. And with the find bar open, Shift and the wheel
  scroll the text sideways, whether or not it has been clicked.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes
  alias ScenicWidgets.SearchBar.State, as: Bar

  setup_all do
    scratch = start!()
    wide = String.duplicate(" and more of it", 30)
    old = ["needle one needle", "needles too", "third" <> wide, "a needle"]
    ScratchRepo.commit_files(scratch, %{"words.txt" => Enum.join(old, "\n")}, "Words")
    now = List.replace_at(old, 3, "one more needle")
    ScratchRepo.write(scratch, "words.txt", Enum.join(now, "\n"))
    {:ok, scratch: scratch}
  end

  # {line, column} of all that are lit in a pane.
  defp lit(id) do
    graph = :sys.get_state(child_pid(id)).assigns.graph
    for({:occurrence, line, col} <- Map.keys(graph.ids), do: {line, col}) |> Enum.sort()
  end

  defp send_input(input) do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    Scenic.ViewPort.Input.send(viewport, input)
  end

  defp shift(action),
    do: send_input({:key, {:key_leftshift, action, if(action == 1, do: [:shift], else: [])}})

  # Where a character of a pane is on the screen.
  defp at(id, line, col) do
    state = child_state(id)
    {x, y} = child_frame(id).pin.point
    height = ScenicWidgets.TextField.State.line_height(state)
    left = ScenicWidgets.TextField.State.text_x_offset(state)
    letter = ScenicWidgets.TextField.State.string_width(state, "m")

    {x + left + (col - 0.5) * letter - state.scroll.offset_x,
     y + (line - 0.5) * height - state.scroll.offset_y}
  end

  defp child_frame(id), do: child_state(id).frame

  defp double_click(id, line, col) do
    {x, y} = at(id, line, col)
    Probes.click(x, y)
    Probes.click(x, y)
  end

  defp picture(name) do
    if folder = System.get_env("VCS_PICTURES") do
      Process.sleep(300)
      {_, 0} = System.cmd("xwd", ["-root", "-silent", "-out", "#{folder}/385_#{name}.xwd"])
    end
  end

  # With the bar open and the keyboard in it.
  defp sideways(id) do
    {x, y} = point_in(id)
    Probes.send_mouse_move(x, y)
    before = offsets(child_state(id))
    shift(1)
    for _ <- 1..3, do: send_input({:cursor_scroll, {{0, -1}, {x, y}}})
    assert wait_until(fn -> offsets(child_state(id)).offset_x > before.offset_x end)
    assert offsets(child_state(id)).offset_y == before.offset_y
    for _ <- 1..30, do: send_input({:cursor_scroll, {{0, 1}, {x, y}}})
    assert wait_until(fn -> offsets(child_state(id)).offset_x == 0 end)
    shift(0)
  end

  defp find(word) do
    Probes.send_keys("f", [:ctrl])
    assert wait_until(fn -> root_state().show_search_bar end)
    settle()
    Probes.send_text(word)
    assert wait_until(fn -> length(working().search_matches) > 1 end)
    press_next()
    settle()
  end

  defp press_next do
    bar = child_state(:search_bar)
    {x, y} = bar.frame.pin.point
    next = Enum.find(Bar.widgets(bar), &(&1.id == :next))
    Probes.click(x + next.x + next.w / 2, y + next.y + next.h / 2)
  end

  defp toggle_matching_words do
    open_menu("view")
    Probes.click_element("icon_menu_view_matching_words")
    Probes.send_keys("escape", [])
    settle()
  end

  spex "Other places of a selected word" do
    scenario "a file by itself" do
      then_ "a double click on a word lights the others, whole words only", context do
        path = ScratchRepo.path(context.scratch, "words.txt")
        {:ok, ref} = Quillex.Buffer.open(%{filepath: path})
        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        settle()
        double_click(:buffer_pane, 1, 2)
        assert wait_until(fn -> lit(:buffer_pane) == [{1, 12}, {4, 10}] end)
        picture("alone")
        {:ok, context}
      end

      then_ "the View menu turns that off and on", context do
        toggle_matching_words()
        assert wait_until(fn -> lit(:buffer_pane) == [] end)
        refute Quillex.RadixCache.ViewStore.get_state().highlight_matching_words
        toggle_matching_words()
        assert wait_until(fn -> lit(:buffer_pane) == [{1, 12}, {4, 10}] end)
        {:ok, context}
      end

      then_ "a click elsewhere puts them out", context do
        {x, y} = at(:buffer_pane, 2, 10)
        Probes.click(x, y)
        assert wait_until(fn -> lit(:buffer_pane) == [] end)
        {:ok, context}
      end

      then_ "with the find bar open Shift and the wheel go sideways", context do
        find("needle")
        sideways(:buffer_pane)
        Probes.send_keys("escape", [])
        assert wait_until(fn -> not root_state().show_search_bar end)
        {:ok, context}
      end
    end

    scenario "side by side" do
      then_ "the word is lit on both, from either", context do
        enter!()
        show!("words.txt")
        settle()
        double_click(:buffer_pane, 1, 2)
        assert wait_until(fn -> lit(:buffer_pane) == [{1, 12}, {4, 10}] end)
        assert wait_until(fn -> lit(:base_pane) == [{1, 1}, {1, 12}, {4, 3}] end)
        picture("both")
        double_click(:base_pane, 1, 9)
        assert wait_until(fn -> lit(:base_pane) == [] end)
        assert wait_until(fn -> lit(:buffer_pane) == [{1, 8}, {4, 1}] end)
        {:ok, context}
      end

      then_ "and Shift and the wheel go sideways there too while Find is open", context do
        find("needle")
        for id <- [:buffer_pane, :base_pane], do: sideways(id)
        Probes.send_keys("escape", [])
        {:ok, context}
      end

      then_ "without the comparison only what is selected here counts", context do
        leave!()
        settle()
        {x, y} = at(:buffer_pane, 2, 10)
        Probes.click(x, y)
        assert wait_until(fn -> lit(:buffer_pane) == [] end)
        {:ok, context}
      end
    end
  end
end
