defmodule Quillex.SearchSettingsCloseOnDocumentClickSpex do
  @moduledoc """
  The project pane's settings dropdown closes when the document is clicked
  (QA B-274).

  The dropdown hangs out of the pane over the editor. It closed on a click
  inside the pane, or once the pointer came back into the pane, but a click in
  the document left it drawn over the results and the text, its last row lit.
  The same after "Edit the exclude list…" opened the list. By mouse: the ⚙,
  the document, the item.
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

  defp settings_open?, do: Query.text_visible?("Edit the exclude list…")

  defp open_settings do
    unless settings_open?(), do: Probes.click_element("search_pane_domain")
    assert wait_until(&settings_open?/0), "the settings did not open"
    Process.sleep(300)
  end

  spex "The search settings dropdown goes away when you click elsewhere",
    description: "A click in the document, or opening the exclude list, puts it away",
    tags: [:project_search, :settings, :dropdown, :regression] do
    scenario "a click in the document" do
      given_ "the project pane with its settings open", context do
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        open_settings()
        {:ok, context}
      end

      when_ "the document is clicked, far from the dropdown", context do
        Probes.click(1000, 900)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the dropdown is gone and the pane stays", context do
        assert wait_until(fn -> not settings_open?() end),
               "the settings stayed open over the document"

        assert Query.text_visible?("SEARCH"), "the click closed the whole pane"
        {:ok, context}
      end
    end

    scenario "Edit the exclude list…" do
      given_ "the settings open again", context do
        open_settings()
        {:ok, context}
      end

      when_ "the item is clicked", context do
        Probes.click_element("search_pane_edit_excludes")

        assert wait_until(fn ->
                 Enum.any?(Quillex.Buffer.list(), &(&1.name == "search_excludes"))
               end),
               "the exclude list did not open"

        Process.sleep(500)
        {:ok, context}
      end

      then_ "the list is open and the dropdown is gone", context do
        assert wait_until(fn -> not settings_open?() end),
               "the settings stayed open over the list"

        {:ok, context}
      end
    end
  end
end
