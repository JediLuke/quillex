defmodule Quillex.HeldFindNextSpex do
  @moduledoc """
  A held F3, Shift+F3 or Shift+Enter keeps walking the matches, as a held
  Enter in the find bar already does.

  QA B-223: plain Enter reaches the query TextField, which takes key repeats
  (key_state 2); Shift+Enter, F3 and Shift+F3 are read by SearchBar (and F3 /
  Shift+F3 by the document's TextField), on the press (key_state 1) only, so
  holding them moved one match. Sublime repeats every one of them.

  Copy to test/spex/quillex/188_held_find_next_spex.exs.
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

  defp wait_until(fun, attempts \\ 30) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp snapshot do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot
  end

  defp line, do: elem(snapshot().cursor, 0)

  defp assert_line(expected, what) do
    assert wait_until(fn -> line() == expected end),
           "#{what}: the caret is on line #{line()}, expected #{expected}"
  end

  spex "Held find keys repeat",
    tags: [:phase_188, :keyboard, :search, :find, :key_repeat] do
    scenario "held F3, Shift+F3 and Shift+Enter with the find bar focused" do
      given_ "ten lines of `foo N` and the find bar on the first match", context do
        {:ok, _ref} =
          Quillex.Buffer.new(%{name: "held-f3.txt", data: Enum.map(1..10, &"foo #{&1}")})

        assert wait_until(fn -> match?(%{name: "held-f3.txt"}, Quillex.Buffer.active()) end),
               "setup: the new buffer never became active"

        Process.sleep(400)
        RealKeys.letter("f", [:ctrl])
        Process.sleep(500)
        RealKeys.letter("a", [:ctrl])
        Enum.each(~w(f o o), &RealKeys.letter(&1, []))

        assert wait_until(fn -> length(snapshot().search.matches) == 10 end),
               "setup: #{inspect(snapshot().search)}"

        Process.sleep(300)
        {:ok, Map.put(context, :start, line())}
      end

      when_ "F3 is held (one press, two repeats)", context do
        RealKeys.hold(:key_f3, 2)
        {:ok, context}
      end

      then_ "the caret moved three matches on", context do
        assert_line(context.start + 3, "the held F3 did not repeat")
        {:ok, context}
      end

      when_ "Shift+F3 is held (one press, two repeats)", context do
        RealKeys.hold(:key_f3, 2, [:shift])
        {:ok, context}
      end

      then_ "the caret moved three matches back", context do
        assert_line(context.start, "the held Shift+F3 did not repeat")
        {:ok, context}
      end

      when_ "F3 is held again, then Shift+Enter is held (one press, two repeats each)", context do
        RealKeys.hold(:key_f3, 2)
        assert_line(context.start + 3, "setup: the second held F3")
        RealKeys.hold(:key_enter, 2, [:shift])
        {:ok, context}
      end

      then_ "Shift+Enter moved three matches back too", context do
        assert_line(context.start, "the held Shift+Enter did not repeat")
        {:ok, context}
      end
    end
  end
end
