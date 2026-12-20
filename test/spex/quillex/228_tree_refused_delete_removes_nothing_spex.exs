defmodule Quillex.TreeRefusedDeleteRemovesNothingSpex do
  @moduledoc """
  QA B-303: deleting a folder the OS will not remove (its parent is
  read-only) emptied it first, then said "Delete failed: could not delete
  sub: permission denied": told it failed, the user had lost the files in
  it. A refused delete now removes nothing. By mouse: the row clicked open,
  the right-click menu's Delete, the prompt's Delete button.

  QA B-305: a delete refused by a folder INSIDE the selected one named the
  blocker by its bare name ("could not delete ro"), a folder the user never
  selected; it is named from the selected folder down ("box/ro").
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  # Sorts first among the project's files, so its row is on screen.
  @name "0b303#{rem(System.os_time(:microsecond), 1_000_000_000)}"

  defp locked, do: Path.join(File.cwd!(), @name)
  defp sub, do: Path.join(locked(), "sub")
  defp deep, do: Path.join(sub(), "deep.txt")

  @box "0b305#{rem(System.os_time(:microsecond), 1_000_000_000)}"

  defp box, do: Path.join(File.cwd!(), @box)
  defp box_ro, do: Path.join(box(), "ro")
  defp box_file, do: Path.join(box_ro(), "x.txt")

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
    File.mkdir_p!(sub())
    File.write!(deep(), "keep me\n")
    File.chmod!(locked(), 0o555)
    File.mkdir_p!(box_ro())
    File.write!(box_file(), "keep me too\n")
    File.chmod!(box_ro(), 0o555)

    on_exit(fn ->
      File.chmod(locked(), 0o755)
      File.rm_rf(locked())
      File.chmod(box_ro(), 0o755)
      File.rm_rf(box())
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "A folder delete the OS refuses removes nothing",
    description: "deleting a folder inside a read-only folder: refused, and its files are kept",
    tags: [:file_tree, :delete, :errors, :mouse, :regression] do
    scenario "the folder's parent is read-only" do
      given_ "the tree open on the read-only folder, its child folder shown, by mouse", context do
        Probes.click_element("icon_menu_view")
        Process.sleep(300)
        Probes.click_element("icon_menu_view_file_nav")
        Process.sleep(800)
        RealKeys.key(:key_esc)
        Process.sleep(300)

        assert wait_until(fn -> shown?(locked()) end), "setup: the tree never showed the folder"
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{locked()}")
        Probes.click(x, y)

        assert wait_until(fn -> "sub" in ScriptInspector.extract_rendered_text() end),
               "setup: clicking the folder did not show its child"

        {:ok, context}
      end

      when_ "the child folder is deleted from its right-click menu", context do
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{sub()}")
        RealKeys.right_click(x, y)
        Process.sleep(500)
        assert Query.text_visible?("Delete"), "the row's menu did not open"
        # The menu opens at the pointer; Delete is its second row.
        Probes.click(x + 30, y + 45)
        Process.sleep(400)
        assert Query.text_visible?(~s(This permanently deletes "sub/".)), "no Delete prompt"
        Probes.click_element("nav_delete_prompt_btn_discard")
        {:ok, context}
      end

      then_ "the delete is refused and the folder's file is still there", context do
        assert wait_until(fn ->
                 Query.text_visible?("Delete failed: could not delete sub: permission denied")
               end),
               "status: #{inspect(Query.rendered_text())}"

        assert File.read!(deep()) == "keep me\n"
        {:ok, context}
      end
    end

    scenario "a read-only folder inside the selected one is named from it down" do
      given_ "the tree still open, the writable folder shown", context do
        assert wait_until(fn -> shown?(box()) end), "setup: the tree does not show #{@box}"
        {:ok, context}
      end

      when_ "the writable folder is deleted from its right-click menu", context do
        {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{box()}")
        RealKeys.right_click(x, y)
        Process.sleep(500)
        assert Query.text_visible?("Delete"), "the row's menu did not open"
        Probes.click(x + 30, y + 45)
        Process.sleep(400)

        assert Query.text_visible?(~s(This permanently deletes "#{@box}/".)),
               "no Delete prompt for #{@box}/"

        Probes.click_element("nav_delete_prompt_btn_discard")
        {:ok, context}
      end

      then_ "the refusal names the read-only folder by its place, and nothing is gone", context do
        assert wait_until(fn ->
                 Query.text_visible?(
                   "Delete failed: could not delete #{@box}/ro: permission denied"
                 )
               end),
               "status: #{inspect(Query.rendered_text())}"

        assert File.read!(box_file()) == "keep me too\n"
        {:ok, context}
      end
    end
  end
end
