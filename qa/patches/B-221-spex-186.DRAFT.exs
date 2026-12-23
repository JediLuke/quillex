defmodule Quillex.GotoLineTakesKeyRepeatSpex do
  @moduledoc """
  A held key repeats in Go to Line, as it does in the document and the file
  finder.

  QA B-221: the prompt took key presses (action 1) and swallowed releases
  (action 0); the repeats a held key sends (action 2) fell through to the
  root's catch-all. Holding Backspace on "29" deleted one digit, so the next
  digit made "27"; holding 2 typed one "2". Sublime's Goto Line repeats.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.{AppReset, RealKeys}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp active, do: Quillex.Buffer.active()

  defp cursor do
    {:ok, snapshot} = Quillex.Buffer.fetch(active())
    snapshot.cursor
  end

  defp fresh_buffer!(name) do
    {:ok, _ref} = Quillex.Buffer.new(%{name: name, data: Enum.map(1..40, &"line #{&1}")})

    assert wait_until(fn -> match?(%{name: ^name}, active()) end),
           "setup: #{name} never became active"

    Process.sleep(400)
  end

  spex "Go to Line takes a held key's repeats",
    tags: [:phase_186, :keyboard, :goto_line, :key_repeat] do
    scenario "a held Backspace clears the whole number" do
      given_ "a 40-line buffer and Go to Line holding 29", context do
        fresh_buffer!("repeat-backspace.txt")
        RealKeys.letter("g", [:ctrl])
        Process.sleep(500)
        RealKeys.key(:key_2, "2")
        RealKeys.key(:key_9, "9")
        Process.sleep(200)
        {:ok, context}
      end

      when_ "Backspace is held (one press, one repeat), then 7 and Enter", context do
        RealKeys.hold(:key_backspace, 1)
        Process.sleep(200)
        RealKeys.key(:key_7, "7")
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the caret is on line 7, not 27", context do
        assert wait_until(fn -> match?({7, _}, cursor()) end),
               "the held Backspace did not repeat: cursor #{inspect(cursor())} " <>
                 "(line 27 = only one digit was deleted)"

        {:ok, context}
      end
    end

    scenario "a held digit repeats" do
      given_ "a 40-line buffer and an empty Go to Line", context do
        fresh_buffer!("repeat-digit.txt")
        RealKeys.letter("g", [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      when_ "2 is held (one press, one repeat), then Enter", context do
        RealKeys.hold(:key_2, 1)
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the caret is on line 22, not 2", context do
        assert wait_until(fn -> match?({22, _}, cursor()) end),
               "the held 2 did not repeat: cursor #{inspect(cursor())} (line 2 = one digit typed)"

        {:ok, context}
      end
    end
  end
end
