defmodule Quillex.ToggleFoldFromBodySpex do
  @moduledoc """
  Toggle Fold folds the block containing the caret, from anywhere in its body.

  Ctrl+Alt+[ (and View ▸ Toggle Fold) with the caret inside `def greet`'s
  body did nothing: only a caret on the header line folded, though the
  command says "the code block containing the cursor" (QA B-191).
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

  @header_end String.length("  def greet(name) when is_binary(name) do") + 1

  defp drawn, do: ScriptInspector.extract_rendered_text()

  # A folded block draws one placeholder row: "… N lines".
  defp placeholders, do: Enum.filter(drawn(), &(&1 =~ ~r/… \d+ lines?$/))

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

    {:ok, ref} = Quillex.Buffer.new(%{name: "fold-body.ex", data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    {:ok, ref: ref}
  end

  spex "Toggle Fold from a block's body",
    description: "Click into `def greet`'s body, Ctrl+Alt+[",
    tags: [:folding, :keyboard, :mouse, :cursor] do
    scenario "Ctrl+Alt+[ with the caret on line 5" do
      given_ "the caret is in `def greet`'s body (line 5), placed by a click", context do
        {x, y} = point(5, 150)
        Probes.click(x, y)
        assert wait_until(fn -> match?({5, _}, snapshot(context.ref).cursor) end)
        Process.sleep(500)
        {:ok, context}
      end

      when_ "Ctrl+Alt+[ is pressed", context do
        RealKeys.chord(:key_leftbrace, [:ctrl, :alt])
        {:ok, context}
      end

      then_ "`def greet` folds, and the caret is at the end of its header", context do
        assert wait_until(fn -> placeholders() != [] end),
               "Toggle Fold from the body folded nothing: #{inspect(drawn())}"

        assert wait_until(fn -> snapshot(context.ref).cursor == {4, @header_end} end),
               "the caret is at #{inspect(snapshot(context.ref).cursor)}"

        refute Enum.any?(drawn(), &String.contains?(&1, "Hello,")),
               "the body of `def greet` is still drawn: #{inspect(drawn())}"

        {:ok, context}
      end
    end
  end
end
