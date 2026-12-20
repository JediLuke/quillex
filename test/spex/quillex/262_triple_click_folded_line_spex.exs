defmodule Quillex.TripleClickFoldedLineSpex do
  @moduledoc """
  A triple-click on a folded line selects the line as drawn: the header and
  the block it hides, and the fold stays shut.

  It selected the header only, up to the start of the first HIDDEN line, so
  the caret landed inside the fold and the fold opened (QA B-356). Shift+Down
  from the same header already selected through the fold (QA B-205).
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

    {:ok, ref} = Quillex.Buffer.new(%{name: "triple-fold.ex", data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    {:ok, ref: ref}
  end

  spex "Triple-click a folded line",
    description: "Fold `def greet`, triple-click its header",
    tags: [:folding, :mouse, :selection] do
    scenario "the header and its hidden body are selected; the fold stays shut" do
      given_ "`def greet` (line 4) is folded", context do
        {x, y} = point(4, 150)
        Probes.click(x, y)
        assert wait_until(fn -> match?({4, _}, snapshot(context.ref).cursor) end)
        Process.sleep(300)
        RealKeys.chord(:key_leftbrace, [:ctrl, :alt])

        assert wait_until(fn -> placeholders() != [] end),
               "the block did not fold: #{inspect(drawn())}"

        Process.sleep(500)
        {:ok, context}
      end

      when_ "the folded header is triple-clicked", context do
        {x, y} = point(4, 300)
        Probes.click(x, y)
        Probes.click(x, y)
        Probes.click(x, y)
        Process.sleep(800)
        {:ok, context}
      end

      then_ "lines 4-6 are selected and the fold is still shut", context do
        assert wait_until(fn ->
                 match?(%{start: {4, 1}, end: {6, 1}}, snapshot(context.ref).selection)
               end),
               "the selection is #{inspect(snapshot(context.ref).selection)}, " <>
                 "the caret #{inspect(snapshot(context.ref).cursor)}"

        assert placeholders() != [],
               "the fold opened: #{inspect(drawn())}"

        {:ok, context}
      end
    end
  end
end
