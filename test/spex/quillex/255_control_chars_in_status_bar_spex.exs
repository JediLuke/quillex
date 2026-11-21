defmodule Quillex.ControlCharsInStatusBarSpex do
  @moduledoc """
  QA B-342: the status bar drew its message raw, so a file name holding a
  newline ("Reloaded a⏎b.txt from disk") broke the message over two lines
  and its second line fell out of the thin strip (B-338 fixed the tree, the
  tabs and Ctrl+P, B-341 the Ctrl+O picker). The strip is one line: each
  control character is now drawn as its Control Picture (`␊`).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, FileOpener, ScriptInspector}

  @prefix "0b342#{rem(System.os_time(:microsecond), 1_000_000_000)}"
  @file_name @prefix <> "a\nb.txt"

  defp file_path, do: Path.join(File.cwd!(), @file_name)

  # Scenic draws a text with a newline as one text per line, so a broken
  # message shows as its first line alone: the check looks for the whole
  # message drawn as ONE text.
  defp drawn_with_prefix,
    do: Enum.filter(ScriptInspector.extract_rendered_text(), &String.contains?(&1, @prefix))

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
    File.write!(file_path(), "before\n")

    on_exit(fn ->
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

  spex "A newline in a file name is drawn on one line in the status bar",
    tags: [:status_bar, :unicode_names, :external_sync, :regression] do
    scenario "another program changes the open `a⏎b.txt`" do
      given_ "the file open and clean", context do
        :ok = FileOpener.open_file(file_path())

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?("before") end),
               "setup: the file never opened"

        {:ok, context}
      end

      when_ "another program rewrites it", context do
        File.write!(file_path(), "after\n")

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?("after") end),
               "setup: the change was never reloaded"

        {:ok, context}
      end

      then_ "the reload status draws the name on one line", context do
        message = "Reloaded #{@prefix}a␊b.txt from disk"

        assert wait_until(fn -> message in drawn_with_prefix() end),
               "status not drawn on one line: #{inspect(drawn_with_prefix())}"

        {:ok, context}
      end
    end
  end
end
