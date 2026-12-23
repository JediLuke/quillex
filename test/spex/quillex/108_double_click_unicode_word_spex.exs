defmodule Quillex.DoubleClickUnicodeWordSpex do
  @moduledoc """
  Double-clicking a word made of non-ASCII letters selects the whole word,
  as Ctrl+Left/Right already treat it. TextField's word test was ASCII
  `\\w`, so a double-click on `ï` in `naïve` selected `na`, and on a word of
  accented letters nothing at all (QA B-082).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.SemanticHelpers

  # Twenty letters, none of them ASCII: anywhere the double-click lands in
  # it, the old ASCII word test saw no word at all.
  @word "äöüßäöüßäöüßäöüßäöüß"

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

  defp ordered(%{start: a, end: b}), do: Enum.min_max([a, b])
  defp ordered(nil), do: nil

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Double-click a word of non-ASCII letters",
    description: "Double-click inside a word with no ASCII letters in it",
    tags: [:mouse, :selection, :unicode] do
    scenario "The whole word is selected" do
      given_ "a line holding one word of twenty accented letters", context do
        {:ok, ref} = Quillex.Buffer.new(%{name: "unicode-word.txt", data: [@word, "next"]})

        :ok = Quillex.Buffer.activate(ref)
        on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
        Process.sleep(500)
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "the user double-clicks inside the word", context do
        {x, y} = point(1, 150)
        Probes.click(x, y)
        Probes.click(x, y)

        assert wait_until(fn -> snapshot(context.ref).selection != nil end),
               "a double-click on #{@word} selected nothing"

        {:ok, context}
      end

      then_ "the selection is the whole word", context do
        assert ordered(snapshot(context.ref).selection) == {{1, 1}, {1, 21}},
               "expected the whole word, got #{inspect(snapshot(context.ref).selection)}"

        {:ok, context}
      end
    end
  end
end
