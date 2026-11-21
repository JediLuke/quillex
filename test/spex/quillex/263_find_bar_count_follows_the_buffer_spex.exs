defmodule Quillex.FindBarCountFollowsTheBufferSpex do
  @moduledoc """
  The find bar stays open over the next buffer when Ctrl+W closes the one it
  was searching, and its "current/total" count is the NEW buffer's.

  It kept the closed buffer's count: `1/3` over an empty untitled buffer,
  and typing more into the bar never changed it (QA B-357). The bar's count
  is only sent when a search's match count changes, and a switched-to buffer
  has no search of its own.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.ScriptInspector

  # The bar draws its count as one text, "current/total" (spex 06, QA B-284).
  defp match_count do
    Enum.find_value(ScriptInspector.extract_rendered_text(), fn text ->
      case Regex.run(~r/^(\d+)\/(\d+)$/, text) do
        [_, current, total] -> {String.to_integer(current), String.to_integer(total)}
        nil -> nil
      end
    end)
  end

  defp total, do: match_count() |> then(fn count -> count && elem(count, 1) end)

  defp occurrences(ref, word) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot.lines |> Enum.join("\n") |> String.split(word) |> length() |> Kernel.-(1)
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

    {:ok, ref} =
      Quillex.Buffer.new(%{name: "b357-three-defs.ex", data: ["def a", "def b", "def c"]})

    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn ->
      if ref in Quillex.Buffer.list(), do: Quillex.Buffer.close(ref, :discard)
    end)

    {:ok, ref: ref}
  end

  spex "Ctrl+W from the find bar",
    description:
      "Search `def` in a buffer, close it with Ctrl+W while the bar holds the keyboard",
    tags: [:search, :find_bar, :tabs, :keyboard] do
    scenario "the bar's count is the next buffer's, not the closed one's" do
      given_ "the find bar counts three `def`s in a clean buffer", context do
        {:ok, snapshot} = Quillex.Buffer.fetch(context.ref)

        refute Quillex.Buffer.unsaved?(snapshot),
               "setup: the buffer is dirty, Ctrl+W would prompt"

        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        Probes.send_text("def")

        assert wait_until(fn -> total() == 3 end),
               "setup: the bar never counted 3, it shows #{inspect(match_count())}"

        {:ok, context}
      end

      when_ "Ctrl+W closes that buffer", context do
        RealKeys.letter("w", [:ctrl])

        assert wait_until(fn -> Quillex.Buffer.active() not in [nil, context.ref] end),
               "Ctrl+W did not close the buffer"

        Process.sleep(500)
        {:ok, context}
      end

      then_ "the count drawn is the active buffer's own", context do
        expected = occurrences(Quillex.Buffer.active(), "def")
        wait_until(fn -> (total() || 0) == expected end)

        assert (total() || 0) == expected,
               "the bar shows #{inspect(match_count())} over a buffer holding #{expected} `def`s"

        {:ok, context}
      end
    end
  end
end
