defmodule Quillex.TreeCtrlClickFolderSpex do
  @moduledoc """
  QA B-040: Ctrl+click on an open folder in the file tree added it to the
  selection AND collapsed it, so the files just selected inside it vanished
  from view. Ctrl and Shift only change the selection, as in Sublime and
  VS Code; a plain click is what opens and closes a folder.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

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

  defp ctrl_click(path) do
    {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{path}")
    RealKeys.ctrl_click(x, y)
    Process.sleep(500)
  end

  spex "Ctrl+click on an open folder keeps it open",
    tags: [:file_tree, :mouse, :multi_select] do
    scenario "open config/, Ctrl+click a file in it, then Ctrl+click config/ itself" do
      given_ "config/ open in the tree, with one of its files Ctrl+clicked", context do
        toggle_file_nav()
        config = Path.join(File.cwd!(), "config")
        assert wait_until(fn -> shown?(config) end), "setup: the tree never showed config/"

        Probes.click_element("item_text_#{config}")
        [first | _] = config |> File.ls!() |> Enum.sort()
        child = Path.join(config, first)
        assert wait_until(fn -> shown?(child) end), "setup: the click did not open config/"
        Process.sleep(300)

        ctrl_click(child)
        {:ok, Map.merge(context, %{config: config, child: child})}
      end

      when_ "config/ itself is Ctrl+clicked", context do
        ctrl_click(context.config)
        {:ok, context}
      end

      then_ "config/ is still open: the selected file is still on screen", context do
        Process.sleep(300)

        assert shown?(context.child),
               "Ctrl+click on config/ collapsed it: #{Path.basename(context.child)}, " <>
                 "selected a moment ago, is no longer drawn"

        {:ok, context}
      end
    end
  end
end
