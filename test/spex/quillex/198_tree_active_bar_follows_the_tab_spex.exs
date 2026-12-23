defmodule Quillex.TreeActiveBarFollowsTheTabSpex do
  @moduledoc """
  The tree's "active file" accent bar moves with the active buffer.

  The tree marks the active buffer's file with a band and a bar on its left
  edge. Opening another file from the tree, or clicking another tab, moved the
  band but left the bar on the file that was active before (QA B-237): a
  change of active file only recoloured the rows, and the bar is drawn by the
  full render alone.

  Real double-clicks on tree rows and real clicks on tabs. Asserted on the
  backgrounds the screen draws behind each row's name: a row that is neither
  active, selected nor hovered must look like an untouched one.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticHelpers, SemanticProbe}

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

  defp row(name), do: Path.join(File.cwd!(), name)

  defp shown?(name), do: :"item_text_#{row(name)}" in SemanticProbe.ids(~r/item_text_/).index

  # What the screen draws behind each text with this name: the tree row's and,
  # for an open file, its tab's (in no fixed order).
  defp bands(name) do
    for {text, fill} <- ScriptInspector.extract_text_backdrops(), text == name, do: fill
  end

  defp band(name), do: hd(bands(name))

  # Plain = drawn like LICENSE, a row this spex never touches (and never opens).
  defp plain?(name), do: band("LICENSE") in bands(name)

  defp active_name, do: SemanticHelpers.get_selected_tab_label()

  defp double_click_row(name) do
    {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{row(name)}")
    Probes.click(x, y)
    Probes.click(x, y)
    Process.sleep(300)
  end

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      Probes.send_mouse_move(1000, 600)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "The tree's active bar follows the active buffer",
    description:
      "open mix.exs then README.md from the tree, then switch tabs: mix.exs ends up plain",
    tags: [:file_tree, :tabs, :mouse, :regression] do
    scenario "open two files from the tree by double-click" do
      given_ "the file tree open, showing mix.exs, README.md and LICENSE", context do
        toggle_file_nav()

        assert wait_until(fn ->
                 shown?("mix.exs") and shown?("README.md") and shown?("LICENSE")
               end),
               "setup: the tree never showed mix.exs, README.md and LICENSE"

        {:ok, context}
      end

      when_ "mix.exs is double-clicked, then README.md", context do
        double_click_row("mix.exs")
        assert wait_until(fn -> active_name() == "mix.exs" end), "setup: mix.exs never opened"
        double_click_row("README.md")
        assert wait_until(fn -> active_name() == "README.md" end), "setup: README.md never opened"
        Probes.send_mouse_move(1000, 600)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the mix.exs row no longer looks active", context do
        assert wait_until(fn -> plain?("mix.exs") end),
               "mix.exs still drawn as active with README.md active " <>
                 "(mix.exs #{inspect(bands("mix.exs"))}, LICENSE #{inspect(band("LICENSE"))})"

        {:ok, context}
      end
    end

    scenario "switch to mix.exs and back by clicking the tabs" do
      given_ "mix.exs and README.md open, README.md active", context do
        assert active_name() == "README.md"
        {:ok, context}
      end

      when_ "the mix.exs tab is clicked, then the README.md tab", context do
        {:ok, _} = SemanticHelpers.click_tab_by_label("mix.exs")

        assert wait_until(fn -> active_name() == "mix.exs" end),
               "setup: the mix.exs tab never activated"

        {:ok, _} = SemanticHelpers.click_tab_by_label("README.md")

        assert wait_until(fn -> active_name() == "README.md" end),
               "setup: the README.md tab never activated"

        Process.sleep(500)
        {:ok, context}
      end

      then_ "the mix.exs row looks like any other row", context do
        assert wait_until(fn -> plain?("mix.exs") end),
               "mix.exs still drawn as active after switching back to README.md " <>
                 "(mix.exs #{inspect(bands("mix.exs"))}, LICENSE #{inspect(band("LICENSE"))})"

        {:ok, context}
      end
    end
  end
end
