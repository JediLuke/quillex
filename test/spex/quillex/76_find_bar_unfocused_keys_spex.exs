defmodule Quillex.FindBarUnfocusedKeysSpex do
  @moduledoc """
  With the find bar open but the document clicked, keys belong to the
  document alone.

  Clicking the document leaves the find bar on screen but hands the keyboard
  back to the editor. The bar still hears every keystroke (it requests `:key`
  input, and the viewport sends keys to every scene that asked), and its
  Ctrl+Z, Ctrl+Shift+Z and Shift+Enter clauses did not check that it held
  focus. So one Ctrl+Z undid two steps, and Shift+Enter put a newline in the
  document and then jumped to the previous match (QA B-024).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp active_snapshot do
    {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)
    snapshot
  end

  defp bar_state do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, [bar]} = Scenic.Scene.child(root, :search_bar)
    :sys.get_state(bar).assigns.state
  end

  defp click_into_buffer do
    %{x: fx, y: fy} = Quillex.TestHelpers.SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 70), trunc(fy + 16))
    Process.sleep(200)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "The find bar leaves the document's keys alone once the document is clicked",
    description: "Undo, redo and Shift+Enter act once, on the document",
    tags: [:keyboard, :search, :find, :undo] do
    scenario "Ctrl+Z undoes one step, Ctrl+Shift+Z redoes one" do
      given_ "a search for 'foo' open, then the document clicked and XY typed at the end",
             context do
        AppReset.reset!()
        Process.sleep(300)
        click_into_buffer()
        Probes.send_text("foo bar foo")
        Process.sleep(300)
        Probes.send_keys("f", [:ctrl])
        Process.sleep(500)
        Probes.send_keys("a", [:ctrl])
        Probes.send_text("foo")
        Process.sleep(800)
        assert root_state().show_search_bar, "Ctrl+F did not open the find bar"

        click_into_buffer()
        assert root_state().show_search_bar, "clicking the document closed the find bar"
        Probes.send_keys("end", [])
        Process.sleep(100)
        Probes.send_text("XY")
        Process.sleep(300)

        assert active_snapshot().lines == ["foo bar fooXY"],
               "setup: #{inspect(active_snapshot().lines)}"

        {:ok, context}
      end

      when_ "Ctrl+Z is pressed once", context do
        RealKeys.letter("z", [:ctrl])
        Process.sleep(300)
        {:ok, context}
      end

      then_ "only the Y is gone", context do
        assert active_snapshot().lines == ["foo bar fooX"],
               "one Ctrl+Z undid more than one step: #{inspect(active_snapshot().lines)}"

        {:ok, context}
      end

      when_ "Ctrl+Shift+Z is pressed once", context do
        RealKeys.letter("z", [:ctrl, :shift])
        Process.sleep(300)
        {:ok, context}
      end

      then_ "the Y is back, and nothing else changed", context do
        assert active_snapshot().lines == ["foo bar fooXY"],
               "one Ctrl+Shift+Z redid the wrong amount: #{inspect(active_snapshot().lines)}"

        {:ok, context}
      end
    end

    scenario "Shift+Enter in the document is a newline, not a jump to a match" do
      when_ "Shift+Enter is pressed at the end of the line", context do
        Probes.send_keys("end", [])
        Process.sleep(100)
        Probes.send_keys("enter", [:shift])
        Process.sleep(300)
        {:ok, context}
      end

      then_ "a new empty line, with the caret on it", context do
        snapshot = active_snapshot()

        assert snapshot.lines == ["foo bar fooXY", ""],
               "Shift+Enter did not split the line: #{inspect(snapshot.lines)}"

        assert snapshot.cursor == {2, 1},
               "Shift+Enter also moved the caret (to a match?): #{inspect(snapshot.cursor)}"

        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end

    # B-028: with the bar already open and the document clicked, Ctrl+F and
    # Ctrl+H took the keyboard off the document but never gave it to the bar,
    # so the keys typed next went nowhere.
    scenario "Ctrl+F and Ctrl+H from the document hand the keyboard back to the bar" do
      given_ "a search for 'two' open, then the document clicked", context do
        AppReset.reset!()
        Process.sleep(300)
        click_into_buffer()
        Probes.send_text("one two")
        Process.sleep(300)
        Probes.send_keys("f", [:ctrl])
        Process.sleep(500)
        Probes.send_keys("a", [:ctrl])
        Probes.send_text("two")
        Process.sleep(800)
        click_into_buffer()
        assert root_state().show_search_bar, "clicking the document closed the find bar"
        {:ok, context}
      end

      when_ "Ctrl+F is pressed, then 'on' typed; then the document clicked, Ctrl+H, 'q'",
            context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(500)
        RealKeys.letter("o", [])
        RealKeys.letter("n", [])
        Process.sleep(500)
        after_find = bar_state()

        click_into_buffer()
        RealKeys.letter("h", [:ctrl])
        Process.sleep(600)
        RealKeys.letter("q", [])
        Process.sleep(500)

        {:ok, Map.merge(context, %{after_find: after_find, after_replace: bar_state()})}
      end

      then_ "the keys went to the bar's fields, and the document is untouched", context do
        assert context.after_find.query == "on",
               "after Ctrl+F the typing should replace the query, query is " <>
                 inspect(context.after_find.query)

        assert context.after_replace.replace_query == "q",
               "after Ctrl+H the typing should go into the replacement, it reads " <>
                 inspect(context.after_replace.replace_query)

        assert active_snapshot().lines == ["one two"],
               "the document should be untouched: #{inspect(active_snapshot().lines)}"

        {:ok, context}
      end
    end

    # B-029: the bar is still in replace mode from the scenario above. Ctrl+F
    # from the document dropped replace mode in the root (and the row's share
    # of the document's input gate) while the bar went on drawing the row, so
    # a click on the drawn replacement field typed into the document.
    scenario "Ctrl+F from the document over a replace bar leaves replace mode in both" do
      given_ "the replace bar open, then the document clicked", context do
        assert bar_state().replace_mode, "setup: the bar should be in replace mode"
        click_into_buffer()
        {:ok, context}
      end

      when_ "Ctrl+F is pressed", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the bar and the editor agree: plain find, no replacement row", context do
        refute root_state().show_replace, "Ctrl+F should leave replace mode"

        refute bar_state().replace_mode,
               "the root left replace mode but the bar still draws the replacement row"

        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
