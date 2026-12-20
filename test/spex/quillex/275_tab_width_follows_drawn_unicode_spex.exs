defmodule Quillex.TabWidthFollowsDrawnUnicodeSpex do
  @moduledoc """
  QA B-379: a tab was sized by counting its name's graphemes, but the driver
  draws one box per codepoint with width: a ZWJ family is one grapheme and
  three boxes. The tab came out two cells short and the name ran into its ×.
  Two names that draw the same number of cells now get the same tab.

  By mouse: View ▸ File Navigator, each file opened by a click on its row.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

  # Short: a tab is capped at 200 px (19 cells), and two capped tabs are equal
  # whatever their names.
  @token rem(System.os_time(:microsecond), 10_000)
  # Both sort first among the project's files, so both rows are on screen.
  # 👨‍👩‍👧 draws three boxes, the same cells as FAM.
  @emoji "0b379#{@token}_👨‍👩‍👧.txt"
  @plain "0b379#{@token}_FAM.txt"

  defp path(name), do: Path.join(File.cwd!(), name)

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp row_centre(name) do
    case SemanticProbe.screen_centre("item_text_#{path(name)}") do
      {:ok, {x, y}} -> {x, y}
      _ -> nil
    end
  end

  defp tab_width(name) do
    [%{uuid: uuid}] = Enum.filter(Quillex.Buffer.list(), &(&1.path == path(name)))
    %{entry: %{screen_bounds: %{width: w}}} = SemanticProbe.dump("tab_bar_#{uuid}")
    w
  end

  defp active_path, do: Quillex.Buffer.active_buf().path

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    for name <- [@emoji, @plain], do: File.write!(path(name), "#{name}\n")

    on_exit(fn ->
      for name <- [@emoji, @plain], do: File.rm(path(name))
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "A tab is as wide as its name is drawn",
    tags: [:tabs, :unicode, :rendering, :mouse, :regression] do
    scenario "a name with a ZWJ emoji beside one drawing the same cells" do
      given_ "the tree is opened by mouse", context do
        Probes.click_element("icon_menu_view")
        Process.sleep(300)
        Probes.click_element("icon_menu_view_file_nav")
        Process.sleep(800)
        RealKeys.key(:key_esc)

        assert wait_until(fn -> row_centre(@emoji) != nil and row_centre(@plain) != nil end),
               "setup: the tree never drew both rows"

        {:ok, context}
      end

      when_ "each file is opened by a click on its row", context do
        for name <- [@emoji, @plain] do
          {x, y} = row_centre(name)
          Probes.click(trunc(x), trunc(y))

          assert wait_until(fn -> active_path() == path(name) end),
                 "clicking #{name} did not open it"
        end

        {:ok, context}
      end

      then_ "both tabs are the same width", context do
        assert wait_until(fn -> tab_width(@emoji) == tab_width(@plain) end),
               "the 👨‍👩‍👧 tab is #{tab_width(@emoji)} px, the FAM tab #{tab_width(@plain)} px"

        {:ok, context}
      end
    end
  end
end
