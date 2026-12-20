defmodule Quillex.FindJumpDropsAStaleSelectionSpex do
  @moduledoc """
  When the find bar moves the caret to a match, a selection made before is
  dropped: it no longer has the caret at its end.

  The search put the caret on the match and left the old selection where it
  was, so after Esc the next key replaced the selected word on line 1 while
  the caret, and the view, were on the match three lines down (QA B-373).
  A selection that IS the match (Ctrl+F seeded from a selected word) stays.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.{Probes, Query}
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticHelpers}

  @lines ["hello world", "alpha", "beta", "foo bar"]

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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    {:ok, ref} = Quillex.Buffer.new(%{name: "b373-find.txt", data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)

    on_exit(fn ->
      if ref in Quillex.Buffer.list(), do: Quillex.Buffer.close(ref, :discard)
    end)

    {:ok, ref: ref}
  end

  spex "A find that jumps away from a selection",
    description: "Select `hello`, Ctrl+F, type `foo`, Esc, type X",
    tags: [:search, :find_bar, :selection, :keyboard, :mouse] do
    scenario "the selection left behind is dropped, and X lands at the match" do
      given_ "`hello ` on line 1 is selected by Ctrl+Shift+Right", context do
        RealKeys.chord(:key_home, [:ctrl])
        Process.sleep(200)
        RealKeys.chord(:key_right, [:ctrl, :shift])

        # Ctrl+Right stops at the start of the next word, so `hello ` (B-175).
        assert wait_until(fn -> selected_range() == {{1, 1}, {1, 7}} end),
               "setup: Ctrl+Shift+Right selected #{inspect(snapshot().selection)}"

        {:ok, context}
      end

      when_ "Ctrl+F opens the bar and `foo` is typed into it", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        Probes.send_text("foo")

        assert wait_until(fn -> snapshot().cursor == {4, 1} end),
               "setup: the search did not move the caret to `foo`: #{inspect(snapshot().cursor)}"

        {:ok, context}
      end

      then_ "the caret is on the match and line 1 is no longer selected", context do
        selection = snapshot().selection

        assert selection in [nil, %{start: {4, 1}, end: {4, 4}}, %{start: {4, 4}, end: {4, 1}}],
               "the caret is on `foo` at {4, 1}, but the selection is still #{inspect(selection)}"

        {:ok, context}
      end

      when_ "Esc closes the bar and X is typed", context do
        RealKeys.key(:key_esc)
        Process.sleep(400)
        Probes.send_text("X")
        Process.sleep(400)
        {:ok, context}
      end

      then_ "line 1 is untouched and X is at the match", context do
        assert wait_until(fn -> Enum.at(snapshot().lines, 3) =~ "X" end),
               "X never reached line 4: the buffer is #{inspect(snapshot().lines)}"

        assert Enum.at(snapshot().lines, 0) == "hello world",
               "the stale selection on line 1 was replaced: #{inspect(snapshot().lines)}"

        {:ok, context}
      end
    end

    scenario "by mouse: a double-clicked word, Edit ▸ Find, then a query found elsewhere" do
      given_ "`hello` is selected by a double-click", context do
        {x, y} = word_point()
        Probes.click(x, y)
        Process.sleep(60)
        Probes.click(x, y)

        assert wait_until(fn -> selected_range() == {{1, 1}, {1, 6}} end),
               "setup: the double-click selected #{inspect(snapshot().selection)}"

        {:ok, context}
      end

      when_ "Edit ▸ Find is clicked and `beta` typed", context do
        Probes.click_element("icon_menu_edit")

        assert wait_until(fn -> String.contains?(Query.rendered_text(), "Find & Replace") end),
               "setup: the Edit menu never opened"

        Probes.click_element("icon_menu_edit_find")
        Process.sleep(400)
        Probes.send_text("beta")

        assert wait_until(fn -> snapshot().cursor == {3, 1} end),
               "setup: the search did not move the caret to `beta`: #{inspect(snapshot().cursor)}"

        {:ok, context}
      end

      then_ "the double-clicked word is no longer selected", context do
        assert selected_range() in [nil, {{3, 1}, {3, 5}}],
               "the caret is on `beta` at {3, 1}, but #{inspect(snapshot().selection)} is still selected"

        {:ok, context}
      end

      when_ "Esc closes the bar and Y is typed", context do
        RealKeys.key(:key_esc)
        Process.sleep(400)
        Probes.send_text("Y")
        Process.sleep(400)
        {:ok, context}
      end

      then_ "line 1 is untouched and Y is at the match", context do
        assert wait_until(fn -> Enum.at(snapshot().lines, 2) =~ "Y" end),
               "Y never reached line 3: the buffer is #{inspect(snapshot().lines)}"

        assert Enum.at(snapshot().lines, 0) == "hello world",
               "the stale selection on line 1 was replaced: #{inspect(snapshot().lines)}"

        {:ok, context}
      end
    end
  end
end
