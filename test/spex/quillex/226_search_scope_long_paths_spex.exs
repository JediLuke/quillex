defmodule Quillex.SearchScopeLongPathsSpex do
  @moduledoc """
  QA B-294: the project pane's scope tree named each row's semantic entry
  with an atom built from the full path (`:"search_pane_scope_/abs/path"`),
  and an atom stops at 255 characters. With one file in the project whose
  path passed that, opening "Choose search scope" crashed the pane. The
  pane's other ids already shortened such names (B-100's `path_atom/1`);
  the scope rows did not. By mouse: the ⚙ and "Choose search scope" by id.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # Sorts first among the project's files; the full path is over 255 characters.
  @name "0b294#{rem(System.os_time(:microsecond), 1_000_000_000)}_" <>
          String.duplicate("s", 215) <> ".txt"

  defp file_path, do: Path.join(File.cwd!(), @name)

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    File.write!(file_path(), "long scope name\n")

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

  spex "The search scope tree lists a file whose path is over 255 characters",
    description: "opening the scope tree with a very long path in the project",
    tags: [:project_search, :scope, :regression] do
    scenario "the scope tree opened over a project holding a long path" do
      given_ "the project pane with its settings open", context do
        assert String.length(file_path()) > 255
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
        # The header TOGGLES the tree, and its open state outlives the pane
        # (spex 223 may have left it open): start from it closed, so the click
        # below is the one that opens it.
        if scope_tree_drawn?(), do: Probes.click_element("search_pane_scope")
        assert wait_until(fn -> not scope_tree_drawn?() end), "the scope tree would not close"
        {:ok, context}
      end

      when_ "Choose search scope is clicked", context do
        Probes.click_element("search_pane_scope")
        {:ok, context}
      end

      then_ "the scope tree lists the long-named file beside the rest", context do
        assert wait_until(fn -> Query.text_visible?(@name) end),
               "no scope row for the long-named file (did the pane crash?)"

        assert Query.text_visible?("README.md")
        assert Query.text_visible?("SEARCH"), "the pane went away"

        # Leave the tree closed: 41, 58 and 64 open it with one click.
        Probes.click_element("search_pane_scope")
        assert wait_until(fn -> not scope_tree_drawn?() end), "the scope tree would not close"
        {:ok, context}
      end
    end
  end
end
