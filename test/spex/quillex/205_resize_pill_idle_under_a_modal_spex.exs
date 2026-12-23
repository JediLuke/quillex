defmodule Quillex.ResizePillIdleUnderAModalSpex do
  @moduledoc """
  The sidebar's resize pill is not drawn lit under a modal.

  With the pointer resting on the resize pill (the ↔ bubble on the divider
  between the file tree and the document), the pill is lit. Ctrl+O then opens
  the Open picker without moving the pointer, and the pill stayed lit under
  the picker's backdrop (QA B-252): the pill is left where it is in the graph
  while a modal is up, so it was never redrawn. Closing the picker with the
  pointer still on the pill lights it again.

  Real pointer moves and keys. Asserted on the fill the screen draws for the
  pill.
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

  # The pill: a 24 px round bubble (28 while dragged).
  defp pill_fill do
    case ScriptInspector.extract_rrect_fills({24, 24, 12}) do
      [fill] -> fill
      _ -> nil
    end
  end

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
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "The resize pill is not drawn lit under a keyboard-opened modal",
    description:
      "rest the pointer on the resize pill, Ctrl+O: the pill is drawn unlit under the picker",
    tags: [:file_tree, :hover, :mouse, :regression] do
    scenario "the pointer resting on the pill, then Ctrl+O opens the Open picker over it" do
      given_ "the file tree open with the pointer resting on the resize pill, lit", context do
        toggle_file_nav()
        {:ok, {x, y}} = SemanticProbe.screen_centre(:file_nav_resize_handle)
        Probes.send_mouse_move(x + 60, y)
        Process.sleep(300)
        unlit = pill_fill()
        assert unlit, "setup: the resize pill is not drawn"
        Probes.send_mouse_move(x, y)

        assert wait_until(fn -> pill_fill() != unlit end),
               "setup: hovering the resize pill never lit it (#{inspect(unlit)})"

        {:ok, Map.merge(context, %{unlit: unlit, lit: pill_fill(), x: x, y: y})}
      end

      when_ "Ctrl+O opens the Open picker without moving the pointer", context do
        RealKeys.letter("o", [:ctrl])
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the pill is drawn unlit under the picker", context do
        assert wait_until(fn -> pill_fill() == context.unlit end),
               "the resize pill stayed lit under the Open picker " <>
                 "(#{inspect(pill_fill())}, unlit #{inspect(context.unlit)})"

        {:ok, context}
      end

      # As a tab (B-251): the pointer must move to light it again; resting
      # through the modal is not hovering (the backdrop covered the pill).
      and_ "Esc closes the picker, and the pointer moving on the pill lights it again", context do
        RealKeys.key(:key_esc)
        Process.sleep(400)
        Probes.send_mouse_move(context.x + 1, context.y)

        assert wait_until(fn -> pill_fill() == context.lit end),
               "the resize pill did not light again under the moving pointer " <>
                 "(#{inspect(pill_fill())}, lit #{inspect(context.lit)})"

        {:ok, context}
      end
    end
  end
end
