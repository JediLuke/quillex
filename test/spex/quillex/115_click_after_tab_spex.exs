defmodule Quillex.ClickAfterTabSpex do
  @moduledoc """
  A click after a mid-line tab lands on the character under the pointer.
  TextField measured each character alone to find the clicked column, and a
  lone tab always measured a full tab width, while it is drawn only to the
  next tab stop: every tab before the click pushed the caret columns to the
  left of the pointer (QA B-096).

  No pixel knowledge needed: at the default tab width of 4, `tab<TAB>sep…`
  and `tab sep…` are drawn identically, so a click at the same X on both
  lines must give the same column.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.SemanticHelpers

  @tabbed "tab\tseparated\tvalues"
  @spaced "tab separated   values"

  defp snapshot(ref) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot
  end

  # Line n's middle is 16 px below the frame top; rows are 24 px apart.
  defp click_line(line, dx) do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(fx + dx, fy + 16 + (line - 1) * 24)
    # Far enough apart that the next click is never a double-click.
    Process.sleep(700)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "A click after a tab lands where it was aimed",
    description: "Click past a mid-line tab, compared with the same text spaced out",
    tags: [:mouse, :cursor, :tabs] do
    scenario "The same X gives the same column with a tab or with spaces" do
      given_ "a tabbed line over the same line written with spaces", context do
        {:ok, ref} = Quillex.Buffer.new(%{name: "click-tab.txt", data: [@tabbed, @spaced, "end"]})
        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)
        click_line(3, 90)
        {:ok, Map.put(context, :ref, ref)}
      end

      then_ "clicks in `separated` and on `values` match", context do
        for dx <- [200, 330] do
          click_line(2, dx)
          {2, spaced_col} = snapshot(context.ref).cursor
          click_line(1, dx)
          {1, tabbed_col} = snapshot(context.ref).cursor

          # Same character on screen, so the same place in the text: the
          # spaced line's three spaces before `values` are the tabbed line's
          # one tab. (Clicks inside them are not compared: a tab rounds as
          # one character.)
          refute spaced_col in 15..16, "x+#{dx} landed inside the gap: pick another X"
          expected = if spaced_col >= 17, do: spaced_col - 2, else: spaced_col

          assert tabbed_col == expected,
                 "at x+#{dx} the spaced line gave column #{spaced_col}, " <>
                   "the tabbed line #{tabbed_col}, not #{expected}"
        end

        {:ok, context}
      end
    end
  end
end
