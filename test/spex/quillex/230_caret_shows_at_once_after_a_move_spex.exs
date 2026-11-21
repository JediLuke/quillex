defmodule Quillex.CaretShowsAtOnceAfterAMoveSpex do
  @moduledoc """
  The caret is drawn at its new place the moment it moves, as in Sublime Text.

  The caret blinks every 500 ms, and a move did not restart the blink: a key
  pressed during the blink's off half moved the caret while it stayed
  hidden, so for up to half a second nothing on screen showed where typing
  would go, and the drawn caret (Scenic leaves a hidden primitive out of the
  semantic table) still stood at its old place (QA B-310). A move now shows
  the caret and starts the blink over.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers
  alias Quillex.TestHelpers.SemanticProbe

  # Well under the 500 ms blink: a caret left hidden by the move is still
  # hidden when this runs out.
  @shown_within_ms 150
  # Presses spaced so that sixteen of them span several blinks, landing in
  # both halves of it.
  @between_presses_ms 170

  defp wait_until(fun, budget_ms) do
    deadline = System.monotonic_time(:millisecond) + budget_ms
    poll(fun, deadline)
  end

  defp poll(fun, deadline) do
    cond do
      fun.() ->
        true

      System.monotonic_time(:millisecond) > deadline ->
        false

      true ->
        Process.sleep(10)
        poll(fun, deadline)
    end
  end

  # Where the caret is DRAWN: its rect on screen, not the buffer's cursor.
  defp caret_left do
    %{entry: %{screen_bounds: %{left: left}}} = SemanticProbe.dump(:cursor)
    left
  end

  defp snapshot do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot
  end

  # Press the key, wait for the buffer to take it, then let a full blink
  # cycle pass so the drawn caret has settled whatever the blink's phase.
  defp settled_left(key, cursor) do
    RealKeys.key(key)
    assert wait_until(fn -> snapshot().cursor == cursor end, 2_000)
    Process.sleep(1_100)
    caret_left()
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 120), trunc(fy + 16))
    Process.sleep(500)
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "The caret shows at once where it moved",
    description: "Home and End pressed in turn, the drawn caret read straight after each",
    tags: [:keyboard, :cursor] do
    scenario "every Home and End press draws the caret at its new place at once" do
      given_ "a line of ten letters, and where Home and End draw the caret", context do
        RealKeys.letter("a", [:ctrl])
        RealKeys.key(:key_backspace)
        for letter <- String.graphemes("abcdefghij"), do: RealKeys.letter(letter, [])
        assert wait_until(fn -> snapshot().lines == ["abcdefghij"] end, 2_000)

        home = settled_left(:key_home, {1, 1})
        end_ = settled_left(:key_end, {1, 11})
        assert end_ > home, "End drew the caret at #{end_}, Home at #{home}"

        {:ok, Map.merge(context, %{home: home, end: end_})}
      end

      when_ "Home and End are pressed in turn, sixteen times", context do
        late =
          for i <- 1..16, reduce: [] do
            late ->
              {key, cursor, left} =
                if rem(i, 2) == 1,
                  do: {:key_home, {1, 1}, context.home},
                  else: {:key_end, {1, 11}, context.end}

              Process.sleep(@between_presses_ms)
              RealKeys.key(key)
              assert wait_until(fn -> snapshot().cursor == cursor end, 2_000)

              if wait_until(fn -> caret_left() == left end, @shown_within_ms),
                do: late,
                else: [{i, key, caret_left()} | late]
          end

        {:ok, Map.put(context, :late, Enum.reverse(late))}
      end

      then_ "the caret was drawn at its new place straight after every press", context do
        assert context.late == [],
               "not drawn at its new place within #{@shown_within_ms} ms " <>
                 "(press, key, drawn left; Home #{context.home}, End #{context.end}): " <>
                 inspect(context.late)

        {:ok, context}
      end
    end
  end
end
