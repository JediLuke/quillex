defmodule Quillex.ProjectResultShowsDeepMatchSpex do
  @moduledoc """
  A project-search result row shows its match, however far into the line.

  The excerpt kept 12 characters before the match, and the row was then
  clipped to the pane's width, which at the default width ended exactly where
  the match began: `316  …erent way …`, no match and no highlight (QA B-052).
  In a wider pane the same clip cut the match short: `…way of worshipping…`.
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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "A project-search result row shows a match deep in a long line",
    description: "the row slides to the match instead of stopping short of it",
    tags: [:search, :project_search] do
    scenario "a match 3,000 characters into the Ethics" do
      given_ "the project search pane, opened with Ctrl+Shift+F", context do
        RealKeys.letter("f", [:ctrl, :shift])
        Process.sleep(800)
        {:ok, context}
      end

      when_ "the user searches for words on line 316 of the Ethics", context do
        # Built from pieces, so this file's own line is not a short result
        # row showing the same words.
        Probes.send_text(Enum.join(["worship", "ping God"]))
        {:ok, context}
      end

      then_ "the line's row shows the whole match after its line number", context do
        # (No "…" between the gutter's and the match: the row's own text.)
        assert wait_until(fn ->
                 Query.rendered_text() =~ ~r/316  …[^…]{0,12}worshipping God/u
               end),
               "no result row shows the match: " <>
                 inspect(Regex.scan(~r/316  [^\n]*/u, Query.rendered_text()))

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
