defmodule Quillex.FindBarKeepsItsClicksAfterAMenuSpex do
  @moduledoc """
  A menu closing leaves the find bar's clicks with the find bar.

  The editor pane drops the clicks that land on the bar by the bar's
  rectangle. A menu's dropdown swaps that rectangle for its own, and its
  closing cleared it for good: after Edit ▸ Find & Replace by mouse (the bar opens
  before the dropdown reports it closed), or after any menu opened over an
  open bar, the next click on the bar's Aa also clicked the document under
  it. The caret jumped, the document took the keyboard, and the next letters
  were typed into the document while the query still looked focused
  (QA B-360).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  @lines ["foo bar foo", "Foo baz foo.", "foo"]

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

  defp snapshot do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot
  end

  defp bar_open?, do: "Aa" in ScriptInspector.extract_rendered_text()

  defp fresh_buffer do
    AppReset.reset!()
    {:ok, buf} = Quillex.Buffer.new(%{name: "menu266.txt", data: @lines})
    :ok = Quillex.Buffer.activate(buf)
    Process.sleep(500)
    RealKeys.chord(:key_home, [:ctrl])
    assert wait_until(fn -> snapshot().cursor == {1, 1} end), "setup: the caret never reached 1,1"
  end

  # The bar registers its toggles for clicking by id in replace mode only.
  # The caret is read before typing: the query `z` then finds `baz`.
  defp click_aa_then_type_zq do
    assert wait_until(fn ->
             match?({:ok, _}, SemanticProbe.screen_centre(:case_sensitive_toggle))
           end),
           "the bar's Aa toggle was never registered"

    {:ok, {x, y}} = SemanticProbe.screen_centre(:case_sensitive_toggle)
    Probes.click(x, y)
    Process.sleep(400)
    caret = snapshot().cursor
    RealKeys.letter("z", [])
    RealKeys.letter("q", [])
    Process.sleep(400)
    caret
  end

  defp assert_keys_went_to_the_query(caret_after_click) do
    shown = ScriptInspector.extract_rendered_text()
    snap = snapshot()

    RealKeys.key(:key_esc)
    Process.sleep(300)

    assert snap.lines == @lines,
           "the letters typed after the Aa click went into the document: #{inspect(snap.lines)}"

    assert caret_after_click == {1, 1},
           "the Aa click also clicked the document under it: caret #{inspect(caret_after_click)}"

    assert Enum.any?(shown, &String.ends_with?(&1, "zq")),
           "the letters never reached the query: #{inspect(shown)}"
  end

  spex "the find bar keeps its clicks after a menu closes",
    description: "click Aa after a menu, type: the letters go to the query",
    tags: [:find, :menus, :mouse, :focus, :regression] do
    scenario "Edit ▸ Find & Replace by mouse, then the bar's Aa clicked" do
      given_ "a document, caret at 1,1, and the bar opened from the Edit menu", context do
        fresh_buffer()
        Probes.click_element("icon_menu_edit")
        Process.sleep(300)
        Probes.click_element("icon_menu_edit_find_replace")
        assert wait_until(&bar_open?/0), "setup: Edit ▸ Find & Replace never opened the bar"
        Process.sleep(500)
        {:ok, context}
      end

      when_ "Aa is clicked and z q typed", context do
        {:ok, Map.put(context, :caret, click_aa_then_type_zq())}
      end

      then_ "the document and its caret are untouched, the query got zq", context do
        assert_keys_went_to_the_query(context.caret)
        {:ok, context}
      end
    end

    scenario "Ctrl+H, the View menu opened and closed over the bar, then Aa clicked" do
      given_ "the bar opened by Ctrl+H, then the View menu opened by click and closed by Esc",
             context do
        fresh_buffer()
        RealKeys.letter("h", [:ctrl])
        assert wait_until(&bar_open?/0), "setup: Ctrl+H never opened the bar"
        Process.sleep(500)
        Probes.click_element("icon_menu_view")
        Process.sleep(400)
        RealKeys.key(:key_esc)
        Process.sleep(400)
        assert bar_open?(), "setup: the Esc that closed the menu also closed the bar"
        {:ok, context}
      end

      when_ "Aa is clicked and z q typed", context do
        {:ok, Map.put(context, :caret, click_aa_then_type_zq())}
      end

      then_ "the document and its caret are untouched, the query got zq", context do
        assert_keys_went_to_the_query(context.caret)
        AppReset.reset!()
        {:ok, context}
      end
    end
  end
end
