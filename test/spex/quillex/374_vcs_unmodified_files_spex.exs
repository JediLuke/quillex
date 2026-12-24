defmodule Quillex.VcsUnmodifiedFilesSpex do
  @moduledoc """
  "Show unmodified files": the whole project as a tree, the same files as the
  file navigator has, with the changed ones as they are in the list of changes,
  the deleted ones where they were, and everything else to be opened as a file.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.GUI.ChangesPaneModel
  alias Quillex.RadixCache.{DiffStore, TreeStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  setup_all do
    scratch = start!()

    ScratchRepo.commit_files(
      scratch,
      %{".github/ci.yml" => "on: push\n", "deps/one/mix.exs" => "one\n", "src/a.ex" => "a\n"},
      "More"
    )

    ScratchRepo.write(scratch, "lib/calc.ex", "changed\n")
    ScratchRepo.delete(scratch, "lib/vcs/added.ex")
    ScratchRepo.write(scratch, "README.md", "# Staged\n")
    ScratchRepo.git!(scratch, ["add", "README.md"])
    ScratchRepo.write(scratch, "fresh.txt", "new\n")
    enter!()
    {:ok, scratch: scratch}
  end

  # What is under Changes, or the whole list where there are no sections.
  defp tree do
    settle()
    if VcsStore.get_state().staging, do: listed(:unstaged), else: row_ids()
  end

  defp toggle, do: setting("show_unmodified")

  defp on? do
    settings = child_state(:changes_pane).header.settings
    Enum.find(settings, &(&1.id == :show_unmodified)).checked?
  end

  defp open(folder) do
    click_row(folder)
    settle()
  end

  defp area, do: if(VcsStore.get_state().staging, do: :unstaged)
  defp item(path), do: row(if(area(), do: {area(), path}, else: path))
  defp shown_file, do: root_state().active_buf.name

  spex "Show unmodified files" do
    scenario "over what is not committed" do
      then_ "it is off, and there are the changes in their folders", context do
        refute on?()
        assert tree() == ~w(lib/ lib/vcs/ lib/vcs/added.ex lib/calc.ex fresh.txt)
        {:ok, context}
      end

      then_ "on, the whole project is there, as the file navigator has it", context do
        toggle()
        assert on?()

        # Folders with something changed in them are open.
        assert tree() ==
                 ~w(docs/ lib/ lib/gui/ lib/vcs/ lib/vcs/added.ex lib/calc.ex src/) ++
                   ~w(fresh.txt logo.bin notes.txt README.md same.txt)

        {:ok, context}
      end

      then_ "what is changed looks as it did, and the deleted file is in its place", context do
        assert item("lib/calc.ex").badge.text == "M"
        assert [%{tone: :added}, %{tone: :removed}] = item("lib/calc.ex").trailing
        assert %{badge: %{text: "D"}, struck?: true} = item("lib/vcs/added.ex")
        assert item("docs/").trailing == []
        assert %{badge: nil, trailing: [], actions: []} = item("same.txt")
        assert Enum.map(item("lib/calc.ex").actions, & &1.id) == [:discard, :stage]
        {:ok, context}
      end

      then_ "what is staged is in its own place, and named in the tree", context do
        assert listed(:staged) == ["README.md"]
        assert item("README.md").trailing == [%{text: "staged", tone: :staged}]
        click_row("README.md", :unstaged)
        settle()
        assert %{area: :staged, selected: "README.md"} = VcsStore.get_state()
        assert says(:working_header) =~ "What will be committed"
        {:ok, context}
      end

      then_ "a file with no changes opens as a file, and the mode stays", context do
        click_row("same.txt", :unstaged)
        assert wait_until(fn -> root_state().compare == :off and shown_file() == "same.txt" end)
        settle()
        assert child_state(:base_pane) == nil
        assert child_state(:changes_pane).selected_id == {:unstaged, "same.txt"}
        assert working().decorations == nil
        {:ok, context}
      end

      then_ "a changed one shows what is changed", context do
        click_row("lib/calc.ex", :unstaged)
        await_split!("lib/calc.ex")
        assert child_state(:changes_pane).selected_id == {:unstaged, "lib/calc.ex"}
        {:ok, context}
      end

      then_ "a folder is read when it is opened, and shut again", context do
        refute "docs/page_10.md" in tree()
        open("docs/")
        assert Enum.count(tree(), &String.starts_with?(&1, "docs/page_")) == 80
        open("docs/")
        refute "docs/page_10.md" in tree()
        open("lib/")
        refute "lib/calc.ex" in tree()
        # How many changes are out of sight in it.
        assert item("lib/").trailing == [%{text: "2", tone: :changed}]
        open("lib/")
        assert "lib/calc.ex" in tree()
        {:ok, context}
      end

      then_ "the next changed file is the next one of those", context do
        order = ChangesPaneModel.order(VcsStore.get_state())
        # As they are listed, wherever they are.
        assert order == Enum.filter(row_ids(), &(&1 in order))
        assert length(order) == 4
        Probes.send_keys("pagedown", ["alt"])

        assert wait_until(fn -> VcsStore.get_state().selected == "fresh.txt" end),
               inspect({VcsStore.get_state().selected, order})

        settle()
        {:ok, context}
      end

      then_ "a file that comes, or goes, does so in the tree", context do
        ScratchRepo.write(context.scratch, "src/b.ex", "b\n")
        assert wait_until(fn -> "src/b.ex" in tree() end)
        assert item("src/b.ex").badge.text == "?"
        ScratchRepo.delete(context.scratch, "src/b.ex")
        assert wait_until(fn -> "src/b.ex" not in tree() end)
        {:ok, context}
      end

      then_ "the filter finds any file, in folders that were never opened too", context do
        VcsStore.set_view(:filter, "page_1")
        assert wait_until(fn -> length(tree()) == 11 end)
        assert hd(tree()) == "docs/"
        VcsStore.set_view(:filter, "calc")
        assert wait_until(fn -> tree() == ["lib/", "lib/calc.ex"] end)
        VcsStore.set_view(:filter, "")
        assert wait_until(fn -> "same.txt" in tree() end)
        refute "docs/page_10.md" in tree()
        {:ok, context}
      end
    end

    scenario "over two branches" do
      then_ "it is the tree of what is on the right, on disk or not", context do
        VcsStore.show(:branches)
        VcsStore.set_base("main")
        VcsStore.set_target("work")
        settle()
        assert wait_until(fn -> VcsStore.get_state().load == :idle end)
        ids = tree()
        # Deleted on the branch; there on the branch, and not on disk; not on it.
        assert "lib/gui/unused.ex" in ids
        assert item("lib/gui/unused.ex").struck?
        assert "lib/vcs/added.ex" in ids
        refute "fresh.txt" in ids
        # Changed, and hidden in the navigator.
        assert ".github/ci.yml" in ids
        assert "docs/" in ids
        refute "docs/page_10.md" in ids
        open("docs/")
        assert "docs/page_10.md" in tree()
        open("docs/")
        {:ok, context}
      end

      then_ "a file with no changes is shown as it is there, on its own", context do
        click_row("same.txt")

        assert wait_until(fn ->
                 DiffStore.get_state().path == "same.txt" and root_state().compare == :off
               end)

        settle()
        assert shown_file() =~ "same.txt ("
        assert working().read_only
        assert child_state(:base_pane) == nil
        assert child_state(:changes_pane).selected_id == "same.txt"
        click_row("lib/calc.ex")
        await_split!("lib/calc.ex")
        {:ok, context}
      end

      then_ "and off again there are the changes", context do
        toggle()
        assert Enum.all?(files(), &(&1.badge != nil or &1.kind == :branch))
        refute "same.txt" in tree()
        TreeStore.await_idle()
        assert TreeStore.get_state() == TreeStore.initial()
        leave!()
        {:ok, context}
      end
    end
  end
end
