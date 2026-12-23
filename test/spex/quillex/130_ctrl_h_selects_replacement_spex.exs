defmodule Quillex.CtrlHSelectsReplacementSpex do
  @moduledoc """
  Ctrl+H inside the find bar selects the replacement, as Ctrl+F selects the
  query.

  Ctrl+H from the query moved the keyboard to the replacement field but left
  its old text unselected, so what was typed next was appended to it
  (QA B-130; Ctrl+F's twin was B-030).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.SemanticHelpers

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "Ctrl+H in the find bar starts a new replacement",
    description: "The replacement's old text is selected, so typing replaces it",
    tags: [:find_bar, :keyboard, :regression] do
    scenario "a replacement was typed, then Ctrl+H is pressed from the query" do
      given_ "the replace bar with query b and replacement X", context do
        {:ok, buf} = Quillex.Buffer.new(%{name: "ctrlh130.txt", data: ["abc abc"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 120), trunc(fy + 16))
        Process.sleep(200)
        Probes.send_keys("h", [:ctrl])
        Process.sleep(900)
        Probes.send_text("b")
        Process.sleep(300)
        Probes.send_keys("tab", [])
        Process.sleep(200)
        Probes.send_text("X")
        Process.sleep(300)
        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "we go back to the query, press Ctrl+H, type Z and Replace All", context do
        Probes.send_keys("tab", [:shift])
        Process.sleep(300)
        Probes.send_keys("h", [:ctrl])
        Process.sleep(500)
        Probes.send_text("Z")
        Process.sleep(300)
        Probes.send_keys("enter", [:ctrl, :alt])
        Process.sleep(600)
        {:ok, context}
      end

      then_ "every b became Z, not XZ", context do
        {:ok, snap} = Quillex.Buffer.fetch(context.buf)

        assert snap.lines == ["aZc aZc"],
               "Ctrl+H left the old replacement unselected: #{inspect(snap.lines)}"

        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
