defmodule Quillex.FindBarStaysBesideSidePaneSpex do
  @moduledoc """
  In a narrow window with a side pane open, the find bar stays inside the
  editor: the pane's own buttons stay clickable.

  QA B-165: the bar kept its full width pinned to the editor's top right, so
  with the editor narrower than the bar it ran left over the pane, covering
  the pane's × and regex toggle; a click on them hit the bar instead.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe, ViewportResizer}

  @narrow {800, 500}

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp pane_open?, do: "SEARCH" in ScriptInspector.extract_rendered_text()

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    {original_w, original_h} = ViewportResizer.viewport_size()

    on_exit(fn ->
      AppReset.reset!()
      ViewportResizer.resize(original_w, original_h)
      Process.sleep(400)
    end)

    :ok
  end

  spex "the find bar stays beside the side pane",
    description: "narrow window, replace bar open, project pane open, click the pane's ×",
    tags: [:find, :resize, :mouse, :project_search] do
    scenario "the pane's × closes the pane, not something in the find bar" do
      given_ "an 800-wide window, the find bar holding a query, the project pane open",
             context do
        {w, h} = @narrow
        ViewportResizer.resize(w, h)
        Process.sleep(800)
        RealKeys.letter("h", [:ctrl])
        Process.sleep(800)
        Probes.send_text("zqxw")
        Process.sleep(200)
        RealKeys.key(:key_tab)
        Process.sleep(200)
        Probes.send_text("rrpl")

        assert wait_until(fn -> "rrpl" in ScriptInspector.extract_rendered_text() end),
               "setup: the replacement never showed"

        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(&pane_open?/0), "setup: the project pane never opened"
        Process.sleep(600)
        {:ok, context}
      end

      when_ "the pane's × is clicked", context do
        {:ok, {x, y}} = SemanticProbe.screen_centre(:search_pane_close)
        Probes.click(x, y)
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the pane closed and the find bar kept its replace row", context do
        assert wait_until(fn -> not pane_open?() end, 20),
               "the click on the pane's × did not close the pane (the find bar took it?)"

        # Spilled over the pane, the bar's ▾ lay under the × and took the
        # click too: the replace row folded away.
        assert "rrpl" in ScriptInspector.extract_rendered_text(),
               "the replace row folded: the click also hit the find bar's ▾"

        {:ok, context}
      end
    end
  end
end
