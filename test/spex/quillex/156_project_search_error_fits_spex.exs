defmodule Quillex.ProjectSearchErrorFitsSpex do
  @moduledoc """
  QA B-049: with Regex on, an invalid pattern in the project search pane put
  its error ("missing closing parenthesis (at position 7)") on the status
  line unclipped: drawn straight through the ‹ › ⚙ ⊘ buttons and off the
  pane's right edge onto the editor. The idle "Search <root>" line was
  already clipped to its slot; the error now is too, keeping its start, the
  part that says what is wrong.

  Regex is switched on and off again by mouse: the toggle outlives the pane
  and `AppReset` does not put it back.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  @message "missing closing"

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  defp click(id) do
    {:ok, {x, y}} = SemanticProbe.screen_centre(id)
    ScenicMcp.Tools.handle_mouse_click(%{"x" => x, "y" => y})
    Process.sleep(400)
  end

  defp error_lines,
    do: Enum.filter(ScriptInspector.extract_rendered_text(), &String.starts_with?(&1, @message))

  spex "An invalid regex's error fits the project pane's status line",
    tags: [:project_search, :mouse, :layout] do
    scenario "Regex on, then a pattern with an open parenthesis" do
      given_ "the project search pane open with Regex switched on by mouse", context do
        RealKeys.letter("f", [:ctrl, :shift])

        assert wait_until(fn ->
                 :search_pane_toggle_regex in SemanticProbe.ids(~r/search_pane_toggle/).index
               end),
               "setup: Ctrl+Shift+F did not open the project search pane"

        click("search_pane_toggle_regex")
        {:ok, context}
      end

      when_ "the query is replaced by needle(", context do
        click("search_pane_field_query")
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("needle(")
        {:ok, context}
      end

      then_ "the error is drawn clipped to the line, not run off the pane", context do
        assert wait_until(fn -> error_lines() != [] end),
               "no regex error was drawn: #{inspect(ScriptInspector.extract_rendered_text())}"

        [line] = error_lines()

        assert String.ends_with?(line, "…"),
               "the error is drawn whole, #{String.length(line)} characters, through the " <>
                 "status line's buttons and past the pane's edge: #{inspect(line)}"

        {:ok, context}
      end

      then_ "Regex goes off again, by the same toggle", context do
        click("search_pane_toggle_regex")
        assert wait_until(fn -> error_lines() == [] end), "Regex off still shows the error"
        RealKeys.key(:key_esc)
        {:ok, context}
      end
    end
  end
end
