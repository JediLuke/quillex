defmodule Quillex.ReplaceDropsARewrittenSelectionSpex do
  @moduledoc """
  A replace that rewrites the text drops the selection it was made over.

  `foo` selected, Ctrl+H (the query is seeded from it), `x` replaced in:
  the line became `x bar` and the selection stayed on {1,1}..{1,4}, now
  over `x b`, so after Esc the next key deleted ` b`. Replace All that
  leaves no match did the same (QA B-374).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticHelpers}

  # Replace needs the ONLY `foo`: with another one left, Replace jumps to it
  # and B-373's move_to/2 already drops the selection (no red on old code).
  @one_foo ["foo bar", "baz"]
  @two_foos ["foo bar", "baz foo"]

  defp snapshot do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot
  end

  defp selected_range do
    case snapshot().selection do
      nil -> nil
      %{start: a, end: b} -> Enum.min_max([a, b])
    end
  end

  # A few characters into line 1's first word, clear of the gutter (spex 56).
  defp word_point do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    {fx + 70, fy + 16}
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

  defp fresh_buffer(name, lines) do
    {:ok, ref} = Quillex.Buffer.new(%{name: name, data: lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)
    ref
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "A replace over a selected word",
    description: "Select `foo`, Ctrl+H, Tab, type x, replace, Esc, type Q",
    tags: [:search, :replace, :selection, :keyboard, :mouse] do
    scenario "Replace of the only match on the line: the selection does not outlive it" do
      given_ "`foo` on line 1 is selected by Shift+Right", context do
        ref = fresh_buffer("b374-replace.txt", @one_foo)
        RealKeys.chord(:key_home, [:ctrl])
        Process.sleep(200)
        for _ <- 1..3, do: RealKeys.shift(:key_right)

        assert wait_until(fn -> selected_range() == {{1, 1}, {1, 4}} end),
               "setup: Shift+Right ×3 selected #{inspect(snapshot().selection)}"

        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Ctrl+H, Tab, `x`, and Enter replace the first `foo`", context do
        RealKeys.letter("h", [:ctrl])
        Process.sleep(400)
        RealKeys.key(:key_tab)
        Process.sleep(200)
        Probes.send_text("x")
        Process.sleep(200)
        RealKeys.key(:key_enter)

        assert wait_until(fn -> hd(snapshot().lines) == "x bar" end),
               "setup: Replace did not rewrite line 1: #{inspect(snapshot().lines)}"

        {:ok, context}
      end

      then_ "`x b` is not selected", context do
        refute selected_range() == {{1, 1}, {1, 4}},
               "line 1 is `x bar` and {1,1}..{1,4} is still selected: #{inspect(snapshot().selection)}"

        {:ok, context}
      end

      when_ "Esc closes the bar and Q is typed", context do
        RealKeys.key(:key_esc)
        Process.sleep(400)
        Probes.send_text("Q")
        Process.sleep(400)
        {:ok, context}
      end

      then_ "line 1 still holds `x bar`", context do
        assert wait_until(fn -> Enum.any?(snapshot().lines, &(&1 =~ "Q")) end),
               "Q never reached the buffer: #{inspect(snapshot().lines)}"

        assert String.replace(hd(snapshot().lines), "Q", "") == "x bar",
               "the stale selection was typed over: #{inspect(snapshot().lines)}"

        Quillex.Buffer.close(context.ref, :discard)
        {:ok, context}
      end
    end

    scenario "by mouse: a double-clicked word, Replace All clicked, nothing left to match" do
      given_ "`foo` is selected by a double-click", context do
        ref = fresh_buffer("b374-replace-all.txt", @two_foos)
        {x, y} = word_point()
        Probes.click(x, y)
        Process.sleep(60)
        Probes.click(x, y)

        assert wait_until(fn -> selected_range() == {{1, 1}, {1, 4}} end),
               "setup: the double-click selected #{inspect(snapshot().selection)}"

        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Ctrl+H, Tab, `x`, and a click on All", context do
        RealKeys.letter("h", [:ctrl])
        Process.sleep(400)
        RealKeys.key(:key_tab)
        Process.sleep(200)
        Probes.send_text("x")
        Process.sleep(200)
        Probes.click_element("replace_all_btn_bg")

        assert wait_until(fn -> snapshot().lines == ["x bar", "baz x"] end),
               "setup: Replace All did not rewrite both lines: #{inspect(snapshot().lines)}"

        {:ok, context}
      end

      then_ "`x b` is not selected", context do
        refute selected_range() == {{1, 1}, {1, 4}},
               "both `foo`s are `x` and {1,1}..{1,4} is still selected: #{inspect(snapshot().selection)}"

        {:ok, context}
      end

      when_ "Esc closes the bar and Q is typed", context do
        RealKeys.key(:key_esc)
        Process.sleep(400)
        Probes.send_text("Q")
        Process.sleep(400)
        {:ok, context}
      end

      then_ "line 1 still holds `x bar`", context do
        assert wait_until(fn -> Enum.any?(snapshot().lines, &(&1 =~ "Q")) end),
               "Q never reached the buffer: #{inspect(snapshot().lines)}"

        assert String.replace(hd(snapshot().lines), "Q", "") == "x bar",
               "the stale selection was typed over: #{inspect(snapshot().lines)}"

        Quillex.Buffer.close(context.ref, :discard)
        {:ok, context}
      end
    end
  end
end
