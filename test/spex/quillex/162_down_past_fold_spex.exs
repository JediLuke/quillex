defmodule Quillex.DownPastFoldSpex do
  @moduledoc """
  One Down from a folded header goes to the line after the fold.

  The "… N lines" row under a folded header is a display row of its own that
  maps back to the header, so Down from the header landed on it and the caret
  did not move: passing a fold took two presses (QA B-190).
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

    {:ok, ref} = Quillex.Buffer.new(%{name: "fold-down.ex", data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    {:ok, ref: ref}
  end

  spex "Down and Up step over a fold's summary row",
    description: "Fold `def greet` at the caret, Down once, Up once",
    tags: [:folding, :keyboard, :cursor] do
    scenario "Down from a folded header" do
      given_ "`def greet` (line 4) is folded with Ctrl+Alt+[, the caret on its header", context do
        RealKeys.chord(:key_home, [:ctrl])
        for _ <- 1..3, do: RealKeys.key(:key_down)
        assert wait_until(fn -> snapshot(context.ref).cursor == {4, 1} end)
        RealKeys.chord(:key_leftbrace, [:ctrl, :alt])

        assert wait_until(fn -> placeholders() != [] end),
               "Ctrl+Alt+[ did not fold `def greet`: #{inspect(drawn())}"

        {:ok, context}
      end

      when_ "Down is pressed once", context do
        RealKeys.key(:key_down)
        {:ok, context}
      end

      then_ "the caret is on line 6, the line after the fold, and the fold stays shut", context do
        assert wait_until(fn -> match?({6, _}, snapshot(context.ref).cursor) end),
               "one Down from the folded header left the caret at #{inspect(snapshot(context.ref).cursor)}"

        assert placeholders() != [], "Down opened the fold: #{inspect(drawn())}"
        {:ok, context}
      end

      when_ "Up is pressed once", context do
        RealKeys.key(:key_up)
        {:ok, context}
      end

      then_ "the caret is back on the header line", context do
        assert wait_until(fn -> match?({4, _}, snapshot(context.ref).cursor) end),
               "one Up from below the fold left the caret at #{inspect(snapshot(context.ref).cursor)}"

        {:ok, context}
      end
    end
  end
end
