defmodule Quillex.FindOptionsSpex do
  @moduledoc """
  Match Case and Use Regular Expression, in the ordinary find.

  The project-search pane has had both since it was written. The find bar
  had neither, so the same question asked of one buffer and of the whole
  project got two different answers — and the plain find could not be made
  to match `foo(` literally or `f.o` as a pattern at all.
  """
  use SexySpex

  alias ScenicMcp.Probes
  alias ScenicWidgets.SearchBar.State, as: BarState

  setup_all do
    case Application.ensure_all_started(:quillex) do
      {:ok, _} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
    end

    Process.sleep(1_500)
    Quillex.TestHelpers.AppReset.reset!()
    Process.sleep(500)
    :ok
  end

  defp root_scene, do: :sys.get_state(Process.whereis(Quillex.RootScene))
  defp root_state, do: root_scene().assigns.state

  defp child!(id) do
    {:ok, child} = Scenic.Scene.child(root_scene(), id)
    if is_list(child), do: List.first(child), else: child
  end

  defp bar_state, do: :sys.get_state(child!(:search_bar)).assigns.state

  defp field_pid do
    bar = :sys.get_state(child!(:search_bar))
    {:ok, c} = Scenic.Scene.child(bar, :search_bar_query_field)
    if is_list(c), do: List.first(c), else: c
  end

  defp pane_state, do: :sys.get_state(child!(:buffer_pane)).assigns.state

  defp matches, do: pane_state().search_matches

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

  # The toggles are drawn from State.widgets/1, so their rectangles are known
  # rather than guessed — click the middle of the one we mean.
  defp click_widget(id) do
    state = bar_state()
    w = Enum.find(BarState.widgets(state), &(&1.id == id))
    {fx, fy} = state.frame.pin.point

    Probes.click(trunc(fx + w.x + w.w / 2), trunc(fy + w.y + w.h / 2))
    Process.sleep(600)
  end

  # Select all, then type over it. This is the whole point of the fields being
  # TextFields: Ctrl+A did nothing in this bar until they were, and clearing
  # it meant a fistful of backspaces.
  defp set_query(text) do
    Probes.send_keys("a", [:ctrl])
    Process.sleep(200)
    Probes.send_text(text)
    Process.sleep(400)

    assert wait_until(fn -> bar_state().query == text end),
           "the field should hold #{inspect(text)}, got #{inspect(bar_state().query)}"
  end

  spex "the find bar can match case and match patterns" do
    scenario "the same query, three ways" do
      given_ "a buffer with mixed case, and the find bar open on it", context do
        {:ok, buf} =
          Quillex.Buffer.new(%{
            name: "options.txt",
            data: ["Hello hello HELLO", "world"]
          })

        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)

        Probes.send_keys("f", [:ctrl])
        Process.sleep(900)
        assert root_state().show_search_bar

        set_query("hello")

        assert wait_until(fn -> length(matches()) == 3 end),
               "a plain find is case-insensitive, so all three should match: " <>
                 inspect(matches())

        {:ok, context}
      end

      when_ "Match Case is turned on", context do
        click_widget({:toggle, :case_sensitive})

        assert bar_state().case_sensitive, "the toggle should be lit"

        {:ok, context}
      end

      then_ "only the exact spelling matches, without retyping the query", context do
        assert wait_until(fn -> length(matches()) == 1 end),
               "only the lower-case one should survive: #{inspect(matches())}"

        assert root_state().search_opts[:case_sensitive]

        {:ok, context}
      end

      then_ "and Use Regular Expression makes the query a pattern", context do
        click_widget({:toggle, :case_sensitive})
        assert wait_until(fn -> length(matches()) == 3 end)

        click_widget({:toggle, :regex})
        assert bar_state().regex

        set_query("h.llo")

        assert wait_until(fn -> length(matches()) == 3 end),
               "h.llo should match all three spellings: #{inspect(matches())}"

        {:ok, context}
      end

      then_ "a pattern that does not compile is survivable", context do
        # Every keystroke runs a search, so a pattern is INVALID for most of
        # the time it is being typed — "h", "h*", "h**" in turn. What matters
        # is that none of that takes the editor down. (That an invalid pattern
        # matches nothing is asserted where it can be asserted precisely:
        # against the reducer, not against whichever keystroke's result
        # happens to land last.)
        set_query("h**")

        assert root_state().show_search_bar, "the bar should still be there"
        assert Process.alive?(child!(:buffer_pane)), "and so should the editor"

        # And it still works afterwards.
        set_query("hello")

        assert wait_until(fn -> length(matches()) == 3 end),
               "the find should still work after an invalid pattern: #{inspect(matches())}"

        {:ok, context}
      end
    end

    # B-023: a capture group made every match raise inside the buffer. The
    # find itself was rejected (0 matches), and once a grouped pattern that
    # matched nothing was stored, the edit that created a match crashed the
    # buffer process, which came back holding none of what had been typed.
    scenario "a pattern with a group matches, and editing under it is safe" do
      given_ "a buffer, and the find bar open with patterns on", context do
        {:ok, buf} = Quillex.Buffer.new(%{name: "groups.txt", data: ["abc zz def"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)

        Probes.send_keys("f", [:ctrl])
        Process.sleep(900)
        assert root_state().show_search_bar
        unless bar_state().regex, do: click_widget({:toggle, :regex})
        assert bar_state().regex

        {:ok, Map.put(context, :buf, buf)}
      end

      then_ "a grouped pattern finds what the bare one would", context do
        set_query("(zz)")

        assert wait_until(fn -> matches() == [{1, 5, "zz"}] end),
               "(zz) should match the zz in \"abc zz def\": #{inspect(matches())}"

        {:ok, context}
      end

      when_ "a grouped pattern that matches nothing yet, then typing a match", context do
        set_query("(qq)")
        assert wait_until(fn -> matches() == [] end)

        %{x: fx, y: fy} = Quillex.TestHelpers.SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 70), trunc(fy + 16))
        Process.sleep(200)
        Probes.send_keys("end", [])
        Probes.send_text(" qq")
        Process.sleep(600)

        {:ok, context}
      end

      then_ "the text is kept and the new match is found", context do
        assert wait_until(fn ->
                 {:ok, snap} = Quillex.Buffer.fetch(context.buf)
                 snap.lines == ["abc zz def qq"]
               end),
               "the typed text should be in the buffer: " <>
                 inspect(elem(Quillex.Buffer.fetch(context.buf), 1).lines)

        assert wait_until(fn -> matches() == [{1, 12, "qq"}] end),
               "the edit should add a match: #{inspect(matches())}"

        {:ok, context}
      end
    end

    scenario "the bar says what its buttons do" do
      then_ "every button carries a tooltip", context do
        labelled =
          BarState.widgets(bar_state())
          |> Enum.filter(& &1.tooltip)
          |> Enum.map(& &1.id)

        for id <- [
              :toggle_replace,
              {:toggle, :case_sensitive},
              {:toggle, :regex},
              :prev,
              :next,
              :close
            ] do
          assert id in labelled, "#{inspect(id)} should explain itself"
        end

        {:ok, context}
      end

      then_ "hovering one shows it", context do
        state = bar_state()
        w = Enum.find(BarState.widgets(state), &(&1.id == :close))
        {fx, fy} = state.frame.pin.point

        Probes.send_mouse_move(trunc(fx + w.x + w.w / 2), trunc(fy + w.y + w.h / 2))
        Process.sleep(500)

        assert wait_until(fn -> bar_state().hovered == :close end),
               "the close button should be hovered: #{inspect(bar_state().hovered)}"

        assert ScenicMcp.Query.text_visible?("Close"),
               "its tooltip should be on screen"

        {:ok, context}
      end
    end

    # B-025: a status message ("Applied undo") rebuilds the root graph, and
    # with it the find bar. The new bar said 0/0 over highlighted matches and
    # drew both toggles off, while the search went on using them.
    scenario "a status message leaves the count and the toggles alone" do
      given_ "Match Case and Regex on, two matches, and the document clicked", context do
        {:ok, buf} = Quillex.Buffer.new(%{name: "status.txt", data: ["a.c abc ABC x"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)

        Probes.send_keys("f", [:ctrl])
        Process.sleep(900)
        assert root_state().show_search_bar
        unless bar_state().case_sensitive, do: click_widget({:toggle, :case_sensitive})
        unless bar_state().regex, do: click_widget({:toggle, :regex})
        assert bar_state().case_sensitive and bar_state().regex
        set_query("a.c")

        assert wait_until(fn -> length(matches()) == 2 and bar_state().total_matches == 2 end),
               "a.c, case-sensitive, should match a.c and abc only: #{inspect(matches())}"

        %{x: fx, y: fy} = Quillex.TestHelpers.SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 70), trunc(fy + 16))
        Process.sleep(200)
        Probes.send_keys("end", [])
        Probes.send_text("Z")
        Process.sleep(400)

        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "Ctrl+Z puts up a status message", context do
        Probes.send_keys("z", [:ctrl])

        assert wait_until(fn -> root_state().status_message != nil end),
               "undo should report itself in the status bar"

        Process.sleep(600)
        {:ok, context}
      end

      then_ "the bar still counts the matches and still shows both options on", context do
        {:ok, snap} = Quillex.Buffer.fetch(context.buf)
        assert snap.lines == ["a.c abc ABC x"], "setup: #{inspect(snap.lines)}"
        assert length(matches()) == 2, "the search should still match: #{inspect(matches())}"

        bar = bar_state()

        assert bar.total_matches == 2 and bar.current_match > 0,
               "the bar should still say n/2, says #{bar.current_match}/#{bar.total_matches}"

        assert bar.case_sensitive, "Match Case is still in force, so it should be drawn on"
        assert bar.regex, "Regex is still in force, so it should be drawn on"

        {:ok, context}
      end
    end

    # B-027: the same rebuild re-created the bar on a status message appearing
    # AND on it clearing by itself 8s later. The replacement being typed was
    # wiped each time, and the next key went to the query field instead,
    # overwriting the search.
    scenario "typing a replacement survives a status message coming and going" do
      given_ "the replace bar open, xy typed as the replacement", context do
        # The scenario above leaves its message up; both edges are tested here.
        assert wait_until(fn -> root_state().status_message == nil end, 10_000)

        {:ok, buf} = Quillex.Buffer.new(%{name: "replace_status.txt", data: ["a b c b"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)

        Probes.send_keys("h", [:ctrl])
        Process.sleep(900)
        assert root_state().show_search_bar and bar_state().replace_mode
        # Clicked, not trusted to Ctrl+H: the bar is still open from the
        # scenario above, and Ctrl+H from the document then leaves the keyboard
        # with nobody (B-028).
        click_widget(:search_field)
        set_query("b")
        assert wait_until(fn -> bar_state().total_matches == 2 end)

        click_widget(:replace_field)
        Quillex.TestHelpers.RealKeys.letter("x", [])
        Quillex.TestHelpers.RealKeys.letter("y", [])

        assert wait_until(fn -> bar_state().replace_query == "xy" end),
               "setup: the replacement should read xy, got #{inspect(bar_state().replace_query)}"

        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "an undo raises a status message, and typing goes on while it clears", context do
        %{x: fx, y: fy} = Quillex.TestHelpers.SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 70), trunc(fy + 16))
        Process.sleep(200)
        Probes.send_keys("end", [])
        Probes.send_text("Z")
        Process.sleep(400)
        Probes.send_keys("z", [:ctrl])

        assert wait_until(fn -> root_state().status_message != nil end),
               "undo should report itself in the status bar"

        Process.sleep(600)
        appeared = bar_state().replace_query

        click_widget(:replace_field)
        Quillex.TestHelpers.RealKeys.letter("q", [])

        assert wait_until(fn -> root_state().status_message == nil end, 10_000),
               "the status message should clear by itself"

        Process.sleep(600)
        Quillex.TestHelpers.RealKeys.letter("r", [])
        Process.sleep(400)

        {:ok, Map.put(context, :appeared, appeared)}
      end

      then_ "every key is in the replacement and the query is untouched", context do
        assert context.appeared == "xy",
               "the replacement should still read xy when the message appears, " <>
                 "read #{inspect(context.appeared)}"

        bar = bar_state()

        assert bar.replace_query == "xyqr",
               "the replacement should read xyqr, reads #{inspect(bar.replace_query)}"

        assert bar.query == "b", "the query should still be b, is #{inspect(bar.query)}"

        {:ok, snap} = Quillex.Buffer.fetch(context.buf)
        assert snap.lines == ["a b c b"], "the document: #{inspect(snap.lines)}"

        # The options outlive the bar and AppReset, so leave them as found:
        # left on, the next spex's plain find matched case-sensitively.
        if bar.case_sensitive, do: click_widget({:toggle, :case_sensitive})
        if bar.regex, do: click_widget({:toggle, :regex})
        refute bar_state().case_sensitive or bar_state().regex
        Probes.send_keys("escape", [])
        Process.sleep(300)

        {:ok, context}
      end
    end
  end
end
