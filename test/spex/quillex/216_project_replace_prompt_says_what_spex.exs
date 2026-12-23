defmodule Quillex.ProjectReplacePromptSaysWhatSpex do
  @moduledoc """
  The project Replace All prompt says what is replaced, and with what
  (QA B-270).

  It read "Replace 2 occurrences across 1 file?" whatever the fields held, so
  an empty replacement, which DELETES every match in files that have no undo
  on disk, looked exactly like any other. The title stays (spex 174 matches
  it); the message now names the query and the replacement, and says so out
  loud when the replacement is empty. Keyboard up to the prompt (Ctrl+Alt+Enter,
  as spex 174), the prompt cancelled by Escape: nothing is written.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # The project is the whole working directory, this source and the logs
  # included: a token made at run time is in the fixture file only.
  # `System.unique_integer` repeats across VMs (STATE): use the clock.
  defp token, do: "qrb#{:persistent_term.get({__MODULE__, :n})}pw"

  defp dir, do: Path.join(File.cwd!(), "b270_spex")
  defp file, do: Path.join(dir(), "target.txt")
  defp original, do: "#{token()} one\nkeep me\n#{token()} two\n"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    :persistent_term.put({__MODULE__, :n}, rem(System.os_time(:microsecond), 1_000_000_000))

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

  # Replacement typed into the field (may be ""), then the query: the pane's
  # query is seeded with the last one, so it is selected and replaced.
  defp search_with_replacement(replacement) do
    RealKeys.key(:key_esc)
    Process.sleep(300)
    RealKeys.letter("h", [:ctrl, :shift])
    assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
    Process.sleep(300)
    RealKeys.letter("a", [:ctrl])
    RealKeys.key(:key_backspace)
    if replacement != "", do: Probes.send_text(replacement)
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
  end

  spex "The project Replace All prompt names the query and the replacement",
    description: "An empty replacement is called a deletion; a filled one is quoted",
    tags: [:project_search, :replace, :dialog, :regression] do
    scenario "an empty replacement says every match is deleted" do
      given_ "a file with the token twice, searched with the replacement emptied", context do
        File.mkdir_p!(dir())
        File.write!(file(), original())
        search_with_replacement("")
        {:ok, context}
      end

      when_ "Replace All is asked for", context do
        RealKeys.chord(:key_enter, [:ctrl, :alt])
        {:ok, context}
      end

      then_ "the prompt says the matches are deleted", context do
        assert wait_until(&prompt_open?/0), "no prompt: #{Query.rendered_text()}"

        assert Query.text_visible?("is deleted:"),
               "the prompt hid the deletion: #{Query.rendered_text()}"

        # Quoted: the bare token is also in the pane's query and rows.
        assert Query.text_visible?("\"#{token()}\""), "the query is not named in the prompt"
        {:ok, context}
      end

      when_ "Escape answers it", context do
        Process.sleep(300)
        RealKeys.key(:key_esc)
        {:ok, context}
      end

      then_ "nothing was written", context do
        assert wait_until(fn -> not prompt_open?() end), "Escape did not close the prompt"
        Process.sleep(500)
        assert File.read!(file()) == original()
        {:ok, context}
      end
    end

    scenario "a replacement is quoted in the prompt" do
      given_ "the same search with PIN as the replacement", context do
        search_with_replacement("PIN")
        {:ok, context}
      end

      when_ "Replace All is asked for", context do
        RealKeys.chord(:key_enter, [:ctrl, :alt])
        {:ok, context}
      end

      then_ "the prompt says what the matches become", context do
        assert wait_until(&prompt_open?/0), "no prompt: #{Query.rendered_text()}"

        assert Query.text_visible?("\"PIN\""),
               "the replacement is not named: #{Query.rendered_text()}"

        refute Query.text_visible?("is deleted:")
        Process.sleep(300)
        RealKeys.key(:key_esc)
        assert wait_until(fn -> not prompt_open?() end)
        assert File.read!(file()) == original()
        {:ok, context}
      end
    end
  end
end
