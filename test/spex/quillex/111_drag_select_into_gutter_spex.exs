defmodule Quillex.DragSelectIntoGutterSpex do
  @moduledoc """
  A drag-select follows the pointer into the line-number gutter. The
  gutter's fold hover took every pointer move beside a foldable line, and
  a blank line before an indented block counts as foldable, so a drag
  released beside such a line ended on the last line the pointer had
  crossed in the text (QA B-087).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.SemanticHelpers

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
    :ok
  end

  spex "Drag-select into the gutter beside a blank line",
    description: "Drag up from line 9 to line 4, then left into the gutter beside line 3",
    tags: [:mouse, :selection, :gutter, :folding] do
    scenario "The selection ends on the line beside the pointer" do
      given_ "a document whose line 3 is blank, before an indented block", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{
            name: "gutter-drag.ex",
            data: [
              "defmodule A do",
              "  @doc \"x\"",
              "",
              "  def a do",
              "    1",
              "  end",
              "",
              "  def b, do: 2",
              "end"
            ]
          })

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user drags from line 9 to line 4, then into the gutter beside line 3",
            context do
        {x9, y9} = point(9, 150)
        {x4, y4} = point(4, 150)
        {_, y3} = point(3, 150)
        {gx, _} = point(3, 5)

        # A press has to follow a click in the pane (see spex 56): one on
        # another line, and long enough before that the press is not taken
        # as the second half of a double-click.
        {x1, y1} = point(1, 150)
        Probes.click(x1, y1)
        Process.sleep(700)
        Probes.mouse_down(x9, y9)
        Process.sleep(120)

        for {x, y} <- [{x9, y9 - 40}, {x4, y4}, {gx, y4}, {gx, y3}] do
          Probes.send_mouse_move(x, y)
          Process.sleep(60)
        end

        Probes.mouse_up(gx, y3)
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the selection runs from line 9 to the start of line 3", context do
        assert wait_until(fn ->
                 match?(%{end: {3, 1}}, snapshot(context.ref).selection)
               end),
               "the drag ended beside line 3: selection #{inspect(snapshot(context.ref).selection)}"

        {:ok, context}
      end
    end
  end
end
