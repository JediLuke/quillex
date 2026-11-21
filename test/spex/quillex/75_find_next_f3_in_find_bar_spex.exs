defmodule Quillex.FindNextF3InFindBarSpex do
  @moduledoc """
  F3 goes to the next match while the find bar holds the keyboard.

  The Edit menu and the help both say Find Next is F3. The editor's own F3
  binding only runs while the editor has focus, and Ctrl+F gives focus to the
  find bar, whose catch-all clause dropped every key it did not know. So F3
  did nothing at exactly the moment someone is searching (QA B-022). Shift+F3
  is the previous match, as in Sublime Text, beside the bar's Shift+Enter.

  The keys are sent the way a keyboard sends them: the modifier goes down,
  F3 is pressed and released carrying it, then the modifier comes up. F3 has
  no codepoint.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Tools
  alias Quillex.TestHelpers.AppReset

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp active_snapshot do
    {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)
    snapshot
  end

  defp click_into_buffer do
    %{x: fx, y: fy} = Quillex.TestHelpers.SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 70), trunc(fy + 16))
    Process.sleep(200)
  end

  defp f3(mods) do
    Enum.each(mods, fn :shift ->
      {:ok, :sent} = Tools.send_input({:key, {:key_leftshift, 1, []}})
    end)

    {:ok, :sent} = Tools.send_input({:key, {:key_f3, 1, mods}})
    {:ok, :sent} = Tools.send_input({:key, {:key_f3, 0, mods}})

    Enum.each(mods, fn :shift ->
      {:ok, :sent} = Tools.send_input({:key, {:key_leftshift, 0, mods}})
    end)

    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "F3 and Shift+F3 step through matches from the find bar",
    description: "Find Next works by its advertised key while the bar is focused",
    tags: [:keyboard, :search, :find] do
    scenario "F3, F3, then Shift+F3 with the find bar focused" do
      given_ "three matches of 'foo', the find bar open on the first", context do
        AppReset.reset!()
        Process.sleep(300)
        click_into_buffer()
        Probes.send_text("foo x foo y foo")
        Process.sleep(300)
        Probes.send_keys("home", [:ctrl])
        Process.sleep(200)
        Probes.send_keys("f", [:ctrl])
        Process.sleep(500)
        assert root_state().show_search_bar, "Ctrl+F did not open the find bar"
        Probes.send_keys("a", [:ctrl])
        Process.sleep(100)
        Probes.send_text("foo")
        Process.sleep(800)

        snapshot = active_snapshot()
        assert length(snapshot.search.matches) == 3, "setup: #{inspect(snapshot.search)}"
        assert snapshot.cursor == {1, 1}, "setup: the caret is at #{inspect(snapshot.cursor)}"
        {:ok, context}
      end

      when_ "F3 is pressed", context do
        f3([])
        {:ok, context}
      end

      then_ "the caret is on the second match", context do
        assert active_snapshot().cursor == {1, 7},
               "F3 did not move to the next match: caret at #{inspect(active_snapshot().cursor)}"

        assert root_state().show_search_bar, "F3 closed the find bar"
        {:ok, context}
      end

      when_ "F3 is pressed again", context do
        f3([])
        {:ok, context}
      end

      then_ "the caret is on the third match", context do
        assert active_snapshot().cursor == {1, 13},
               "the second F3 did not move on: caret at #{inspect(active_snapshot().cursor)}"

        {:ok, context}
      end

      when_ "Shift+F3 is pressed", context do
        f3([:shift])
        {:ok, context}
      end

      then_ "the caret is back on the second match, and the text is untouched", context do
        snapshot = active_snapshot()

        assert snapshot.cursor == {1, 7},
               "Shift+F3 did not go back a match: caret at #{inspect(snapshot.cursor)}"

        assert snapshot.lines == ["foo x foo y foo"],
               "stepping through matches changed the text: #{inspect(snapshot.lines)}"

        {:ok, context}
      end
    end

    # Since QA B-133, F3 goes on from the caret, not from the match last visited.
    # The click lands inside the first "foo x", so one F3 is the second match:
    # the stored index (third match) or a doubled F3 (B-024) both give {1, 13}.
    scenario "F3 after clicking back into the document moves exactly one match" do
      given_ "the bar still open on the second match, and the document clicked", context do
        assert active_snapshot().search.current_index == 1,
               "setup: #{inspect(active_snapshot().search)}"

        click_into_buffer()
        assert root_state().show_search_bar, "clicking the document closed the find bar"
        {1, col} = active_snapshot().cursor

        assert col in 2..6,
               "setup: the click did not land between the first two matches: col #{col}"

        {:ok, context}
      end

      when_ "F3 is pressed", context do
        f3([])
        {:ok, context}
      end

      then_ "the next match after the caret, exactly one step", context do
        assert active_snapshot().cursor == {1, 7},
               "F3 from the document did not land on the next match after the caret " <>
                 "(two answers skip one): caret at #{inspect(active_snapshot().cursor)}"

        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
