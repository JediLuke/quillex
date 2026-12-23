defmodule Quillex.TreeMoveThroughALinkSaysWhySpex do
  @moduledoc """
  A tree move the disk refuses says why in words.

  Dragging a folder onto a symlink that points back at that folder asks the
  OS to move the folder into itself; it refuses (EINVAL) and nothing moves.
  The status then showed a raw Erlang tuple (QA B-235):
  `Move failed: {:move_failed, "…/b235_dir", "…/b235_a_link/b235_dir", :einval}`.

  Real pointer drag. Asserted on the status text drawn and on the disk.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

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

  defp dir, do: Path.join(File.cwd!(), "b235_dir")
  defp link, do: Path.join(File.cwd!(), "b235_a_link")

  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  defp move_status do
    Enum.find(ScriptInspector.extract_rendered_text(), &String.starts_with?(&1, "Move failed"))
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
      File.rm(link())
      File.rm_rf(dir())
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "A tree move refused by the disk says why",
    description: "drag a folder onto a symlink to itself: a sentence, not an Erlang tuple",
    tags: [:file_tree, :hostile, :mouse, :regression] do
    scenario "drag b235_dir onto b235_a_link (-> b235_dir), the row above it" do
      given_ "a folder and a symlink to it, both shown in the tree", context do
        File.mkdir_p!(dir())
        File.write!(Path.join(dir(), "kept.txt"), "kept\n")
        File.ln_s!("b235_dir", link())
        toggle_file_nav()

        assert wait_until(fn -> shown?(dir()) and shown?(link()) end),
               "setup: the tree never showed both rows"

        {:ok, context}
      end

      when_ "the folder's row is dragged onto the link's row", context do
        {:ok, {x1, y1}} = SemanticProbe.screen_centre("item_text_#{dir()}")
        {:ok, {x2, y2}} = SemanticProbe.screen_centre("item_text_#{link()}")
        RealKeys.drag(x1, y1, x2, y2)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "nothing moved, and the status says why in words", context do
        assert wait_until(fn -> move_status() != nil end),
               "no \"Move failed\" status was drawn (#{inspect(Enum.take(ScriptInspector.extract_rendered_text(), -6))})"

        assert File.read!(Path.join(dir(), "kept.txt")) == "kept\n"

        refute move_status() =~ "{:",
               "the status shows a raw Erlang term: #{inspect(move_status())}"

        assert move_status() == "Move failed: b235_dir cannot be moved into itself"
        {:ok, context}
      end
    end
  end
end
