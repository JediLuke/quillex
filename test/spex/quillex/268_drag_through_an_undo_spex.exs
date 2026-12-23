defmodule Quillex.DragThroughAnUndoSpex do
  @moduledoc """
  A drag's selection always lies inside the document. Press the mouse in
  lines that were just pasted, undo the paste with Ctrl+Z while the button
  is still down, and drag on: the drag kept the line and column it was
  pressed at, so the buffer ended up selecting from a line that no longer
  existed (`{10, 10}` in a 6-line buffer). Ctrl+C then copied a line break
  that is not in the text (QA B-363).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys}

  @lines ["aaa line", "bbb line", "ccc line", "ddd line", "eee line", ""]
  @pasted Enum.map_join(1..7, "\n", &"p#{&1} pasted")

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

  defp inside?(lines, {line, col}) do
    line >= 1 and line <= length(lines) and col >= 1 and
      col <= String.length(Enum.at(lines, line - 1)) + 1
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "A drag held through Ctrl+Z selects only text that exists",
    description: "paste seven lines, press in them, Ctrl+Z, drag up, release",
    tags: [:mouse, :keyboard, :undo, :selection, :regression] do
    scenario "the selection ends inside the shortened document" do
      given_ "a six-line buffer with seven lines pasted at its end", context do
        {:ok, ref} = Quillex.Buffer.new(%{data: @lines, dirty: false})
        assert wait_until(fn -> Quillex.Buffer.active() == ref end)
        Process.sleep(500)

        RealKeys.chord(:key_end, [:ctrl])
        # The test environment's clipboard is this file (config/test.exs).
        File.write!("/tmp/quillex_test_clipboard", @pasted)
        RealKeys.chord(:key_v, [:ctrl])

        assert wait_until(fn -> length(snapshot(ref).lines) == 12 end),
               "setup: the paste never landed: #{inspect(snapshot(ref).lines)}"

        Process.sleep(400)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the mouse goes down on pasted line 10, Ctrl+Z undoes the paste, and the mouse drags up to line 2",
            context do
        Probes.mouse_down(300, 266)
        Process.sleep(100)
        RealKeys.chord(:key_z, [:ctrl])

        assert wait_until(fn -> snapshot(context.ref).lines == @lines end),
               "setup: Ctrl+Z did not undo the paste: #{inspect(snapshot(context.ref).lines)}"

        Process.sleep(400)

        for x <- [200, 150, 120] do
          Probes.send_mouse_move(x, 76)
          Process.sleep(60)
        end

        RealKeys.release(120, 76)
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the drag selected text, and both ends of it are in the document", context do
        snap = snapshot(context.ref)
        assert snap.lines == @lines
        assert %{start: from, end: to} = snap.selection, "the drag selected nothing"
        assert to |> elem(0) == 2, "the drag did not follow the mouse to line 2: #{inspect(to)}"

        assert inside?(snap.lines, from) and inside?(snap.lines, to),
               "the selection #{inspect(snap.selection)} reaches outside the #{length(snap.lines)}-line document"

        {:ok, context}
      end
    end
  end
end
