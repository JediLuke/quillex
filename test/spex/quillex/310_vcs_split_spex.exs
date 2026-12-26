defmodule Quillex.VcsSplitSpex do
  @moduledoc """
  A changed file as two panes: the base on the left, the working copy on the
  right, what each is said above it, and what a file that cannot be shown
  that way gets instead.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{DiffStore, ViewStore}
  alias Quillex.RootScene.Renderizer
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.{Probes, Query}

  setup_all do
    {:ok, scratch: start!()}
  end

  defp place(pane), do: {top_line(pane), pane.cursor}

  spex "The two sides of a changed file" do
    scenario "entering the mode with a changed file open" do
      given_ "a changed file, wrapped, folded, its caret and view in the middle", context do
        {:ok, ref} =
          Quillex.Buffer.open(%{filepath: ScratchRepo.path(context.scratch, "lib/calc.ex")})

        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        ViewStore.toggle_word_wrap()
        assert wait_until(fn -> working().wrap_mode == :word end)
        # Up from the last row: the headers take some of the height, and a caret
        # on that row would have to take the view with it.
        for at <- [{70, 3}, {60, 3}] do
          {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, at})
          assert wait_until(fn -> working().cursor == at end)
        end

        settle()
        assert top_line(working()) > 1
        {:ok, Map.put(context, :before, place(working()))}
      end

      when_ "the mode is entered", context do
        enter_branches!()
        await_split!("lib/calc.ex")
        {:ok, context}
      end

      then_ "there are two equal panes, and the caret and the view are where they were",
            context do
        %{base_pane: left, buffer_pane: right} = Renderizer.editor_layout(root_state())
        assert left.size.height == right.size.height
        assert abs(left.size.width - right.size.width) <= 1
        assert base().frame.size.width == left.size.width
        assert working().frame.size.width == right.size.width
        assert place(working()) == context.before
        assert level?()
        {:ok, context}
      end

      then_ "each header says what is under it", context do
        base = String.slice(ScratchRepo.git!(context.scratch, ["rev-parse", "main"]), 0, 7)
        assert says(:base_header) == "main, where your work branched off (#{base})"
        assert says(:working_header) =~ "Your file · calc.ex"
        assert Query.text_visible?("where your work branched off")
        assert Query.text_visible?("Your file · calc.ex")
        {:ok, context}
      end

      then_ "matching lines are level, and each difference is marked on its side", context do
        assert base().read_only and not working().read_only
        assert display_row(base(), 150) == display_row(working(), 151)
        assert base().decorations.marks == %{100 => "~"}
        assert working().decorations.marks == %{100 => "~", 101 => "+"}
        assert base().decorations.fill == %{101 => 1}
        {:ok, context}
      end

      then_ "neither side wraps, and the menu says why not", context do
        assert working().wrap_mode == :none
        assert base().wrap_mode == :none
        wrap = menu_item(:view, "word_wrap")
        refute wrap.enabled?
        assert wrap.tooltip == "Not available while comparing side by side."
        # Folding is, on both sides at once: 382.
        assert menu_item(:view, "toggle_fold").enabled?
        {:ok, context}
      end

      then_ "the setting itself was not touched", context do
        assert ViewStore.get_state().word_wrap
        {:ok, context}
      end
    end

    scenario "going to another file and back" do
      when_ "another changed file is chosen", context do
        ref = root_state().active_buf
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {130, 2}})
        assert wait_until(fn -> working().cursor == {130, 2} end)
        settle()

        context =
          Map.merge(context, %{pane: child_pid(:buffer_pane), at: place(working()), calc: ref})

        show!("lib/gui/new_name.ex")
        {:ok, context}
      end

      then_ "the left header has the old name, and the pane is the same one", context do
        assert says(:base_header) =~ "lib/gui/old_name.ex"
        assert says(:working_header) =~ "new_name.ex"
        assert says(:working_header) =~ "No differences"
        assert child_pid(:buffer_pane) == context.pane
        {:ok, context}
      end

      then_ "back at the first file, its caret and view are where they were", context do
        Quillex.Buffer.activate(context.calc)
        await_split!("lib/calc.ex")
        assert place(working()) == context.at
        assert child_pid(:buffer_pane) == context.pane
        assert level?()
        {:ok, context}
      end
    end

    scenario "files with only one side" do
      then_ "a new file is all additions, facing nothing", context do
        show!("notes.txt")
        assert says(:base_header) == "Not in main"
        assert working().decorations.marks == %{1 => "+"}
        assert base().lines == [""]
        assert level?()
        {:ok, context}
      end

      then_ "a deleted file is its base by itself, and the right side says so", context do
        click_row("lib/gui/unused.ex")
        assert wait_until(fn -> root_state().compare == :base_only end)
        settle()
        assert base().lines == ["a", "b", "c", ""]
        assert base().decorations.marks == %{1 => "−", 2 => "−", 3 => "−"}
        assert Query.text_visible?("You deleted this file")
        assert says(:working_header) =~ "unused.ex"
        # The document underneath is out of sight, so it must not be typed into.
        refute working().focused
        {:ok, context}
      end

      then_ "a binary file has a sentence and no panes", context do
        click_row("logo.bin")
        assert wait_until(fn -> match?({:message, _}, root_state().compare) end)
        settle()
        assert base() == nil
        assert Query.text_visible?("Binary file. 4 bytes → 5 bytes.")
        refute working().focused
        {:ok, context}
      end

      then_ "and a file that can be shown takes its place again", context do
        pane = child_pid(:buffer_pane)
        show!("lib/calc.ex")
        assert child_pid(:buffer_pane) == pane
        assert working().focused
        refute Query.text_visible?("Binary file.")
        {:ok, context}
      end
    end

    scenario "a file that is not a change" do
      then_ "it has the whole editor to itself, wrapped as asked", context do
        same = ScratchRepo.path(context.scratch, "same.txt")
        {:ok, _} = Quillex.Buffer.open(%{filepath: same})
        assert wait_until(fn -> root_state().compare == :off end)
        settle()
        assert base() == nil
        assert working().wrap_mode == :word
        assert menu_item(:view, "word_wrap").enabled?
        show!("lib/calc.ex")
        {:ok, context}
      end
    end

    scenario "what lies over the panes" do
      then_ "a menu opened over them is drawn above both, and its rows are clicked", context do
        open_menu()
        settle()
        before = {base().cursor, working().cursor}
        Probes.click_element("icon_menu_vcs_vcs_ignore_blank_lines")
        assert wait_until(fn -> DiffStore.await_idle() && option(:ignore_blank_lines) end)
        settle()
        assert {base().cursor, working().cursor} == before
        Probes.click_element("icon_menu_vcs_vcs_ignore_blank_lines")
        assert wait_until(fn -> not option(:ignore_blank_lines) end)
        Probes.send_keys("escape", [])
        settle()
        # Over both, in the order they are drawn in.
        ids = drawn_order([:buffer_pane, :base_pane, :icon_menu])
        assert List.last(ids) == :icon_menu
        {:ok, context}
      end
    end
  end

  defp option(name), do: Quillex.RadixCache.VcsStore.get_state().options[name]

  # The root scene's components, bottom to top.
  defp drawn_order(ids) do
    graph = root_scene().assigns.graph

    walk = fn walk, uid ->
      case graph.primitives[uid] do
        %{module: Scenic.Primitive.Group, data: children} ->
          Enum.flat_map(children, &walk.(walk, &1))

        %{id: id} ->
          [id]
      end
    end

    walk.(walk, 0) |> Enum.filter(&(&1 in ids))
  end
end
