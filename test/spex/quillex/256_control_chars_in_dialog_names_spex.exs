defmodule Quillex.ControlCharsInDialogNamesSpex do
  @moduledoc """
  QA B-343: a dialog message breaks its lines on `\\n`, so a file name
  holding a newline was split over two lines in the close prompt ("Save
  changes to "zq" / b.txt" before closing?"), and likewise in the quit list,
  the delete prompt and the Save As replace prompt. The names are now drawn
  with each control character as its Control Picture (`␊`), as B-338 does
  for the tree and the tabs.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, FileOpener, RealKeys, ScriptInspector}

  @prefix "0b343#{rem(System.os_time(:microsecond), 1_000_000_000)}"
  @file_name @prefix <> "a\nb.txt"

  defp file_path, do: Path.join(File.cwd!(), @file_name)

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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    File.write!(file_path(), "before\n")

    on_exit(fn ->
      RealKeys.key(:key_esc)

      Quillex.Buffer.list()
      |> Enum.find(&(&1.path == file_path()))
      |> case do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

      File.rm(file_path())
      AppReset.reset!()
    end)

    :ok
  end

  spex "A newline in a file name is drawn on one line in the close prompt",
    tags: [:unsaved_prompt, :unicode_names, :keyboard, :regression] do
    scenario "Ctrl+W on the edited `a⏎b.txt`" do
      given_ "the file open with an unsaved edit", context do
        :ok = FileOpener.open_file(file_path())

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?("before") end),
               "setup: the file never opened"

        Probes.send_text("X")

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?("Xbefore") end),
               "setup: the edit never landed"

        {:ok, context}
      end

      when_ "Ctrl+W asks about the unsaved changes", context do
        RealKeys.letter("w", [:ctrl])

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?("Unsaved Changes") end),
               "setup: no close prompt"

        {:ok, context}
      end

      then_ "the prompt names the file on one line", context do
        # Scenic draws a text with a newline as one text per line, so a
        # broken name never shows up whole in one drawn text.
        quoted = "\"#{@prefix}a␊b.txt\""

        assert Enum.any?(ScriptInspector.extract_rendered_text(), &String.contains?(&1, quoted)),
               "the name is not drawn on one line: " <>
                 inspect(
                   Enum.filter(
                     ScriptInspector.extract_rendered_text(),
                     &String.contains?(&1, ["Save changes", "before closing"])
                   )
                 )

        {:ok, context}
      end
    end
  end
end
