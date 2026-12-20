defmodule Quillex.TabIndentsSelectionSpex do
  @moduledoc """
  Tab and Shift+Tab with a selection spanning lines indent and unindent
  every selected line, the selection kept (README: "Tab and Shift+Tab indent
  and unindent"). Tab used to replace the lines with one tab, and Shift+Tab
  unindented only the caret's line (QA B-063).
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

  spex "Tab and Shift+Tab over a selection spanning lines",
    description: "Select two lines with Shift+Down, Tab, then Shift+Tab",
    tags: [:editing, :selection, :keyboard] do
    scenario "Indent then unindent two selected lines" do
      given_ "three lines, the first two selected with the keyboard", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{name: "tab-indent.txt", data: ["one", "two", "three"]})

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)

        {x, y} = point(1, 120)
        Probes.click(x, y)
        assert wait_until(fn -> match?({1, _}, snapshot(ref).cursor) end)

        RealKeys.key(:key_home)
        RealKeys.shift(:key_down)
        RealKeys.shift(:key_down)

        assert wait_until(fn -> snapshot(ref).selection == %{start: {1, 1}, end: {3, 1}} end),
               "the setup selection is wrong: #{inspect(snapshot(ref).selection)}"

        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user presses Tab", context do
        RealKeys.key(:key_tab)
        assert wait_until(fn -> snapshot(context.ref).lines != ["one", "two", "three"] end)
        {:ok, context}
      end

      then_ "both selected lines are indented and still selected", context do
        snap = snapshot(context.ref)

        assert snap.lines == ["\tone", "\ttwo", "three"],
               "Tab over two selected lines should indent them, got #{inspect(snap.lines)}"

        assert snap.selection == %{start: {1, 1}, end: {3, 1}}
        {:ok, context}
      end

      then_ "Shift+Tab unindents both lines again", context do
        RealKeys.shift(:key_tab)

        assert wait_until(fn -> snapshot(context.ref).lines == ["one", "two", "three"] end),
               "Shift+Tab should unindent both lines, got #{inspect(snapshot(context.ref).lines)}"

        assert snapshot(context.ref).selection == %{start: {1, 1}, end: {3, 1}}
        {:ok, context}
      end
    end
  end
end
