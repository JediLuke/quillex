defmodule Quillex.TreeRenameLongNameSpex do
  @moduledoc """
  A name longer than the file tree's rename box scrolls inside it, so the
  caret, and what is typed there, stay in sight (QA B-202).

  The box drew the whole name from its left edge and nothing moved it: with
  the caret at the end of a long name, typing went on off the pane, unseen.
  A click lands on the letter drawn under it, so a click near the box's
  right edge, with the end of the name showing there, puts the caret near
  the end.
  """
  use SexySpex
  @moduletag timeout: 120_000

  @long "a_really_long_file_name_that_goes_on_and_on_past_the_tree_edge.txt"

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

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
    dir = Path.join(File.cwd!(), "b202")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, @long), "long")

    on_exit(fn ->
      File.rm_rf!(dir)
      AppReset.reset!()
    end)

    {:ok, dir: dir}
  end

  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  # By mouse, as a user does it: right-click the row, then Rename.
  defp open_rename(path) do
    {:ok, {x, y}} = SemanticProbe.screen_centre("item_text_#{path}")
    ScenicMcp.Tools.handle_mouse_click(%{"x" => x, "y" => y, "button" => "right"})
    Process.sleep(400)
    {:ok, {rx, ry}} = SemanticProbe.screen_centre({:context_action, :rename})
    Probes.click(rx, ry)
    Process.sleep(400)
  end

  # The row's label area: its left edge is where the rename box begins (the
  # name itself is drawn 5 px further in), and it runs to the row's end.
  defp label_left(path) do
    {:ok, {cx, cy}} = SemanticProbe.screen_centre("item_text_#{path}")
    %{entry: %{screen_bounds: %{width: w}}} = SemanticProbe.dump("item_text_#{path}")
    {cx - w / 2, cy}
  end

  spex "a long name scrolls inside the tree's rename box",
    tags: [:file_tree, :mouse, :one_line_field, :qa] do
    scenario "with the caret at the end, a click near the box's right edge lands near the end" do
      given_ "the tree open on b202/, the rename box open on the long name (caret at the end)",
             context do
        toggle_file_nav()
        assert wait_until(fn -> shown?(context.dir) end), "setup: the tree never showed b202/"
        Probes.click_element("item_text_#{context.dir}")
        file = Path.join(context.dir, @long)
        assert wait_until(fn -> shown?(file) end), "setup: the click did not open b202/"
        Process.sleep(300)
        open_rename(file)
        {:ok, Map.put(context, :file, file)}
      end

      when_ "we click 150 px into the box, type Q and press Enter", context do
        {left, y} = label_left(context.file)
        Probes.click(round(left + 150), round(y))
        Process.sleep(300)
        RealKeys.letter("q", [:shift])
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the Q is in the name's second half, where the end of the name was drawn", context do
        assert wait_until(fn -> not File.exists?(context.file) end),
               "not renamed: the folder holds #{inspect(File.ls!(context.dir))}"

        [renamed] = File.ls!(context.dir)
        {at, 1} = :binary.match(renamed, "Q")

        assert at > div(String.length(@long), 2),
               "the click put the Q at #{at} of #{String.length(@long)} (#{renamed}): " <>
                 "the box drew the name's start, not the caret's end"

        {:ok, context}
      end
    end
  end
end
