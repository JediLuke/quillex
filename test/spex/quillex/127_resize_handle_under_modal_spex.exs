defmodule Quillex.ResizeHandleUnderModalSpex do
  @moduledoc """
  The file navigator's resize handle stays under an open modal.

  A status message appearing or clearing re-drew the handle at the END of the
  window's drawing, above the Open picker's backdrop: a drag on it resized
  the file navigator under the modal (QA B-127, B-122's sibling).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  defp toggle_file_nav_by_menu do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(900)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  spex "The resize handle cannot be dragged under a modal",
    description: "A status message clearing under the Open picker leaves the handle below it",
    tags: [:file_nav, :modal, :mouse, :regression] do
    scenario "Status message clears under the Open picker, then the handle is dragged" do
      given_ "the file navigator open, a status message up, then Ctrl+O", context do
        toggle_file_nav_by_menu()
        before = SemanticHelpers.get_buffer_frame()
        assert before.x > 0, "the file navigator did not open: #{inspect(before)}"

        Probes.click(trunc(before.x + 200), trunc(before.y + 100))
        Process.sleep(300)
        RealKeys.letter("x", [])
        Process.sleep(200)
        RealKeys.letter("z", [:ctrl])
        Process.sleep(300)
        RealKeys.letter("o", [:ctrl])
        # The status message clears 8 s after it appeared: that redraw happens
        # with the picker up.
        Process.sleep(9_500)
        {:ok, Map.put(context, :before, before)}
      end

      when_ "the resize handle is dragged 250 px to the right", context do
        %{x: x, y: y, height: h} = context.before
        hy = trunc(y + h * 0.9)
        Probes.send_mouse_move(x, hy)
        Process.sleep(100)
        Probes.mouse_down(x, hy)
        Process.sleep(100)

        Enum.each(1..10, fn i ->
          Probes.send_mouse_move(x + i * 25, hy)
          Process.sleep(30)
        end)

        Probes.mouse_up(x + 250, hy)
        Process.sleep(600)
        RealKeys.key(:key_esc)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the file navigator kept its width", context do
        after_drag = SemanticHelpers.get_buffer_frame()

        assert after_drag.x == context.before.x,
               "the handle took a drag under the modal: navigator #{context.before.x} → #{after_drag.x}"

        toggle_file_nav_by_menu()
        {:ok, context}
      end
    end
  end
end
