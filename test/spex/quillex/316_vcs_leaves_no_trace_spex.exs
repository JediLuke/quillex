defmodule Quillex.VcsLeavesNoTraceSpex do
  @moduledoc """
  Into Version Control, a comparison, and out: the editor is what it was, down
  to its folds and the line at the top, and nothing goes on running.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{BisectStore, BlameStore, DiffStore, VcsStore, ViewStore}
  alias Quillex.RootScene.Renderizer
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  setup_all do
    scratch = start!()

    blocks =
      for i <- 1..60 do
        "def block_#{i} do\n  one = #{i}\n  two = #{String.duplicate("long words ", 40)}\nend\n"
      end

    text = Enum.join(blocks)
    ScratchRepo.commit_files(scratch, %{"lib/folds.ex" => text}, "Something to fold")
    ScratchRepo.write(scratch, "lib/folds.ex", String.replace(text, "one = 30\n", "one = 0\nx\n"))
    {:ok, scratch: scratch}
  end

  @settings [
    :wrap_mode,
    :folding,
    :folds,
    :cursor,
    :scroll_link,
    :host_keys,
    :decorations,
    :annotations,
    :line_number_width,
    :show_line_numbers,
    :read_only,
    :lines
  ]

  defp editor do
    state = root_state()

    %{
      pane: Map.take(working(), @settings),
      top: top_line(working()),
      layout: Renderizer.editor_layout(state),
      word_wrap: state.word_wrap,
      wrap_row: menu_item(:view, "word_wrap"),
      owner: state.keyboard_owner,
      processes: Registry.count(Quillex.BufferRegistry)
    }
  end

  spex "Leaving Version Control" do
    scenario "after a comparison" do
      given_ "a wrapped file with folds, scrolled", context do
        {:ok, ref} =
          Quillex.Buffer.open(%{filepath: ScratchRepo.path(context.scratch, "lib/folds.ex")})

        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        ViewStore.toggle_word_wrap()
        assert wait_until(fn -> working().wrap_mode == :word end)

        for line <- [5, 13],
            do:
              Scenic.Scene.put_child(
                root_scene(),
                :buffer_pane,
                {:action, {:toggle_fold, line}}
              )

        assert wait_until(fn -> MapSet.size(working().folds) == 2 end)
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {122, 3}})
        assert wait_until(fn -> working().cursor == {122, 3} end)
        settle()
        assert top_line(working()) > 1
        offset = working().scroll.offset_y

        {:ok,
         Map.merge(context, %{
           before: editor(),
           offset: offset,
           ref: ref,
           process: child_pid(:buffer_pane)
         })}
      end

      when_ "the mode is entered and the file is compared", context do
        enter!()
        VcsStore.set_base("HEAD")
        await_split!("lib/folds.ex")
        VcsStore.set_option(:collapse_unchanged, true)
        settle()
        assert working().decorations.collapsed != %{}
        assert working().folds == MapSet.new()
        assert working().wrap_mode == :none
        assert level?()
        # With all that staging brings.
        layout = Renderizer.editor_layout(root_state())
        assert layout.margin != nil and layout.commit_box != nil
        Probes.send_keys("c", ["ctrl", "alt"])
        assert wait_until(fn -> root_state().keyboard_owner == :commit_box end)
        Probes.send_text("a message")
        settle()
        click_name("row_pane_check_unstaged_lib/folds.ex")
        assert wait_until(fn -> VcsStore.get_state().reviews != %{} end)
        Probes.send_keys("f6", [])
        Probes.send_keys("b", ["ctrl", "alt"])
        assert wait_until(fn -> working().annotations != nil or base().annotations != nil end)
        settle()
        row = menu_item(:view, "word_wrap")
        refute row.enabled?
        assert row.tooltip == "Not available while comparing side by side."
        base_uuid = DiffStore.get_state().left.buffer_uuid
        assert Registry.lookup(Quillex.BufferRegistry, {base_uuid, Quillex.Buffer.Process}) != []

        # And a bisect, which is left where it is.
        folder = start_bisect!().session.folder
        assert Renderizer.editor_layout(root_state()).bisect_pane != nil
        {:ok, Map.merge(context, %{base_uuid: base_uuid, bisect: folder})}
      end

      then_ "leaving puts everything back", context do
        leave!()
        assert wait_until(fn -> root_state().compare == :off end)
        settle()
        assert child_state(:base_pane) == nil

        for id <- [
              :base_header,
              :working_header,
              :overview,
              :margin_actions,
              :commit_box,
              :bisect_pane
            ],
            do: assert(Scenic.Scene.child(root_scene(), id) == {:ok, []}, "#{id}")

        assert wait_until(fn ->
                 Registry.count(Quillex.BufferRegistry) == context.before.processes
               end),
               "a base document is still running"

        assert Registry.lookup(
                 Quillex.BufferRegistry,
                 {context.base_uuid, Quillex.Buffer.Process}
               ) == []

        for row <- ~w(vcs_stage vcs_unstage vcs_discard vcs_undo_discard vcs_commit
                      vcs_reviewed vcs_next_unreviewed vcs_blame vcs_bisect),
            do: refute(menu_item(:vcs, row).enabled?, row)

        now = editor()
        for {key, was} <- context.before, do: assert({key, now[key]} == {key, was})
        # On the same row, though every row was laid out anew: twice wrapped at
        # another width, and once not at all.
        assert_in_delta working().scroll.offset_y, context.offset, working().font.size
        assert child_pid(:buffer_pane) == context.process
        {:ok, context}
      end

      then_ "scrolling and typing are the editor's own business again", context do
        messages =
          root_hears(fn ->
            {x, y} = point_in(:buffer_pane)
            Probes.send_scroll(0, 2, x, y)
            Probes.send_text("z")
            assert wait_until(fn -> Enum.any?(working().lines, &(&1 =~ "z")) end)
          end)

        refute Enum.any?(messages, &(inspect(&1) =~ "scrolled")), inspect(messages, limit: 10)
        assert working().decorations == nil
        assert working().annotations == nil
        assert :sys.get_state(BlameStore).following == nil
        assert %{repo: nil, job: nil, runner: nil} = :sys.get_state(BisectStore)
        assert BisectStore.get_state().phase == :none
        {:ok, context}
      end

      then_ "in and out again, five times, leaves no process behind", context do
        processes = Registry.count(Quillex.BufferRegistry)

        for _ <- 1..5 do
          enter!()
          await_split!("lib/folds.ex")
          leave!()
        end

        assert wait_until(fn -> Registry.count(Quillex.BufferRegistry) == processes end)

        # The bisect was there all the time, and only that.
        assert File.dir?(context.bisect)
        enter!()
        assert await_bisect!(:offered).session.folder == context.bisect
        assert list_in_place?()
        click_name("bisect_pane_header_stop")
        await_bisect!(:none)
        leave!()
        refute File.exists?(context.bisect)
        assert ScratchRepo.git!(context.scratch, ["for-each-ref", "refs/bisect"]) == ""
        {:ok, context}
      end
    end
  end
end
