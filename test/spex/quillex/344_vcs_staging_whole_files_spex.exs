defmodule Quillex.VcsStagingWholeFilesSpex do
  @moduledoc """
  Files with no lines to point at: one that is gone, a binary one, one that is new.
  The keys for a change are then for the file. And the question before the first
  write, as it looks.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{VcsStore, ViewStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    scratch = start!()
    ScratchRepo.delete(scratch, "same.txt")
    ScratchRepo.write(scratch, "logo.bin", <<0, 7, 7>>)
    ScratchRepo.write(scratch, "README.md", "# Changed\n")
    {:ok, scratch: scratch}
  end

  defp show(path, area) do
    click_row(path, area)

    assert wait_until(fn ->
             match?(%{path: ^path, area: ^area}, root_state().diff) and
               root_state().diff.state not in [:waiting, :loading]
           end),
           inspect(
             {Map.take(VcsStore.get_state(), [:selected, :area, :load, :staging]),
              Map.take(root_state().diff, [:path, :area, :state, :target]), root_state().compare}
           )

    settle()
  end

  defp press(key), do: Probes.send_keys(key, ["ctrl", "alt"])

  defp lists!(section, paths) do
    assert wait_until(fn -> listed(section) == paths end),
           inspect({listed(section), VcsStore.get_state().outcome, root_state().status_message})

    settle()
  end

  spex "Staging files as a whole" do
    scenario "the question before the first write" do
      then_ "it is pictured", context do
        enter!()
        VcsStore.set_base("HEAD")
        settle()
        assert scratch_root!() == context.scratch.path

        for theme <- [:high_contrast, :alchemical_dark] do
          ViewStore.set_theme(theme)
          assert wait_until(fn -> root_state().theme == theme end)
          settle()
          click_action(:stage, "README.md", :unstaged)
          assert wait_until(fn -> Query.text_visible?("Write to this repository?") end)
          settle()
          Process.sleep(500)
          Probes.take_screenshot("344_trust_#{theme}")
          Probes.send_keys("escape", [])
          assert wait_until(fn -> root_state().vcs_prompt == nil end)
          settle()
        end

        assert listed(:staged) == []
        start_staging!()
        {:ok, context}
      end
    end

    scenario "with the keys" do
      then_ "a file that is gone", context do
        show("same.txt", :unstaged)
        press("s")
        lists!(:staged, ["same.txt"])
        assert ScratchRepo.staged(context.scratch, "same.txt") == nil
        show("same.txt", :staged)
        press("u")
        lists!(:staged, [])
        {:ok, context}
      end

      then_ "a binary one", context do
        show("logo.bin", :unstaged)
        press("s")
        lists!(:staged, ["logo.bin"])
        assert ScratchRepo.staged(context.scratch, "logo.bin") == <<0, 7, 7>>
        show("logo.bin", :staged)
        press("u")
        lists!(:staged, [])
        {:ok, context}
      end

      then_ "one that is new", context do
        show("notes.txt", :unstaged)
        press("s")
        lists!(:staged, ["notes.txt"])
        show("notes.txt", :staged)
        press("u")
        lists!(:staged, [])
        assert "notes.txt" in listed(:unstaged)
        {:ok, context}
      end

      then_ "leaving with the staged one of a file that is gone on show", context do
        show("same.txt", :unstaged)
        press("s")
        lists!(:staged, ["same.txt"])
        show("same.txt", :staged)
        assert root_state().compare == :base_only
        scene = Process.whereis(Quillex.RootScene)
        leave!()
        assert wait_until(fn -> root_state().compare == :off end)
        assert Process.whereis(Quillex.RootScene) == scene
        enter!()
        show("same.txt", :staged)
        press("u")
        lists!(:staged, [])
        {:ok, context}
      end

      then_ "discarding what is gone brings it back", context do
        show("same.txt", :unstaged)
        press("k")
        assert wait_until(fn -> Query.text_visible?("Bring back same.txt?") end)
        settle()
        click_name("vcs_discard_prompt_btn_discard")

        assert wait_until(fn ->
                 File.exists?(ScratchRepo.path(context.scratch, "same.txt"))
               end)

        assert wait_until(fn -> root_state().vcs_prompt == nil end)
        settle()
        {:ok, context}
      end
    end
  end
end
