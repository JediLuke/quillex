defmodule Quillex.VcsStagingListSpex do
  @moduledoc """
  Against the last commit the list says what is staged and what is not, and a
  file goes from one to the other by its row's button, by a key, or because
  somebody did it in a terminal. The first time, the user is asked.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    scratch = start!()
    ScratchRepo.write(scratch, "README.md", "# Changed\n")
    ScratchRepo.write(scratch, "same.txt", "another text\n")
    {:ok, scratch: scratch}
  end

  defp goes(fun, check) do
    fun.()
    assert wait_until(check), inspect({row_ids(), header(), VcsStore.get_state().outcome})
    settle()
  end

  spex "The list of what is staged" do
    scenario "the first write to a repository" do
      given_ "the comparison with HEAD, in a scratch repository", context do
        enter!()
        VcsStore.set_base("HEAD")
        settle()
        assert scratch_root!() == context.scratch.path
        {:ok, context}
      end

      then_ "there are sections, with how many each has", context do
        assert row_ids() == [
                 {:section, :unstaged},
                 {:unstaged, "README.md"},
                 {:unstaged, "same.txt"},
                 {:section, :untracked},
                 {:unstaged, "notes.txt"}
               ]

        assert %{label: "Unstaged", kind: :branch, trailing: [%{text: "2"}]} =
                 row({:section, :unstaged})

        assert hd(header()) == "Working copy  vs  HEAD"
        assert Enum.at(header(), 1) =~ "last commit · "
        {:ok, context}
      end

      then_ "the user is asked, and may say no", context do
        click_action(:stage, "README.md", :unstaged)
        assert wait_until(fn -> Query.text_visible?("Write to this repository?") end)
        settle()
        assert Query.text_visible?("filters")
        Probes.send_keys("escape", [])
        assert wait_until(fn -> VcsStore.get_state().asking == nil end)
        settle()
        assert ScratchRepo.staged(context.scratch, "README.md") == "# Scratch\n"
        {:ok, context}
      end

      then_ "or yes, and what was asked for is done", context do
        click_action(:stage, "README.md", :unstaged)
        assert wait_until(fn -> Query.text_visible?("Write to this repository?") end)
        settle()

        goes(fn -> click_name("vcs_trust_prompt_btn_discard") end, fn ->
          listed(:staged) == ["README.md"]
        end)

        assert listed(:unstaged) == ["same.txt"]
        assert ScratchRepo.staged(context.scratch, "README.md") == "# Changed\n"
        assert Query.text_visible?("Staged README.md")
        {:ok, context}
      end
    end

    scenario "after that" do
      then_ "a button of a section is for all that is in it", context do
        goes(fn -> click_name("row_pane_action_stage_section_untracked") end, fn ->
          listed(:staged) == ["README.md", "notes.txt"]
        end)

        goes(fn -> click_name("row_pane_action_unstage_section_staged") end, fn ->
          listed(:staged) == []
        end)

        assert listed(:untracked) == ["notes.txt"]
        {:ok, context}
      end

      then_ "keys do the same to the row the cursor is on", context do
        # Entering gives the list the keyboard.
        leave!()
        enter!()
        for key <- ["home", "down"], do: Probes.send_keys(key, [])
        settle()

        goes(fn -> Probes.send_keys("s", ["ctrl", "alt"]) end, fn ->
          listed(:staged) == ["README.md"]
        end)

        # On the section it is for all of them.
        Probes.send_keys("home", [])
        settle()

        goes(fn -> Probes.send_keys("u", ["ctrl", "alt"]) end, fn -> listed(:staged) == [] end)
        {:ok, context}
      end

      then_ "a staged file that is edited again is in both, and each shows its own", context do
        goes(fn -> click_action(:stage, "README.md", :unstaged) end, fn ->
          listed(:staged) == ["README.md"]
        end)

        ScratchRepo.write(context.scratch, "README.md", "# Changed\nand again\n")
        goes(fn -> VcsStore.refresh() end, fn -> "README.md" in listed(:unstaged) end)

        click_row("README.md", :unstaged)
        await_split!("README.md")
        assert says(:base_header) =~ "Index (what is staged)"
        assert says(:working_header) =~ "Working copy · README.md"
        assert base().lines == ["# Changed", ""]

        click_row("README.md", :staged)
        assert wait_until(fn -> says(:working_header) =~ "Index (what is staged)" end)
        settle()
        assert says(:base_header) =~ "HEAD"
        assert base().lines == ["# Scratch", ""]
        assert working().lines == ["# Changed", ""]
        assert working().read_only
        Probes.send_text("x")
        assert wait_until(fn -> Query.text_visible?("cannot be edited") end)
        {:ok, context}
      end

      then_ "what is staged or committed in a terminal is seen", context do
        ScratchRepo.git!(context.scratch, ["add", "README.md", "same.txt"])
        assert wait_until(fn -> listed(:staged) == ["README.md", "same.txt"] end)
        assert wait_until(fn -> working().lines == ["# Changed", "and again", ""] end)
        settle()

        ScratchRepo.git!(context.scratch, ["commit", "-qm", "By hand"])
        assert wait_until(fn -> listed(:staged) == [] end)
        settle()
        assert row_ids() == [{:section, :untracked}, {:unstaged, "notes.txt"}]
        # The file is no longer staged: the document itself is in front again.
        assert wait_until(fn -> not working().read_only end)
        assert says(:working_header) =~ "No differences"
        {:ok, context}
      end

      then_ "a file that is not saved is not staged", context do
        click_row("notes.txt")
        await_split!("notes.txt")
        Probes.send_text("unsaved ")
        assert wait_until(fn -> hd(working().lines) =~ "unsaved" end)
        click_action(:stage, "notes.txt", :unstaged)
        assert wait_until(fn -> Query.text_visible?("Save notes.txt before staging") end)
        settle()
        assert listed(:staged) == []
        Probes.send_keys("s", ["ctrl"])
        assert wait_until(fn -> not root_state().active_buf.dirty? end)
        settle()

        goes(fn -> click_action(:stage, "notes.txt", :unstaged) end, fn ->
          listed(:staged) == ["notes.txt"]
        end)

        assert ScratchRepo.staged(context.scratch, "notes.txt") =~ "unsaved"
        {:ok, context}
      end

      then_ "as a tree the folders are in their sections, and shut on their own", context do
        ScratchRepo.write(context.scratch, "lib/calc.ex", "a\n")
        ScratchRepo.write(context.scratch, "lib/vcs/added.ex", "b\n")
        ScratchRepo.git!(context.scratch, ["add", "lib/calc.ex"])
        VcsStore.set_view(:layout, :tree)
        goes(fn -> VcsStore.refresh() end, fn -> row({:unstaged, "lib/vcs/"}) != nil end)
        assert row({:staged, "lib/"}).expanded?

        goes(fn -> click_name("row_pane_row_staged_lib/") end, fn ->
          not row({:staged, "lib/"}).expanded?
        end)

        assert row({:unstaged, "lib/vcs/"}).expanded?
        VcsStore.set_view(:layout, :list)
        settle()
        {:ok, context}
      end

      then_ "against anything else there is one list, and nothing to stage", context do
        VcsStore.set_base("main")
        settle()
        assert Enum.all?(row_ids(), &is_binary/1)
        assert Enum.all?(rows(), &(&1.actions == []))
        {:ok, context}
      end
    end
  end
end
