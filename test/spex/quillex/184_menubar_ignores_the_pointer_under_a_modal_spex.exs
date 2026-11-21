defmodule Quillex.MenubarIgnoresThePointerUnderAModalSpex do
  @moduledoc """
  Nothing behind a modal answers the pointer.

  With the close prompt up, resting the pointer on a menubar icon lit the
  icon and, after the hover delay, drew its tooltip ("Editing commands")
  over the prompt's scrim, though a click on the icon opens nothing (QA
  B-219). The menubar heard every pointer move, wherever the pointer was
  and whatever lay on top of it.

  Real pointer moves and key events. Asserted on what the screen shows.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.{Probes, Query}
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

  # Rest the pointer on the Edit icon for longer than the tooltip delay.
  # The move off the bar first: when the pointer was already on the bar, the
  # root relays a `:clear_hover` for it, and under load that can land after
  # the move back onto the icon and cancel its tooltip (run 100). Let it land.
  defp rest_on_edit_icon do
    Probes.send_mouse_move(300, 300)
    Process.sleep(500)
    {:ok, {x, y}} = SemanticProbe.screen_centre(:icon_menu_edit)
    Probes.send_mouse_move(x, y)
    Process.sleep(1_000)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      Probes.send_mouse_move(300, 300)
      AppReset.reset!()
    end)

    :ok
  end

  spex "The menubar ignores the pointer under a modal",
    description: "Close prompt up, pointer resting on the Edit icon: no tooltip over the scrim",
    tags: [:menu, :tooltip, :hover, :unsaved_prompt, :modal, :regression] do
    scenario "a tooltip shows with no modal, and not under the close prompt" do
      given_ "the pointer resting on the Edit icon with nothing in the way", context do
        rest_on_edit_icon()

        assert wait_until(&tooltip_shown?/0),
               "no tooltip even without a modal: the probe is blind"

        Probes.send_mouse_move(300, 300)
        assert wait_until(fn -> not tooltip_shown?() end)
        {:ok, context}
      end

      when_ "a dirty buffer's close prompt is up and the pointer rests on the Edit icon",
            context do
        RealKeys.letter("e", [])
        RealKeys.letter("w", [:ctrl])
        assert wait_until(fn -> Query.text_visible?("Unsaved Changes") end), "no close prompt"
        rest_on_edit_icon()
        {:ok, context}
      end

      then_ "no tooltip is drawn over the prompt's scrim", context do
        refute tooltip_shown?(), "the menubar drew \"#{@tooltip}\" over the close prompt"
        {:ok, context}
      end

      then_ "Esc dismisses the prompt and the tooltip works again", context do
        RealKeys.key(:key_esc)
        assert wait_until(fn -> not Query.text_visible?("Unsaved Changes") end)
        rest_on_edit_icon()
        assert wait_until(&tooltip_shown?/0), "the tooltip did not come back after the prompt"
        {:ok, context}
      end
    end
  end
end
