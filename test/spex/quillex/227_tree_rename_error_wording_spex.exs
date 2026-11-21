defmodule Quillex.TreeRenameErrorWordingSpex do
  @moduledoc """
  QA B-295: a tree rename the OS refused put a raw Elixir tuple in the status
  bar, both full paths included: "Rename failed: {:rename_failed,
  \"/…/notes.txt\", \"/…/notes.txtnnnn…\", :enametoolong}". It now says it in
  words, as the move errors do (B-235). By mouse: the tree's right-click menu
  and its Rename row; the name typed for real.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

  # Sorts first among the project's files, so its row is on screen.
  @name "0b295#{rem(System.os_time(:microsecond), 1_000_000_000)}.txt"

  defp file_path, do: Path.join(File.cwd!(), @name)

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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    File.write!(file_path(), "keep me\n")

    on_exit(fn ->
      File.rm(file_path())
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "A rename the OS refuses is reported in words",
    description:
      "renaming a file to a name over 255 bytes: the status names the file and the reason",
    tags: [:file_tree, :rename, :errors, :mouse, :regression] do
    scenario "a name too long for the file system" do
      given_ "the tree open with the file's rename box up, by mouse", context do
        Probes.click_element("icon_menu_view")
        Process.sleep(300)
        Probes.click_element("icon_menu_view_file_nav")
        Process.sleep(800)
        RealKeys.key(:key_esc)
        Process.sleep(300)

        assert wait_until(fn -> shown?(file_path()) end), "setup: the tree never showed the file"
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{file_path()}")
        RealKeys.right_click(x, y)
        Process.sleep(500)
        assert Query.text_visible?("Rename"), "the row's menu did not open"
        # The menu opens at the pointer; Rename is its first row.
        Probes.click(x + 30, y + 15)
        Process.sleep(400)
        {:ok, context}
      end

      when_ "a 260-character name is typed and Enter pressed", context do
        Probes.send_text(String.duplicate("n", 260))
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the status says which file and why, and the file is untouched", context do
        assert wait_until(fn ->
                 Query.text_visible?("Rename failed: could not rename #{@name}")
               end),
               "status: #{inspect(Query.rendered_text())}"

        refute Query.text_visible?("{:rename_failed"), "the raw tuple is still shown"
        assert File.read!(file_path()) == "keep me\n"
        {:ok, context}
      end
    end
  end
end
