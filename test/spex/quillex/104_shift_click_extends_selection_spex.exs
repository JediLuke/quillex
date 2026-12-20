defmodule Quillex.ShiftClickExtendsSelectionSpex do
  @moduledoc """
  Shift+click selects from the caret to the clicked point, as in every
  editor. It used to be a plain click: the caret moved and nothing was
  selected (QA B-069).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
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

  spex "Shift+click extends the selection",
    description: "Click, then Shift+click on another line",
    tags: [:editing, :selection, :mouse] do
    scenario "Click in line 1, Shift+click in line 2" do
      given_ "two lines, caret placed by a click in line 1", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{
            name: "shift-click.txt",
            data: ["alpha beta gamma", "second line here"]
          })

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)

        {x, y} = point(1, 120)
        Probes.click(x, y)

        assert wait_until(fn -> match?({1, c} when c > 1, snapshot(ref).cursor) end),
               "the click did not place the caret mid-line 1: #{inspect(snapshot(ref).cursor)}"

        {:ok, Map.merge(context, %{ref: ref, anchor: snapshot(ref).cursor})}
      end

      when_ "Shift+click further along line 2", context do
        {x, y} = point(2, 200)
        RealKeys.shift_click(x, y)

        assert wait_until(fn -> match?({2, _}, snapshot(context.ref).cursor) end),
               "the Shift+click did not reach line 2: #{inspect(snapshot(context.ref).cursor)}"

        {:ok, context}
      end

      then_ "the text from the caret to the click is selected", context do
        snap = snapshot(context.ref)
        assert snap.selection != nil, "Shift+click selected nothing"
        %{start: a, end: b} = snap.selection
        assert Enum.sort([a, b]) == [context.anchor, snap.cursor]
        assert snap.lines == ["alpha beta gamma", "second line here"]
        {:ok, context}
      end
    end
  end
end
