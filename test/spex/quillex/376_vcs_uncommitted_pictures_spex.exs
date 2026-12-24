defmodule Quillex.VcsUncommittedPicturesSpex do
  @moduledoc """
  Pictures of what is not committed, to be looked at, in the default theme and High
  Contrast: before and after something is staged, a file with sections of both
  kinds, every file, branches, the menu, what is behind the gear, the box to commit
  from, and the narrowest sidebar there is; and the navigator and a search at the same
  width, for the list has to look like both. What can be asserted is that all of it
  fits, and that nobody needs the colours.
  """
  use SexySpex
  @moduletag timeout: 180_000

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, ProjectSearchStore, VcsStore, ViewStore}
  alias Quillex.TestHelpers.{ScratchRepo, SemanticProbe}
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

  defp rest_on(name) do
    {:ok, {x, y}} = SemanticProbe.screen_centre(String.to_existing_atom(name))
    Probes.send_mouse_move(x, y)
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
        setting("show_unmodified")
        picture("every_file")
        open_settings()
        picture("settings")
        close_settings()
        open_menu()
        picture("menu")
        Probes.send_keys("escape", [])
        settle()
        width(160)
        picture("narrow_every_file")
        setting("show_unmodified")
        picture("narrow")
        open_settings()
        picture("narrow_settings")
        close_settings()
        width(360)
        {:ok, context}
      end

      then_ "a list with a field over it and a box under it", context do
        for on <- ~w(filter commit layout_list), do: setting(on)
        picture("all_of_it")
        for off <- ~w(filter commit layout_tree), do: setting(off)
        setting("checklist")
        open_settings()
        click_name("row_pane_setting_sort")
        assert wait_until(fn -> child_state(:changes_pane).settings_select == :sort end)
        picture("checklist_and_sort")
        close_settings()
        setting("checklist")
        assert child_state(:commit_box) == nil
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
        rest_on("row_pane_header_show_branches")
        picture("tooltip")
        # Off it again, or it is over the next one too.
        rest_on("row_pane_row_lib/calc.ex")
        width(160)
        picture("narrow_branches")
        width(360)
        leave!()
        {:ok, context}
      end

      then_ "the navigator, and a search", context do
        if not root_state().show_file_nav, do: ViewStore.toggle_file_nav()
        assert wait_until(fn -> child_state(:file_nav) != nil end)
        width(360)
        picture("navigator")
        Probes.send_keys("f", ["ctrl", "shift"])
        assert wait_until(fn -> child_state(:project_search_pane) != nil end)
        assert wait_until(fn -> root_state().keyboard_owner == :side_pane end)
        settle()
        # The field takes the characters a message or two after its pane has the keys.
        Process.sleep(700)
        Probes.send_text("one")

        assert wait_until(fn -> ProjectSearchStore.get_state().files != [] end)
        settle()
        picture("search")
        click_name("search_pane_domain")
        assert wait_until(fn -> child_state(:project_search_pane).domain_open? end)
        picture("search_settings")
        ViewStore.close_project_search()
        {:ok, context}
      end
    end
  end
end
