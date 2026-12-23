defmodule Quillex.ModalClearsALitMenubarHoverSpex do
  @moduledoc """
  A modal opened from the keyboard clears the menubar hover under it.

  With the pointer resting on the Edit icon, its hover and its tooltip
  ("Editing commands") are lit. Ctrl+O then opened the Open picker over
  them and both stayed lit under the backdrop until the pointer moved (QA
  B-225): the menubar is cleared only when the pointer leaves it, and a
  keyboard-opened modal moves no pointer.

  Real pointer moves and key events. Asserted on what the screen shows.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  @tooltip "Editing commands"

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

  defp tooltip_shown?, do: @tooltip in ScriptInspector.extract_rendered_text()

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      RealKeys.key(:key_esc)
      Probes.send_mouse_move(300, 300)
      AppReset.reset!()
    end)

    :ok
  end

  spex "A keyboard-opened modal clears the menubar hover under it",
    description: "Pointer resting on the Edit icon, Ctrl+O / Ctrl+G: no tooltip under the modal",
    tags: [:menu, :tooltip, :hover, :file_picker, :modal, :regression] do
    scenario "the Edit icon's tooltip is up, then Ctrl+O opens the Open picker" do
      given_ "the pointer resting on the Edit icon, its tooltip shown", context do
        # Off the bar first, and let the relayed clear land (spex 184).
        Probes.send_mouse_move(300, 300)
        Process.sleep(500)
        {:ok, {x, y}} = SemanticProbe.screen_centre(:icon_menu_edit)
        Probes.send_mouse_move(x, y)

        assert wait_until(&tooltip_shown?/0), "setup: no tooltip on the Edit icon"
        {:ok, context}
      end

      when_ "Ctrl+O opens the Open picker without moving the pointer", context do
        RealKeys.letter("o", [:ctrl])
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the tooltip is gone from under the picker", context do
        assert wait_until(fn -> not tooltip_shown?() end),
               "the Edit icon's tooltip stayed drawn under the Open picker"

        {:ok, context}
      end
    end

    scenario "the Edit icon's tooltip is up, then Ctrl+G opens Go to Line" do
      given_ "no modal, the pointer resting on the Edit icon, its tooltip shown", context do
        RealKeys.key(:key_esc)
        Process.sleep(300)
        Probes.send_mouse_move(300, 300)
        Process.sleep(500)
        {:ok, {x, y}} = SemanticProbe.screen_centre(:icon_menu_edit)
        Probes.send_mouse_move(x, y)

        assert wait_until(&tooltip_shown?/0), "setup: no tooltip on the Edit icon"
        {:ok, context}
      end

      when_ "Ctrl+G opens Go to Line without moving the pointer", context do
        RealKeys.letter("g", [:ctrl])
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the tooltip is gone from under the box", context do
        assert wait_until(fn -> not tooltip_shown?() end),
               "the Edit icon's tooltip stayed drawn under Go to Line"

        RealKeys.key(:key_esc)
        {:ok, context}
      end
    end
  end
end
