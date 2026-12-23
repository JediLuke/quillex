defmodule Quillex.SaveAsNameWithANewlineSpex do
  @moduledoc """
  QA B-344: the Save As name box is a one-line TextField, but it split its
  initial text on `\\n`, so a file name holding a newline became TWO lines
  drawn on top of each other (`b.` over `zq`, then `txt`). The stem
  selection counted the whole name on line 1, so typing replaced only the
  part before the newline: `K` + Enter saved `K⏎b.txt`, not `K.txt`. The box
  now keeps the name as one line, drawn with the newline as `␊`.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, FileOpener, RealKeys, ScriptInspector}

  @prefix "0b344#{rem(System.os_time(:microsecond), 1_000_000_000)}"
  @file_name @prefix <> "a\nb.txt"
  @new_name @prefix <> "K.txt"

  defp file_path, do: Path.join(File.cwd!(), @file_name)
  defp new_path, do: Path.join(File.cwd!(), @new_name)

  defp drawn, do: ScriptInspector.extract_rendered_text()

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
      |> Enum.filter(&(&1.path in [file_path(), new_path()]))
      |> Enum.each(&Quillex.Buffer.close(&1, :discard))

      File.rm(file_path())
      File.rm(new_path())
      AppReset.reset!()
    end)

    :ok
  end

  spex "Save As keeps a name holding a newline on one line",
    tags: [:save_as, :unicode_names, :keyboard, :regression] do
    scenario "Ctrl+Shift+S on `a⏎b.txt`, then a new stem typed over the selected one" do
      given_ "the file open", context do
        :ok = FileOpener.open_file(file_path())

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?("before") end),
               "setup: the file never opened"

        {:ok, context}
      end

      when_ "Ctrl+Shift+S opens Save As", context do
        RealKeys.letter("s", [:ctrl, :shift])

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?("File name:") end),
               "Ctrl+Shift+S did not open Save As"

        Process.sleep(400)
        {:ok, context}
      end

      then_ "the name box draws the name as one line", context do
        # Scenic draws a text with a newline as one text per line: the broken
        # box drew the part before the newline as a text of its own.
        ours = Enum.filter(drawn(), &String.contains?(&1, @prefix))

        refute (@prefix <> "a") in ours,
               "the name box split the name at the newline: #{inspect(ours)}"

        assert (@prefix <> "a␊b.txt") in ours,
               "the name is not drawn whole: #{inspect(ours)}"

        {:ok, context}
      end

      when_ "a new stem is typed over the selected one and Enter pressed", context do
        Probes.send_text(@prefix <> "K")
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file is saved under the new stem with the old extension", context do
        assert wait_until(fn -> File.exists?(new_path()) end),
               "no #{inspect(@new_name)} on disk; files: " <>
                 inspect(Enum.filter(File.ls!(File.cwd!()), &String.starts_with?(&1, @prefix)))

        assert File.read!(new_path()) == "before\n"
        assert File.read!(file_path()) == "before\n"

        {:ok, buf} = Quillex.Buffer.fetch(Quillex.Buffer.active_buf())
        assert buf.ref.path == new_path()

        {:ok, context}
      end
    end
  end
end
