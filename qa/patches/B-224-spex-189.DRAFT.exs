defmodule Quillex.HeldEditChordsRepeatSpex do
  @moduledoc """
  A held Ctrl+Z keeps undoing, a held Ctrl+Y keeps redoing, a held Ctrl+V
  keeps pasting and a held Ctrl+D keeps deleting lines, as in Sublime (and
  as a held Backspace already does here).

  QA B-224: the document's store-backed bindings matched the press
  (key_state 1) only, so a held chord acted once. Every keystroke is its own
  undo step (Q-012), so undoing a typed word meant one press per letter.

  Copy to test/spex/quillex/189_held_edit_chords_repeat_spex.exs.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, RealKeys}

  # The test environment's clipboard is this file (config/test.exs).
  @clipboard "/tmp/quillex_test_clipboard"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  defp wait_until(fun, attempts \\ 30) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp lines do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot.lines
  end

  defp fresh_buffer!(name, data) do
    {:ok, _ref} = Quillex.Buffer.new(%{name: name, data: data})

    assert wait_until(fn -> match?(%{name: ^name}, Quillex.Buffer.active()) end),
           "setup: #{name} never became active"

    Process.sleep(400)
  end

  spex "Held editing chords repeat in the document",
    tags: [:phase_189, :keyboard, :undo, :clipboard, :key_repeat] do
    scenario "held Ctrl+Z undoes, held Ctrl+Y redoes, step after step" do
      given_ "abcdef typed into an empty buffer, one key at a time", context do
        fresh_buffer!("held-undo.txt", [""])
        Enum.each(~w(a b c d e f), &RealKeys.letter(&1, []))
        assert wait_until(fn -> lines() == ["abcdef"] end), "setup: #{inspect(lines())}"
        {:ok, context}
      end

      when_ "Ctrl+Z is held (one press, three repeats)", context do
        RealKeys.hold(:key_z, 3, [:ctrl])
        {:ok, context}
      end

      then_ "four keystrokes are undone", context do
        assert wait_until(fn -> lines() == ["ab"] end),
               "the held Ctrl+Z did not repeat: #{inspect(lines())} (abcde = one undo)"

        {:ok, context}
      end

      when_ "Ctrl+Y is held (one press, one repeat)", context do
        RealKeys.hold(:key_y, 1, [:ctrl])
        {:ok, context}
      end

      then_ "two keystrokes are redone", context do
        assert wait_until(fn -> lines() == ["abcd"] end),
               "the held Ctrl+Y did not repeat: #{inspect(lines())} (abc = one redo)"

        {:ok, context}
      end
    end

    scenario "held Ctrl+V pastes again and again" do
      given_ "an empty buffer and xy on the clipboard", context do
        File.write!(@clipboard, "xy")
        fresh_buffer!("held-paste.txt", [""])
        {:ok, context}
      end

      when_ "Ctrl+V is held (one press, two repeats)", context do
        RealKeys.hold(:key_v, 2, [:ctrl])
        {:ok, context}
      end

      then_ "xy is pasted three times", context do
        assert wait_until(fn -> lines() == ["xyxyxy"] end),
               "the held Ctrl+V did not repeat: #{inspect(lines())} (xy = one paste)"

        {:ok, context}
      end
    end

    scenario "held Ctrl+D deletes line after line" do
      given_ "six lines, the caret on the first", context do
        fresh_buffer!("held-delete-line.txt", Enum.map(1..6, &"line #{&1}"))
        {:ok, context}
      end

      when_ "Ctrl+D is held (one press, two repeats)", context do
        RealKeys.hold(:key_d, 2, [:ctrl])
        {:ok, context}
      end

      then_ "three lines are gone", context do
        assert wait_until(fn -> lines() == ["line 4", "line 5", "line 6"] end),
               "the held Ctrl+D did not repeat: #{inspect(lines())} (5 lines = one delete)"

        {:ok, context}
      end
    end
  end
end
