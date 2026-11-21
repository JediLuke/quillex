defmodule Quillex.FindKeepsTheSelectionCaretSpex do
  @moduledoc """
  Opening the find bar over a selection leaves the selection's caret alone.

  `foo` selected left to right with Shift+Right (caret {1,4}), Ctrl+F seeds
  the query from it: the caret jumped to {1,1}, so after Esc Shift+Right
  shrank the selection to `f` instead of extending it to `foo ` (QA B-375).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.{Probes, Query}
  alias Quillex.TestHelpers.{AppReset, RealKeys}

  @lines ["foo bar foo"]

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

  defp fresh_buffer(name) do
    {:ok, ref} = Quillex.Buffer.new(%{name: name, data: @lines})
    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)
    ref
  end

  defp select_first_foo do
    RealKeys.chord(:key_home, [:ctrl])
    Process.sleep(200)
    for _ <- 1..3, do: RealKeys.shift(:key_right)

    assert wait_until(fn -> selected_range() == {{1, 1}, {1, 4}} end),
           "setup: Shift+Right ×3 selected #{inspect(snapshot().selection)}"
  end

  defp esc_then_shift_right do
    RealKeys.key(:key_esc)
    Process.sleep(400)
    RealKeys.shift(:key_right)
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Find over a selected word keeps its caret",
    description: "Select `foo` left to right, open Find, Esc, Shift+Right extends to `foo `",
    tags: [:search, :selection, :keyboard, :mouse] do
    scenario "Ctrl+F, Esc, Shift+Right" do
      given_ "`foo` on line 1 is selected by Shift+Right", context do
        ref = fresh_buffer("b375-ctrl-f.txt")
        select_first_foo()
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Ctrl+F opens the bar, Esc closes it, Shift+Right is pressed", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(500)
        esc_then_shift_right()
        {:ok, context}
      end

      then_ "the selection grew to `foo `", context do
        assert wait_until(fn -> selected_range() == {{1, 1}, {1, 5}} end),
               "Shift+Right after Find did not extend `foo`: #{inspect(snapshot().selection)}, " <>
                 "caret #{inspect(snapshot().cursor)}"

        Quillex.Buffer.close(context.ref, :discard)
        {:ok, context}
      end
    end

    scenario "by mouse: Edit ▸ Find, Esc, Shift+Right" do
      given_ "`foo` on line 1 is selected by Shift+Right", context do
        ref = fresh_buffer("b375-edit-find.txt")
        select_first_foo()
        {:ok, Map.put(context, :ref, ref)}
      end

      when_ "Edit ▸ Find is clicked, then Esc and Shift+Right", context do
        Probes.click_element("icon_menu_edit")

        assert wait_until(fn -> String.contains?(Query.rendered_text(), "Find & Replace") end),
               "setup: the Edit menu never opened"

        Probes.click_element("icon_menu_edit_find")
        Process.sleep(500)
        esc_then_shift_right()
        {:ok, context}
      end

      then_ "the selection grew to `foo `", context do
        assert wait_until(fn -> selected_range() == {{1, 1}, {1, 5}} end),
               "Shift+Right after Edit ▸ Find did not extend `foo`: #{inspect(snapshot().selection)}, " <>
                 "caret #{inspect(snapshot().cursor)}"

        Quillex.Buffer.close(context.ref, :discard)
        {:ok, context}
      end
    end
  end
end
