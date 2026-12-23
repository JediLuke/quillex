defmodule Quillex.HeldFindNextSpex do
  @moduledoc """
  A held F3, Shift+F3 or Shift+Enter keeps walking the matches, as a held
  Enter in the find bar already does.

  QA B-223: plain Enter reaches the query TextField, which takes key repeats
  (key_state 2); Shift+Enter, F3 and Shift+F3 are read by SearchBar (and F3 /
  Shift+F3 by the document's TextField), on the press (key_state 1) only, so
  holding them moved one match. Sublime repeats every one of them.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticHelpers}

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

    # With the document clicked, F3 and Shift+F3 are the editor's own keys
    # (TextField's store-backed bindings), not the find bar's.
    scenario "held F3 and Shift+F3 with the document clicked" do
      given_ "the bar still on foo, and a click at the end of line 1", context do
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 300), trunc(fy + 16))

        assert wait_until(fn -> snapshot().cursor == {1, 6} end),
               "setup: the click did not land at the end of line 1: #{inspect(snapshot().cursor)}"

        Process.sleep(300)
        {:ok, context}
      end

      when_ "F3 is held (one press, two repeats)", context do
        RealKeys.hold(:key_f3, 2)
        {:ok, context}
      end

      then_ "the caret moved three matches on, to line 4", context do
        assert_line(4, "the held F3 in the document did not repeat")
        {:ok, context}
      end

      when_ "Shift+F3 is held (one press, two repeats)", context do
        RealKeys.hold(:key_f3, 2, [:shift])
        {:ok, context}
      end

      then_ "the caret moved three matches back, to line 1", context do
        assert_line(1, "the held Shift+F3 in the document did not repeat")
        {:ok, context}
      end
    end
  end
end
