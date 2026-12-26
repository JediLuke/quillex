defmodule Quillex.VcsCommitSpex do
  @moduledoc """
  The box at the foot of the list: a message of several lines, how many files are
  staged, and what came of the commit, whatever a hook had to say about it.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{VcsStore, ViewStore}
  alias Quillex.RootScene.Renderizer
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    scratch = start!()
    ScratchRepo.write(scratch, "README.md", "# Changed\n")
    ScratchRepo.write(scratch, "same.txt", "another text\n")
    {:ok, scratch: scratch}
  end

  defp box do
    case Scenic.Scene.child(root_scene(), :commit_box) do
      {:ok, [pid]} -> :sys.get_state(pid, 30_000).assigns.state
      _none -> nil
    end
  end

  # Both what the box has and what the field in it shows.
  defp field do
    {:ok, [box]} = Scenic.Scene.child(root_scene(), :commit_box)
    {:ok, [pid]} = Scenic.Scene.child(:sys.get_state(box, 30_000), :commit_message)
    :sys.get_state(pid, 30_000).assigns.state
  end

  defp typed!(text) do
    assert wait_until(fn -> box().text == text end),
           inspect({box().text, Map.take(field(), [:lines, :focused, :cursor, :input_mode])})

    assert Enum.join(field().lines, "\n") == text
  end

  defp to_box! do
    Probes.send_keys("c", ["ctrl", "alt"])
    assert wait_until(fn -> root_state().keyboard_owner == :commit_box and box().focused end)
    settle()
  end

  defp commit!, do: Probes.send_keys("enter", ["ctrl"])

  defp log(context, format),
    do: context.scratch |> ScratchRepo.git!(["log", "-1", "--format=#{format}"]) |> String.trim()

  defp outcome!(ok?) do
    assert wait_until(fn ->
             match?(%{action: :commit, ok?: ^ok?}, VcsStore.get_state().outcome)
           end),
           inspect(VcsStore.get_state().outcome)

    settle()
    VcsStore.get_state().outcome
  end

  spex "The commit box" do
    scenario "where it is" do
      then_ "not in a comparison with a branch", context do
        enter!()
        Quillex.VCS.Trust.trust(scratch_root!())
        VcsStore.show(:branches)
        settle()
        assert box() == nil
        assert Renderizer.editor_layout(root_state()).commit_box == nil
        {:ok, context}
      end

      then_ "its key goes to the comparison with HEAD, and into it", context do
        to_box!()
        assert VcsStore.get_state().comparison.base == "HEAD"
        assert wait_until(fn -> VcsStore.get_state().staging != nil end)
        settle()
        layout = Renderizer.editor_layout(root_state())
        assert child_state(:changes_pane).frame == layout.side_pane
        assert layout.commit_box.pin.y == layout.side_pane.pin.y + layout.side_pane.size.height
        assert root_state().keyboard_owner == :commit_box
        # Here for this once; from now on it is one of the settings.
        commit_section(true)
        assert box() != nil and root_state().keyboard_owner == :commit_box
        {:ok, context}
      end
    end

    scenario "writing" do
      then_ "what is typed is in the message, and not in the document", context do
        document = working().lines
        Probes.send_text("Say what changed")
        typed!("Say what changed")
        for _ <- 1..2, do: Probes.send_keys("enter", [])
        Probes.send_text("And why.")
        typed!("Say what changed\n\nAnd why.")
        assert working().lines == document
        {:ok, context}
      end

      then_ "with nothing staged it says so, and keeps the message", context do
        commit!()
        assert outcome!(false).message =~ "Nothing is staged"
        assert box().text == "Say what changed\n\nAnd why."
        assert Query.text_visible?("Nothing is staged")
        {:ok, context}
      end

      then_ "Escape goes to the list, and the message waits", context do
        Probes.send_keys("escape", [])
        assert wait_until(fn -> root_state().keyboard_owner == :side_pane end)
        settle()
        refute box().focused
        leave!()
        assert box() == nil
        enter!()
        settle()
        assert box().text == "Say what changed\n\nAnd why."
        {:ok, context}
      end

      then_ "it counts the files that are staged", context do
        assert box().label == "Commit"
        click_action(:stage, "README.md", :unstaged)
        assert wait_until(fn -> box().label == "Commit 1 file" end)
        # The rows move up as the first one goes: not until they have.
        settle()
        click_action(:stage, "notes.txt", :unstaged)
        assert wait_until(fn -> box().label == "Commit 2 files" end)
        settle()
        {:ok, context}
      end
    end

    scenario "a hook that says no" do
      then_ "nothing is lost, and what it said is there to read", context do
        lines = Enum.map_join(1..30, "\n", &"echo 'finding #{&1}' >&2")
        ScratchRepo.hook(context.scratch, "pre-commit", lines <> "\nexit 1\n")
        head = ScratchRepo.head(context.scratch)

        click_name("commit_button")
        outcome = outcome!(false)
        assert outcome.detail =~ "finding 30"
        assert ScratchRepo.head(context.scratch) == head
        assert box().text == "Say what changed\n\nAnd why."
        assert listed(:staged) == ["notes.txt", "README.md"]
        assert Query.text_visible?("Not committed")
        Process.sleep(500)
        Probes.take_screenshot("343_hook")

        click_name("commit_output")
        assert wait_until(fn -> root_state().active_buf.name == "Commit output" end)
        settle()
        assert "finding 30" in working().lines
        assert root_state().active_buf.read_only?
        {:ok, context}
      end
    end

    scenario "committing" do
      then_ "Ctrl+Enter commits, message and all, and the list empties", context do
        ScratchRepo.hook(context.scratch, "pre-commit", "exit 0\n")

        for theme <- [:high_contrast, :alchemical_dark] do
          ViewStore.set_theme(theme)
          assert wait_until(fn -> root_state().theme == theme end)
          to_box!()
          Process.sleep(500)
          Probes.take_screenshot("343_box_#{theme}")
        end

        commit!()
        assert outcome!(true).message =~ "Say what changed"
        assert log(context, "%B") == "Say what changed\n\nAnd why."
        assert log(context, "%an <%ae>") == "Scratch Author <author@example.invalid>"
        assert wait_until(fn -> listed(:staged) == [] end)
        settle()
        assert listed(:unstaged) == ["same.txt"]
        assert box().text == ""
        assert box().label == "Commit"
        assert compared() =~ "HEAD " <> log(context, "%h")
        assert Query.text_visible?("Committed")
        Process.sleep(500)
        Probes.take_screenshot("343_committed")
        {:ok, context}
      end

      then_ "an empty message is refused", context do
        click_action(:stage, "same.txt", :unstaged)
        assert wait_until(fn -> listed(:staged) == ["same.txt"] end)
        settle()
        to_box!()
        commit!()
        assert outcome!(false).message =~ "Write a commit message first"
        assert listed(:staged) == ["same.txt"]
        {:ok, context}
      end

      then_ "to amend, the last message is there to be changed", context do
        count = context.scratch |> ScratchRepo.git!(["rev-list", "--count", "HEAD"])
        click_name("commit_amend")
        typed!("Say what changed\n\nAnd why.")
        assert box().label == "Amend last commit"
        # Taken back, the borrowed message goes with it.
        click_name("commit_amend")
        typed!("")
        assert wait_until(fn -> box().label == "Commit 1 file" end)
        click_name("commit_amend")
        typed!("Say what changed\n\nAnd why.")
        Probes.send_text(" Twice.")
        typed!("Say what changed\n\nAnd why. Twice.")
        commit!()
        assert wait_until(fn -> listed(:staged) == [] end)
        settle()
        assert log(context, "%B") == "Say what changed\n\nAnd why. Twice."
        assert ScratchRepo.git!(context.scratch, ["rev-list", "--count", "HEAD"]) == count
        assert ScratchRepo.git!(context.scratch, ["status", "--porcelain"]) == ""
        assert box().text == ""
        refute VcsStore.get_state().amend
        {:ok, context}
      end

      then_ "with everything committed both parts are empty, and a message can still be written",
            context do
        assert files() == [] and count(:staged) == "0" and count(:unstaged) == "0"
        assert box() != nil
        {:ok, context}
      end
    end

    scenario "going elsewhere" do
      then_ "with another base the box goes, and the keyboard is not lost with it", context do
        to_box!()
        VcsStore.set_base("main")
        settle()
        assert wait_until(fn -> box() == nil end)
        assert root_state().keyboard_owner == :side_pane
        leave!()
        assert root_state().keyboard_owner == :buffer
        {:ok, context}
      end

      then_ "outside the mode its key does nothing", context do
        Probes.send_keys("c", ["ctrl", "alt"])
        settle()
        refute VcsStore.get_state().active?
        assert box() == nil
        assert root_state().keyboard_owner == :buffer
        {:ok, context}
      end
    end
  end
end
