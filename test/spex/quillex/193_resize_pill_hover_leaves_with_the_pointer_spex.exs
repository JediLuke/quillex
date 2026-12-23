defmodule Quillex.ResizePillHoverLeavesWithThePointerSpex do
  @moduledoc """
  The sidebar's resize pill unlights when the pointer leaves it.

  Hovering the pill (the ↔ bubble on the divider between the file tree and
  the document) lights it. Moving the pointer on into the document, or back
  into the tree, left it lit for good (QA B-231): the root scene cleared it
  only on a pointer move it received itself, and Scenic delivers the root no
  pointer moves over a child.

  Real pointer moves. Asserted on the fill the screen draws for the pill.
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

  # Onto the pill from the document side: its fill there, then lit on it.
  defp hover_pill do
    {:ok, {x, y}} = SemanticProbe.screen_centre(:file_nav_resize_handle)
    Probes.send_mouse_move(x + 60, y)
    Process.sleep(300)
    unlit = pill_fill()
    assert unlit, "setup: the resize pill is not drawn"
    Probes.send_mouse_move(x, y)

    assert wait_until(fn -> pill_fill() != unlit end),
           "setup: hovering the resize pill never lit it (#{inspect(unlit)})"

    {{x, y}, unlit}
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

  spex "The resize pill's hover leaves with the pointer",
    description:
      "hover the sidebar's resize pill, then move into the document or the tree: unlit",
    tags: [:file_tree, :hover, :mouse, :regression] do
    scenario "hover the pill, then move the pointer into the document" do
      given_ "the file tree open with the pointer on the resize pill", context do
        toggle_file_nav()
        {_at, unlit} = hover_pill()
        {:ok, Map.put(context, :unlit, unlit)}
      end

      when_ "the pointer moves on into the document", context do
        Probes.send_mouse_move(1000, 600)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the pill is no longer lit", context do
        assert wait_until(fn -> pill_fill() == context.unlit end),
               "the resize pill stayed lit with the pointer in the document " <>
                 "(#{inspect(pill_fill())}, unlit #{inspect(context.unlit)})"

        {:ok, context}
      end
    end

    scenario "hover the pill, then move the pointer back into the tree" do
      given_ "the pointer on the resize pill", context do
        {at, unlit} = hover_pill()
        {:ok, Map.merge(context, %{at: at, unlit: unlit})}
      end

      when_ "the pointer moves left into the file tree", context do
        {x, y} = context.at
        Probes.send_mouse_move(x - 120, y)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the pill is no longer lit", context do
        assert wait_until(fn -> pill_fill() == context.unlit end),
               "the resize pill stayed lit with the pointer in the tree " <>
                 "(#{inspect(pill_fill())}, unlit #{inspect(context.unlit)})"

        {:ok, context}
      end
    end
  end
end
