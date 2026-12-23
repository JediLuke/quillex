defmodule Quillex.EditExcludesTakesTheKeyboardSpex do
  @moduledoc """
  "Edit the exclude list…" in the project pane's settings opens the list for
  editing, so the keyboard goes to it (QA B-273).

  The file opened in a tab, but the keyboard stayed in the pane's query: the
  first pattern typed went into the search, restarted it, and the list was
  untouched. By mouse up to the item (the ⚙ and the row), real key events
  after it. Nothing is saved: the dirty list is discarded by the reset.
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

  defp excludes_buffer do
    Enum.find(Quillex.Buffer.list(), &(&1.name == "search_excludes"))
  end

  spex "Edit the exclude list… hands the keyboard to the list it opens",
    description: "Typing after the menu item edits the file, not the project query",
    tags: [:project_search, :settings, :focus, :regression] do
    scenario "the item clicked from the pane's settings" do
      given_ "the project pane open with a query typed", context do
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("needle")
        Process.sleep(300)
        {:ok, context}
      end

      when_ "Edit the exclude list… is clicked in its settings", context do
        # The ⚙ toggles: an earlier spex may have left the settings open.
        unless Query.text_visible?("Edit the exclude list…"),
          do: Probes.click_element("search_pane_domain")

        assert wait_until(fn -> Query.text_visible?("Edit the exclude list…") end)
        Process.sleep(300)
        Probes.click_element("search_pane_edit_excludes")

        assert wait_until(fn ->
                 buf = excludes_buffer()
                 buf != nil and Quillex.Buffer.active().uuid == buf.uuid
               end),
               "the exclude list did not open"

        Process.sleep(400)
        {:ok, context}
      end

      and_ "zqx is typed", context do
        Enum.each(~w(z q x), &RealKeys.letter(&1, []))
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the letters are in the list, and the query is untouched", context do
        {:ok, snap} = Quillex.Buffer.fetch(excludes_buffer())

        assert String.starts_with?(hd(snap.lines), "zqx"),
               "the list did not get the keys: #{inspect(hd(snap.lines))}"

        refute Query.text_visible?("needlezqx"), "the keys went into the project query"
        {:ok, context}
      end
    end
  end
end
