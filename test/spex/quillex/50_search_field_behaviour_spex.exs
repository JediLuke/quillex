defmodule Quillex.SearchFieldBehaviourSpex do
  @moduledoc """
  The search pane's fields are TextFields, and behave like one.

  They used to be hand-rolled: a string and an integer cursor, with just
  enough key handling to type and backspace. Everything else a one-line input
  should do had to be written again here or go missing, and mostly it went
  missing — Ctrl+Backspace deleted a single character, and there was no
  selection and no clipboard at all.

  This is the proof that the reuse is real rather than nominal: none of the
  behaviour below is implemented in the pane.
  """
  use SexySpex

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.RealKeys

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

  defp child!(scene, id) do
    {:ok, child} = Scenic.Scene.child(scene, id)
    if is_list(child), do: List.first(child), else: child
  end

  defp pane_scene, do: :sys.get_state(child!(root_scene(), :project_search_pane))
  defp pane_state, do: pane_scene().assigns.state

  # Looked up fresh and retried: opening or closing the replacement row
  # rebuilds the pane's graph, which builds new field processes. A pid read a
  # moment ago may be gone by the time it is asked anything.
  defp field_state(id, attempts \\ 5) do
    :sys.get_state(child!(pane_scene(), id)).assigns.state
  catch
    :exit, _ when attempts > 1 ->
      Process.sleep(150)
      field_state(id, attempts - 1)
  end

  defp query_text, do: field_state(:search_pane_query_field).lines |> Enum.join()

  defp open_pane do
    Probes.send_keys("f", [:ctrl, :shift])
    Process.sleep(1_200)
  end

  spex "the pane's fields are TextFields" do
    scenario "behaviour the pane never implemented" do
      given_ "the query field holding a phrase", context do
        open_pane()

        assert :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state.show_project_search

        # Clear whatever it was seeded with, then type a phrase of our own.
        Probes.send_keys("a", [:ctrl])
        Process.sleep(200)
        Probes.send_text("hello brave world")
        Process.sleep(700)

        assert query_text() == "hello brave world",
               "typing should reach the field: #{inspect(query_text())}"

        {:ok, context}
      end

      when_ "Ctrl+Backspace is pressed", context do
        Probes.send_keys("backspace", [:ctrl])
        Process.sleep(600)

        {:ok, context}
      end

      then_ "it deletes a word, which the hand-rolled field could not", context do
        assert query_text() == "hello brave ",
               "Ctrl+Backspace should take the whole word: #{inspect(query_text())}"

        {:ok, context}
      end

      then_ "Ctrl+A then a keystroke replaces the lot", context do
        Probes.send_keys("a", [:ctrl])
        Process.sleep(300)
        Probes.send_text("x")
        Process.sleep(500)

        assert query_text() == "x",
               "select-all then type should replace, got #{inspect(query_text())}"

        {:ok, context}
      end

      then_ "and the pane knows what its field contains", context do
        assert wait_until(fn -> pane_state().query == "x" end),
               "the field reports up to the pane: #{inspect(pane_state().query)}"

        {:ok, context}
      end

      then_ "Tab moves the keyboard to the replacement field", context do
        # The replacement row is behind a disclosure now; with it shut there
        # is only one field and nothing for Tab to move to.
        Probes.click_element("search_pane_replace_caret")
        Process.sleep(600)

        assert pane_state().replace_open?,
               "the caret should have opened the replacement row"

        Probes.send_keys("tab", [])
        Process.sleep(600)

        assert pane_state().focused_field == :replace

        # Exactly one field holds the keyboard — the bug this whole session
        # was about, one level further down.
        refute field_state(:search_pane_query_field).focused
        assert field_state(:search_pane_replace_field).focused

        {:ok, context}
      end

      then_ "and typing now lands in the replacement, not the query", context do
        Probes.send_text("zzz")
        Process.sleep(600)

        assert field_state(:search_pane_replace_field).lines |> Enum.join() == "zzz"
        assert query_text() == "x", "the query must not have changed"

        {:ok, context}
      end
    end
  end

  # The same file-backed clipboard 30_clipboard_spex uses, so the paste is
  # deterministic and never reads the developer's real clipboard.
  @clipboard_file "/tmp/quillex_test_clipboard"

  spex "the clipboard reaches the pane's fields" do
    scenario "Ctrl+V pastes into the query, and types nothing" do
      given_ "a phrase on the clipboard and the query field focused", context do
        File.write!(@clipboard_file, "needle in the haystack")

        open_pane()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(300)

        assert field_state(:search_pane_query_field).focused

        {:ok, context}
      end

      when_ "Ctrl+V is pressed, the way the driver reports it", context do
        # A chord arrives twice from a real driver: as the :key it is bound to
        # and again as the codepoint of the letter under the finger. The
        # second one is what used to be typed into the field as a "v".
        Probes.send_keys("v", [:ctrl])
        Probes.send_codepoint("v", [:ctrl])
        Process.sleep(700)

        {:ok, context}
      end

      then_ "the query is the clipboard, with no stray letter", context do
        assert query_text() == "needle in the haystack",
               "Ctrl+V should paste and nothing else: #{inspect(query_text())}"

        assert wait_until(fn -> pane_state().query == "needle in the haystack" end),
               "the pasted text should reach the pane: #{inspect(pane_state().query)}"

        {:ok, context}
      end
    end
  end

  # QA B-011: Ctrl+Shift+H and Edit ▸ Replace in Project gave the keyboard to
  # the replacement field without opening its row. The field had never been
  # built, so everything typed went nowhere.
  defp pane_closed do
    Quillex.TestHelpers.AppReset.reset!()
    Process.sleep(500)
    refute root_scene().assigns.state.show_project_search
  end

  defp type_real(word), do: word |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))

  defp replace_text, do: field_state(:search_pane_replace_field).lines |> Enum.join()

  spex "Replace in Project opens the replacement row" do
    scenario "Ctrl+Shift+H, then typing, fills the replacement field" do
      given_ "the pane closed", context do
        pane_closed()
        {:ok, context}
      end

      when_ "Ctrl+Shift+H is pressed and a word typed", context do
        Probes.send_keys("h", [:ctrl, :shift])
        Process.sleep(1_200)
        type_real("pin")
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the row is open and holds the word", context do
        assert pane_state().replace_open?,
               "Replace in Project must show the replacement field"

        assert replace_text() == "pin"
        {:ok, context}
      end

      then_ "cleanup: the pane closed again, for the scenarios after", context do
        pane_closed()
        {:ok, context}
      end
    end

    scenario "Edit ▸ Replace in Project, by mouse, does the same" do
      given_ "the pane closed", context do
        pane_closed()
        {:ok, context}
      end

      when_ "the menu item is clicked and a word typed", context do
        Probes.click_element("icon_menu_edit")
        Process.sleep(400)
        Probes.click_element("icon_menu_edit_replace_in_project")
        Process.sleep(1_200)
        type_real("pin")
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the row is open and holds the word", context do
        assert pane_state().replace_open?,
               "Replace in Project must show the replacement field"

        assert replace_text() == "pin"
        {:ok, context}
      end

      then_ "cleanup: the pane closed again, for the scenarios after", context do
        pane_closed()
        {:ok, context}
      end
    end
  end
end
