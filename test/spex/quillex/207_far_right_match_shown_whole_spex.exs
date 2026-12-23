defmodule Quillex.FarRightMatchShownWholeSpex do
  @moduledoc """
  A search jump to a match far along a long line shows the whole match.

  Find (and opening a project-search result) moved the caret onto a match
  near the end of a 3000-character line, but the view scrolled sideways only
  far enough to show the caret, 10 px from the right edge: the match was
  drawn past the window, its first letter the only part on screen (QA
  B-254). Sublime brings the match into the middle of the view. A match
  longer than half the view was still cut off: it was its START that went to
  the middle (B-254's leftover); now the whole match is centred.

  Real Ctrl+F, typing and Enter. Asserted on where the match's highlight is
  drawn.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, FileOpener, RealKeys, SemanticProbe}

  @name "b254_long_line.txt"
  @long_name "b254_long_match.txt"

  defp path, do: Path.join(File.cwd!(), @name)
  defp long_path, do: Path.join(File.cwd!(), @long_name)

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

  # Match i's highlight on screen: {left, right}.
  defp match_span(i \\ 0) do
    case SemanticProbe.screen_centre({:search_match, i}) do
      {:ok, {cx, _cy}} ->
        w = SemanticProbe.dump({:search_match, i}).entry.screen_bounds.width
        {cx - w / 2, cx + w / 2}

      _ ->
        nil
    end
  end

  defp window_width do
    {:ok, vp} = Scenic.ViewPort.info(:main_viewport)
    {w, _h} = vp.size
    w
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      RealKeys.key(:key_esc)
      AppReset.reset!()
      File.rm(path())
      File.rm(long_path())
    end)

    :ok
  end

  spex "A search jump shows the whole match on a long line",
    description:
      "Find a match near the end of a 3000-character line: it is drawn inside the window",
    tags: [:search, :find_bar, :scroll, :regression] do
    scenario "find a word near the end of a very long line" do
      given_ "a file whose second line is 3000 characters long", context do
        words = Enum.map_join(1..300, "  ", &"word#{String.pad_leading("#{&1}", 4, "0")}")
        File.write!(path(), "short line above\n#{words}\nshort line below\n")
        :ok = FileOpener.open_file(path())

        assert wait_until(fn -> Enum.any?(Quillex.Buffer.list(), &(&1.name == @name)) end),
               "setup: the file did not open"

        Process.sleep(500)
        {:ok, context}
      end

      when_ "the user finds word0299 with Ctrl+F, typing and Enter", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        Probes.send_text("word0299")
        Process.sleep(600)
        RealKeys.key(:key_enter)
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the whole match is drawn inside the window", context do
        assert wait_until(fn -> match_span() != nil end), "no match highlight was drawn"
        {left, right} = match_span()
        width = window_width()

        assert left >= 0 and right <= width,
               "match drawn at x #{round(left)}..#{round(right)}, window is #{width} wide"

        {:ok, context}
      end
    end

    scenario "find a phrase longer than half the window, far along the line" do
      given_ "a long line holding one phrase twice, the phrase ~70% of the window wide",
             context do
        RealKeys.key(:key_esc)
        Process.sleep(300)

        words = fn range ->
          Enum.map_join(range, "  ", &"word#{String.pad_leading("#{&1}", 4, "0")}")
        end

        # 10 columns per word at 14.4 px (Roboto Mono 24).
        n = trunc(window_width() * 0.7 / 144)
        phrase = Enum.map_join(1..n, "  ", &"phrase#{String.pad_leading("#{&1}", 2, "0")}")

        line =
          Enum.join([words.(1..100), phrase, words.(101..250), phrase, words.(251..300)], "  ")

        File.write!(long_path(), "short line above\n#{line}\nshort line below\n")
        :ok = FileOpener.open_file(long_path())

        assert wait_until(fn -> Enum.any?(Quillex.Buffer.list(), &(&1.name == @long_name)) end),
               "setup: the file did not open"

        Process.sleep(500)
        {:ok, Map.put(context, :phrase, phrase)}
      end

      when_ "the user finds the phrase with Ctrl+F and typing, then Enter to its second copy",
            context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        Probes.send_text(context.phrase)
        Process.sleep(800)
        RealKeys.key(:key_enter)
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the whole phrase is drawn inside the window", context do
        assert wait_until(fn -> match_span(1) != nil end), "no match highlight was drawn"
        {left, right} = match_span(1)
        width = window_width()

        assert right - left > width / 2,
               "setup: the match is #{round(right - left)} px wide, not over half of #{width}"

        assert left >= 0 and right <= width,
               "match drawn at x #{round(left)}..#{round(right)}, window is #{width} wide"

        {:ok, context}
      end
    end
  end
end
