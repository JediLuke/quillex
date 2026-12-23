defmodule Quillex.FoldMovesHiddenCaretSpex do
  @moduledoc """
  Folding the block the caret is in moves the caret out of the fold.

  A gutter click that folded `def greet` while the caret sat in its body left
  the caret on the hidden line: it was drawn on line 1, and Down moved it UP
  to line 2 (QA B-189). Sublime moves the caret to the end of the fold's
  header line, so it is drawn where it is.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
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

    {:ok, ref} = Quillex.Buffer.new(%{name: "fold-caret.ex", data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    {:ok, ref: ref}
  end

  spex "Folding the caret's block moves the caret to the fold's header",
    description: "Caret in `def greet`'s body, click the gutter triangle on line 4",
    tags: [:folding, :mouse, :gutter, :cursor] do
    scenario "A gutter fold over the caret" do
      given_ "the caret is in `def greet`'s body (line 5), placed by a click", context do
        {x, y} = point(5, 150)
        Probes.click(x, y)
        assert wait_until(fn -> match?({5, _}, snapshot(context.ref).cursor) end)
        Process.sleep(700)
        {:ok, context}
      end

      when_ "the gutter triangle on line 4 is clicked", context do
        {x, y} = point(4, 6)
        Probes.click(x, y)

        assert wait_until(fn -> placeholders() != [] end),
               "the gutter click did not fold `def greet`: #{inspect(drawn())}"

        {:ok, context}
      end

      then_ "the caret is at the end of the header line, and drawn there", context do
        assert wait_until(fn -> snapshot(context.ref).cursor == {4, @header_end} end),
               "the caret stayed inside the fold: #{inspect(snapshot(context.ref).cursor)}"

        assert wait_until(fn -> match?({4, _}, SemanticHelpers.get_cursor_position()) end),
               "the caret is drawn at #{inspect(SemanticHelpers.get_cursor_position())}"

        assert placeholders() != [], "moving the caret opened the fold again"
        {:ok, context}
      end
    end
  end
end
