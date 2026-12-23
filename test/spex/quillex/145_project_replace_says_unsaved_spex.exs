defmodule Quillex.ProjectReplaceSaysUnsavedSpex do
  @moduledoc """
  Project Replace All says when it changed an open file only in its tab
  (QA B-077).

  An open file's matches are replaced through its buffer, so unsaved work is
  kept and one Ctrl+Z undoes them; the disk file is not touched. The message
  said only "Replaced N matches in M files", so a user believed every file
  was written.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, FileOpener, RealKeys, SemanticHelpers}

  # The project is the whole working directory, this source and the logs
  # included: a token made at run time is in these two files only.
  defp token, do: "qbx#{:persistent_term.get({__MODULE__, :n})}tok"

  defp dir, do: Path.join(File.cwd!(), "b077_spex")
  defp open_file, do: Path.join(dir(), "open.txt")
  defp closed_file, do: Path.join(dir(), "closed.txt")

  defp buffer_for(path), do: Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    :persistent_term.put({__MODULE__, :n}, System.unique_integer([:positive]))

    on_exit(fn ->
      case buffer_for(open_file()) do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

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

  spex "Project Replace All says which files it left unsaved",
    description: "an open file is changed in its tab, not on disk, and the message says so",
    tags: [:project_search, :replace, :mouse, :regression] do
    scenario "one file open and clean, one closed, both matching" do
      given_ "the open file in a tab, and both files listed in the pane", context do
        File.mkdir_p!(dir())
        File.write!(open_file(), "an #{token()} here\n")
        File.write!(closed_file(), "a #{token()} there\n")
        :ok = FileOpener.open_file(open_file())

        assert wait_until(fn -> "open.txt" in SemanticHelpers.get_tab_labels() end),
               "the file never got a tab"

        refute buffer_for(open_file()).dirty?

        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        Probes.click_element("search_pane_field_query")
        Process.sleep(150)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(token())

        assert wait_until(
                 fn ->
                   Query.text_visible?("of 2") and Query.text_visible?("closed.txt") and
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
        assert wait_until(fn -> Query.text_visible?("Cancel") end), "no Replace All prompt"
        Process.sleep(300)
        Probes.click_element("project_replace_prompt_btn_discard")
        {:ok, context}
      end

      then_ "the closed file is on disk, the open one changed in its tab, and it says so",
            context do
        assert wait_until(fn -> File.read!(closed_file()) == "a Z there\n" end),
               "the closed file was not replaced"

        assert File.read!(open_file()) == "an #{token()} here\n",
               "the open file's disk copy must be untouched"

        # Another process than the one that wrote the file changes the tab.
        assert wait_until(fn ->
                 {:ok, %{lines: lines}} = Quillex.Buffer.fetch(buffer_for(open_file()))
                 hd(lines) == "an Z here" and buffer_for(open_file()).dirty?
               end),
               "the open file was not changed in its tab"

        assert wait_until(fn -> Query.text_visible?("Replaced 2 matches in 2 files") end),
               "no count: #{Query.rendered_text()}"

        assert Query.text_visible?("1 open file changed in its tab, not saved"),
               "the message did not say the open file is unsaved: #{Query.rendered_text()}"

        {:ok, context}
      end
    end
  end
end
