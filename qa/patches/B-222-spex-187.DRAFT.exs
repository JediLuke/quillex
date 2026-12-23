defmodule Quillex.OpenPickerTakesKeyRepeatSpex do
  @moduledoc """
  A held Down (or Up) in the Open picker keeps moving, as in any list.

  QA B-222: the picker's reducer took key presses (key_state 1) only, so the
  repeats a held arrow sends (key_state 2) were dropped: holding Down in a
  long folder moved one row. Enter stays press-only: a held Enter must not
  open a file in the folder its press just entered.

  Copy to test/spex/quillex/187_open_picker_takes_key_repeat_spex.exs.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, RealKeys}

  # Sorts before every other entry in the project root (spex 101's trick), so
  # it is row 0; its files are rows 0..4 inside it.
  @dir "000_a_b222_dir"
  @files ~w(a.txt b.txt c.txt d.txt e.txt)

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    dir = Path.join(File.cwd!(), @dir)
    File.mkdir_p!(dir)
    for name <- @files, do: File.write!(Path.join(dir, name), "#{name}\n")

    on_exit(fn ->
      AppReset.reset!()
      File.rm_rf(Path.join(File.cwd!(), @dir))
    end)

    :ok
  end

  defp wait_until(fun, attempts \\ 30) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp active_name do
    case Quillex.Buffer.active() do
      %{name: name} -> name
      other -> other
    end
  end

  defp open_picker_inside_dir! do
    RealKeys.letter("o", [:ctrl])
    Process.sleep(600)
    # Row 0 is @dir: Enter goes into it, and a.txt is selected.
    RealKeys.key(:key_enter)
    Process.sleep(400)
  end

  spex "The Open picker takes a held arrow's repeats",
    tags: [:phase_187, :keyboard, :file_picker, :key_repeat] do
    scenario "a held Down moves one row per repeat" do
      given_ "the Open picker inside a folder of a..e.txt, a.txt selected", context do
        open_picker_inside_dir!()
        {:ok, context}
      end

      when_ "Down is held (one press, two repeats), then Enter", context do
        RealKeys.hold(:key_down, 2)
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "d.txt opens, not b.txt", context do
        assert wait_until(fn -> active_name() == "d.txt" end),
               "the held Down did not repeat: #{inspect(active_name())} opened " <>
                 "(b.txt = only the press moved)"

        {:ok, context}
      end
    end

    scenario "a held Up moves one row per repeat" do
      given_ "the Open picker inside the folder, e.txt selected by four presses", context do
        open_picker_inside_dir!()
        for _ <- 1..4, do: RealKeys.key(:key_down)
        Process.sleep(200)
        {:ok, context}
      end

      when_ "Up is held (one press, two repeats), then Enter", context do
        RealKeys.hold(:key_up, 2)
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "b.txt opens, not d.txt", context do
        assert wait_until(fn -> active_name() == "b.txt" end),
               "the held Up did not repeat: #{inspect(active_name())} opened " <>
                 "(d.txt = only the press moved)"

        {:ok, context}
      end
    end
  end
end
