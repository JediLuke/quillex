defmodule Quillex.VcsBlameCommitSpex do
  @moduledoc """
  From a line to the commit it is from, side by side with the one before, and
  back; and on, from what was there before it, through the file's history.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{BlameStore, VcsStore}
  alias Quillex.RootScene.Renderizer
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}
  alias ScenicWidgets.TextField.{Annotations, State}

  setup_all do
    scratch = start!()
    text = &Enum.map_join(1..80, "\n", fn n -> if n == 60, do: &1, else: "row #{n}" end)

    ids =
      for n <- 1..4,
          do:
            ScratchRepo.commit_files(
              scratch,
              %{"sub/story.txt" => text.("told #{n}")},
              "Told #{n}"
            )

    ScratchRepo.write(scratch, "sub/story.txt", text.("told 4") <> "\nnot yet")
    {:ok, scratch: scratch, ids: ids}
  end

  defp key(pane, line) do
    annotations = child_state(pane).annotations
    annotations && Annotations.at(annotations, line)
  end

  defp go_to(pane, line) do
    Scenic.Scene.put_child(root_scene(), pane, {:go_to, {line, 1}})
    assert wait_until(fn -> elem(child_state(pane).cursor, 0) == line end)
  end

  defp await_blame!(pane, line, id) do
    assert wait_until(fn -> key(pane, line) == id end), inspect(child_state(pane).annotations)
    BlameStore.await_idle()
    settle()
  end

  defp await_commit!(id) do
    assert wait_until(fn ->
             match?(%{id: ^id}, VcsStore.get_state().comparison.right) and
               match?(%{right: %{revision: %{id: ^id}}, state: :ready}, root_state().diff)
           end),
           inspect({VcsStore.get_state().comparison, root_state().diff})

    await_split!("sub/story.txt")
  end

  defp click_note(line) do
    %{pin: %{point: {x, y}}} = Renderizer.editor_layout(root_state()).buffer_pane
    size = State.line_height(working())
    row = display_row(working(), line) - 1
    Probes.send_mouse_click(x + 30, y + row * size - working().scroll.offset_y + size / 2)
  end

  spex "From a line to its commit" do
    scenario "there and back" do
      given_ "a file with a history, blamed", context do
        enter!()
        VcsStore.set_base("HEAD")
        assert wait_until(fn -> VcsStore.get_state().staging != nil end)
        settle()
        show!("sub/story.txt")
        [_, _, _, last] = context.ids
        # On no change of either comparison, for Back to be told from both.
        go_to(:buffer_pane, 50)
        Probes.send_keys("b", ["ctrl", "alt"])
        await_blame!(:buffer_pane, 60, last)
        {:ok, Map.put(context, :tab, root_state().active_buf.uuid)}
      end

      when_ "the note of a line is clicked", context do
        [_, _, _, last] = context.ids
        click_note(60)
        await_commit!(last)
        {:ok, context}
      end

      then_ "what the commit did is on show, at that line", context do
        assert row_ids() == ["sub/story.txt"]
        assert Enum.at(base().lines, 59) == "told 3"
        assert Enum.at(working().lines, 59) == "told 4"
        assert wait_until(fn -> working().cursor == {60, 1} end)
        # It says which it is, once.
        name = String.slice(List.last(context.ids), 0, 7)
        assert String.starts_with?(says(:working_header), "#{name} · story.txt")
        assert Enum.any?(header(), &(&1 =~ "Told 4"))
        assert hd(header()) =~ "Back to"
        {:ok, context}
      end

      then_ "Back is what it was before", context do
        click_name("row_pane_header_back")

        assert wait_until(fn ->
                 VcsStore.get_state().staging != nil and
                   root_state().active_buf.uuid == context.tab
               end)

        await_split!("sub/story.txt")
        await_blame!(:buffer_pane, 60, List.last(context.ids))
        assert working().cursor == {50, 1}
        refute hd(header()) =~ "Back to"
        {:ok, context}
      end
    end

    scenario "through the history" do
      when_ "what was before the line's commit is asked for", context do
        [_, _, third, last] = context.ids
        go_to(:buffer_pane, 60)
        Probes.send_keys("p", ["ctrl", "alt"])
        await_commit!(last)
        await_blame!(:base_pane, 60, third)
        {:ok, context}
      end

      then_ "the old text is blamed, with the caret at the line, and so on back", context do
        [first, second, third, _last] = context.ids
        assert wait_until(fn -> elem(base().cursor, 0) == 60 end)
        assert root_state().keyboard_owner == :base_pane
        Probes.send_keys("p", ["ctrl", "alt"])
        await_commit!(third)
        await_blame!(:base_pane, 60, second)
        assert wait_until(fn -> elem(base().cursor, 0) == 60 end)
        Probes.send_keys("p", ["ctrl", "alt"])
        await_commit!(second)
        await_blame!(:base_pane, 60, first)
        {:ok, context}
      end

      then_ "to where the file starts", context do
        [first | _] = context.ids
        assert wait_until(fn -> elem(base().cursor, 0) == 60 end)
        Probes.send_keys("p", ["ctrl", "alt"])
        await_commit!(first)
        assert says(:base_header) =~ "Not in"
        # There is nothing older to blame.
        await_blame!(:buffer_pane, 60, first)
        {:ok, context}
      end

      then_ "and each Back is one step", context do
        [_, second, third, last] = context.ids

        for id <- [second, third, last] do
          click_name("row_pane_header_back")
          await_commit!(id)
        end

        click_name("row_pane_header_back")
        assert wait_until(fn -> VcsStore.get_state().staging != nil end)
        await_split!("sub/story.txt")
        assert VcsStore.get_state().back == nil
        {:ok, context}
      end
    end

    scenario "where there is nothing to open" do
      then_ "a line that is not committed says so", context do
        await_blame!(:buffer_pane, 60, List.last(context.ids))
        go_to(:buffer_pane, 81)
        assert wait_until(fn -> root_state().keyboard_owner == :buffer end) or grab()
        Probes.send_keys("o", ["ctrl", "alt"])
        assert wait_until(fn -> Query.text_visible?("This line is not committed yet") end)
        assert VcsStore.get_state().back == nil
        {:ok, context}
      end

      then_ "without blame there is no line to ask about", context do
        Probes.send_keys("b", ["ctrl", "alt"])
        assert wait_until(fn -> working().annotations == nil end)
        assert menu_item(:vcs, "vcs_open_commit") == nil
        Probes.send_keys("o", ["ctrl", "alt"])
        assert wait_until(fn -> Query.text_visible?("Turn on Blame first") end)
        {:ok, context}
      end

      then_ "the first commit of all has none before it", context do
        {:ok, ref} =
          Quillex.Buffer.open(%{filepath: ScratchRepo.path(context.scratch, "same.txt")})

        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        Probes.send_keys("b", ["ctrl", "alt"])
        assert wait_until(fn -> is_binary(key(:buffer_pane, 1)) end)
        BlameStore.await_idle()
        Probes.send_keys("o", ["ctrl", "alt"])
        assert wait_until(fn -> Query.text_visible?("is the first commit") end)
        leave!()
        VcsStore.set_base(nil)
        {:ok, context}
      end
    end
  end

  defp grab do
    Probes.send_keys("f6", [])
    wait_until(fn -> root_state().keyboard_owner == :buffer end)
  end
end
