defmodule Quillex.ProjectReplaceKeepsCrlfSpex do
  @moduledoc """
  Project Replace All keeps a CRLF file's line endings when the file is not
  open (QA B-206).

  A file that is not open was matched with each line's "\\r" still on it: a
  pattern running to the end of a line (`.*`) took the "\\r" with it, so the
  replaced lines were written back with a bare LF, and `$` never matched at
  the end of a CRLF line at all. An open file was right: the buffer holds its
  lines without the "\\r", as every load does.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # The project is the whole working directory, this source and the logs
  # included: a token made at run time is in the fixture file only.
  defp token, do: "qcr#{:persistent_term.get({__MODULE__, :n})}lf"

  defp dir, do: Path.join(File.cwd!(), "b206_spex")
  defp crlf_file, do: Path.join(dir(), "windows.txt")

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

  defp click(id) do
    Probes.click_element(id)
    Process.sleep(250)
  end

  spex "Project Replace All keeps the CRLF line endings of a file that is not open",
    description:
      "Regex on, `<token> .*` replaced in a closed CRLF file: the bytes keep their \\r\\n",
    tags: [:project_search, :replace, :mouse, :line_endings, :regression] do
    scenario "a regex that runs to the end of the line, over a closed CRLF file" do
      given_ "a CRLF file holding the token twice, not open, searched with Regex on", context do
        File.mkdir_p!(dir())
        File.write!(crlf_file(), "#{token()} one\r\nkeep me\r\n#{token()} two\r\n")

        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        click("search_pane_toggle_regex")
        # The field is seeded with the last query: replace it.
        click("search_pane_field_query")
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("#{token()} .*")

        # Replace All takes the results on screen: wait for both lines, and
        # for the walk over the rest of the project to finish.
        assert wait_until(
                 fn ->
                   Query.text_visible?("of 2") and Query.text_visible?("windows.txt") and
                     not Query.text_visible?("searching")
                 end,
                 600
               ),
               "the search did not list both lines: #{Query.rendered_text()}"

        {:ok, context}
      end

      when_ "a replacement is typed and Replace All is confirmed, by mouse", context do
        click("search_pane_replace_caret")
        Process.sleep(150)
        click("search_pane_field_replace")
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("DONE")
        Process.sleep(300)
        click("search_pane_replace_all")

        assert wait_until(fn -> Query.text_visible?("Cancel") end),
               "the Replace All prompt did not open"

        Process.sleep(300)
        Probes.click_element("project_replace_prompt_btn_discard")
        {:ok, context}
      end

      then_ "both lines are replaced and every line still ends in \\r\\n", context do
        assert wait_until(fn ->
                 File.read!(crlf_file()) != "#{token()} one\r\nkeep me\r\n#{token()} two\r\n"
               end),
               "Replace All did not write the file; on screen: #{Query.rendered_text()}"

        assert File.read!(crlf_file()) == "DONE\r\nkeep me\r\nDONE\r\n",
               "the line endings changed: #{inspect(File.read!(crlf_file()))}"

        {:ok, context}
      end

      when_ "the Regex toggle is switched back off", context do
        click("search_pane_toggle_regex")
        {:ok, context}
      end

      then_ "nothing else was written", context do
        assert File.read!(crlf_file()) == "DONE\r\nkeep me\r\nDONE\r\n"
        {:ok, context}
      end
    end
  end
end
