defmodule Quillex.ProjectReplaceUnwritableFileSpex do
  @moduledoc """
  Project Replace All over a file it cannot write reports it, and replaces
  the rest (QA B-128).

  Before, a read-only result file (or one deleted after the search) raised
  `File.Error` inside the search store: the store died mid-replace, AFTER the
  files before it were rewritten, and came back empty. The pane lost its
  results and no message said what had happened.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # The project is the whole working directory, this source and the logs
  # included: a token made at run time is in these two files only.
  defp token, do: "qbx#{:persistent_term.get({__MODULE__, :n})}tok"

  defp dir, do: Path.join(File.cwd!(), "b128_spex")
  defp locked, do: Path.join(dir(), "locked.txt")
  defp open_file, do: Path.join(dir(), "open.txt")

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    :persistent_term.put({__MODULE__, :n}, System.unique_integer([:positive]))

    on_exit(fn ->
      AppReset.reset!()
      File.chmod(locked(), 0o644)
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

  spex "Project Replace All reports a file it cannot write",
    description: "the read-only file is named and left alone; the other is replaced",
    tags: [:project_search, :replace, :mouse, :regression] do
    scenario "one read-only file and one writable file match" do
      given_ "a read-only and a writable file holding the token, searched in the pane",
             context do
        File.mkdir_p!(dir())
        File.write!(locked(), "a #{token()} here\n")
        File.write!(open_file(), "an #{token()} there\n")
        File.chmod!(locked(), 0o444)

        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        # The field is seeded with the last query: replace it.
        Probes.click_element("search_pane_field_query")
        Process.sleep(150)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(token())

        # Replace All takes the results on screen: wait for both files, and
        # for the walk over the rest of the project to finish.
        assert wait_until(
                 fn ->
                   Query.text_visible?("of 2") and Query.text_visible?("open.txt") and
                     not Query.text_visible?("searching")
                 end,
                 600
               ),
               "the search did not list both files: #{Query.rendered_text()}"

        {:ok, context}
      end

      when_ "a replacement is typed and Replace All is confirmed, by mouse", context do
        Probes.click_element("search_pane_replace_caret")
        Process.sleep(400)
        Probes.click_element("search_pane_field_replace")
        Process.sleep(150)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("Z")
        Process.sleep(300)
        Probes.click_element("search_pane_replace_all")

        assert wait_until(fn -> Query.text_visible?("Cancel") end),
               "the Replace All prompt did not open"

        Process.sleep(300)
        Probes.click_element("project_replace_prompt_btn_discard")
        {:ok, context}
      end

      then_ "the writable file is replaced, the read-only one named and untouched", context do
        assert wait_until(fn -> File.read!(open_file()) == "an Z there\n" end),
               "the writable file was not replaced: #{inspect(File.read!(open_file()))}; " <>
                 "on screen: #{Query.rendered_text()}"

        assert File.read!(locked()) == "a #{token()} here\n"

        assert wait_until(fn -> Query.text_visible?("couldn't write locked.txt") end),
               "no message named the file that could not be written"

        # The status names locked.txt too, so count: its result row is the other.
        rows = length(String.split(Query.rendered_text(), "locked.txt")) - 1

        assert rows >= 2 and not Query.text_visible?("Type to search"),
               "the pane lost its results: locked.txt's match should still be listed"

        {:ok, context}
      end
    end
  end
end
