defmodule Quillex.TreeFocusRingFollowsKeysSpex do
  @moduledoc """
  After a click in the file tree, Down / Up move the focus ring with them.

  QA B-145: the keyboard focus moved but its ring stayed on the clicked row,
  so Enter, F2 and Delete acted on a row the user could not see. The tree
  restyled the rows' fills on a focus move and never redrew the ring, and a
  focus move that also scrolled skipped even that.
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
    :ok
  end

  # A row's name is registered as :"item_text_<abs path>" while it is drawn.
  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    # A toggle row leaves the View menu open: it would eat the next click.
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  spex "the tree's focus ring follows the arrow keys",
    description: "click a folder, Down twice: the ring is on the row two below",
    tags: [:file_tree, :keyboard, :mouse] do
    scenario "click config/, then Down, Down, Up" do
      given_ "the file tree open with the config folder clicked", context do
        toggle_file_nav()
        config = Path.join(File.cwd!(), "config")
        assert wait_until(fn -> shown?(config) end), "setup: the tree never showed config/"

        Probes.click_element("item_text_#{config}")

        # config/ holds only files with lowercase names, so the tree lists
        # them in plain sorted order under it.
        [first, second | _] = config |> File.ls!() |> Enum.sort()

        assert wait_until(fn -> shown?(Path.join(config, first)) end),
               "setup: the click did not open config/"

        assert wait_until(fn -> "config" in ScriptInspector.extract_focus_ringed_texts() end),
               "setup: the clicked row has no ring"

        {:ok, Map.merge(context, %{one_below: first, two_below: second})}
      end

      when_ "Down is pressed twice", context do
        RealKeys.key(:key_down)
        Process.sleep(300)
        RealKeys.key(:key_down)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the ring is on the row two below, and Up brings it back one", context do
        assert wait_until(fn ->
                 ScriptInspector.extract_focus_ringed_texts() |> Enum.member?(context.two_below)
               end),
               "the ring did not follow Down to #{context.two_below}: ringed " <>
                 inspect(ScriptInspector.extract_focus_ringed_texts())

        refute "config" in ScriptInspector.extract_focus_ringed_texts(),
               "the clicked row still has the ring"

        RealKeys.key(:key_up)

        assert wait_until(fn ->
                 ScriptInspector.extract_focus_ringed_texts() |> Enum.member?(context.one_below)
               end),
               "the ring did not follow Up to #{context.one_below}: ringed " <>
                 inspect(ScriptInspector.extract_focus_ringed_texts())

        AppReset.reset_layout!()
        {:ok, context}
      end
    end
  end

  # QA B-148: Shift+click range-selected, Shift+Down / Shift+Up only moved
  # the ring, so a keyboard user could not pick several rows to delete.
  spex "Shift+arrows in the tree extend the selection",
    description: "click a folder, Shift+Down twice: Delete offers all three rows",
    tags: [:file_tree, :keyboard, :mouse] do
    scenario "click config/, Shift+Down, Shift+Down, then right-click ▸ Delete" do
      given_ "the file tree open with the config folder clicked", context do
        toggle_file_nav()
        config = Path.join(File.cwd!(), "config")
        assert wait_until(fn -> shown?(config) end), "setup: the tree never showed config/"

        {:ok, %{clicked_at: %{y: row_y}}} =
          ScenicMcp.Tools.click_element(%{"element_id" => "item_text_#{config}"})

        assert wait_until(fn -> "config" in ScriptInspector.extract_focus_ringed_texts() end),
               "setup: the clicked row has no ring"

        {:ok, Map.merge(context, %{config: config, row_y: row_y})}
      end

      when_ "Shift+Down is pressed twice and Delete chosen from the context menu", context do
        RealKeys.shift(:key_down)
        Process.sleep(300)
        RealKeys.shift(:key_down)
        Process.sleep(500)

        # A right-click on a selected row keeps the selection; the menu opens
        # at the pointer. Its semantic bounds are local to the tree, so click
        # the projected centre (QA B-149).
        {:ok, _} =
          ScenicMcp.Tools.handle_mouse_click(%{
            "x" => 40,
            "y" => context.row_y,
            "button" => "right"
          })

        Process.sleep(400)
        {:ok, {x, y}} = SemanticProbe.screen_centre({:context_action, :delete})
        Probes.click(x, y)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the Delete prompt offers config/ and the two rows below it", context do
        three? =
          wait_until(fn -> ScriptInspector.rendered_text_contains?("Delete 3 entries?") end)

        shown = ScriptInspector.extract_rendered_text()

        # Cancel before asserting, so a failure leaves no prompt for the next spex.
        RealKeys.key(:key_esc)
        Process.sleep(400)
        AppReset.reset_layout!()

        assert three?, "Shift+Down did not extend the selection: #{inspect(shown)}"
        assert Enum.any?(shown, &String.contains?(&1, "\"config/\""))
        assert File.dir?(context.config), "Esc on the Delete prompt deleted config/"
        {:ok, context}
      end
    end
  end
end
