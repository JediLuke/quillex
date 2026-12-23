defmodule Quillex.VcsDiscardSpex do
  @moduledoc """
  Discarding changes that are not staged: a question that names what will be lost,
  a document that is not left behind, and a way back.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, VcsStore, ViewStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  @story Enum.map(1..40, &"line #{&1}")
  @now @story |> List.replace_at(4, "line five") |> List.insert_at(20, "new")

  setup_all do
    scratch = start!()

    files = %{"story.txt" => text(@story), "gone.txt" => "gone\n", "other.txt" => "other\n"}
    ScratchRepo.commit_files(scratch, files, "Story")
    ScratchRepo.write(scratch, "story.txt", text(@now))
    ScratchRepo.write(scratch, "other.txt", "another\n")
    ScratchRepo.write(scratch, "fresh.txt", "not tracked\n")
    ScratchRepo.delete(scratch, "gone.txt")
    {:ok, scratch: scratch}
  end

  defp text(lines), do: Enum.join(lines, "\n") <> "\n"

  defp on_disk(context, path) do
    case File.read(ScratchRepo.path(context.scratch, path)) do
      {:ok, content} -> content
      {:error, :enoent} -> nil
    end
  end

  defp asked!(words) do
    assert wait_until(fn -> root_state().vcs_prompt != nil end),
           inspect(root_state().status_message)

    settle()
    for word <- words, do: assert(Query.text_visible?(word), word)
  end

  defp answer(action) do
    click_name("vcs_discard_prompt_btn_#{action}")
    assert wait_until(fn -> root_state().vcs_prompt == nil end)
    settle()
  end

  defp disk!(context, path, content) do
    assert wait_until(fn -> on_disk(context, path) == content end),
           inspect({on_disk(context, path), VcsStore.get_state().outcome})

    settle()
  end

  defp undo! do
    assert wait_until(fn -> VcsStore.get_state().undo != nil end)
    settle()
    click_name("row_pane_header_undo_discard")
  end

  spex "Discarding changes" do
    scenario "one change of a file that is open" do
      given_ "the caret in it", context do
        enter!()
        start_staging!()
        click_row("story.txt", :unstaged)
        await_split!("story.txt")
        {:ok, _} = Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {5, 1}})
        assert wait_until(fn -> working().cursor == {5, 1} end)
        settle()
        {:ok, context}
      end

      then_ "it asks, naming what will be lost, and Escape is no", context do
        Probes.send_keys("k", ["ctrl", "alt"])
        asked!(["Discard 2 lines in story.txt?", "Undo Discard"])
        # Nothing behind the question hears a key.
        Probes.send_text("zzz")
        Probes.send_keys("s", ["ctrl", "alt"])
        settle()
        Probes.send_keys("escape", [])
        assert wait_until(fn -> root_state().vcs_prompt == nil end)
        settle()
        assert working().lines == @now ++ [""]
        assert on_disk(context, "story.txt") == text(@now)
        assert listed(:staged) == []
        assert root_state().keyboard_owner == :buffer
        {:ok, context}
      end

      then_ "Enter is no as well: the safe answer is the default", context do
        Probes.send_keys("k", ["ctrl", "alt"])
        asked!([])
        Probes.send_keys("enter", [])
        assert wait_until(fn -> root_state().vcs_prompt == nil end)
        settle()
        assert on_disk(context, "story.txt") == text(@now)
        {:ok, context}
      end

      then_ "yes puts back the lines, on disk and in the open document", context do
        Probes.send_keys("k", ["ctrl", "alt"])
        asked!([])
        answer(:discard)
        kept = List.insert_at(@story, 20, "new")
        disk!(context, "story.txt", text(kept))
        assert wait_until(fn -> working().lines == kept ++ [""] end)
        refute root_state().active_buf.dirty?
        assert DiffStore.get_state().change_count == 1
        {:ok, context}
      end

      then_ "and there is a way back in sight", context do
        assert Enum.any?(header(), &(&1 =~ "Undo"))
        assert menu_item(:vcs, "vcs_undo_discard").enabled?
        undo!()
        disk!(context, "story.txt", text(@now))
        assert wait_until(fn -> working().lines == @now ++ [""] end)
        refute Enum.any?(header(), &(&1 =~ "Undo"))
        refute menu_item(:vcs, "vcs_undo_discard").enabled?
        {:ok, context}
      end

      then_ "the button between the sides asks the same", context do
        click_margin(:discard, 21)
        asked!(["Discard 1 line in story.txt?"])
        answer(:cancel)
        assert on_disk(context, "story.txt") == text(@now)
        {:ok, context}
      end
    end

    scenario "whole files, from the list" do
      then_ "one with changes", context do
        click_action(:discard, "story.txt", :unstaged)
        asked!(["Discard the changes in story.txt?", "+2"])
        answer(:discard)
        disk!(context, "story.txt", text(@story))
        assert wait_until(fn -> working().lines == @story ++ [""] end)
        refute "story.txt" in listed(:unstaged)
        undo!()
        disk!(context, "story.txt", text(@now))
        {:ok, context}
      end

      then_ "one that is not tracked is deleted, its tab with it, and comes back", context do
        click_row("fresh.txt", :unstaged)
        await_split!("fresh.txt")
        click_action(:discard, "fresh.txt", :unstaged)
        asked!(["Delete fresh.txt?", "not tracked"])
        answer(:discard)
        disk!(context, "fresh.txt", nil)
        assert wait_until(fn -> listed(:untracked) == [] end)

        assert wait_until(fn ->
                 not Enum.any?(Quillex.Buffer.list(), &(&1.name =~ "fresh.txt"))
               end)

        undo!()
        disk!(context, "fresh.txt", "not tracked\n")
        assert wait_until(fn -> listed(:untracked) == ["fresh.txt"] end)
        {:ok, context}
      end

      then_ "of one that was deleted it is the deletion that goes", context do
        click_action(:discard, "gone.txt", :unstaged)
        asked!(["Bring back gone.txt?"])
        answer(:discard)
        disk!(context, "gone.txt", "gone\n")
        ScratchRepo.delete(context.scratch, "gone.txt")
        VcsStore.refresh()
        assert wait_until(fn -> "gone.txt" in listed(:unstaged) end)
        settle()
        {:ok, context}
      end

      then_ "with the keys of the list, for the row it is on", context do
        click_row("other.txt", :unstaged)
        await_split!("other.txt")
        # Its own click left the keyboard in the document; back to the list.
        leave!()
        enter!()
        for key <- ["home", "down", "down"], do: Probes.send_keys(key, [])
        settle()
        Probes.send_keys("k", ["ctrl", "alt"])
        asked!(["Discard the changes in other.txt?"])

        for theme <- [:high_contrast, :alchemical_dark] do
          Probes.send_keys("escape", [])
          assert wait_until(fn -> root_state().vcs_prompt == nil end)
          ViewStore.set_theme(theme)
          assert wait_until(fn -> root_state().theme == theme end)
          settle()
          Probes.send_keys("k", ["ctrl", "alt"])
          asked!([])
          Process.sleep(500)
          Probes.take_screenshot("342_question_#{theme}")
        end

        answer(:discard)
        disk!(context, "other.txt", "other\n")
        Process.sleep(500)
        Probes.take_screenshot("342_undo")
        {:ok, context}
      end

      then_ "what has changed since is not written over", context do
        ScratchRepo.write(context.scratch, "other.txt", "by somebody else\n")
        VcsStore.refresh()
        assert wait_until(fn -> "other.txt" in listed(:unstaged) end)
        settle()
        undo!()

        assert wait_until(fn ->
                 match?(%{ok?: false, action: :undo_discard}, VcsStore.get_state().outcome)
               end)

        settle()
        assert Query.text_visible?("other.txt")
        assert on_disk(context, "other.txt") == "by somebody else\n"
        {:ok, context}
      end
    end

    scenario "outside the mode" do
      then_ "nothing is left of it", context do
        leave!()
        refute menu_item(:vcs, "vcs_discard").enabled?
        refute menu_item(:vcs, "vcs_undo_discard").enabled?
        Probes.send_keys("k", ["ctrl", "alt"])
        settle()
        assert root_state().vcs_prompt == nil
        {:ok, context}
      end
    end
  end
end
