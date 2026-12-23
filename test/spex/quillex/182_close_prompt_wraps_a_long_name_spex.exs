defmodule Quillex.ClosePromptWrapsALongNameSpex do
  @moduledoc """
  The close prompt keeps a long file name inside the dialog.

  The prompt's message wrapped only at spaces, so a file name with none
  (`a_really_long_…_name.txt`) was drawn as one line that ran out past the
  dialog's right edge, over the scrim (QA B-217). Now a word wider than the
  line is cut into line-sized pieces.

  Real key events. Asserted on what the screen shows.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, FileOpener, RealKeys, ScriptInspector}

  @name "b217_a_really_long_file_name_with_no_spaces_at_all_" <>
          String.duplicate("x", 60) <> ".txt"

  defp path, do: Path.join(File.cwd!(), @name)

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

  # The message lines that hold a piece of the name (the tab label is cut
  # long before its x run).
  defp name_lines do
    Enum.filter(ScriptInspector.extract_rendered_text(), &String.contains?(&1, "xxxxxxxxxx"))
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    File.write!(path(), "long\n")

    on_exit(fn ->
      File.rm(path())
      AppReset.reset!()
    end)

    :ok
  end

  spex "The close prompt wraps a long file name",
    description:
      "A dirty file with a 120-character name, Ctrl+W: the name stays inside the dialog",
    tags: [:files, :close, :unsaved_prompt, :layout, :regression] do
    scenario "a name with no spaces is cut into lines" do
      given_ "the long-named file open and edited", context do
        :ok = FileOpener.open_file(path())
        Process.sleep(600)
        RealKeys.letter("e", [])
        {:ok, buf} = Quillex.Buffer.fetch(Quillex.Buffer.active_buf())
        assert buf.ref.path == path()
        {:ok, context}
      end

      when_ "we press Ctrl+W", context do
        RealKeys.letter("w", [:ctrl])
        assert wait_until(fn -> Query.text_visible?("Unsaved Changes") end), "no close prompt"
        Process.sleep(400)
        {:ok, context}
      end

      then_ "every line of the message fits the dialog and the whole name is there", context do
        lines = name_lines()
        assert lines != [], "the prompt does not show the name"

        # The dialog is at most 560 px wide and the wrap allows 68 characters a
        # line; the name alone is #{String.length(@name)}.
        assert Enum.all?(lines, &(String.length(&1) <= 68)),
               "a message line runs past the dialog: #{inspect(Enum.map(lines, &String.length/1))}"

        assert String.contains?(Enum.join(lines), @name), "a piece of the name went missing"

        RealKeys.key(:key_esc)
        assert wait_until(fn -> not Query.text_visible?("Unsaved Changes") end)
        {:ok, context}
      end
    end
  end
end
