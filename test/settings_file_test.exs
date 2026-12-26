defmodule Quillex.SettingsFileTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Quillex.SettingsFile

  setup do
    dir = Path.join(System.tmp_dir!(), "qlx_settings_#{System.unique_integer([:positive])}")
    System.put_env("XDG_CONFIG_HOME", dir)
    on_exit(fn -> File.rm_rf(dir) end)
    :ok
  end

  test "no file means no saved settings" do
    assert SettingsFile.load() == %{}
    refute SettingsFile.exists?()
  end

  test "a saved view round-trips, theme included" do
    {:ok, path} = SettingsFile.save(%{tab_width: 8, theme: :alchemical_dark, word_wrap: true})
    assert File.exists?(path)

    loaded = SettingsFile.load()
    assert loaded.tab_width == 8
    assert loaded.theme == :alchemical_dark
    assert loaded.word_wrap == true
  end

  test "only the named keys are written" do
    {:ok, path} = SettingsFile.save(%{tab_width: 8, active_buf: "secret", show_file_picker: true})
    body = File.read!(path)

    assert body =~ "tab_width"
    refute body =~ "active_buf"
    refute body =~ "show_file_picker"
  end

  test "a corrupt file is ignored rather than fatal" do
    File.mkdir_p!(Path.dirname(SettingsFile.path()))
    File.write!(SettingsFile.path(), "{not json")

    # Ignoring it is logged by design; capture it so a passing suite is quiet.
    capture_log(fn -> assert SettingsFile.load() == %{} end)
  end

  test "an unknown theme is dropped, the rest survives" do
    File.mkdir_p!(Path.dirname(SettingsFile.path()))
    File.write!(SettingsFile.path(), ~s({"theme": "no_such_theme", "tab_width": 3}))

    loaded = SettingsFile.load()
    refute Map.has_key?(loaded, :theme)
    assert loaded.tab_width == 3
  end

  # QA B-328: loaded as is, "yes" crashed the store at the first Word Wrap
  # toggle and "four" crashed the View menu every time it opened.
  test "a value the View menu could not have set is dropped, the rest survives" do
    File.mkdir_p!(Path.dirname(SettingsFile.path()))

    File.write!(
      SettingsFile.path(),
      ~s({"word_wrap": "yes", "tab_width": "four", "text_size": 0, "fold_level": 9,
          "chrome_zoom": 100.5, "file_nav_width": null, "diff_split": 1000, "auto_indent": false, "tab_width_x": 1,
          "show_line_numbers": true, "text_size_y": 3})
    )

    assert SettingsFile.load() == %{auto_indent: false, show_line_numbers: true}
  end

  test "every value in range is kept" do
    File.mkdir_p!(Path.dirname(SettingsFile.path()))

    File.write!(
      SettingsFile.path(),
      ~s({"tab_width": 12, "text_size": 72, "fold_level": 1, "chrome_zoom": 50,
          "file_nav_width": 800, "diff_split": 900, "word_wrap": true})
    )

    assert SettingsFile.load() == %{
             tab_width: 12,
             text_size: 72,
             fold_level: 1,
             chrome_zoom: 50,
             file_nav_width: 800,
             diff_split: 900,
             word_wrap: true
           }
  end

  test "how to compare is saved; what is compared is not" do
    alias Quillex.RadixCache.VcsStore

    snapshot =
      VcsStore.initial()
      |> put_in([:options, :algorithm], :histogram)
      |> put_in([:options, :whitespace], :amount)
      |> put_in([:options, :include_untracked], false)
      |> put_in([:options, :collapse_unchanged], true)
      |> put_in([:view, :layout], :tree)
      |> put_in([:view, :sort], :name)
      |> put_in([:view, :commit?], true)
      |> put_in([:view, :show_unmodified?], true)
      |> put_in([:comparison, :base], "main")

    {:ok, path} = SettingsFile.save(VcsStore.saved_settings(snapshot))

    assert SettingsFile.load() == %{
             vcs_algorithm: :histogram,
             vcs_whitespace: :amount,
             vcs_ignore_blank_lines: false,
             vcs_intraline: true,
             vcs_collapse_unchanged: true,
             vcs_change_marks: false,
             vcs_include_untracked: false,
             vcs_show_files_as: :tree,
             vcs_filter_files: false,
             vcs_show_commit: true,
             vcs_sort: :name,
             vcs_showing: :uncommitted,
             vcs_show_unmodified: true,
             vcs_review_checklist: false
           }

    refute File.read!(path) =~ "main"
  end

  test "a list that was only the default once does not undo the tree" do
    {:ok, path} = SettingsFile.save(%{tab_width: 3})
    File.write!(path, ~s({"vcs_changes_view": "list", "tab_width": 3}))
    assert SettingsFile.load() == %{tab_width: 3}
  end

  test "the branches that were chosen are saved with the repository they are of" do
    repo = %Quillex.VCS.Repo{system: :git, root: "/some/where", impl: Quillex.VCS.Git}

    for branches <- [
          %{base: "main", target: :working_copy, mode: :direct},
          %{base: nil, target: "feature/x", mode: :since_branching}
        ] do
      snapshot = %{
        Quillex.RadixCache.VcsStore.initial()
        | repo: repo,
          branches: branches,
          showing: :branches
      }

      {:ok, _path} = SettingsFile.save(Quillex.RadixCache.VcsStore.saved_settings(snapshot))
      saved = SettingsFile.load()
      assert saved.vcs_branches == Map.put(branches, :root, "/some/where")
      assert saved.vcs_showing == :branches
    end

    for odd <- [~s("main"), ~s({"root": 3, "mode": "direct"}), ~s({"root": "/x", "mode": "x"})] do
      File.write!(SettingsFile.path(), ~s({"vcs_branches": #{odd}, "tab_width": 3}))
      assert SettingsFile.load() == %{tab_width: 3}
    end
  end

  test "a method or whitespace choice there is no such thing as is dropped" do
    File.mkdir_p!(Path.dirname(SettingsFile.path()))

    File.write!(
      SettingsFile.path(),
      ~s({"vcs_algorithm": "magic", "vcs_whitespace": 3, "vcs_intraline": "yes", "tab_width": 3})
    )

    assert SettingsFile.load() == %{tab_width: 3}
  end
end
