defmodule Quillex.DeleteLineOverSelectionSpex do
  @moduledoc """
  Ctrl+D (Delete Line) with a selection spanning lines deletes every line
  the selection touches, as Sublime's Delete Line does, and one Ctrl+Z puts
  them back with the selection. It used to delete only the caret's line,
  and undo came back without the selection (QA B-079).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @lines ["one", "two", "three", "four", "five"]

  defp snapshot(ref) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot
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

  # Line 1's middle row is 16 px below the frame top; rows are 24 px apart.
  defp point(line, dx) do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    {fx + dx, fy + 16 + (line - 1) * 24}
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Ctrl+D over a selection spanning lines",
    description: "Select from line 2 into line 4 with Shift+Down, Ctrl+D, then Ctrl+Z",
    tags: [:editing, :selection, :keyboard, :undo] do
    scenario "Delete the three touched lines, then undo" do
      given_ "five lines, line 2 col 2 to line 4 col 2 selected with the keyboard", context do
        {:ok, ref} = Quillex.Buffer.new(%{name: "delete-lines.txt", data: @lines})

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)

        {x, y} = point(2, 120)
        Probes.click(x, y)
        assert wait_until(fn -> match?({2, _}, snapshot(ref).cursor) end)

        RealKeys.key(:key_home)
        RealKeys.key(:key_right)
        RealKeys.shift(:key_down)
        RealKeys.shift(:key_down)

        assert wait_until(fn -> snapshot(ref).selection == %{start: {2, 2}, end: {4, 2}} end),
               "the setup selection is wrong: #{inspect(snapshot(ref).selection)}"

        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user presses Ctrl+D", context do
        RealKeys.letter("d", [:ctrl])
        assert wait_until(fn -> snapshot(context.ref).lines != @lines end)
        {:ok, context}
      end

      then_ "lines 2, 3 and 4 are gone, the caret at the start of what was line 5", context do
        snap = snapshot(context.ref)

        assert snap.lines == ["one", "five"],
               "Ctrl+D should delete every selected line, got #{inspect(snap.lines)}"

        assert snap.selection == nil
        assert snap.cursor == {2, 1}
        {:ok, context}
      end

      then_ "one Ctrl+Z restores the lines and the selection", context do
        RealKeys.letter("z", [:ctrl])

        assert wait_until(fn -> snapshot(context.ref).lines == @lines end),
               "Ctrl+Z should restore the lines, got #{inspect(snapshot(context.ref).lines)}"

        assert snapshot(context.ref).selection == %{start: {2, 2}, end: {4, 2}},
               "Ctrl+Z should restore the selection, got #{inspect(snapshot(context.ref).selection)}"

        {:ok, context}
      end
    end

    scenario "A selection ending at column 1 does not take that line" do
      given_ "line 2 selected whole with Shift+Down from its start", context do
        {:ok, ref} = Quillex.Buffer.new(%{name: "delete-lines-2.txt", data: @lines})

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)

        {x, y} = point(2, 120)
        Probes.click(x, y)
        assert wait_until(fn -> match?({2, _}, snapshot(ref).cursor) end)

        RealKeys.key(:key_home)
        RealKeys.shift(:key_down)

        assert wait_until(fn -> snapshot(ref).selection == %{start: {2, 1}, end: {3, 1}} end),
               "the setup selection is wrong: #{inspect(snapshot(ref).selection)}"

        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user presses Ctrl+D", context do
        RealKeys.letter("d", [:ctrl])
        assert wait_until(fn -> snapshot(context.ref).lines != @lines end)
        {:ok, context}
      end

      then_ "only line 2 is deleted", context do
        snap = snapshot(context.ref)

        assert snap.lines == ["one", "three", "four", "five"],
               "Ctrl+D should delete only the line selected whole, got #{inspect(snap.lines)}"

        {:ok, context}
      end
    end
  end
end
