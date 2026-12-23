defmodule Quillex.SearchPaneHeaderKeepsCountSpex do
  @moduledoc """
  A file's header in the project search results keeps its match count when
  the row is too narrow for the whole label: the NAME gives way.

  With the replace row open the rows leave room for their Replace and
  dismiss buttons, and the header `name  (N)` was cut from its end, so the
  count was the first thing to go while the name still read fine (QA B-267).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  @file_name "b267_long_header_name_file.txt"

  defp token, do: "qhc#{:persistent_term.get({__MODULE__, :n})}"
  defp fixture, do: Path.join(File.cwd!(), @file_name)

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    # The clock, not `unique_integer`: that restarts small in every VM, and an
    # earlier run's log (inside the project being searched) holds its token.
    :persistent_term.put({__MODULE__, :n}, System.os_time(:microsecond))
    File.write!(fixture(), "one #{token()}\ntwo #{token()}\n")

    on_exit(fn ->
      RealKeys.key(:key_esc)
      AppReset.reset!()
      File.rm(fixture())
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

  spex "A clipped file header keeps its match count",
    description: "Replace row open: the long name is cut short, `(2)` stays",
    tags: [:project_search, :mouse, :regression] do
    scenario "a long file name with two matches, the replace row opened by mouse" do
      given_ "the pane showing the file's two matches", context do
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(token())

        # The project is the whole working directory: give it time.
        assert wait_until(
                 fn ->
                   Query.text_visible?("of 2") and not Query.text_visible?("searching")
                 end,
                 150
               ),
               "the two matches were not found: #{Query.rendered_text()}"

        {:ok, context}
      end

      when_ "the user opens the replace row with ▸", context do
        Probes.click_element("search_pane_replace_caret")

        assert wait_until(fn -> Query.text_visible?("Replace with") end),
               "the replace row did not open"

        Process.sleep(400)
        {:ok, context}
      end

      then_ "the header still says `(2)`", context do
        assert wait_until(fn -> Query.text_visible?("(2)") end),
               "the header lost its count: #{Query.rendered_text()}"

        # Close the replace row again: the pane's toggles outlive a reset.
        Probes.click_element("search_pane_replace_caret")
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
