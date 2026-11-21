defmodule Quillex.TreeHoverLeavesWithThePointerSpex do
  @moduledoc """
  A tree row's hover band goes when the pointer leaves the tree.

  Hovering a row lights its band. Moving the pointer on into the document
  left that band lit until the pointer came back to the tree (QA B-226): the
  tree cleared its hover only on a pointer move over itself, and the root's
  relay for a move elsewhere never received the event.

  Real pointer moves. Asserted on the row backgrounds the screen draws.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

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

  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  # The band drawn behind a row's name.
  defp band(name) do
    ScriptInspector.extract_text_backdrops()
    |> Enum.find_value(fn {text, fill} -> if text == name, do: fill end)
  end

  # Lit = drawn in a different colour from an unhovered neighbour's band.
  defp lit?(name, neighbour), do: band(name) != band(neighbour)

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      Probes.send_mouse_move(1000, 600)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "A tree row's hover band leaves with the pointer",
    description: "hover the config/ row, then move into the document or Ctrl+O: no row lit",
    tags: [:file_tree, :hover, :mouse, :regression] do
    scenario "hover config/, then move the pointer into the document" do
      given_ "the file tree open with the pointer on the config/ row", context do
        toggle_file_nav()
        config = Path.join(File.cwd!(), "config")
        assert wait_until(fn -> shown?(config) end), "setup: the tree never showed config/"

        # Off the tree first: a hover right after the tree opens can be lost.
        Probes.send_mouse_move(1000, 600)
        Process.sleep(300)
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{config}")
        Probes.send_mouse_move(x - 20, y)
        Probes.send_mouse_move(x, y)

        assert wait_until(fn -> lit?("config", "lib") end),
               "setup: the config/ row's band never lit (config #{inspect(band("config"))}, " <>
                 "lib #{inspect(band("lib"))})"

        {:ok, context}
      end

      when_ "the pointer moves on into the document", context do
        Probes.send_mouse_move(1000, 600)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "no row is lit", context do
        assert wait_until(fn -> not lit?("config", "lib") end),
               "the config/ row stayed lit with the pointer in the document " <>
                 "(config #{inspect(band("config"))}, lib #{inspect(band("lib"))})"

        {:ok, context}
      end
    end

    scenario "hover config/, then Ctrl+O opens the Open picker over it" do
      given_ "the pointer resting on the config/ row, its band lit", context do
        config = Path.join(File.cwd!(), "config")
        Probes.send_mouse_move(1000, 600)
        Process.sleep(300)
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{config}")
        Probes.send_mouse_move(x - 20, y)
        Probes.send_mouse_move(x, y)

        assert wait_until(fn -> lit?("config", "lib") end),
               "setup: the config/ row's band never lit"

        {:ok, context}
      end

      when_ "Ctrl+O opens the Open picker without moving the pointer", context do
        RealKeys.letter("o", [:ctrl])
        Process.sleep(800)
        {:ok, context}
      end

      then_ "no row is lit under the picker", context do
        assert wait_until(fn -> not lit?("config", "lib") end),
               "the config/ row stayed lit under the Open picker " <>
                 "(config #{inspect(band("config"))}, lib #{inspect(band("lib"))})"

        RealKeys.key(:key_esc)
        {:ok, context}
      end
    end
  end
end
