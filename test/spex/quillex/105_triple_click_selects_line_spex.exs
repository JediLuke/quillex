defmodule Quillex.TripleClickSelectsLineSpex do
  @moduledoc """
  Triple-click selects the whole line with its line break, the caret at the
  start of the next line, as in Sublime. It used to select nothing: the
  third click undid the double-click's word and left a bare caret (QA B-070).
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

  spex "Triple-click selects the line",
    description: "Three clicks on one spot in line 2, then Shift+Down",
    tags: [:editing, :selection, :mouse] do
    scenario "Triple-click in the middle of line 2" do
      given_ "four lines in a fresh buffer", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{
            name: "triple-click.txt",
            data: ["alpha beta gamma", "second line here", "third", "fourth"]
          })

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user clicks three times on one spot in line 2", context do
        {x, y} = point(2, 150)
        Probes.click(x, y)
        Probes.click(x, y)
        Probes.click(x, y)

        assert wait_until(fn -> snapshot(context.ref).selection != nil end),
               "triple-click selected nothing: #{inspect(snapshot(context.ref).cursor)}"

        {:ok, context}
      end

      then_ "line 2 is selected with its line break, the caret on line 3", context do
        snap = snapshot(context.ref)
        assert snap.selection == %{start: {2, 1}, end: {3, 1}}
        assert snap.cursor == {3, 1}
        assert snap.lines == ["alpha beta gamma", "second line here", "third", "fourth"]
        {:ok, context}
      end

      then_ "Shift+Down extends the selection by a line", context do
        RealKeys.shift(:key_down)

        assert wait_until(fn -> snapshot(context.ref).cursor == {4, 1} end),
               "Shift+Down did not move the caret: #{inspect(snapshot(context.ref).cursor)}"

        assert snapshot(context.ref).selection == %{start: {2, 1}, end: {4, 1}}
        {:ok, context}
      end
    end
  end
end
