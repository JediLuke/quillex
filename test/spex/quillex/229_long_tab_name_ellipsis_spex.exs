defmodule Quillex.LongTabNameEllipsisSpex do
  @moduledoc """
  QA B-306: a tab whose file name is too long for it was cut with an ASCII
  "..." (three cells of the name lost), while the tree, the project pane's
  result rows and the menus cut with one "…". By mouse: the file opened from
  the tree, the tree closed from the View menu.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  # Sorts first among the project's files, so its row is on screen.
  @prefix "0b306#{rem(System.os_time(:microsecond), 1_000_000_000)}"
  @name @prefix <> "_" <> String.duplicate("n", 60) <> ".txt"

  defp file, do: Path.join(File.cwd!(), @name)

  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  defp active_path do
    {:ok, buf} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    buf.ref.path
  end

  defp drawn_with_name,
    do: Enum.filter(ScriptInspector.extract_rendered_text(), &String.starts_with?(&1, @prefix))

  defp toggle_tree do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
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
    AppReset.reset_project_root!()
    File.write!(file(), "long name\n")

    on_exit(fn ->
      File.rm(file())
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "A long tab name is cut with one ellipsis",
    description: "a file name too long for its tab ends in …, like the tree and the menus",
    tags: [:tabs, :rendering, :mouse, :regression] do
    scenario "a long-named file opened from the tree" do
      given_ "the tree open on the long-named file, by mouse", context do
        toggle_tree()
        assert wait_until(fn -> shown?(file()) end), "setup: the tree never showed #{@name}"
        {:ok, context}
      end

      when_ "its row is clicked, then the tree is closed", context do
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{file()}")
        Probes.click(x, y)

        assert wait_until(fn -> active_path() == file() end),
               "clicking the row did not open #{@name}"

        # Closed, so the only drawn text holding the name is the tab's.
        toggle_tree()
        {:ok, context}
      end

      then_ "the tab draws the start of the name and one …", context do
        assert wait_until(fn -> length(drawn_with_name()) == 1 end),
               "drawn: #{inspect(drawn_with_name())}"

        [label] = drawn_with_name()
        assert String.ends_with?(label, "…"), "tab label: #{inspect(label)}"
        refute String.ends_with?(label, "..."), "tab label: #{inspect(label)}"
        assert String.starts_with?(@name, String.trim_trailing(label, "…"))
        {:ok, context}
      end
    end
  end
end
