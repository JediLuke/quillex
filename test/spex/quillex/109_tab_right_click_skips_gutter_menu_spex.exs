defmodule Quillex.TabRightClickSkipsGutterMenuSpex do
  @moduledoc """
  A right-click on the first tab, above the document's line-number gutter,
  opens the tab menu only. The editor's gutter menu checked the pointer's x
  but not its y, so it opened too, half under the tab bar; Escape closed
  only the tab menu and the next click on the text went to closing the
  hidden one, so the caret did not move (QA B-083).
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

  # Probes has no right-click wrapper (as in spex 69).
  defp right_click(x, y) do
    {:ok, _} =
      ScenicMcp.Tools.handle_mouse_click(%{"x" => x, "y" => y, "button" => "right"})

    Process.sleep(350)
    :ok
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Right-click on the first tab's left edge",
    description: "Right-click the tab bar above the gutter, Escape, then click the text",
    tags: [:mouse, :tabs, :gutter] do
    scenario "The next click on the text places the caret" do
      given_ "a document with three lines, active, the caret on line 1", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{name: "gutter-menu.txt", data: ["one", "two", "three"]})

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)
        assert match?({1, _}, snapshot(ref).cursor)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user right-clicks the first tab at its left edge, then presses Escape",
            context do
        %{y: fy} = SemanticHelpers.get_buffer_frame()
        right_click(1, div(fy, 2))
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end

      then_ "a click on line 3 puts the caret on line 3", context do
        {x, y} = point(3, 150)
        Probes.click(x, y)

        assert wait_until(fn -> match?({3, _}, snapshot(context.ref).cursor) end),
               "the click on line 3 was swallowed: caret #{inspect(snapshot(context.ref).cursor)}"

        {:ok, context}
      end
    end
  end

  # The left-click guard had the same x-only test: a click on the first
  # tab's left edge also toggled the fold of the document's top line (QA B-084).
  spex "Left-click on the first tab's left edge",
    description: "Click the tab bar above the gutter, come back, click line 2",
    tags: [:mouse, :tabs, :gutter, :folding] do
    scenario "The document's top line is not folded" do
      given_ "a foldable document, active, behind an earlier first tab", context do
        {:ok, ref} =
          Quillex.Buffer.new(%{
            name: "gutter-fold.ex",
            data: ["defmodule A do", "  def a do", "    1", "  end", "end", "after"]
          })

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user clicks the first tab at its left edge, then comes back", context do
        %{y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(1, div(fy, 2))
        Process.sleep(400)
        :ok = Quillex.Buffer.activate(context.ref)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "a click on the second row puts the caret on line 2", context do
        # Folded, line 1 hides lines 2..5 and the second row is line 6.
        {x, y} = point(2, 150)
        Probes.click(x, y)

        assert wait_until(fn -> match?({2, _}, snapshot(context.ref).cursor) end),
               "line 1 was folded by the tab click: caret #{inspect(snapshot(context.ref).cursor)}"

        {:ok, context}
      end
    end
  end
end
