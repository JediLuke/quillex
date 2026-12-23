defmodule Quillex.DragDoesNotSurviveItsTabSpex do
  @moduledoc """
  A mouse drag belongs to the document it started in. The editor pane is one
  text widget that follows whichever tab is active, and it used to keep a
  drag in progress across a tab switch: press the mouse in one tab, close it
  with Ctrl+W while the button is still down, move, and the tab underneath
  got a selection anchored at the line and column pressed in the closed tab.
  The next keystroke would have replaced text the user never selected
  (QA B-362).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys}

  @lines ["alpha beta gamma", "delta epsilon zeta", "eta theta iota"]

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp snapshot(ref) do
    {:ok, snap} = Quillex.Buffer.fetch(ref)
    snap
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "A drag held through Ctrl+W ends with its tab",
    description: "press in one tab, Ctrl+W, drag over the next tab's text, release",
    tags: [:tabs, :mouse, :keyboard, :regression] do
    scenario "the tab left behind gets no selection" do
      given_ "a three-line tab with its caret at the start, and a second tab in front of it",
             context do
        {:ok, left} = Quillex.Buffer.new(%{data: @lines, dirty: false})
        assert wait_until(fn -> Quillex.Buffer.active() == left end)

        {:ok, front} = Quillex.Buffer.new(%{data: ["one two three four five six"], dirty: false})
        assert wait_until(fn -> Quillex.Buffer.active() == front end)
        Process.sleep(500)

        assert snapshot(left).selection == nil
        {:ok, Map.merge(context, %{left: left, front: front})}
      end

      when_ "the mouse goes down in the front tab, Ctrl+W closes it, and the mouse drags on",
            context do
        Probes.mouse_down(300, 52)
        Process.sleep(100)
        RealKeys.chord(:key_w, [:ctrl])

        assert wait_until(fn -> Quillex.Buffer.active() == context.left end),
               "setup: Ctrl+W did not close the front tab"

        Process.sleep(400)

        for x <- [150, 200, 260] do
          Probes.send_mouse_move(x, 76)
          Process.sleep(60)
        end

        RealKeys.release(260, 76)
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the tab left behind has no selection and its caret did not move", context do
        snap = snapshot(context.left)

        assert snap.selection == nil,
               "the drag from the closed tab selected #{inspect(snap.selection)} in the tab left behind"

        assert snap.cursor == {1, 1}, "the caret moved to #{inspect(snap.cursor)}"
        {:ok, context}
      end
    end
  end
end
