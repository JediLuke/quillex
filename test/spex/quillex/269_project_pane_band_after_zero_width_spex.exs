defmodule Quillex.ProjectPaneBandAfterZeroWidthSpex do
  @moduledoc """
  The project search pane marks a match exactly where the match is drawn,
  even when the line holds a zero-width character before it.

  The band was placed at the match's grapheme offset times a cell width, but
  a BOM or a zero-width space is a grapheme that draws nothing: each one
  before the match slid the band a cell to the right, so `zero​width​spaces`
  read `s[paces ]` (QA B-372).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  @file_name "b372_zero_width_band.txt"
  @zero_width [0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF]

  defp token, do: "qzw#{:persistent_term.get({__MODULE__, :n})}"
  defp clip_token, do: "qzc#{:persistent_term.get({__MODULE__, :n})}"
  defp zwj_token, do: "qzj#{:persistent_term.get({__MODULE__, :n})}"
  @tail "tail words to fill the row out past the edge of the pane and then some"
  defp fixture, do: Path.join(File.cwd!(), @file_name)

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    # The clock, not `unique_integer`: an earlier run's log (inside the
    # project being searched) would hold a repeated token.
    :persistent_term.put({__MODULE__, :n}, System.os_time(:microsecond))
    # Lines 3 and 4 draw the same text: line 3 holds 30 U+200B (B-376).
    # Lines 5 and 6 draw the token 7 cells in: 👨‍👩‍👧 is 3 boxes, 👍🏽 2 (B-380).
    File.write!(
      fixture(),
      "﻿#{token()} first\nzero​width​#{token()} two\n" <>
        "ab#{String.duplicate("\u200B", 30)} #{clip_token()} #{@tail}\n" <>
        "ab #{clip_token()} #{@tail}\n" <>
        "x 👨‍👩‍👧👍🏽 #{zwj_token()} a\nx FAMTN #{zwj_token()} b\n"
    )

    on_exit(fn ->
      RealKeys.key(:key_esc)
      AppReset.reset!()
      File.rm(fixture())
    end)

    :ok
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

  # The result rows that show the token, each with the band drawn under it:
  # the shortest filled rectangle drawn since the previous text (the row's
  # own background is the full row height).
  defp match_rows do
    ScriptInspector.extract_text_rects()
    |> Enum.filter(fn {text, _x, _rects} ->
      String.contains?(text, token()) and Regex.match?(~r/^\d+  /, text)
    end)
    |> Enum.map(fn {text, x, rects} ->
      {text, x, Enum.min_by(rects, fn {_x, _w, h} -> h end, fn -> nil end)}
    end)
  end

  defp cells(text) do
    text
    |> String.graphemes()
    |> Enum.count(fn g -> not Enum.all?(String.to_charlist(g), &(&1 in @zero_width)) end)
  end

  spex "The project pane's match band sits on the match after a zero-width character",
    description:
      "A BOM and two U+200B before the token: the band starts where the token is drawn",
    tags: [:project_search, :unicode, :regression] do
    scenario "a file with a BOM and zero-width spaces before the matches" do
      given_ "the project pane showing the file's two matches", context do
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(token())

        # The project is the whole working directory: give it time.
        assert wait_until(
                 fn ->
                   Query.text_visible?("of 2") and not Query.text_visible?("searching")
                 end,
                 150
               ),
               "the two matches were not found: #{Query.rendered_text()}"

        Process.sleep(300)
        {:ok, context}
      end

      then_ "each band starts where the token is drawn, and is the token's width", context do
        rows = match_rows()
        assert length(rows) == 2, "expected the two match rows drawn: #{inspect(rows)}"

        for {text, text_x, band} <- rows do
          assert band != nil, "no band under #{inspect(text)}"
          {band_x, band_w, _h} = band
          [before, _] = String.split(text, token(), parts: 2)
          # The token is plain ASCII: its width gives the cell width.
          cw = band_w / String.length(token())

          assert abs(band_x - (text_x + cells(before) * cw)) < 0.5,
                 "the band under #{inspect(text)} starts at #{band_x}, " <>
                   "but the token is drawn at #{text_x + cells(before) * cw} " <>
                   "(#{cells(before)} cells in, cell #{cw})"
        end

        {:ok, context}
      end
    end

    # QA B-376: the row's clip measured graphemes, so each zero-width
    # character took a cell of the row's room: line 3 drew
    # `3  … qzc… tail wor…` where line 4 drew `4  ab qzc… tail words to fill…`.
    scenario "a long row with zero-width characters is clipped like the same visible text" do
      given_ "the pane searching for the token on the two long lines", context do
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(clip_token())

        assert wait_until(
                 fn ->
                   Query.text_visible?("of 2") and not Query.text_visible?("searching") and
                     Query.text_visible?("4  ab #{clip_token()}")
                 end,
                 150
               ),
               "the two long lines were not found: #{Query.rendered_text()}"

        Process.sleep(300)
        {:ok, context}
      end

      then_ "both rows draw the same visible text, clipped at the same place", context do
        drawn =
          ScriptInspector.extract_text_rects()
          |> Enum.map(fn {text, _x, _rects} -> text end)
          |> Enum.filter(&String.contains?(&1, clip_token()))

        assert [row3] = Enum.filter(drawn, &String.starts_with?(&1, "3  ")),
               "line 3's row was not drawn once: #{inspect(drawn)}"

        assert [row4] = Enum.filter(drawn, &String.starts_with?(&1, "4  ")),
               "line 4's row was not drawn once: #{inspect(drawn)}"

        assert String.ends_with?(row4, "…"), "line 4's row was not clipped: #{inspect(row4)}"

        assert String.replace(row3, "\u200B", "") |> String.replace_prefix("3", "4") == row4,
               "line 3 (zero-width characters) drew #{inspect(row3)}, line 4 drew #{inspect(row4)}"

        {:ok, context}
      end
    end

    # QA B-380: a ZWJ family is one grapheme drawn as three boxes, 👍🏽 two;
    # counted as one cell each, the band sat 3 cells left of the token.
    scenario "a match after a ZWJ emoji and a skin tone is marked where it is drawn" do
      given_ "the pane searching for the token on the two lines", context do
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(zwj_token())

        assert wait_until(
                 fn -> Query.text_visible?("of 2") and not Query.text_visible?("searching") end,
                 150
               ),
               "the two lines were not found: #{Query.rendered_text()}"

        Process.sleep(300)
        {:ok, context}
      end

      then_ "both bands start the same distance into their rows", context do
        leads =
          ScriptInspector.extract_text_rects()
          |> Enum.filter(fn {text, _x, _rects} ->
            String.contains?(text, zwj_token()) and Regex.match?(~r/^[56]  /, text)
          end)
          |> Map.new(fn {text, x, rects} ->
            {band_x, _w, _h} = Enum.min_by(rects, fn {_x, _w, h} -> h end)
            {String.first(text), band_x - x}
          end)

        assert map_size(leads) == 2, "expected rows 5 and 6 with bands: #{inspect(leads)}"

        assert abs(leads["5"] - leads["6"]) < 0.5,
               "the band after 👨‍👩‍👧👍🏽 is #{leads["5"]} px in, after FAMTN #{leads["6"]} px"

        {:ok, context}
      end
    end
  end
end
