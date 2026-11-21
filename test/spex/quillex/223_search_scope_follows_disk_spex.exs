defmodule Quillex.SearchScopeFollowsDiskSpex do
  @moduledoc """
  The project pane's scope tree follows the disk (QA B-278).

  The scope tree was walked once and kept while the root and the ticks were
  unchanged: a file another program created had no row to untick (though the
  search found it), and a deleted one kept its row, even across closing and
  reopening the pane. By mouse: the ⚙ and "Choose search scope" by id.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # A run-time name: sorts first among the project's files, and is not in any
  # spex source or old log.
  @name "0b278#{rem(System.os_time(:microsecond), 1_000_000_000)}.txt"

  defp file_path, do: Path.join(File.cwd!(), @name)

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()

    on_exit(fn ->
      File.rm(file_path())
      AppReset.reset!()
    end)

    :ok
  end

  # A row of the open scope tree (the project root's own file). The
  # navigator is closed and the query matches nothing in it, so no other
  # row draws this name.
  defp scope_tree_drawn?, do: Query.text_visible?("mix.exs")

  defp wait_until(fun, attempts \\ 40)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(200)
      wait_until(fun, attempts - 1)
    end
  end

  spex "The search scope tree shows files created and deleted on disk",
    description: "a file written by another program gets a scope row; deleted, the row goes",
    tags: [:project_search, :scope, :external_changes, :regression] do
    scenario "the scope tree open while a file comes and goes" do
      given_ "the pane's scope tree is open", context do
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("qqzz")
        Process.sleep(300)

        unless Query.text_visible?("Choose search scope"),
          do: Probes.click_element("search_pane_domain")

        assert wait_until(fn -> Query.text_visible?("Choose search scope") end)
        Process.sleep(300)
        # The header TOGGLES the tree, and its open state outlives the pane:
        # click only if another file left it closed.
        unless scope_tree_drawn?(), do: Probes.click_element("search_pane_scope")

        assert wait_until(&scope_tree_drawn?/0), "the scope tree did not open"

        refute Query.text_visible?(@name)
        {:ok, context}
      end

      when_ "another program writes a new file into the project", context do
        File.write!(file_path(), "from outside\n")
        {:ok, context}
      end

      then_ "the scope tree gets a row for it", context do
        assert wait_until(fn -> Query.text_visible?(@name) end),
               "no scope row for the new file: #{Query.rendered_text()}"

        {:ok, context}
      end

      when_ "the file is deleted", context do
        File.rm!(file_path())
        {:ok, context}
      end

      then_ "its row goes", context do
        assert wait_until(fn -> not Query.text_visible?(@name) end),
               "the deleted file kept its scope row"

        {:ok, context}
      end

      when_ "the pane is closed, the file is written again, and the pane reopens", context do
        # The first Esc closes the settings, the second the pane.
        RealKeys.key(:key_esc)

        assert wait_until(fn -> not Query.text_visible?("Choose search scope") end),
               "Esc did not close the settings"

        RealKeys.key(:key_esc)

        assert wait_until(fn -> not Query.text_visible?("SEARCH") end),
               "Esc did not close the pane"

        File.write!(file_path(), "written while the pane was closed\n")
        Process.sleep(300)
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not reopen"
        Process.sleep(300)

        unless Query.text_visible?("Choose search scope"),
          do: Probes.click_element("search_pane_domain")

        assert wait_until(fn -> Query.text_visible?("Choose search scope") end)
        Process.sleep(300)
        unless scope_tree_drawn?(), do: Probes.click_element("search_pane_scope")
        assert wait_until(&scope_tree_drawn?/0), "the scope tree did not open"
        {:ok, context}
      end

      then_ "the reopened scope tree has a row for it (QA B-296)", context do
        assert wait_until(fn -> Query.text_visible?(@name) end),
               "no scope row for a file written while the pane was closed"

        # Leave the tree closed: 41, 58 and 64 open it with one click.
        Probes.click_element("search_pane_scope")
        assert wait_until(fn -> not scope_tree_drawn?() end), "the scope tree would not close"
        {:ok, context}
      end
    end
  end
end
