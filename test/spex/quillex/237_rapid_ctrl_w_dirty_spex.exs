defmodule Quillex.RapidCtrlWDirtySpex do
  @moduledoc """
  Ctrl+W tapped twice fast on a dirty tab shows ONE Unsaved Changes dialog.
  The dialog takes the keyboard only once it has started, so a second Ctrl+W
  already on its way reached the root and stacked a second dialog on the
  first: the scrim went near-black (QA B-318).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  defp dialog_titles do
    ScriptInspector.extract_rendered_text_with_positions()
    |> Enum.count(fn {text, _pos} -> text == "Unsaved Changes" end)
  end

  spex "Ctrl+W tapped twice on a dirty tab",
    description: "a dirty untitled tab, Ctrl+W ×2 back to back: one dialog",
    tags: [:tabs, :keyboard, :close, :regression] do
    scenario "two Ctrl+W taps with no gap between them" do
      given_ "a dirty untitled tab", context do
        {:ok, _} = Quillex.Buffer.new(%{})
        assert wait_until(fn -> length(Quillex.Buffer.list()) == 2 end)
        Process.sleep(300)
        Probes.send_text("dirty")

        assert wait_until(fn -> Enum.any?(Quillex.Buffer.list(), & &1.dirty?) end),
               "setup: the new tab never went dirty"

        Process.sleep(300)
        {:ok, context}
      end

      when_ "Ctrl+W is tapped twice back to back", context do
        RealKeys.taps(:key_w, 2, [:ctrl])
        Process.sleep(1_000)
        {:ok, context}
      end

      then_ "one Unsaved Changes dialog is drawn, and Cancel leaves the tab open", context do
        assert dialog_titles() == 1,
               "#{dialog_titles()} Unsaved Changes dialogs drawn, one stacked on another"

        Probes.click_element("unsaved_prompt_btn_cancel")
        assert wait_until(fn -> dialog_titles() == 0 end), "Cancel did not close the dialog"
        assert Enum.any?(Quillex.Buffer.list(), & &1.dirty?)
        {:ok, context}
      end
    end
  end
end
