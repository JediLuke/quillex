defmodule Quillex.ControlCharsInNamesDrawnOnOneLineSpex do
  @moduledoc """
  QA B-338: a newline in a file name was drawn as a line break, so the tree
  row showed `line` with `break.txt` cut off under the next row, and the tab
  drew two lines; a tab in a name was a missing-glyph box. Each is now drawn
  as its Unicode Control Picture (`␊`, `␉`) on one line; the file itself is
  untouched. By mouse: the tree from the View menu, the file opened by a
  click on its row.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  # Sorts first among the project's files, so both rows are on screen.
  @prefix "0b338#{rem(System.os_time(:microsecond), 1_000_000_000)}"
  @newline @prefix <> "a\nbreak.txt"
  @tab @prefix <> "b\tname.txt"

  defp path(name), do: Path.join(File.cwd!(), name)

  defp shown?(name), do: :"item_text_#{path(name)}" in SemanticProbe.ids(~r/item_text_/).index

  defp active_path do
    {:ok, buf} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    buf.ref.path
  end

  defp drawn_with_prefix,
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
    for name <- [@newline, @tab], do: File.write!(path(name), "odd name\n")

    on_exit(fn ->
      for name <- [@newline, @tab], do: File.rm(path(name))
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "A newline or tab in a file name is drawn on one line",
    tags: [:file_tree, :tabs, :unicode_names, :mouse, :regression] do
    scenario "`a⏎break.txt` and `b⇥name.txt` in the tree, then in a tab" do
      given_ "the tree open on both files, by mouse", context do
        toggle_tree()

        assert wait_until(fn -> shown?(@newline) and shown?(@tab) end),
               "setup: the tree never showed both names"

        {:ok, context}
      end

      then_ "each row draws its name on one line, the control character as a picture",
            context do
        assert wait_until(fn -> length(drawn_with_prefix()) == 2 end),
               "setup: drawn: #{inspect(drawn_with_prefix())}"

        drawn = drawn_with_prefix()

        refute Enum.any?(drawn, &String.contains?(&1, ["\n", "\t"])),
               "a tree row draws the raw control character: #{inspect(drawn)}"

        assert Enum.any?(drawn, &String.starts_with?(&1, @prefix <> "a␊break")),
               "the newline is not drawn as ␊: #{inspect(drawn)}"

        assert Enum.any?(drawn, &String.starts_with?(&1, @prefix <> "b␉name")),
               "the tab is not drawn as ␉: #{inspect(drawn)}"

        {:ok, context}
      end

      when_ "the newline file's row is clicked, then the tree is closed", context do
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{path(@newline)}")
        Probes.click(x, y)

        assert wait_until(fn -> active_path() == path(@newline) end),
               "clicking the row did not open the file"

        # Closed, so the only drawn text holding the name is the tab's.
        toggle_tree()
        {:ok, context}
      end

      then_ "the tab draws the name on one line too", context do
        assert wait_until(fn -> length(drawn_with_prefix()) == 1 end),
               "drawn: #{inspect(drawn_with_prefix())}"

        [label] = drawn_with_prefix()
        refute String.contains?(label, "\n"), "the tab draws a line break: #{inspect(label)}"
        assert String.starts_with?(label, @prefix <> "a␊"), "tab label: #{inspect(label)}"
        {:ok, context}
      end
    end
  end
end
