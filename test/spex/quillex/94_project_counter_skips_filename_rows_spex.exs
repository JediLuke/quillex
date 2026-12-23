defmodule Quillex.ProjectCounterSkipsFilenameRowsSpex do
  @moduledoc """
  The project-search counter counts matches, not filename rows.

  When files are also named like the query, they head the results as "Files
  matching by name". The counter's total left them out but its position
  counted them, so the first match read "2 of 4" (one such file) and the last
  "5 of 4" (QA B-053).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  defp wait_until(fun, attempts \\ 50)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  defp counter, do: Regex.run(~r/\b\d+ of \d+\b/, Query.rendered_text())

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "The project-search counter counts matches only",
    description: "files matching by name do not shift the N of M",
    tags: [:search, :project_search] do
    scenario "a query that names two files and appears in others" do
      given_ "the project search pane, opened with Ctrl+Shift+F", context do
        RealKeys.letter("f", [:ctrl, :shift])
        Process.sleep(800)
        {:ok, context}
      end

      when_ "the user searches for the Ethics' file name", context do
        # biblio/ and test/support/ both hold spinozas_ethics_p1.txt, and the
        # helpers that open it name it in their code.
        Probes.send_text(Enum.join(["spinozas_", "ethics"]))
        {:ok, context}
      end

      then_ "the first match is 1 of the total", context do
        assert wait_until(fn -> match?(["1 of " <> _], counter()) end),
               "the counter should start at 1, got #{inspect(counter())}"

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
