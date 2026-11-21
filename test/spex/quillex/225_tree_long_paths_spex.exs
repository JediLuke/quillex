defmodule Quillex.TreeLongPathsSpex do
  @moduledoc """
  QA B-293: the file tree named its rows with atoms built from the full path
  (`:"row_/abs/path"`), and an atom stops at 255 characters. A project holding
  one file whose path passed that (a long generated name, a deep
  `node_modules`) crashed the tree the moment it was shown, in a loop, until
  the editor's window was gone; a folder whose children's paths were that
  long crashed it when clicked open.

  The oracle is what the tree draws and what a click on the row opens.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    token = System.os_time(:microsecond)
    # A legal name (under 255 bytes) whose full path is over 255 characters.
    long_name = "000_b293_#{token}_" <> String.duplicate("n", 210) <> ".txt"
    long_file = Path.join(File.cwd!(), long_name)
    File.write!(long_file, "long name\n")

    dir = Path.join(File.cwd!(), "000_b293_dir_#{token}")
    File.mkdir_p!(dir)
    deep_file = Path.join(dir, String.duplicate("d", 230) <> ".txt")
    File.write!(deep_file, "deep\n")

    on_exit(fn ->
      File.rm!(long_file)
      File.rm_rf!(dir)
      AppReset.reset!()
    end)

    {:ok, long_file: long_file, dir: dir, deep_file: deep_file}
  end

  defp shown?(path), do: Path.basename(path) in ScriptInspector.extract_rendered_text()

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  spex "The file tree shows and opens files whose paths are over 255 characters",
    tags: [:file_tree, :mouse] do
    scenario "a long file name at the root, and a folder of long names clicked open" do
      given_ "a project holding a file whose path is over 255 characters", context do
        assert String.length(context.long_file) > 255
        assert String.length(context.deep_file) > 255
        {:ok, context}
      end

      when_ "the tree is shown", context do
        toggle_file_nav()
        {:ok, context}
      end

      then_ "it draws the long name beside the rest of the project", context do
        assert wait_until(fn -> shown?(context.long_file) end),
               "the tree never drew the long-named file (did it crash?)"

        assert shown?(context.dir)
        {:ok, context}
      end

      when_ "the long-named file's row is clicked", context do
        Probes.click_element("item_text_#{context.long_file}")
        {:ok, context}
      end

      then_ "it opens in the editor", context do
        assert wait_until(fn -> Quillex.Buffer.active().path == context.long_file end),
               "the click did not open the long-named file"

        {:ok, context}
      end

      when_ "a folder whose file's path is over 255 characters is clicked open", context do
        Probes.click_element("item_text_#{context.dir}")
        {:ok, context}
      end

      then_ "the tree draws the file inside it", context do
        assert wait_until(fn -> shown?(context.deep_file) end),
               "the tree never drew the folder's long-named file (did it crash?)"

        assert shown?(context.long_file)
        {:ok, context}
      end
    end
  end
end
