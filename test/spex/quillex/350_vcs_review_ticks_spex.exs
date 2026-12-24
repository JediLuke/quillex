defmodule Quillex.VcsReviewTicksSpex do
  @moduledoc """
  Going through what an agent did: each file read is ticked, the list counts
  them, and a tick goes by itself when its file is changed again.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    {:ok, scratch: start!()}
  end

  defp tick(path), do: click_name("row_pane_check_#{path}")
  defp ticks, do: Map.new(rows(), &{&1.id, &1.check})
  defp counted, do: Enum.find(header(), &(&1 =~ "reviewed"))

  defp becomes(fun, check) do
    fun.()
    assert wait_until(check), inspect({ticks(), header(), root_state().vcs.reviews})
    settle()
  end

  spex "Review ticks" do
    scenario "ticking files" do
      given_ "the list of what the branch did", context do
        enter_branches!()
        VcsStore.set_view(:checklist?, true)
        settle()
        assert row_ids() == fixture_paths()
        assert Enum.all?(Map.values(ticks()), &(&1 == false))
        assert counted() == "0 of 6 reviewed"
        {:ok, context}
      end

      when_ "a box is clicked", context do
        selected = VcsStore.get_state().selected
        becomes(fn -> tick("lib/calc.ex") end, fn -> ticks()["lib/calc.ex"] == true end)
        # The box is not the row.
        assert VcsStore.get_state().selected == selected
        {:ok, context}
      end

      then_ "it is ticked, and counted", context do
        assert counted() =~ "1 of 6 reviewed"
        assert Enum.count(ticks(), &(elem(&1, 1) == true)) == 1
        becomes(fn -> tick("lib/calc.ex") end, fn -> ticks()["lib/calc.ex"] == false end)
        assert counted() == "0 of 6 reviewed"
        {:ok, context}
      end

      then_ "a file that is gone and a binary one can be ticked too", context do
        for path <- ["lib/gui/unused.ex", "logo.bin", "notes.txt"],
            do: becomes(fn -> tick(path) end, fn -> ticks()[path] == true end)

        assert counted() =~ "3 of 6 reviewed"
        {:ok, context}
      end

      then_ "the key does it for the file on show, and the list's own for its row", context do
        show!("lib/calc.ex")
        assert root_state().keyboard_owner == :buffer
        lines = working().lines

        becomes(fn -> Probes.send_keys("v", ["ctrl", "alt"]) end, fn ->
          ticks()["lib/calc.ex"] == true
        end)

        assert working().lines == lines

        becomes(fn -> Probes.send_keys("v", ["ctrl", "alt"]) end, fn ->
          ticks()["lib/calc.ex"] == false
        end)

        # A click on a box takes the keys to the list, and its cursor to the row.
        for on? <- [false, true],
            do:
              becomes(fn -> tick("lib/gui/unused.ex") end, fn ->
                ticks()["lib/gui/unused.ex"] == on?
              end)

        assert wait_until(fn -> root_state().keyboard_owner == :side_pane end)
        Probes.send_keys("up", [])

        becomes(fn -> Probes.send_keys("v", ["ctrl", "alt"]) end, fn ->
          ticks()["lib/gui/new_name.ex"] == true
        end)

        assert counted() =~ "4 of 6 reviewed"
        {:ok, context}
      end
    end

    scenario "going to what is left" do
      when_ "the next unreviewed file is asked for", context do
        show!("lib/calc.ex")

        becomes(fn -> Probes.send_keys("n", ["ctrl", "alt"]) end, fn ->
          VcsStore.get_state().selected == "lib/vcs/added.ex"
        end)

        await_split!("lib/vcs/added.ex")
        {:ok, context}
      end

      then_ "it goes round, and says when there is none", context do
        becomes(fn -> Probes.send_keys("n", ["ctrl", "alt"]) end, fn ->
          VcsStore.get_state().selected == "lib/calc.ex"
        end)

        await_split!("lib/calc.ex")

        for path <- ["lib/calc.ex", "lib/vcs/added.ex"],
            do: becomes(fn -> tick(path) end, fn -> ticks()[path] == true end)

        assert counted() =~ "6 of 6 reviewed"
        Probes.send_keys("n", ["ctrl", "alt"])
        assert wait_until(fn -> Query.text_visible?("Every file is reviewed") end)
        {:ok, context}
      end
    end

    scenario "a file changes after it was reviewed" do
      when_ "somebody else writes to it", context do
        path = "lib/vcs/added.ex"

        becomes(
          fn ->
            ScratchRepo.write(context.scratch, path, "defmodule Added do\n  :more\nend\n")
          end,
          fn -> ticks()[path] == :mixed end
        )

        {:ok, context}
      end

      then_ "its tick has gone, and the editor says so", context do
        assert counted() =~ "5 of 6 reviewed · 1 changed since"
        assert row("lib/vcs/added.ex").sublabel == "lib/vcs · changed since reviewed"
        assert wait_until(fn -> Query.text_visible?("added.ex changed since you reviewed it") end)
        # It is the one left to look at.
        Probes.send_keys("n", ["ctrl", "alt"])
        await_split!("lib/vcs/added.ex")
        {:ok, context}
      end

      then_ "put back as it was, it is reviewed; ticked again, it is so as it is now", context do
        path = "lib/vcs/added.ex"

        becomes(
          fn -> ScratchRepo.write(context.scratch, path, "defmodule Added do\nend\n") end,
          fn -> ticks()[path] == true end
        )

        becomes(
          fn -> ScratchRepo.write(context.scratch, path, "defmodule Added do\n  :two\nend\n") end,
          fn -> ticks()[path] == :mixed end
        )

        becomes(fn -> tick(path) end, fn -> ticks()[path] == true end)
        {:ok, context}
      end

      then_ "with unsaved text there is nothing on disk to tick", context do
        becomes(fn -> tick("lib/calc.ex") end, fn -> ticks()["lib/calc.ex"] == false end)
        show!("lib/calc.ex")
        Probes.send_text("t")
        assert wait_until(fn -> root_state().active_buf.dirty? end)
        tick("lib/calc.ex")
        assert wait_until(fn -> Query.text_visible?("Save calc.ex before ticking it") end)
        assert ticks()["lib/calc.ex"] == false
        show!("lib/calc.ex")
        Probes.send_keys("z", ["ctrl"])
        assert wait_until(fn -> not root_state().active_buf.dirty? end)
        becomes(fn -> tick("lib/calc.ex") end, fn -> ticks()["lib/calc.ex"] == true end)
        {:ok, context}
      end
    end

    scenario "hiding what is reviewed" do
      when_ "the header's Hide is clicked with two files left", context do
        for path <- ["lib/vcs/added.ex", "notes.txt"],
            do: becomes(fn -> tick(path) end, fn -> ticks()[path] == false end)

        becomes(fn -> click_name("row_pane_header_hide_reviewed") end, fn ->
          row_ids() == ["lib/vcs/added.ex", "notes.txt"]
        end)

        {:ok, context}
      end

      then_ "the count stays, and the menu says it is on", context do
        assert counted() =~ "4 of 6 reviewed"
        assert menu_item(:vcs, "vcs_hide_reviewed").checked?
        {:ok, context}
      end

      then_ "a file ticked now goes out of the list, and the next one is after it", context do
        show!("lib/vcs/added.ex")

        becomes(fn -> Probes.send_keys("v", ["ctrl", "alt"]) end, fn ->
          row_ids() == ["notes.txt"]
        end)

        # Still on show: nothing is taken from under the reader.
        assert VcsStore.get_state().selected == "lib/vcs/added.ex"
        Probes.send_keys("page_down", ["alt"])
        await_split!("notes.txt")
        {:ok, context}
      end

      then_ "with all of them hidden the list says so, and how to see them", context do
        becomes(fn -> tick("notes.txt") end, fn -> row_ids() == [] end)
        assert Query.text_visible?("Every file is reviewed.")

        becomes(fn -> click_name("row_pane_header_show_reviewed") end, fn ->
          row_ids() == fixture_paths()
        end)

        refute menu_item(:vcs, "vcs_hide_reviewed").checked?
        {:ok, context}
      end
    end

    scenario "leaving, and starting again" do
      then_ "the ticks are there after the mode was left", context do
        before = ticks()
        leave!()
        enter_branches!()
        assert ticks() == before
        {:ok, context}
      end

      then_ "and after another folder was used, for they are read from disk", context do
        before = ticks()
        leave!()
        other = ScratchRepo.create!()
        ScratchRepo.commit_files(other, %{"a.txt" => "a\n"}, "one")
        VcsStore.enter(other.path)

        assert wait_until(fn ->
                 match?(%{root: root} when root == other.path, VcsStore.get_state().repo)
               end)

        settle()
        assert root_state().vcs.reviews == %{}
        VcsStore.leave()
        assert wait_until(fn -> not root_state().vcs.active? end)
        ScratchRepo.cleanup(other)
        enter_branches!()
        assert ticks() == before
        {:ok, context}
      end

      then_ "nothing of it was written to the repository", context do
        assert ScratchRepo.git!(context.scratch, ["stash", "list"]) == ""
        assert ScratchRepo.git!(context.scratch, ["for-each-ref", "refs/quillex"]) == ""
        assert ScratchRepo.git!(context.scratch, ["diff", "--cached", "--name-only"]) == ""
        # The fixture's own, and what this spex wrote.
        assert ScratchRepo.git!(context.scratch, ["status", "--porcelain"]) ==
                 " M lib/vcs/added.ex\n?? notes.txt\n"

        leave!()
        {:ok, context}
      end
    end

    scenario "against the last commit" do
      then_ "a tick stays with a file that is staged", context do
        enter_branches!()
        start_staging!()

        # Ticked in the other comparison, where it was the same change.
        assert ticks()[{:unstaged, "notes.txt"}] == true

        becomes(fn -> click_action(:stage, "notes.txt", :unstaged) end, fn ->
          ticks()[{:staged, "notes.txt"}] == true
        end)

        # A section has no box.
        assert ticks()[{:section, :staged}] == nil
        leave!()
        VcsStore.set_base(nil)
        {:ok, context}
      end
    end
  end
end
