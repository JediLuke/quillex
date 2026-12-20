defmodule Quillex.CtrlTabDoesNotTypeSpex do
  @moduledoc """
  Ctrl+Tab is a command chord, never a character.

  In every tabbed editor Ctrl+Tab (and Ctrl+Shift+Tab) moves between tabs.
  Quillex does not bind it to anything yet, but the editor's Tab clause took
  the key whatever modifiers were held, so pressing it out of habit put a
  literal tab into the document and made a clean file dirty (QA B-006).

  The chord is sent the way a keyboard sends it: the modifier keys go down,
  the Tab press and release carry them, then the modifiers come up. Tab has
  no codepoint, so nothing else reaches the editor.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Tools
  alias Quillex.TestHelpers.AppReset

  defp active_snapshot do
    state = :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state
    {:ok, snapshot} = Quillex.Buffer.fetch(state.active_buf)
    snapshot
  end

  defp click_into_buffer do
    %{x: fx, y: fy} = Quillex.TestHelpers.SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 70), trunc(fy + 16))
    Process.sleep(200)
  end

  defp modifier_key(:ctrl), do: :key_leftctrl
  defp modifier_key(:shift), do: :key_leftshift

  defp chord(key, mods) do
    Enum.each(mods, &({:ok, :sent} = Tools.send_input({:key, {modifier_key(&1), 1, []}})))
    {:ok, :sent} = Tools.send_input({:key, {key, 1, mods}})
    {:ok, :sent} = Tools.send_input({:key, {key, 0, mods}})

    mods
    |> Enum.reverse()
    |> Enum.each(&({:ok, :sent} = Tools.send_input({:key, {modifier_key(&1), 0, mods}})))

    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Ctrl+Tab never types into the document",
    description: "The tab-switching chords leave the text and the dirty flag alone",
    tags: [:keyboard, :editing, :tabs] do
    scenario "Ctrl+Tab and Ctrl+Shift+Tab insert nothing" do
      given_ "a buffer holding one word, caret at its end", context do
        AppReset.reset!()
        Process.sleep(300)
        click_into_buffer()
        Probes.send_text("word")
        Process.sleep(300)
        assert active_snapshot().lines == ["word"], "the setup text never arrived"
        {:ok, context}
      end

      when_ "Ctrl+Tab, then Ctrl+Shift+Tab, are pressed", context do
        chord(:key_tab, [:ctrl])
        chord(:key_tab, [:ctrl, :shift])
        {:ok, context}
      end

      then_ "the document still holds exactly the word", context do
        assert active_snapshot().lines == ["word"],
               "a tab-switching chord typed into the document: #{inspect(active_snapshot().lines)}"

        {:ok, context}
      end

      when_ "a plain Tab is pressed", context do
        chord(:key_tab, [])
        {:ok, context}
      end

      then_ "it still indents, so the chords above really reached the editor", context do
        assert active_snapshot().lines == ["word\t"],
               "plain Tab should insert a tab: #{inspect(active_snapshot().lines)}"

        {:ok, context}
      end
    end
  end
end
