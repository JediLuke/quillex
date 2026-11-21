defmodule Quillex.SearchSettingsShieldTheDocumentSpex do
  @moduledoc """
  A click on the project pane's settings is the settings' alone, also where
  the panel hangs out over the document (QA B-275).

  The panel is wider than the pane. A click on its right part ("list", the end
  of an option's label) did what it said AND clicked the document under it:
  the caret jumped there and the document took the keyboard, so the next key
  was typed into a line hidden under the panel. By mouse: the ⚙ and "list" by
  their ids ("list" sits over the document at the default pane width).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()

    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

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

  defp snapshot do
    {:ok, snap} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snap
  end

  spex "The search settings keep their clicks off the document",
    description: "A click on the panel where it covers the document moves no caret",
    tags: [:project_search, :settings, :dropdown, :regression] do
    scenario "clicking list over the document" do
      given_ "a document full of text and the pane's settings open over it", context do
        Enum.each(1..14, fn i ->
          Probes.send_text("row #{i} abcdefghijklmnop")
          RealKeys.key(:key_enter)
        end)

        RealKeys.chord(:key_home, [:ctrl])
        Process.sleep(300)
        before = snapshot()

        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        # The ⚙ toggles: an earlier spex may have left the settings open.
        unless Query.text_visible?("Edit the exclude list…"),
          do: Probes.click_element("search_pane_domain")

        assert wait_until(fn -> Query.text_visible?("Edit the exclude list…") end)
        Process.sleep(300)

        {:ok, Map.put(context, :before, before)}
      end

      when_ "list is clicked, and a letter typed", context do
        Probes.click_element("search_pane_view_list")
        Process.sleep(400)
        RealKeys.letter("q", [])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the caret has not moved and the document has no q", context do
        snap = snapshot()

        assert snap.cursor == context.before.cursor,
               "the click went through to the document: caret #{inspect(context.before.cursor)} → #{inspect(snap.cursor)}"

        assert snap.lines == context.before.lines,
               "the next key was typed into the document: #{inspect(Enum.find(snap.lines, &(&1 =~ "q")))}"

        # The results view is not reset between spex: put it back.
        Probes.click_element("search_pane_view_tree")
        Process.sleep(300)
        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
