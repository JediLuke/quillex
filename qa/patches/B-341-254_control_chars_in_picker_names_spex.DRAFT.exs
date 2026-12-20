defmodule Quillex.ControlCharsInPickerNamesSpex do
  @moduledoc """
  QA B-341: the Ctrl+O picker drew a newline in a folder or file name as a
  line break, so the entry ran under the next row, and the path line above
  the list broke the same way once inside such a folder (B-338 fixed the
  tree, the tabs and Ctrl+P, not the picker). Each control character is now
  drawn as its Control Picture (`␊`) on one line; the names are untouched.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  # Sorts first among the project's folders, so it is the picker's first
  # entry, selected when it opens.
  @prefix "0b341#{rem(System.os_time(:microsecond), 1_000_000_000)}"
  @dir @prefix <> "a\ndir"
  @file_name @prefix <> "c\nside.txt"

  defp dir_path, do: Path.join(File.cwd!(), @dir)

  defp drawn_with_prefix,
    do: Enum.filter(ScriptInspector.extract_rendered_text(), &String.contains?(&1, @prefix))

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
    AppReset.reset_project_root!()
    File.mkdir_p!(dir_path())
    File.write!(Path.join(dir_path(), @file_name), "odd name\n")

    on_exit(fn ->
      File.rm_rf(dir_path())
      RealKeys.key(:key_esc)
      AppReset.reset!()
    end)

    :ok
  end

  spex "A newline in a name is drawn on one line in the Ctrl+O picker",
    tags: [:file_picker, :unicode_names, :keyboard, :regression] do
    scenario "the `a⏎dir` folder in the list, then its path and its `c⏎side.txt`" do
      given_ "the picker opened with Ctrl+O", context do
        RealKeys.letter("o", [:ctrl])

        assert wait_until(fn -> drawn_with_prefix() != [] end),
               "setup: the picker never drew the folder"

        {:ok, context}
      end

      then_ "the folder's entry draws its name on one line", context do
        drawn = drawn_with_prefix()
        refute Enum.any?(drawn, &String.contains?(&1, "\n")), "raw newline drawn: #{inspect(drawn)}"
        assert @prefix <> "a␊dir" in drawn, "the newline is not drawn as ␊: #{inspect(drawn)}"
        {:ok, context}
      end

      when_ "Enter opens the folder (the first entry, selected)", context do
        RealKeys.key(:key_enter)

        assert wait_until(fn ->
                 Enum.any?(drawn_with_prefix(), &String.contains?(&1, "side.txt"))
               end),
               "setup: Enter did not open the folder: #{inspect(drawn_with_prefix())}"

        {:ok, context}
      end

      then_ "the path line and the file's entry are each on one line", context do
        drawn = drawn_with_prefix()
        refute Enum.any?(drawn, &String.contains?(&1, "\n")), "raw newline drawn: #{inspect(drawn)}"
        assert @prefix <> "c␊side.txt" in drawn, "file entry: #{inspect(drawn)}"

        assert Enum.any?(drawn, &String.ends_with?(&1, @prefix <> "a␊dir")),
               "the path line does not end in the folder drawn on one line: #{inspect(drawn)}"

        {:ok, context}
      end
    end
  end
end
