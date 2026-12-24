defmodule Quillex.VcsStagedSectionsSpex do
  @moduledoc """
  A file with all that was done to it since the last commit, in one view: what is
  staged of it keeps its place and has a colour and a sign of its own. A commit
  takes that and no more.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  @story Enum.map(1..60, &"line #{&1}")

  # Line 10 is another one, three come after 20, and 40 is gone.
  @now Enum.flat_map(1..60, fn
         10 -> ["line ten"]
         20 -> ["line 20", "a", "b", "c"]
         40 -> []
         n -> ["line #{n}"]
       end)

  setup_all do
    scratch = start!()
    ScratchRepo.commit_files(scratch, %{"story.txt" => text(@story)}, "Story")
    ScratchRepo.write(scratch, "story.txt", text(@now))
    ScratchRepo.write(scratch, "fresh.txt", "not tracked\n")
    {:ok, scratch: scratch}
  end

  defp text(lines), do: Enum.join(lines, "\n") <> "\n"
  defp staged(context), do: ScratchRepo.staged(context.scratch, "story.txt")
  defp press(key), do: Probes.send_keys(key, ["ctrl", "alt"])
  defp right, do: working().decorations
  defp left, do: base().decorations
  defp areas, do: DiffStore.get_state().areas
  defp message, do: root_state().status_message

  defp buttons(line),
    do: Enum.find(section_buttons(), &(&1.value == line)).buttons |> Enum.map(& &1.id)

  defp labels(placed), do: Enum.map(placed.buttons, & &1.label)

  # What the index holds, and the sections of the view after it.
  defp becomes(context, lines, areas, fun) do
    fun.()
    assert wait_until(fn -> staged(context) == text(lines) end), inspect(message())
    assert wait_until(fn -> areas() == areas end), inspect(areas())
    settle()
  end

  defp at(line) do
    {:ok, _} = Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {line, 1}})
    assert wait_until(fn -> working().cursor == {line, 1} end)
    settle()
  end

  # As `git add -p` leaves it.
  defp in_index(context, lines) do
    ScratchRepo.write(context.scratch, ".git/in_index", text(lines))

    id =
      ScratchRepo.git!(context.scratch, ["hash-object", "-w", ".git/in_index"]) |> String.trim()

    ScratchRepo.git!(context.scratch, ["update-index", "--cacheinfo", "100644,#{id},story.txt"])
  end

  spex "Staged sections" do
    scenario "one of three, with its button" do
      given_ "the file, with nothing staged", context do
        enter!()
        start_staging!()
        click_row("story.txt", :unstaged)
        await_split!("story.txt")
        assert areas() == [:unstaged, :unstaged, :unstaged]
        assert says(:base_header) =~ "Last commit ("
        for line <- [10, 21, 43], do: assert(buttons(line) == [:stage, :discard])
        {:ok, context}
      end

      then_ "it takes the staged colour and sign where it is, and nothing moves", context do
        at(12)
        {x, y} = point_in(:buffer_pane)
        Probes.send_scroll(0, -4, x, y)
        assert wait_until(fn -> place() |> elem(0) > 0 end)
        settle()
        before = place()
        only = List.insert_at(@story, 20, ["a", "b", "c"]) |> List.flatten()

        becomes(context, only, [:unstaged, :staged, :unstaged], fn ->
          click_section(:stage, 21)
        end)

        assert place() == before

        # It says so in a word too, and the others still offer to be.
        said =
          for b <- section_buttons(), into: %{}, do: {b.value, {b.tag && b.tag.label, labels(b)}}

        assert said[21] == {"Staged", ["Unstage"]}
        assert said[10] == {nil, ["Stage", "Discard"]}

        assert Map.take(right().line_bg, [10, 21, 22, 23]) ==
                 %{10 => :changed, 21 => :staged, 22 => :staged, 23 => :staged}

        assert Map.take(right().marks, [10, 21]) == %{10 => "~", 21 => "✓"}
        assert left().line_bg == %{10 => :changed, 40 => :removed}
        assert buttons(21) == [:unstage]
        assert buttons(10) == [:stage, :discard]
        at(22)
        assert says(:working_header) =~ "change 2 of 3, staged"
        {:ok, context}
      end

      then_ "unstaged it is as it was, and the keys do the same", context do
        becomes(context, @story, [:unstaged, :unstaged, :unstaged], fn ->
          click_section(:unstage, 21)
        end)

        assert right().line_bg[21] == :added

        # What is gone is staged from the place where it was.
        at(43)

        becomes(context, List.delete_at(@story, 39), [:unstaged, :unstaged, :staged], fn ->
          press("s")
        end)

        assert left().line_bg[40] == :staged and left().marks[40] == "✓"
        press("s")
        assert wait_until(fn -> Query.text_visible?("This is staged already") end)
        press("k")
        assert wait_until(fn -> Query.text_visible?("Unstage it first") end)
        settle()

        becomes(context, @story, [:unstaged, :unstaged, :unstaged], fn -> press("u") end)
        {:ok, context}
      end

      then_ "a commit takes that one, and the others are still to be staged", context do
        only = List.replace_at(@story, 9, "line ten")

        becomes(context, only, [:staged, :unstaged, :unstaged], fn ->
          click_section(:stage, 10)
        end)

        press("c")
        assert wait_until(fn -> root_state().keyboard_owner == :commit_box end)
        Probes.send_text("Ten in words")
        assert wait_until(fn -> child_state(:commit_box).text == "Ten in words" end)
        settle()
        Probes.send_keys("enter", ["ctrl"])
        assert wait_until(fn -> areas() == [:unstaged, :unstaged] end), inspect(message())
        settle()

        assert ScratchRepo.git!(context.scratch, ["show", "HEAD:story.txt"]) == text(only)
        assert ScratchRepo.git!(context.scratch, ["log", "-1", "--format=%s"]) =~ "Ten in words"
        assert ScratchRepo.git!(context.scratch, ["diff", "--cached", "--name-only"]) == ""
        left = ScratchRepo.git!(context.scratch, ["diff", "-U0", "story.txt"])
        assert left =~ "+a\n+b\n+c\n" and left =~ "-line 40\n"
        assert File.read!(ScratchRepo.path(context.scratch, "story.txt")) == text(@now)
        # Back again, for the rest.
        ScratchRepo.git!(context.scratch, ["reset", "-q", "HEAD~1"])
        assert wait_until(fn -> length(areas()) == 3 end)
        settle()
        {:ok, context}
      end
    end

    scenario "only some lines" do
      then_ "the selected one is staged, and stands between its neighbours", context do
        # From the box of the message, back to the text.
        {x, y} = point_in(:buffer_pane)
        Probes.click(x, y)
        assert wait_until(fn -> root_state().keyboard_owner == :buffer end)
        at(22)
        Probes.send_keys("end", ["shift"])
        assert wait_until(fn -> working().selection != nil end)
        settle()

        becomes(
          context,
          List.insert_at(@story, 20, "b"),
          [:unstaged, :unstaged, :staged, :unstaged, :unstaged],
          fn -> press("s") end
        )

        assert Map.take(right().line_bg, [21, 22, 23]) ==
                 %{21 => :added, 22 => :staged, 23 => :added}

        {:ok, context}
      end

      then_ "and is what a commit would take: the row under Staged shows that", context do
        click_row("story.txt", :staged)
        assert wait_until(fn -> working().read_only end)
        settle()
        assert says(:working_header) =~ "What will be committed · story.txt"
        assert working().lines == List.insert_at(@story, 20, "b") ++ [""]
        assert right().line_bg == %{21 => :added}
        click_row("story.txt", :unstaged)
        assert wait_until(fn -> length(areas()) == 5 and not working().read_only end)
        await_split!("story.txt")
        {:ok, context}
      end

      then_ "selected again it is unstaged by itself", context do
        at(21)
        for _ <- 1..3, do: Probes.send_keys("down", ["shift"])
        assert wait_until(fn -> working().selection != nil end)
        settle()

        becomes(context, @story, [:unstaged, :unstaged, :unstaged], fn -> press("u") end)
        {:ok, context}
      end
    end

    scenario "somebody else's index, and more typing" do
      then_ "what was staged in a terminal is staged here", context do
        index = @story |> List.replace_at(9, "line ten") |> List.insert_at(20, "c")

        becomes(context, index, [:staged, :unstaged, :staged, :unstaged], fn ->
          in_index(context, index)
        end)

        assert Map.take(right().line_bg, [10, 21, 22, 23]) ==
                 %{10 => :staged, 21 => :added, 22 => :added, 23 => :staged}

        {:ok, context}
      end

      then_ "a staged line that is edited again is both, and each side says its own", context do
        at(10)
        Probes.send_text("x")
        assert wait_until(fn -> hd(areas()) == :partly end)
        settle()
        assert left().line_bg[10] == :staged
        assert right().line_bg[10] == :changed
        assert buttons(10) == [:stage, :unstage]
        assert says(:working_header) =~ "partly staged"
        Probes.send_keys("z", ["ctrl"])
        assert wait_until(fn -> hd(areas()) == :staged end)
        # Lines above move what is staged along with its text.
        Probes.send_keys("home", ["ctrl"])
        Probes.send_text("n")
        Probes.send_keys("enter", [])
        assert wait_until(fn -> right().line_bg[11] == :staged end)
        for _ <- 1..2, do: Probes.send_keys("z", ["ctrl"])
        assert wait_until(fn -> hd(working().lines) == "line 1" end), inspect(working().lines)
        assert wait_until(fn -> right().line_bg[10] == :staged end)
        settle()
        {:ok, context}
      end

      then_ "staged text that is gone from the file still has its place and its button",
            context do
        index = List.insert_at(@story, 5, "staged and gone")

        becomes(context, index, [:partly, :unstaged, :unstaged, :unstaged], fn ->
          in_index(context, index)
        end)

        assert left().fill[6] == 1 and right().fill[6] == 1
        assert buttons(6) == [:stage, :unstage]

        becomes(context, @story, [:unstaged, :unstaged, :unstaged], fn ->
          click_section(:unstage, 6)
        end)

        leave!()
        {:ok, context}
      end
    end

    scenario "a file that is new" do
      then_ "part of it can be staged, and the rest is told from it", context do
        enter!()
        click_row("fresh.txt", :unstaged)
        await_split!("fresh.txt")
        Probes.send_keys("end", ["ctrl"])
        Probes.send_text("two")
        Probes.send_keys("s", ["ctrl"])
        assert wait_until(fn -> not root_state().active_buf.dirty? end)
        assert wait_until(fn -> right() != nil and map_size(right().line_bg) == 2 end)
        at(1)
        Probes.send_keys("end", ["shift"])
        assert wait_until(fn -> working().selection != nil end)
        settle()
        press("s")

        assert wait_until(fn -> areas() == [:staged, :unstaged] end),
               inspect({areas(), message()})

        settle()
        assert right().line_bg == %{1 => :staged, 2 => :added}
        assert "fresh.txt" in listed(:staged) and "fresh.txt" in listed(:unstaged)
        assert VcsStore.get_state().area == :unstaged
        leave!()
        {:ok, context}
      end
    end
  end

  # Where the reader is, and how much there is to read.
  defp place do
    {working().scroll.offset_y, base().scroll.offset_y, working().cursor, length(working().lines),
     length(base().lines)}
  end
end
