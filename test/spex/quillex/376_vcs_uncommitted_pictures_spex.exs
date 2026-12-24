defmodule Quillex.VcsUncommittedPicturesSpex do
  @moduledoc """
  Pictures of what is not committed, to be looked at, in the default theme and High
  Contrast: before and after something is staged, a file with sections of both
  kinds, every file, branches, the menu, and the narrowest sidebar there is. What
  can be asserted is that all of it fits, and that nobody needs the colours.
  """
  use SexySpex
  @moduletag timeout: 180_000

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, VcsStore, ViewStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  @themes [:alchemical_dark, :high_contrast]
  @file_shown "lib/gui/pane_store.ex"

  setup_all do
    scratch = start!()
    code = File.read!("lib/gui/radix_cache/pane_store.ex")

    ScratchRepo.commit_files(
      scratch,
      %{
        @file_shown => code,
        "lib/gui/pane.ex" => "defmodule Pane do\nend\n",
        "test/calc_test.exs" => "one\ntwo\n",
        "test/helper.exs" => "x\n",
        "mix.exs" => "defmodule Scratch do\nend\n"
      },
      "Keep each pane's document in a store"
    )

    [first, second | rest] = String.split(code, "\n")
    {top, below} = Enum.split(rest, 12)
    changed = [first, second, "  # One more line"] ++ top ++ ["  # And one here"] ++ tl(below)
    changed = List.replace_at(changed, 30, Enum.at(changed, 30) <> " # as it was")
    ScratchRepo.write(scratch, @file_shown, Enum.join(changed, "\n"))
    ScratchRepo.write(scratch, "lib/calc.ex", "changed\n")
    ScratchRepo.write(scratch, "README.md", "# Changed\n")
    ScratchRepo.write(scratch, "fresh.txt", "new\nand more\n")
    ScratchRepo.delete(scratch, "test/calc_test.exs")
    enter!()
    Quillex.VCS.Trust.trust(scratch_root!())
    {:ok, scratch: scratch}
  end

  # As in spex 317: nothing says when the window has shown the last frame.
  defp picture(name) do
    for theme <- @themes do
      ViewStore.set_theme(theme)
      assert wait_until(fn -> root_state().theme == theme end)
      settle()
      Process.sleep(800)
      take("376_#{name}_#{theme}")
    end
  end

  # On a virtual display the editor's own pictures are black: with VCS_PICTURES set to
  # a folder they are of the display, as `xwd` has it.
  defp take(name) do
    case System.fetch_env("VCS_PICTURES") do
      :error ->
        Probes.take_screenshot(name)

      {:ok, folder} ->
        {_, 0} =
          System.cmd("xwd", ["-root", "-silent", "-out", Path.join(folder, name <> ".xwd")])
    end
  end

  defp stage(path, count) do
    click_action(:stage, path, :unstaged)
    assert wait_until(fn -> length(listed(:staged)) == count end)
    settle()
  end

  defp width(px) do
    ViewStore.set_file_nav_width(px)
    assert wait_until(fn -> root_state().file_nav_width == px end)
    settle()
  end

  spex "What is not committed looks like" do
    scenario "staging" do
      then_ "nothing, some files, and some sections of one", context do
        show!(@file_shown)
        picture("nothing_staged")
        stage("README.md", 1)
        stage("fresh.txt", 2)
        picture("some_staged")

        {_left, line} = Enum.at(DiffStore.get_state().change_starts, 1)
        click_section(:stage, line)
        assert wait_until(fn -> :staged in DiffStore.get_state().areas end)
        settle()
        assert "✓" in Map.values(working().decorations.marks)
        picture("sections")
        {:ok, context}
      end
    end

    scenario "the rest" do
      then_ "every file, the menu, and the narrowest sidebar", context do
        click_name("row_pane_header_show_unmodified")
        settle()
        picture("every_file")
        open_menu()
        picture("menu")
        Probes.send_keys("escape", [])
        settle()
        width(160)
        picture("narrow_every_file")
        click_name("row_pane_header_show_unmodified")
        settle()
        picture("narrow")
        width(360)
        {:ok, context}
      end

      then_ "branches, wide and narrow", context do
        VcsStore.show(:branches)
        VcsStore.set_base("main")
        VcsStore.set_target("work")
        settle()
        assert wait_until(fn -> VcsStore.get_state().load == :idle end)
        show!("lib/calc.ex")
        picture("branches")
        width(160)
        picture("narrow_branches")
        leave!()
        {:ok, context}
      end
    end
  end
end
