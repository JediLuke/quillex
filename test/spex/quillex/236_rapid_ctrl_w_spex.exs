defmodule Quillex.RapidCtrlWSpex do
  @moduledoc """
  Ctrl+W tapped again before the tab bar has caught up with the first close
  must not crash the editor. The root scene learns the new active tab from
  the buffer store's snapshot, which arrives after key events already
  queued; the second Ctrl+W asked to close the buffer the first had just
  closed, and the scene crashed on the missing buffer process. It restarted
  with its layout reset: the tree's open folders collapsed (QA B-317).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  @extra_tabs 6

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

  spex "Ctrl+W tapped faster than the tab bar redraws",
    description: "several clean tabs, config/ open in the tree, Ctrl+W ×5 back to back",
    tags: [:tabs, :keyboard, :regression] do
    scenario "five Ctrl+W taps with no gap between them" do
      given_ "#{@extra_tabs} more clean tabs, and config/ open in the tree", context do
        for _ <- 1..@extra_tabs, do: {:ok, _} = Quillex.Buffer.new(%{})
        assert wait_until(fn -> length(Quillex.Buffer.list()) == @extra_tabs + 1 end)

        toggle_file_nav()
        config = Path.join(File.cwd!(), "config")
        assert wait_until(fn -> shown?(config) end), "setup: the tree never showed config/"

        Probes.click_element("item_text_#{config}")
        [first | _] = config |> File.ls!() |> Enum.sort()
        child = Path.join(config, first)
        assert wait_until(fn -> shown?(child) end), "setup: the click did not open config/"
        Process.sleep(500)

        {:ok, Map.merge(context, %{child: child, before: length(Quillex.Buffer.list())})}
      end

      when_ "Ctrl+W is tapped five times back to back", context do
        RealKeys.taps(:key_w, 5, [:ctrl])
        Process.sleep(1_500)
        {:ok, context}
      end

      then_ "tabs closed and the editor did not restart: config/ is still open", context do
        after_taps = length(Quillex.Buffer.list())

        assert after_taps < context.before,
               "no tab closed: #{context.before} before the taps, #{after_taps} after"

        assert shown?(context.child),
               "the tree collapsed config/ (#{Path.basename(context.child)} no longer drawn): " <>
                 "the root scene crashed and restarted"

        {:ok, context}
      end
    end
  end
end
