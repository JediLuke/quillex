defmodule Quillex.ProjectResultRowTabSpex do
  @moduledoc """
  A project-search result row shows a tab in its line as whitespace.

  The row's text went to the pane with its mid-line tabs raw, and the pane's
  font has no glyph for a tab: each one was drawn as a box,
  `tab□separated□values` (QA B-264).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # The project is the whole working directory, this source and the logs
  # included: a token made at run time is in the fixture file only.
  defp token, do: "qtb#{:persistent_term.get({__MODULE__, :n})}tab"

  defp dir, do: Path.join(File.cwd!(), "b264_spex")
  defp tabbed_file, do: Path.join(dir(), "tabbed.txt")

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    # The clock, not `unique_integer`: that restarts small in every VM, and an
    # earlier run's log (inside the project being searched) holds its token.
    # Nine digits: the whole line must fit its result row.
    :persistent_term.put({__MODULE__, :n}, rem(System.os_time(:microsecond), 1_000_000_000))

    on_exit(fn ->
      RealKeys.key(:key_esc)
      AppReset.reset!()
      File.rm_rf(dir())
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

  spex "A tab in a project-search result row",
    description: "the row shows the line's tabs as spaces, not as boxes",
    tags: [:project_search, :tabs, :regression] do
    scenario "a match on a tab-separated line" do
      given_ "a file whose line has a tab on each side of the token", context do
        File.mkdir_p!(dir())
        File.write!(tabbed_file(), "tab\t#{token()}\tvalues\n")
        {:ok, context}
      end

      when_ "the user searches the project for the token", context do
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        # The field is seeded with the last query: replace it.
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(token())

        assert wait_until(
                 fn ->
                   Query.text_visible?("of 1") and Query.text_visible?("tabbed.txt") and
                     not Query.text_visible?("searching")
                 end,
                 600
               ),
               "the search did not list the line: #{Query.rendered_text()}"

        {:ok, context}
      end

      then_ "the row reads `tab <token> values`, with no raw tab in it", context do
        refute Query.text_visible?("tab\t#{token()}"),
               "the row's text holds a raw tab (drawn as a box)"

        assert Query.text_visible?("tab #{token()} values"),
               "no row reads `tab #{token()} values`: #{Query.rendered_text()}"

        {:ok, context}
      end
    end
  end
end
