defmodule Quillex.TreeHeldArrowsSpex do
  @moduledoc """
  Held arrow keys repeat in the file tree (QA B-200).

  The tree's ↑ / ↓ / ← / → / Home / End / PgUp / PgDn clauses took only the
  first press (`key_state` 1), so a key repeat (`key_state` 2, as GLFW sends
  it while a key is held) did nothing: holding ↓ moved one row.
  """
  use SexySpex
  @moduletag timeout: 120_000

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
    dir = Path.join(File.cwd!(), "b200")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    for i <- 1..9,
        do: File.write!(Path.join(dir, "f#{String.pad_leading("#{i}", 2, "0")}.txt"), "#{i}")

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

  defp open_paths(dir),
    do: for(%{path: p} <- Quillex.Buffer.list(), is_binary(p), Path.dirname(p) == dir, do: p)

  defp open_paths(dir),
    do: for(%{path: p} <- Quillex.Buffer.list(), is_binary(p), Path.dirname(p) == dir, do: p)

  spex "held arrow keys repeat in the file tree",
    tags: [:file_tree, :keyboard, :mouse, :key_repeat, :qa] do
    scenario "Click b200/ open, hold ↓ (press + 5 repeats), Enter opens f06.txt" do
      given_ "the tree open, b200/ clicked open and selected", context do
        toggle_file_nav()
        assert wait_until(fn -> shown?(context.dir) end), "setup: the tree never showed b200/"
        Probes.click_element("item_text_#{context.dir}")

        assert wait_until(fn -> shown?(Path.join(context.dir, "f09.txt")) end),
               "setup: the click did not open b200/"

        Process.sleep(300)
        {:ok, context}
      end

      when_ "we hold ↓ for a press and five repeats, then press Enter", context do
        RealKeys.hold(:key_down, 5)
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "f06.txt opens: the selection moved six rows", context do
        assert wait_until(fn -> open_paths(context.dir) != [] end),
               "Enter opened nothing from b200/"

        assert open_paths(context.dir) == [Path.join(context.dir, "f06.txt")],
               "Enter opened #{inspect(open_paths(context.dir))}, not f06.txt"

        {:ok, context}
      end
    end
  end
end
