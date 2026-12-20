defmodule Quillex.TreeRenameUnchangedKeepsSpacesSpex do
  @moduledoc """
  QA B-336: the tree's rename box opened on a name with a leading or a
  trailing space, and Enter pressed with nothing changed, renamed the file on
  disk (` notes.txt` became `notes.txt`): the box trimmed what it held, then
  compared the trimmed text with the untrimmed name. Enter on an unchanged
  name is now a no-op, like Esc. By mouse: the tree's right-click menu and
  its Rename row; Enter pressed for real.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

  @token rem(System.os_time(:microsecond), 1_000_000_000)
  # A leading space sorts before every other name in the project, and the
  # "0" keeps the trailing-space one near the top, so both rows are on screen.
  @leading " 0b336lead#{@token}.txt"
  @trailing "0b336trail#{@token}.txt "

  defp path(name), do: Path.join(File.cwd!(), name)

  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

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

  defp open_rename_box(name) do
    assert wait_until(fn -> shown?(path(name)) end),
           "setup: the tree never showed #{inspect(name)}"

    {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{path(name)}")
    RealKeys.right_click(x, y)
    Process.sleep(500)
    assert Query.text_visible?("Rename"), "the row's menu did not open"
    # The menu opens at the pointer; Rename is its first row.
    Probes.click(x + 30, y + 15)
    Process.sleep(400)
  end

  defp assert_kept(name) do
    trimmed = String.trim(name)
    Process.sleep(800)
    refute Query.text_visible?("Renamed to #{trimmed}"), "Enter renamed #{inspect(name)}"
    assert File.read!(path(name)) == "keep me\n", "#{inspect(name)} is gone from the disk"
    refute File.exists?(path(trimmed)), "#{inspect(name)} was renamed to #{inspect(trimmed)}"
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    for name <- [@leading, @trailing], do: File.write!(path(name), "keep me\n")

    on_exit(fn ->
      for name <- [@leading, @trailing, String.trim(@leading), String.trim(@trailing)],
          do: File.rm(path(name))

      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "Enter on an unchanged name renames nothing",
    description:
      "a name with a leading or trailing space survives its rename box opened and closed by Enter",
    tags: [:file_tree, :rename, :unicode_names, :mouse, :regression] do
    scenario "a leading space, then a trailing one" do
      given_ "the tree open, by mouse", context do
        Probes.click_element("icon_menu_view")
        Process.sleep(300)
        Probes.click_element("icon_menu_view_file_nav")
        Process.sleep(800)
        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end

      when_ "the leading-space file's rename box is opened and Enter pressed at once", context do
        open_rename_box(@leading)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file keeps its leading space", context do
        assert_kept(@leading)
        {:ok, context}
      end

      when_ "the trailing-space file's rename box is opened and Enter pressed at once", context do
        open_rename_box(@trailing)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file keeps its trailing space", context do
        assert_kept(@trailing)
        {:ok, context}
      end
    end
  end
end
