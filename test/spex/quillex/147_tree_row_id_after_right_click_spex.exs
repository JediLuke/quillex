defmodule Quillex.TreeRowIdAfterRightClickSpex do
  @moduledoc """
  A tree row's `item_text_<path>` stays on that row after a context menu.

  QA B-156: each row's text primitive carried the same id SideNav registers
  for the row in window coordinates. After a right-click redraw, Scenic's own
  entry for the primitive (component-local, at the text baseline) won, so a
  click on `item_text_<path>` landed about 15 px low: on the NEXT row.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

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
    :ok
  end

  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  defp active_name do
    case Quillex.Buffer.active() do
      %{name: name} -> name
      nil -> nil
    end
  end

  spex "a tree row's id still names that row after a right-click",
    tags: [:file_tree, :mouse, :spex_honesty] do
    scenario "right-click a file row, Esc, then click it by its id" do
      given_ "the tree open on config/, with a right-click and Esc on its first file", context do
        toggle_file_nav()
        config = Path.join(File.cwd!(), "config")
        assert wait_until(fn -> shown?(config) end), "setup: the tree never showed config/"

        Probes.click_element("item_text_#{config}")
        [first, second | _] = config |> File.ls!() |> Enum.sort()
        target = Path.join(config, first)

        assert wait_until(fn -> shown?(target) end), "setup: the click did not open config/"
        Process.sleep(300)

        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{target}")
        ScenicMcp.Tools.handle_mouse_click(%{"x" => x, "y" => y, "button" => "right"})
        Process.sleep(400)
        RealKeys.key(:key_esc)
        Process.sleep(400)

        {:ok, Map.merge(context, %{target: first, next_row: second, target_path: target})}
      end

      when_ "the row is clicked by its id", context do
        Probes.click_element("item_text_#{context.target_path}")
        {:ok, context}
      end

      then_ "that file opens, not the row below it", context do
        assert wait_until(fn -> active_name() == context.target end),
               "clicking item_text_ of #{context.target} opened #{inspect(active_name())} " <>
                 "(the next row is #{context.next_row})"

        {:ok, context}
      end
    end
  end
end
