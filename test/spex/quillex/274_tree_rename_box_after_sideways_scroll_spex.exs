defmodule Quillex.TreeRenameBoxAfterSidewaysScrollSpex do
  @moduledoc """
  QA B-378: renaming a file tree row with the tree scrolled sideways (a long
  name further down) drew the rename box at the row's label in the tree's
  CONTENT, which was scrolled off the pane's left edge: no box anywhere, the
  new name typed blind. The label is now brought into view when the rename
  starts, and the box reaches the pane's right edge as it is shown.

  By mouse: View ▸ File Navigator, a sideways wheel, right-click ▸ Rename.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticHelpers, SemanticProbe}

  @token System.os_time(:microsecond)
  # Both sort before the rest of the project, so both rows are on screen.
  @short "000_b378_#{@token}_a.txt"
  @long "000_b378_#{@token}_" <> String.duplicate("w", 120) <> ".txt"

  defp path(name), do: Path.join(File.cwd!(), name)

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp label_left(name) do
    {:ok, {cx, _}} = SemanticProbe.screen_centre("item_text_#{path(name)}")
    %{entry: %{screen_bounds: %{width: w}}} = SemanticProbe.dump("item_text_#{path(name)}")
    cx - w / 2
  end

  defp centre(name) do
    case SemanticProbe.screen_centre("item_text_#{path(name)}") do
      {:ok, {x, y}} -> {x, y}
      _ -> nil
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    for name <- [@short, @long], do: File.write!(path(name), "#{name}\n")

    on_exit(fn ->
      for name <- [@short, @long], do: File.rm(path(name))
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "The tree's rename box is in view after a sideways scroll",
    tags: [:file_tree, :mouse, :regression] do
    scenario "right-click ▸ Rename on a row of a tree scrolled all the way right" do
      given_ "the tree is opened by mouse and scrolled sideways past a short name", context do
        Probes.click_element("icon_menu_view")
        Process.sleep(300)
        Probes.click_element("icon_menu_view_file_nav")
        Process.sleep(800)
        RealKeys.key(:key_esc)

        assert wait_until(fn -> centre(@short) != nil and centre(@long) != nil end),
               "setup: the tree never drew both rows"

        {x0, y} = centre(@short)
        Probes.send_scroll(-10_000, 0, x0, y)

        assert wait_until(fn -> label_left(@short) < 0 end),
               "setup: the sideways wheel did not scroll the short name off the pane"

        {:ok, context}
      end

      when_ "the short row is right-clicked near the pane's right edge, then Rename", context do
        %{x: pane_right} = SemanticHelpers.get_buffer_frame()
        {_, y} = centre(@short)
        RealKeys.right_click(trunc(pane_right - 30), trunc(y))
        Process.sleep(400)
        {:ok, {rx, ry}} = SemanticProbe.screen_centre({:context_action, :rename})
        Probes.click(rx, ry)
        Process.sleep(400)
        {:ok, Map.put(context, :pane_right, pane_right)}
      end

      then_ "the name's label, where the box is drawn, is back in the pane", context do
        assert wait_until(fn ->
                 left = label_left(@short)
                 left >= 0 and left < context.pane_right / 2
               end),
               "the rename box starts at x #{label_left(@short)}, outside the pane (0..#{context.pane_right})"

        {:ok, context}
      end

      when_ "Z is typed and Enter pressed", context do
        RealKeys.letter("z", [:shift])
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the file is renamed with the Z at the end of its name", context do
        renamed = String.replace_suffix(@short, ".txt", ".txtZ")

        assert wait_until(fn -> File.exists?(path(renamed)) end),
               "not renamed to #{renamed}"

        File.rm(path(renamed))
        {:ok, context}
      end
    end
  end
end
