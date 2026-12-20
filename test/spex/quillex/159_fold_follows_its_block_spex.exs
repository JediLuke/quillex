defmodule Quillex.FoldFollowsItsBlockSpex do
  @moduledoc """
  A fold belongs to its block, not to a line number.

  The pane's store kept folds by line number, so three Enters above a folded
  `def greet` left the fold on line 4, which by then held `defmodule Hello
  do`: the whole module folded and `def greet` opened (QA B-179).
  """
  use SexySpex

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.ScriptInspector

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

  # A folded block draws one placeholder row: "… N lines". `def greet` hides
  # one line; `defmodule Hello` would hide seven.
  defp folded?(hidden), do: Enum.any?(drawn(), &(&1 =~ ~r/… #{hidden} lines?$/))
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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    {:ok, ref} = Quillex.Buffer.new(%{name: "fold-follows.ex", data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    {:ok, ref: ref}
  end

  spex "A fold moves with its block",
    description: "Fold `def greet`, then press Enter three times at the top of the file",
    tags: [:folding, :keyboard, :editing] do
    scenario "Enter above a folded block" do
      given_ "`def greet` (line 4) is folded with Ctrl+Alt+[", context do
        RealKeys.chord(:key_home, [:ctrl])
        for _ <- 1..3, do: RealKeys.key(:key_down)
        assert wait_until(fn -> snapshot(context.ref).cursor == {4, 1} end)
        RealKeys.chord(:key_leftbrace, [:ctrl, :alt])

        assert wait_until(fn -> folded?(1) end),
               "Ctrl+Alt+[ did not fold `def greet`: #{inspect(placeholders())}"

        {:ok, context}
      end

      when_ "Enter is pressed three times at the start of line 1", context do
        RealKeys.chord(:key_home, [:ctrl])
        for _ <- 1..3, do: RealKeys.key(:key_enter)
        assert wait_until(fn -> length(snapshot(context.ref).lines) == length(@lines) + 3 end)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "`def greet` is still the folded block and the module is open", context do
        assert folded?(1) and not folded?(7),
               "the fold placeholder says #{inspect(placeholders())}, not `def greet`'s one line"

        {:ok, context}
      end
    end
  end
end
