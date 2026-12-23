defmodule Quillex.ProjectPaneReplaceAllKeySpex do
  @moduledoc """
  Ctrl+Alt+Enter is Replace All in the project pane too, from either field
  while the replacement row is open (QA B-207).

  The find bar answers to it (QA B-034, Q-010), as Sublime's Replace panel
  does; the project pane did nothing at all. The key only asks: the pane's
  Replace All prompt opens, and nothing is written until it is confirmed.
  Keyboard only up to the prompt; the prompt is confirmed by mouse, as in
  spex 173.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # The project is the whole working directory, this source and the logs
  # included: a token made at run time is in the fixture file only.
  defp token, do: "qra#{:persistent_term.get({__MODULE__, :n})}ke"

  defp dir, do: Path.join(File.cwd!(), "b207_spex")
  defp file, do: Path.join(dir(), "target.txt")
  defp original, do: "#{token()} one\nkeep me\n#{token()} two\n"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    :persistent_term.put({__MODULE__, :n}, System.unique_integer([:positive]))

    on_exit(fn ->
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

  defp prompt_open?, do: Query.text_visible?("Replace 2 occurrences across 1 file?")

  defp replace_all_key, do: RealKeys.chord(:key_enter, [:ctrl, :alt])

  spex "Ctrl+Alt+Enter opens the project Replace All prompt",
    description: "From the replacement field and from the query field, keyboard only",
    tags: [:project_search, :replace, :keyboard, :regression] do
    scenario "from the replacement field, then confirmed" do
      given_ "Replace in Project opened by key, the token searched, a replacement typed",
             context do
        File.mkdir_p!(dir())
        File.write!(file(), original())

        # Ctrl+Shift+H puts the keyboard in the replacement (QA B-011).
        RealKeys.letter("h", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("DONE")
        # Back to the query, which is seeded with the last one: replace it.
        RealKeys.shift(:key_tab)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(token())

        # Replace All takes the results on screen: wait for both lines, and
        # for the walk over the rest of the project to finish.
        assert wait_until(
                 fn ->
                   Query.text_visible?("of 2") and Query.text_visible?("target.txt") and
                     not Query.text_visible?("searching")
                 end,
                 600
               ),
               "the search did not list both lines: #{Query.rendered_text()}"

        RealKeys.key(:key_tab)
        Process.sleep(200)
        {:ok, context}
      end

      when_ "Ctrl+Alt+Enter is pressed in the replacement field", context do
        replace_all_key()
        {:ok, context}
      end

      then_ "the Replace All prompt opens, and nothing is written yet", context do
        assert wait_until(&prompt_open?/0),
               "Ctrl+Alt+Enter did not open the prompt; on screen: #{Query.rendered_text()}"

        assert File.read!(file()) == original()
        {:ok, context}
      end

      when_ "the prompt is confirmed", context do
        Process.sleep(300)
        Probes.click_element("project_replace_prompt_btn_discard")
        {:ok, context}
      end

      then_ "both occurrences are replaced on disk", context do
        assert wait_until(fn -> File.read!(file()) == "DONE one\nkeep me\nDONE two\n" end),
               "Replace All did not write the file: #{inspect(File.read!(file()))}"

        {:ok, context}
      end
    end

    scenario "from the query field, then cancelled with Escape" do
      given_ "the file restored and searched again, the keyboard in the query", context do
        File.write!(file(), original())
        # The pane may still be open from the first scenario: start it over.
        RealKeys.key(:key_esc)
        Process.sleep(300)
        RealKeys.letter("h", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        RealKeys.shift(:key_tab)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(token())

        assert wait_until(
                 fn ->
                   Query.text_visible?("of 2") and Query.text_visible?("target.txt") and
                     not Query.text_visible?("searching")
                 end,
                 600
               ),
               "the search did not list both lines: #{Query.rendered_text()}"

        {:ok, context}
      end

      when_ "Ctrl+Alt+Enter is pressed in the query field", context do
        replace_all_key()
        {:ok, context}
      end

      then_ "the prompt opens", context do
        assert wait_until(&prompt_open?/0),
               "Ctrl+Alt+Enter did not open the prompt from the query: #{Query.rendered_text()}"

        {:ok, context}
      end

      when_ "Escape answers it", context do
        Process.sleep(300)
        RealKeys.key(:key_esc)
        {:ok, context}
      end

      then_ "the prompt is gone and the file is untouched", context do
        assert wait_until(fn -> not prompt_open?() end), "Escape did not close the prompt"
        Process.sleep(500)
        assert File.read!(file()) == original()
        {:ok, context}
      end
    end
  end
end
