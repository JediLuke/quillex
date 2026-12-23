defmodule Quillex.BlankLineIsNotAFoldSpex do
  @moduledoc """
  A blank line is not a fold header. No marker is drawn beside it and
  nothing folds, but a gutter click (or Toggle Fold) on a blank line before
  an indented block stored an invisible fold, and from then on Up and Down
  stepped over the blank line as if it were a "… N lines" row (QA B-314).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.ScriptInspector
  alias Quillex.TestHelpers.SemanticHelpers

  @lines [
    "defmodule Hello do",
    "  @moduledoc \"A greeting.\"",
    "",
    "  def greet(name) when is_binary(name) do",
    "    \"Hello, \#{name}!\"",
    "  end",
    "",
    "  def greet(_), do: {:error, :not_a_string}",
    "end"
  ]

  defp snapshot(ref) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot
  end

  defp placeholders,
    do: Enum.filter(ScriptInspector.extract_rendered_text(), &(&1 =~ ~r/… \d+ lines?$/))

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

    {:ok, ref} = Quillex.Buffer.new(%{name: "blank-fold.ex", data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    {:ok, ref: ref}
  end

  spex "A gutter click beside a blank line folds nothing",
    description: "Click the gutter beside blank line 3, then Down from line 2",
    tags: [:folding, :mouse, :gutter, :cursor] do
    scenario "Down from line 2 still lands on the blank line" do
      given_ "the gutter beside blank line 3 is clicked", context do
        # Unfold All first: a second toggle would clear a fold the other spex left.
        RealKeys.chord(:key_rightbrace, [:ctrl, :alt])
        Process.sleep(200)
        {gx, gy} = point(3, 20)
        Probes.click(gx, gy)
        Process.sleep(300)
        assert placeholders() == [], "a blank line folded: #{inspect(placeholders())}"
        {:ok, context}
      end

      when_ "line 2 is clicked and Down is pressed once", context do
        {x2, y2} = point(2, 150)
        Probes.click(x2, y2)
        assert wait_until(fn -> match?({2, _}, snapshot(context.ref).cursor) end)
        RealKeys.key(:key_down)
        {:ok, context}
      end

      then_ "the caret is on line 3", context do
        assert wait_until(fn -> snapshot(context.ref).cursor == {3, 1} end),
               "Down from line 2 left the caret at #{inspect(snapshot(context.ref).cursor)}"

        {:ok, context}
      end
    end
  end

  spex "Toggle Fold on a blank line folds nothing",
    description: "Ctrl+Alt+[ with the caret on blank line 3, then Up and Down",
    tags: [:folding, :keyboard, :cursor] do
    scenario "Up then Down comes back to the blank line" do
      given_ "the caret is on blank line 3 and Ctrl+Alt+[ is pressed", context do
        RealKeys.chord(:key_rightbrace, [:ctrl, :alt])
        RealKeys.chord(:key_home, [:ctrl])
        RealKeys.key(:key_down)
        RealKeys.key(:key_down)
        assert wait_until(fn -> snapshot(context.ref).cursor == {3, 1} end)
        RealKeys.chord(:key_leftbrace, [:ctrl, :alt])
        Process.sleep(300)
        assert placeholders() == [], "a blank line folded: #{inspect(placeholders())}"
        {:ok, context}
      end

      when_ "Up and then Down are pressed", context do
        RealKeys.key(:key_up)
        assert wait_until(fn -> match?({2, _}, snapshot(context.ref).cursor) end)
        RealKeys.key(:key_down)
        {:ok, context}
      end

      then_ "the caret is back on line 3", context do
        assert wait_until(fn -> snapshot(context.ref).cursor == {3, 1} end),
               "Down from line 2 left the caret at #{inspect(snapshot(context.ref).cursor)}"

        {:ok, context}
      end
    end
  end
end
