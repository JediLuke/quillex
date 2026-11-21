defmodule Quillex.WheelDuringDragSelectSpex do
  @moduledoc """
  The wheel turned during a drag-select extends the selection. The view
  scrolled under the still pointer but the selection kept the line it had
  before the wheel, so a release without a further move ended the selection
  lines short of the pointer (QA B-315).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @lines for n <- 1..300, do: "row #{n}"

  defp snapshot(ref) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot
  end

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

  # Line 1's middle row is 16 px below the frame top; rows are 24 px apart.
  defp point(line, dx) do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    {fx + dx, fy + 16 + (line - 1) * 24}
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    {:ok, ref} = Quillex.Buffer.new(%{name: "wheel-drag.txt", data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    {:ok, ref: ref}
  end

  spex "The wheel during a drag-select moves the selection's end",
    description: "Press on line 2, drag to line 20, turn the wheel down, release in place",
    tags: [:mouse, :selection, :scroll] do
    scenario "Released without a further move" do
      given_ "a drag-select from line 2 to line 20", context do
        {x2, y2} = point(2, 150)
        {x20, y20} = point(20, 150)

        # A press has to follow a click in the pane (see spex 56/111).
        {x1, y1} = point(1, 150)
        Probes.click(x1, y1)
        Process.sleep(700)
        Probes.mouse_down(x2, y2)
        Process.sleep(120)

        for y <- [y2 + 100, y20] do
          Probes.send_mouse_move(x20, y)
          Process.sleep(60)
        end

        assert wait_until(fn -> match?(%{end: {20, _}}, snapshot(context.ref).selection) end),
               "the drag did not reach line 20: #{inspect(snapshot(context.ref).selection)}"

        {:ok, Map.merge(context, %{pointer: {x20, y20}})}
      end

      when_ "the wheel scrolls down with the pointer still, then the button comes up there",
            context do
        {x, y} = context.pointer

        for _ <- 1..3 do
          Probes.send_scroll(0, -3, x, y)
          Process.sleep(80)
        end

        Process.sleep(200)
        # No move before the release: Probes.mouse_up/2 would send one.
        RealKeys.release(x, y)
        Process.sleep(300)
        {:ok, context}
      end

      then_ "the selection ends on the line now under the pointer, below line 20", context do
        %{selection: selection} = snapshot(context.ref)
        assert %{start: {2, _}, end: {end_line, _}} = selection

        assert end_line >= 30,
               "the view scrolled 15 lines but the selection ends on line #{end_line}: #{inspect(selection)}"

        {:ok, context}
      end
    end
  end
end
