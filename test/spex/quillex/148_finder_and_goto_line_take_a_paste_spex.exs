defmodule Quillex.FinderAndGotoLineTakeAPasteSpex do
  @moduledoc """
  Ctrl+V pastes into the Ctrl+P file finder and into Go to Line.

  QA B-158: both popups own the keyboard and had no paste: Ctrl+V left the
  field empty and said nothing. Sublime's Goto Anything and Goto Line take
  a paste. The finder takes the clipboard's first line; Go to Line takes a
  number.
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

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp active, do: Quillex.Buffer.active()

  spex "Ctrl+V reaches the file finder and Go to Line",
    tags: [:phase_148, :clipboard, :keyboard, :file_finder, :goto_line] do
    scenario "a file name pasted into Ctrl+P opens that file" do
      given_ "a clipboard holding a file name and a second line", context do
        File.write!(@clipboard, "mix.exs\nnot this line")
        {:ok, context}
      end

      when_ "Ctrl+P, Ctrl+V and Enter are pressed", context do
        RealKeys.letter("p", [:ctrl])
        Process.sleep(600)
        RealKeys.letter("v", [:ctrl])
        Process.sleep(600)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "mix.exs is the active buffer", context do
        assert wait_until(fn -> match?(%{name: "mix.exs"}, active()) end),
               "the pasted name opened nothing: the active buffer is #{inspect(active())}"

        {:ok, context}
      end
    end

    scenario "a line number pasted into Go to Line goes there" do
      given_ "a 30-line buffer with the caret on line 1 and 24 on the clipboard", context do
        {:ok, _ref} =
          Quillex.Buffer.new(%{name: "paste-goto.txt", data: Enum.map(1..30, &"line #{&1}")})

        assert wait_until(fn -> match?(%{name: "paste-goto.txt"}, active()) end),
               "setup: the new buffer never became active"

        File.write!(@clipboard, "24\n")
        Process.sleep(400)
        {:ok, context}
      end

      when_ "Ctrl+G, Ctrl+V and Enter are pressed", context do
        RealKeys.letter("g", [:ctrl])
        Process.sleep(500)
        RealKeys.letter("v", [:ctrl])
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the caret is on line 24", context do
        assert wait_until(fn ->
                 {:ok, snapshot} = Quillex.Buffer.fetch(active())
                 match?({24, _}, snapshot.cursor)
               end),
               "the pasted line number went nowhere: cursor " <>
                 inspect(elem(Quillex.Buffer.fetch(active()), 1).cursor)

        {:ok, context}
      end
    end
  end
end
