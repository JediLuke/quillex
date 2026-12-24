defmodule Quillex.VcsNothingToCompareSpex do
  @moduledoc """
  A folder that is no repository, and a machine without git: the menu opens,
  the sidebar says so in a sentence, and the editor goes on working.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo

  setup_all do
    scratch = start!()
    plain = ScratchRepo.folder!()
    fresh = ScratchRepo.create!()
    ScratchRepo.commit_files(fresh, %{"a.txt" => "a\n"}, "only commit")

    broken = fixture!()

    on_exit(fn ->
      ScratchRepo.cleanup(broken)
      Application.delete_env(:quillex, :git_executable)
      ScratchRepo.cleanup(plain)
      ScratchRepo.cleanup(fresh)
    end)

    {:ok, scratch: scratch, plain: plain, fresh: fresh, broken: broken}
  end

  defp sentence, do: child_state(:changes_pane).empty.text

  spex "Nothing to compare" do
    scenario "each reason has its sentence" do
      then_ "a folder outside any repository", context do
        use_project(context.plain)
        enter!()
        assert rows() == []
        assert sentence() =~ "No repository found at"
        open_menu()
        assert menu_item(:vcs, "vcs_no_repository") != nil
        ScenicMcp.Probes.send_keys("escape", [])
        assert wait_until(fn -> child_state(:icon_menu).active_menu == nil end)
        settle()
        leave!()
        {:ok, context}
      end

      then_ "a repository with no branch to compare with", context do
        use_project(context.fresh.path)
        enter_branches!()
        assert VcsStore.get_state().comparison.base == nil
        assert sentence() =~ "No base chosen. Pick what to compare against."
        # And the choice of one is open already.
        await_picker!(:base)
        leave!()
        {:ok, context}
      end

      then_ "a base that is not there", context do
        use_project(context.scratch.path)
        enter!()
        VcsStore.set_base("no-such-branch")
        settle()
        assert wait_until(fn -> rows() == [] end)
        assert sentence() =~ "no-such-branch"
        VcsStore.set_base("main")
        assert wait_until(fn -> "lib/calc.ex" in row_ids() end)
        VcsStore.show(:uncommitted)
        settle()
        leave!()
        {:ok, context}
      end

      then_ "git failing, with its own words a click away", context do
        index = ScratchRepo.path(context.broken, ".git/index")
        File.write!(index, "not an index")
        use_project(context.broken.path)
        enter!()
        assert {:error, error} = VcsStore.get_state().load
        assert sentence() == error.message
        ScenicMcp.Probes.click_element("row_pane_header_error_details")
        assert wait_until(fn -> root_state().active_buf.name =~ "git output" end)
        settle()
        {:ok, shown} = Quillex.Buffer.fetch(root_state().active_buf)
        assert Enum.join(shown.lines, "\n") =~ "index"
        leave!()
        {:ok, context}
      end

      then_ "a machine without git", context do
        use_project(context.plain)
        Application.put_env(:quillex, :git_executable, "/no/such/git")
        enter!()
        assert rows() == []
        assert sentence() =~ "git"
        leave!()
        Application.delete_env(:quillex, :git_executable)
        use_project(context.scratch.path)
        enter!()
        assert listed(:unstaged) == ["notes.txt"]
        leave!()
        {:ok, context}
      end
    end
  end
end
