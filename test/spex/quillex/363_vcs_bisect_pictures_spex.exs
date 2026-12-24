defmodule Quillex.VcsBisectPicturesSpex do
  @moduledoc """
  Pictures of a bisect, to be looked at, in the default theme and High Contrast;
  over a history like a real one.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{BisectStore, DiffStore, VcsStore, ViewStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  @themes [:alchemical_dark, :high_contrast]

  setup_all do
    start!()
    scratch = history!()

    on_exit(fn ->
      VcsStore.leave()
      settle_bisect()
      ScratchRepo.cleanup(scratch)
    end)

    use_project(scratch.path)
    enter!()
    VcsStore.set_base("HEAD")
    settle()
    {:ok, scratch: scratch}
  end

  # Pieces of this editor's own code, by several hands, over half a year.
  defp history! do
    scratch = ScratchRepo.create!()
    code = File.read!("lib/gui/radix_cache/pane_store.ex") |> String.split("\n")

    subjects = [
      "Keep the pane's document in one place",
      "Follow the pane that is asked for",
      "Say what each pane is for",
      "Tell the pane when its buffer goes, and what to show instead of it",
      "Do not publish what has not changed",
      "Name the sources in one place",
      "Read the snapshot once",
      "A pane for the left side of a comparison",
      "Typing goes to one process less",
      "Settle before it is drawn",
      "Forget what is gone",
      "Tests for two panes"
    ]

    for {subject, i} <- Enum.with_index(subjects) do
      who = Enum.at(["Ann Archer", "Bartholomew Longname", "Chris"], rem(i, 3))
      text = code |> Enum.take(20 + 12 * i) |> Enum.join("\n")
      text = if i >= 7, do: String.replace(text, "use GenServer", "use Agent"), else: text
      files = %{"lib/pane.ex" => text, "mix.exs" => "# #{div(i, 4)}\n"}
      ScratchRepo.commit_as(scratch, files, subject, who, 180 - 15 * i)
      if i == 0, do: ScratchRepo.git!(scratch, ["tag", "v1.0"])
    end

    scratch
  end

  defp in_themes(name) do
    for theme <- @themes do
      ViewStore.set_theme(theme)
      assert wait_until(fn -> root_state().theme == theme end)
      settle()
      # As in spex 317: nothing says when the window has shown the last frame.
      Process.sleep(500)
      Probes.take_screenshot("363_#{name}_#{theme}")
    end
  end

  # The commit in question is compared, and what it changed is what is seen.
  defp ready do
    assert wait_until(fn -> match?(%{state: :ready}, DiffStore.get_state()) end)

    assert wait_until(fn ->
             [{_left, line} | _] = DiffStore.get_state().change_starts
             elem(working().cursor, 0) == line
           end)

    settle()
    assert working().scroll.offset_y > 0
  end

  spex "What a bisect looks like" do
    scenario "by hand" do
      then_ "the questions, a step, and the menu", context do
        Quillex.VCS.Trust.trust(scratch_root!())
        open_menu()
        click_name("icon_menu_vcs_vcs_bisect")
        await_picker!(:bad)
        Probes.send_keys("enter", [])
        await_picker!(:good)
        in_themes("good")
        Probes.send_text("HEAD")
        assert wait_until(fn -> root_state().vcs_picker.filter == "HEAD" end)
        settle()
        Probes.send_keys("enter", [])
        assert wait_until(fn -> BisectStore.get_state().refused != nil end)
        settle_bisect()
        in_themes("refused")
        Probes.send_keys("escape", [])
        assert wait_until(fn -> root_state().vcs_picker == nil end)

        start_bisect!()
        ready()
        in_themes("begun")
        click_name("bisect_pane_header_good")
        assert wait_until(fn -> length(BisectStore.get_state().session.answers) == 1 end)
        settle_bisect()
        click_name("bisect_pane_header_skip")
        assert wait_until(fn -> length(BisectStore.get_state().session.answers) == 2 end)
        settle_bisect()
        ready()
        in_themes("step")
        open_menu()
        in_themes("menu")
        Probes.send_keys("escape", [])
        settle()
        {:ok, context}
      end

      then_ "one from before", context do
        leave!()
        enter!()
        await_bisect!(:offered)
        in_themes("offered")
        click_name("bisect_pane_header_resume")
        await_bisect!(:going)
        {:ok, context}
      end
    end

    scenario "by a command" do
      then_ "asked for, agreed to, running, and the result", context do
        command =
          "for i in 1 2 3; do echo \"test $i of 3 passed\"; sleep 1; done; grep GenServer lib/pane.ex"

        click_name("bisect_pane_header_run")
        assert wait_until(fn -> match?(%{side: :command}, root_state().vcs_picker) end)
        settle()
        Probes.send_text(command)
        assert wait_until(fn -> root_state().vcs_picker.filter == command end, 15_000)
        settle()
        in_themes("command")
        Probes.send_keys("enter", [])
        assert wait_until(fn -> match?(%{side: :prepare}, root_state().vcs_picker) end)
        settle()
        in_themes("prepare")
        Probes.send_text("true")
        assert wait_until(fn -> root_state().vcs_picker.filter == "true" end)
        settle()
        Probes.send_keys("enter", [])

        assert wait_until(fn ->
                 match?(%{about: {:bisect_run, _, _}}, root_state().vcs_prompt)
               end)

        settle()
        in_themes("consent")
        click_name("bisect_run_prompt_btn_discard")
        assert wait_until(fn -> Enum.any?(working().lines, &(&1 =~ "test 2 of 3")) end)
        in_themes("running")
        assert wait_until(fn -> BisectStore.get_state().session.result != nil end, 40_000)
        settle_bisect()
        ready()
        in_themes("found")
        click_name("bisect_pane_header_output")
        assert wait_until(fn -> root_state().active_buf.name == "bisect output" end)
        in_themes("output")
        click_name("bisect_pane_header_stop")
        await_bisect!(:none)
        {:ok, context}
      end
    end
  end
end
