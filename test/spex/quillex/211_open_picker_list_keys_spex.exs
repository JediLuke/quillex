defmodule Quillex.OpenPickerListKeysSpex do
  @moduledoc """
  Home, End, PgUp and PgDn move the Open picker's selection, as in every
  list: End then Enter opens the last file of a long folder.

  The picker's list took only Up and Down: End left the selection where it
  was, and Enter then opened (or entered) that row; a file 22 rows down took
  22 presses of Down (QA B-263).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # Sorts before every other entry of the project root, so it is row 0 when
  # the picker opens there; 40 files fill more than one page of rows.
  @dir "000_a263_dir"
  @files for i <- 1..40, do: "f#{String.pad_leading("#{i}", 2, "0")}.txt"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    dir = Path.join(File.cwd!(), @dir)
    File.mkdir_p!(dir)
    for name <- @files, do: File.write!(Path.join(dir, name), name <> "\n")

    on_exit(fn ->
      RealKeys.key(:key_esc)
      AppReset.reset!()
      File.rm_rf(Path.join(File.cwd!(), @dir))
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

  defp names, do: Enum.map(Quillex.Buffer.list(), & &1.name)

  defp opened(before), do: names() -- before

  # Ctrl+O, then Enter on row 0 (the folder) to list its 40 files.
  defp open_the_folder(context) do
    Process.sleep(300)
    before = names()
    RealKeys.letter("o", [:ctrl])
    assert wait_until(fn -> Query.text_visible?("Cancel") end), "Open did not open"
    Process.sleep(400)
    RealKeys.key(:key_enter)

    assert wait_until(fn -> Query.text_visible?(Path.join(File.cwd!(), @dir)) end),
           "Enter on row 0 did not list #{@dir}"

    Process.sleep(300)
    {:ok, Map.put(context, :before, before)}
  end

  defp press_then_enter(keys) do
    for key <- keys, do: RealKeys.key(key)
    Process.sleep(300)
    RealKeys.key(:key_enter)
  end

  defp assert_opened(context, name) do
    assert wait_until(fn -> opened(context.before) != [] end),
           "Enter opened nothing (picker still up: #{Query.text_visible?("Cancel")})"

    assert opened(context.before) == [name]
  end

  spex "Open picker: Home, End, PgUp, PgDn",
    description: "the list keys every list has move the Open picker's selection",
    tags: [:files, :file_picker, :keyboard, :qa] do
    scenario "End, then Enter, opens the folder's last file" do
      given_ "the Open picker listing a folder of 40 files", context do
        open_the_folder(context)
      end

      when_ "the user presses End, then Enter", context do
        press_then_enter([:key_end])
        {:ok, context}
      end

      then_ "the last file opened", context do
        assert_opened(context, List.last(@files))
        {:ok, context}
      end
    end

    scenario "Home after End goes back to the first file" do
      given_ "the Open picker listing the folder", context do
        open_the_folder(context)
      end

      when_ "the user presses End, Home, Down, then Enter", context do
        press_then_enter([:key_end, :key_home, :key_down])
        {:ok, context}
      end

      then_ "the second file opened", context do
        assert_opened(context, Enum.at(@files, 1))
        {:ok, context}
      end
    end

    scenario "PgDn moves a page; PgUp comes back by the same page" do
      given_ "the Open picker listing the folder", context do
        open_the_folder(context)
      end

      when_ "the user presses PgDn twice, PgUp once, then Enter", context do
        press_then_enter([:key_pagedown, :key_pagedown, :key_pageup])
        {:ok, context}
      end

      then_ "a file a page down opened: more than one row, short of the end", context do
        assert wait_until(fn -> opened(context.before) != [] end), "Enter opened nothing"
        [name] = opened(context.before)
        row = Enum.find_index(@files, &(&1 == name))
        assert row > 1 and row < length(@files) - 1, "PgDn ×2 + PgUp landed on row #{row}"
        {:ok, context}
      end
    end
  end
end
