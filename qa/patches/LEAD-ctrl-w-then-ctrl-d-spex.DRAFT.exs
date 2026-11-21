defmodule Quillex.CtrlWThenADocumentShortcutSpex do
  @moduledoc """
  A document shortcut the editor itself handles (Ctrl+D, Ctrl+End), pressed
  right after Ctrl+W and before the editor has caught up with the close,
  must not crash the editor. The shortcut went to the buffer that had just
  closed, and the root scene crashed on the missing buffer process. It
  restarted with its layout reset: the tree's open folders collapsed
  (QA B-321).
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

  # What the tree draws, not what it registers: a collapsed folder's rows
  # stay in the semantic index, so an id lookup would always say "shown".
  defp shown?(path), do: Path.basename(path) in ScriptInspector.extract_rendered_text()

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  # Two clean tabs (the newest active) and config/ open in the tree: the
  # open folder is the witness that the root scene did not restart.
  defp two_tabs_and_config_open(context) do
    AppReset.reset!()
    {:ok, _} = Quillex.Buffer.new(%{})
    assert wait_until(fn -> length(Quillex.Buffer.list()) == 2 end)
    %{uuid: uuid} = Quillex.Buffer.active()

    config = Path.join(File.cwd!(), "config")
    unless shown?(config), do: toggle_file_nav()
    assert wait_until(fn -> shown?(config) end), "setup: the tree never showed config/"

    [first | _] = config |> File.ls!() |> Enum.sort()
    child = Path.join(config, first)
    unless shown?(child), do: Probes.click_element("item_text_#{config}")
    assert wait_until(fn -> shown?(child) end), "setup: the click did not open config/"
    Process.sleep(500)

    {:ok, Map.merge(context, %{uuid: uuid, child: child})}
  end

  defp assert_closed_without_restart(context, shortcut) do
    assert wait_until(fn -> context.uuid not in Enum.map(Quillex.Buffer.list(), & &1.uuid) end),
           "Ctrl+W did not close the active tab"

    Process.sleep(1_000)

    assert shown?(context.child),
           "the tree collapsed config/ (#{Path.basename(context.child)} no longer drawn): " <>
             "#{shortcut} went to the closed tab and the root scene crashed and restarted"

    {:ok, context}
  end

  spex "A document shortcut right after Ctrl+W",
    description: "Ctrl+W and Ctrl+D / Ctrl+End in one burst",
    tags: [:tabs, :keyboard, :regression] do
    scenario "Ctrl+W then Ctrl+D (delete line)" do
      given_ "two clean tabs, and config/ open in the tree", context do
        two_tabs_and_config_open(context)
      end

      when_ "Ctrl+W, then Ctrl+D before the tab bar has redrawn", context do
        RealKeys.taps(:key_w, 1, [:ctrl])
        RealKeys.taps(:key_d, 1, [:ctrl])
        {:ok, context}
      end

      then_ "the tab closed and the editor did not restart", context do
        assert_closed_without_restart(context, "Ctrl+D")
      end
    end

    scenario "Ctrl+W then Ctrl+End (end of document)" do
      given_ "two clean tabs, and config/ open in the tree", context do
        two_tabs_and_config_open(context)
      end

      when_ "Ctrl+W, then Ctrl+End before the tab bar has redrawn", context do
        RealKeys.taps(:key_w, 1, [:ctrl])
        RealKeys.taps(:key_end, 1, [:ctrl])
        {:ok, context}
      end

      then_ "the tab closed and the editor did not restart", context do
        assert_closed_without_restart(context, "Ctrl+End")
      end
    end
  end
end
