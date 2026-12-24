defmodule Quillex.VcsSettingsPersistSpex do
  @moduledoc """
  Save Settings as Default keeps how files are compared, which of the two
  comparisons it is, and the branches if they were chosen. A new start has the choices without running git.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias ScenicMcp.Probes

  setup_all do
    dir =
      Path.join(System.tmp_dir!(), "quillex_vcs_settings_#{System.unique_integer([:positive])}")

    before = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", dir)
    scratch = start!()

    on_exit(fn ->
      if before,
        do: System.put_env("XDG_CONFIG_HOME", before),
        else: System.delete_env("XDG_CONFIG_HOME")

      for {option, value} <- VcsStore.initial().options, do: VcsStore.set_option(option, value)
      VcsStore.set_view(:sort, :path)
      VcsStore.sync()
      File.rm_rf!(dir)
    end)

    {:ok, scratch: scratch}
  end

  spex "The way files are compared is kept" do
    scenario "saved from the View menu, in the mode" do
      given_ "a method, a whitespace choice and the list", context do
        enter_branches!()
        VcsStore.set_option(:algorithm, :minimal)
        VcsStore.set_option(:whitespace, :amount)
        VcsStore.set_option(:collapse_unchanged, true)
        VcsStore.set_view(:layout, :list)
        VcsStore.set_view(:filter?, true)
        VcsStore.set_view(:commit?, true)
        VcsStore.set_view(:sort, :status)
        settle()
        {:ok, context}
      end

      when_ "Save Settings as Default is chosen and confirmed", context do
        open_menu("view")
        Probes.click_element("icon_menu_view_save_default_settings")
        assert wait_until(fn -> root_state().show_save_settings_prompt end)
        settle()
        Probes.click_element("save_settings_prompt_btn_discard")
        assert wait_until(fn -> File.exists?(Quillex.SettingsFile.path()) end)
        settle()
        {:ok, context}
      end

      then_ "the choices are in the file, and a base nobody chose is not", context do
        saved = Quillex.SettingsFile.load()
        assert saved.vcs_algorithm == :minimal
        assert saved.vcs_whitespace == :amount
        assert saved.vcs_show_files_as == :list
        assert saved.vcs_filter_files and saved.vcs_show_commit
        assert saved.vcs_sort == :status
        assert saved.vcs_ignore_blank_lines == false
        assert saved.vcs_intraline == true
        assert saved.vcs_collapse_unchanged == true
        assert saved.vcs_include_untracked == true
        assert saved.vcs_showing == :branches
        assert saved.vcs_show_unmodified == false
        assert saved.vcs_review_checklist == false

        text = File.read!(Quillex.SettingsFile.path())
        for word <- ~w(main since_branching vcs_base vcs_target), do: refute(text =~ word)
        # The list's own width and place are the mode's, not a preference.
        refute text =~ "changes_open"
        {:ok, context}
      end

      then_ "the store, started again, has them, off and without git", context do
        leave!()
        calls = Quillex.VCS.Git.Exec.call_count()
        pid = Process.whereis(VcsStore)
        Process.exit(pid, :kill)

        assert wait_until(fn ->
                 now = Process.whereis(VcsStore)
                 now != nil and now != pid
               end)

        state = VcsStore.get_state()
        assert state.options.algorithm == :minimal
        assert state.options.whitespace == :amount
        assert state.options.collapse_unchanged
        assert %{layout: :list, filter?: true, commit?: true, filter: ""} = state.view
        assert state.showing == :branches
        refute state.active?
        assert Quillex.VCS.Git.Exec.call_count() == calls
        {:ok, context}
      end
    end
  end
end
