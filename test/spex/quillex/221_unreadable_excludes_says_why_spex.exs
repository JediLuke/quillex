defmodule Quillex.UnreadableExcludesSaysWhySpex do
  @moduledoc """
  An exclude list that cannot be read is reported, not crashed on (QA B-277).

  With `<config>/quillex/search_excludes` unreadable, the project pane's
  ⚙ ▸ "Edit the exclude list…" took the root scene down (a MatchError on the
  open's `{:error, …}`). It now says why in the status bar, as File ▸ Open
  does, and the pane stays. By mouse: the ⚙ and the item by id.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # The documented place (`Quillex.ConfigDir`: $XDG_CONFIG_HOME/quillex).
  defp list_path,
    do: Path.join([System.fetch_env!("XDG_CONFIG_HOME"), "quillex", "search_excludes"])

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()

    on_exit(fn ->
      if File.exists?(list_path()), do: File.chmod!(list_path(), 0o644)
      AppReset.reset!()
    end)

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

  spex "An unreadable exclude list is reported, and the editor stays up",
    description: "Edit the exclude list… on a file that cannot be read says so",
    tags: [:project_search, :settings, :hostile, :regression] do
    scenario "the list made unreadable" do
      given_ "the pane's settings open, the list existing but unreadable", context do
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)

        # A search writes the list if it is missing.
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("qqzz")
        assert wait_until(fn -> File.exists?(list_path()) end), "no exclude list was written"
        File.chmod!(list_path(), 0)

        unless Query.text_visible?("Edit the exclude list…"),
          do: Probes.click_element("search_pane_domain")

        assert wait_until(fn -> Query.text_visible?("Edit the exclude list…") end)
        Process.sleep(300)
        {:ok, context}
      end

      when_ "Edit the exclude list… is clicked", context do
        Probes.click_element("search_pane_edit_excludes")
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the status says why, the pane is still there, no list tab opened", context do
        # In words (QA B-349: it said "Failed to open …/search_excludes: eacces").
        assert wait_until(fn ->
                 Query.text_visible?("Cannot open search_excludes: permission denied")
               end),
               "no word of the failure: #{Query.rendered_text()}"

        assert Query.text_visible?("SEARCH"), "the pane went with the failure"
        refute Enum.any?(Quillex.Buffer.list(), &(&1.name == "search_excludes"))
        {:ok, context}
      end
    end
  end
end
