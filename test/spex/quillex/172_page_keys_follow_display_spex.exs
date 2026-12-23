defmodule Quillex.PageKeysFollowDisplaySpex do
  @moduledoc """
  PageUp / PageDown page by the rows the view draws, not by source lines.

  They moved a fixed count of SOURCE lines: with folds a page was half a
  screen and could land on a hidden line, opening its fold; under word wrap
  it skipped several screens the reader never saw (QA B-204). Up and Down
  were already fold- and wrap-aware.
  """
  use SexySpex

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.ScriptInspector
  alias Quillex.TestHelpers.SemanticProbe

  # 40 functions of 9 lines: at fold level 2 each body (6 lines) is hidden.
  # Nine, not eight: a page is often 48 lines, and a page that is a whole
  # number of blocks lands every press on the same (visible) line of a block.
  @nested ["defmodule Big do"] ++
            Enum.flat_map(1..40, fn i ->
              [
                "  def f#{i}(x) do",
                "    y = x",
                "    if x > #{i} do",
                "      x * #{i}",
                "    else",
                "      x + #{i}",
                "    end",
                "  end",
                ""
              ]
            end) ++ ["end"]

  # 100 lines of ~400 characters: each wraps onto several rows.
  @wrapped for i <- 1..100,
               do:
                 "L#{String.pad_leading(to_string(i), 3, "0")} " <>
                   Enum.join(List.duplicate("word", 80), " ")

  defp drawn, do: ScriptInspector.extract_rendered_text()
  defp placeholders, do: Enum.filter(drawn(), &(&1 =~ ~r/… \d+ lines?$/))

  defp cursor(ref) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    snapshot.cursor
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

  defp open(name, lines) do
    {:ok, ref} = Quillex.Buffer.new(%{name: name, data: lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)
    on_exit(fn -> Quillex.Buffer.close(ref, :discard) end)
    ref
  end

  defp set_fold_level(level) do
    Probes.click_element("icon_menu_view")
    Process.sleep(150)
    %{entry: %{screen_bounds: bounds}} = SemanticProbe.dump(:icon_menu_view_fold_level)
    x = bounds.left + bounds.width - 24
    Probes.click(x, bounds.top + bounds.height / 2)
    Process.sleep(100)
    Probes.click(x, bounds.top + 28 + 28 * (level - 0.5))
    Process.sleep(350)
    RealKeys.key(:key_esc)
    Process.sleep(150)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset_display!() end)
    :ok
  end

  spex "PageUp and PageDown page through folded code by drawn rows",
    description: "Fold every def body (View ▸ Set Fold Level ▸ 2), Ctrl+End, PageUp",
    tags: [:folding, :keyboard, :cursor, :page] do
    scenario "PageUp from the end of a folded file" do
      given_ "a file whose 40 def bodies are folded, the caret at its end", context do
        ref = open("page-folds.ex", @nested)
        set_fold_level(2)

        assert wait_until(fn -> placeholders() != [] end),
               "Set Fold Level 2 folded nothing: #{inspect(Enum.take(drawn(), 12))}"

        RealKeys.chord(:key_end, [:ctrl])
        assert wait_until(fn -> match?({362, _}, cursor(ref)) end)
        {:ok, Map.merge(context, %{ref: ref, folds: length(placeholders())})}
      end

      then_ "each PageUp to the top leaves the folds shut and the caret on a drawn line",
            context do
        Enum.reduce_while(1..12, cursor(context.ref), fn press, before ->
          RealKeys.key(:key_pageup)
          assert wait_until(fn -> cursor(context.ref) != before end, 10) or before == {1, 1}
          Process.sleep(300)
          {line, _} = now = cursor(context.ref)
          text = Enum.at(@nested, line - 1)

          assert text =~ ~r/^(  def |  end|end|defmodule|$)/,
                 "PageUp ##{press} put the caret on line #{line} (#{inspect(text)}), inside a folded body"

          assert length(placeholders()) >= context.folds,
                 "PageUp ##{press} opened a fold (caret on line #{line})"

          if line == 1, do: {:halt, now}, else: {:cont, now}
        end)

        {:ok, context}
      end
    end
  end

  spex "PageDown under word wrap goes one screen, not several",
    description: "100 long wrapped lines, View ▸ Word Wrap, Ctrl+Home, PageDown",
    tags: [:word_wrap, :keyboard, :cursor, :page] do
    scenario "PageDown from the top of a wrapped file" do
      given_ "a file of long wrapped lines, Word Wrap on, the caret on line 1", context do
        ref = open("page-wrap.txt", @wrapped)
        Probes.click_element("icon_menu_view")
        Process.sleep(150)
        Probes.click_element("icon_menu_view_word_wrap")
        Process.sleep(300)
        RealKeys.key(:key_esc)
        Process.sleep(200)
        RealKeys.chord(:key_home, [:ctrl])
        assert wait_until(fn -> cursor(ref) == {1, 1} end)

        shown =
          drawn()
          |> Enum.flat_map(&Regex.scan(~r/\bL(\d{3})\b/, &1, capture: :all_but_first))
          |> Enum.map(fn [n] -> String.to_integer(n) end)

        assert shown != [] and Enum.max(shown) < 40,
               "Word Wrap did not wrap the lines: #{inspect(Enum.take(shown, 5))} .. #{inspect(Enum.max(shown, fn -> nil end))}"

        {:ok, Map.merge(context, %{ref: ref, last_shown: Enum.max(shown)})}
      end

      when_ "PageDown is pressed once", context do
        RealKeys.key(:key_pagedown)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the caret is at most one line past the last line that was on screen", context do
        {line, _} = cursor(context.ref)

        assert line > 1, "PageDown did not move the caret"

        assert line <= context.last_shown + 1,
               "PageDown jumped to line #{line}; the screen showed lines 1..#{context.last_shown}: " <>
                 "lines #{context.last_shown + 1}..#{line - 1} were skipped unseen"

        {:ok, context}
      end
    end
  end
end
