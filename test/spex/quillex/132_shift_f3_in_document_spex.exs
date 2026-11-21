defmodule Quillex.ShiftF3InDocumentSpex do
  @moduledoc """
  Shift+F3 finds the previous match from the document, as F3 finds the next.

  With the find bar holding the keyboard both keys worked; once the document
  was clicked only F3 did, and Shift+F3 was silently dropped (QA B-132).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "Shift+F3 steps back through the matches from the document",
    description: "F3 and Shift+F3 both answer once the document has the keyboard",
    tags: [:find_bar, :keyboard, :regression] do
    scenario "three matches, the document clicked, F3 twice then Shift+F3" do
      given_ "a search for a over three lines, then a click in the document", context do
        {:ok, buf} = Quillex.Buffer.new(%{name: "shiftf3.txt", data: ["xa", "xa", "xa"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        Probes.send_keys("f", [:ctrl])
        Process.sleep(900)
        Probes.send_text("a")
        Process.sleep(500)
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 300), trunc(fy + 16))
        Process.sleep(400)
        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "we press F3 twice, then Shift+F3", context do
        RealKeys.key(:key_f3)
        Process.sleep(300)
        RealKeys.key(:key_f3)
        Process.sleep(300)
        {:ok, snap} = Quillex.Buffer.fetch(context.buf)
        assert snap.cursor == {3, 2}, "F3 did not reach the last match: #{inspect(snap.cursor)}"
        RealKeys.shift(:key_f3)
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the caret is back on the second match", context do
        {:ok, snap} = Quillex.Buffer.fetch(context.buf)
        assert snap.cursor == {2, 2}, "Shift+F3 did not move: #{inspect(snap.cursor)}"
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end

    # QA B-133: F3 went on from the last match visited (line 2), not the click.
    scenario "F3 after a click on line 3 goes to the match on line 4" do
      given_ "a search for a over five lines, then a click at the end of line 3", context do
        {:ok, buf} =
          Quillex.Buffer.new(%{name: "f3click.txt", data: ["xa", "xa", "xa", "xa", "xa"]})

        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        Probes.send_keys("f", [:ctrl])
        Process.sleep(900)
        Probes.send_text("a")
        Process.sleep(500)
        # Rows are 24 px apart at the default text size; line 1 is at fy + 16.
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 300), trunc(fy + 16 + 2 * 24))
        Process.sleep(400)
        {:ok, snap} = Quillex.Buffer.fetch(buf)
        assert {3, _} = snap.cursor
        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "we press F3", context do
        RealKeys.key(:key_f3)
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the caret is on line 4's match, not back on line 2", context do
        {:ok, snap} = Quillex.Buffer.fetch(context.buf)
        assert snap.cursor == {4, 2}, "F3 went to #{inspect(snap.cursor)}"
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
