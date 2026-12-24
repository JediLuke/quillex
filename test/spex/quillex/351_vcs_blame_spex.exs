defmodule Quillex.VcsBlameSpex do
  @moduledoc """
  Who last changed each line, beside the text: asked for with a key, moving with
  what is typed, with the commit's message on hover, and gone when the mode is.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{BlameStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.Git.Exec
  alias ScenicMcp.Probes
  alias ScenicWidgets.TextField.{Annotations, State}

  setup_all do
    scratch = start!()
    [branch, start] = String.split(ScratchRepo.git!(scratch, ["log", "--format=%H"]))
    {:ok, scratch: scratch, branch: branch, start: start}
  end

  defp blamed(pane \\ :buffer_pane), do: child_state(pane).annotations

  # What the column says of a line.
  defp says_of(line, pane \\ :buffer_pane) do
    annotations = blamed(pane)

    case annotations && Annotations.at(annotations, line) do
      nil -> nil
      key -> annotations.notes[key].text
    end
  end

  defp await_blame!(line, start) do
    assert wait_until(fn -> (says_of(line) || "") =~ start end), inspect(blamed())
    BlameStore.await_idle()
    settle()
  end

  defp toggle, do: Probes.send_keys("b", ["ctrl", "alt"])
  defp short(id), do: String.slice(id, 0, 7)

  spex "Blame" do
    scenario "beside the working copy" do
      given_ "a file that two commits have made", context do
        enter_branches!()
        show!("lib/calc.ex")
        assert blamed() == nil
        refute menu_item(:vcs, "vcs_blame").checked?
        assert menu_item(:vcs, "vcs_blame_whitespace") == nil
        {:ok, Map.put(context, :width, working().line_number_width)}
      end

      when_ "blame is asked for", context do
        toggle()
        await_blame!(1, short(context.start))
        {:ok, context}
      end

      then_ "each line has its commit", context do
        assert says_of(99) =~ short(context.start)
        assert says_of(100) =~ short(context.branch)
        assert says_of(101) =~ short(context.branch)
        assert says_of(102) =~ short(context.start)
        assert working().line_number_width > context.width
        # The two sides are still level, and it is only on one.
        assert blamed(:base_pane) == nil
        assert level?()
        assert menu_item(:vcs, "vcs_blame").checked?
        assert menu_item(:vcs, "vcs_blame_whitespace").enabled?
        {:ok, context}
      end

      then_ "what is typed is not committed, at once, and what is below moves", context do
        show!("lib/calc.ex")
        Scenic.Scene.put_child(root_scene(), :buffer_pane, {:go_to, {50, 1}})
        assert wait_until(fn -> working().cursor == {50, 1} end)
        calls = :sys.get_state(BlameStore).kept
        Probes.send_text("x")
        Probes.send_keys("enter", [])
        assert wait_until(fn -> says_of(51) =~ "Not committed" end)
        BlameStore.await_idle()
        settle()
        assert says_of(49) =~ short(context.start)
        assert says_of(50) =~ "Not committed"
        assert says_of(101) =~ short(context.branch)
        # And the history has not been read again.
        assert :sys.get_state(BlameStore).kept == calls
        Probes.send_keys("z", ["ctrl"])
        Probes.send_keys("z", ["ctrl"])
        assert wait_until(fn -> not root_state().active_buf.dirty? end)
        await_blame!(50, short(context.start))
        {:ok, context}
      end

      then_ "resting on a note shows what the commit said", context do
        Scenic.Scene.put_child(root_scene(), :buffer_pane, {:go_to, {100, 1}})
        assert wait_until(fn -> working().cursor == {100, 1} end)
        settle()

        %{pin: %{point: {x, y}}} =
          Quillex.RootScene.Renderizer.editor_layout(root_state()).buffer_pane

        row = display_row(working(), 100) - 1
        size = State.line_height(working())
        top = y + row * size - working().scroll.offset_y + size / 2
        Probes.send_mouse_move(x + 30, top)
        assert wait_until(fn -> working().annotation_tip != nil end)
        tip = blamed().notes[working().annotation_hover].tip
        assert hd(tip) == "What the branch did"
        assert List.last(tip) == context.branch
        Probes.send_mouse_move(x + 400, top)
        assert wait_until(fn -> working().annotation_tip == nil end)
        {:ok, context}
      end

      then_ "with line numbers off they are there for it, and only for it", context do
        Quillex.RadixCache.ViewStore.toggle_line_numbers()
        assert wait_until(fn -> not root_state().show_line_numbers end)
        settle()
        assert working().show_line_numbers
        toggle()
        assert wait_until(fn -> blamed() == nil end)
        settle()
        refute working().show_line_numbers
        Quillex.RadixCache.ViewStore.toggle_line_numbers()
        assert wait_until(fn -> root_state().show_line_numbers end)
        settle()
        assert working().line_number_width == context.width
        {:ok, context}
      end
    end

    scenario "beside other documents" do
      then_ "the base, when the keyboard is there", context do
        Probes.send_keys("f6", [])
        assert wait_until(fn -> root_state().keyboard_owner == :base_pane end)
        toggle()
        assert wait_until(fn -> (says_of(100, :base_pane) || "") =~ short(context.start) end)
        assert blamed() == nil
        Probes.send_keys("f6", [])
        assert wait_until(fn -> root_state().keyboard_owner == :buffer end)
        # To the other side, and off there.
        toggle()
        await_blame!(100, short(context.branch))
        assert blamed(:base_pane) == nil
        {:ok, context}
      end

      then_ "a file that did not change, alone in the editor", context do
        {:ok, ref} =
          Quillex.Buffer.open(%{filepath: ScratchRepo.path(context.scratch, "same.txt")})

        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        await_blame!(1, short(context.start))
        assert blamed().runs == [{1, 200, context.start}]
        {:ok, context}
      end

      then_ "one that is not under version control, and one that is no file", context do
        show!("notes.txt")
        await_blame!(1, "Not committed")
        Probes.send_keys("n", ["ctrl"])
        await_blame!(1, "Not in this project")
        {:ok, context}
      end

      then_ "leaving the mode takes it away, and coming back does not bring it", context do
        leave!()
        assert wait_until(fn -> blamed() == nil end)
        assert :sys.get_state(BlameStore).following == nil
        calls = Exec.call_count()
        toggle()
        settle()
        assert Exec.call_count() == calls
        assert VcsStore.get_state().blame.pane == nil
        enter_branches!()
        assert blamed() == nil
        leave!()
        {:ok, context}
      end
    end
  end
end
