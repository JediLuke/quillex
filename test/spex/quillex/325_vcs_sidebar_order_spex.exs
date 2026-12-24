defmodule Quillex.VcsSidebarOrderSpex do
  @moduledoc """
  The list of changes in the order asked for, which "next file" goes by too; and
  what it says when the base has moved so far on that "since branching" lists
  what the base has long had.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  setup_all do
    scratch = start!()
    ScratchRepo.write(scratch, "aaa_big.txt", "")
    on_exit(fn -> VcsStore.set_view(:sort, :path) end)
    {:ok, scratch: scratch}
  end

  # The Select row opened, and its nth choice, which is drawn beneath the row.
  defp choose_sort(nth, sort) do
    Probes.click_element("icon_menu_vcs_vcs_sort")
    assert wait_until(fn -> menu_item(:vcs, "vcs_sort").expanded? end)
    settle()
    menu = child_state(:icon_menu)
    bounds = menu.dropdown_bounds.vcs.items["vcs_sort"]
    [primitive] = Scenic.Graph.get(root_scene().assigns.graph, :icon_menu)
    {left, top} = primitive.transforms.translate
    y = top + bounds.y + menu.theme.dropdown_item_height * (nth + 0.5)
    Probes.click(round(left + bounds.x + bounds.width - 40), round(y))
    assert wait_until(fn -> VcsStore.get_state().view.sort == sort end)
  end

  spex "The order of the list" do
    scenario "sorting" do
      then_ "by path to begin with", context do
        enter_branches!()
        assert row_ids() == ["aaa_big.txt" | fixture_paths()]
        {:ok, context}
      end

      then_ "by name, whatever the folder: the menu has it", context do
        open_menu()
        choose_sort(2, :name)
        Probes.send_keys("escape", [])
        settle()

        assert row_ids() ==
                 ~w(aaa_big.txt lib/vcs/added.ex lib/calc.ex logo.bin lib/gui/new_name.ex notes.txt lib/gui/unused.ex)

        {:ok, context}
      end

      then_ "the most changed first", context do
        VcsStore.set_view(:sort, :most_changed)
        settle()
        assert hd(row_ids()) in ["lib/calc.ex", "lib/gui/unused.ex"]
        # Those with no lines counted come last, by path.
        assert List.last(row_ids()) in ["logo.bin", "notes.txt"]
        {:ok, context}
      end

      then_ "by kind, and the next file is the next in the list", context do
        VcsStore.set_view(:sort, :status)
        settle()
        ids = row_ids()
        assert Enum.map(ids, &row(&1).badge.text) == ~w(M M A D R ? ?)
        show!("lib/calc.ex")
        Probes.send_keys("pagedown", ["alt"])
        next = Enum.at(ids, Enum.find_index(ids, &(&1 == "lib/calc.ex")) + 1)
        assert wait_until(fn -> VcsStore.get_state().selected == next end), next
        settle()
        VcsStore.set_view(:sort, :path)
        settle()
        leave!()
        {:ok, context}
      end
    end

    scenario "a base that has moved" do
      then_ "it says so, and offers the direct comparison", context do
        # `main` takes over all that `work` did, in a commit of its own.
        repo = context.scratch
        ScratchRepo.git!(repo, ["stash", "--include-untracked"])
        many = for i <- 1..30, into: %{}, do: {"many/#{i}.txt", "#{i}\n"}
        ScratchRepo.commit_files(repo, many, "Many")
        ScratchRepo.checkout(repo, "main")
        ScratchRepo.git!(repo, ["merge", "--squash", "work"])
        ScratchRepo.commit(repo, "All of work, squashed")
        ScratchRepo.checkout(repo, "work")
        ScratchRepo.commit_files(repo, %{"many/1.txt" => "one\n"}, "And one more")

        enter_branches!()
        assert length(row_ids()) > 30
        said = Enum.join(header(), " ")
        assert said =~ "main has moved 1 commit since this branch started."
        assert said =~ "Compare directly? (1 file)"
        Probes.click_element("row_pane_header_compare_directly")
        assert wait_until(fn -> VcsStore.get_state().comparison.mode == :direct end)
        settle()
        assert row_ids() == ["many/1.txt"]
        refute Enum.join(header(), " ") =~ "has moved"
        VcsStore.set_mode(:since_branching)
        settle()
        leave!()
        {:ok, context}
      end
    end
  end
end
