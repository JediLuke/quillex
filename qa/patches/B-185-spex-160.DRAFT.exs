# DRAFT (shift 20261017-060501): spex for B-185. NOT run. Copy to
# test/spex/quillex/160_enter_at_folded_header_spex.exs, run it BEFORE applying
# B-185-reveal-caret-fold.DRAFT.diff (expect red: "the caret's line is hidden"),
# then apply the diff and run it green.
defmodule Quillex.EnterAtFoldedHeaderSpex do
  @moduledoc """
  The caret is never hidden inside a fold.

  Enter at the end of a folded `def greet` put the new line, and the caret,
  inside the fold: the placeholder still read "… 2 lines" and no caret was
  drawn until the next key opened the fold (QA B-185). Sublime opens a fold
  you type at.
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

  # A folded block draws one placeholder row: "… N lines".
  defp placeholders, do: Enum.filter(drawn(), &String.contains?(&1, " lines"))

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

    {:ok, ref} = Quillex.Buffer.new(%{name: "fold-enter.ex", data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    {:ok, ref: ref}
  end

  spex "Enter at a folded header opens the fold",
    description: "Fold `def greet`, End, Enter: the new line and the caret are on screen",
    tags: [:folding, :keyboard, :editing] do
    scenario "Enter at the end of a folded header" do
      given_ "`def greet` (line 4) is folded with Ctrl+Alt+[", context do
        RealKeys.chord(:key_home, [:ctrl])
        for _ <- 1..3, do: RealKeys.key(:key_down)
        assert wait_until(fn -> snapshot(context.ref).cursor == {4, 1} end)
        RealKeys.chord(:key_leftbrace, [:ctrl, :alt])

        assert wait_until(fn -> placeholders() != [] end),
               "Ctrl+Alt+[ did not fold `def greet`: #{inspect(drawn())}"

        {:ok, context}
      end

      when_ "End, then Enter", context do
        RealKeys.key(:key_end)
        RealKeys.key(:key_enter)
        assert wait_until(fn -> length(snapshot(context.ref).lines) == length(@lines) + 1 end)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the caret is on the new line 5, and no fold hides it", context do
        assert {5, _} = snapshot(context.ref).cursor

        assert placeholders() == [],
               "the caret's line is hidden: the fold still draws #{inspect(placeholders())}"

        # "Hello," is only on line 5 (highlighting may split the line into tokens).
        assert Enum.any?(drawn(), &String.contains?(&1, "Hello,")),
               "the fold opened but its body is not drawn: #{inspect(drawn())}"

        {:ok, context}
      end
    end
  end
end
