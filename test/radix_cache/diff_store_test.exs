defmodule Quillex.RadixCache.DiffStoreTest do
  use ExUnit.Case, async: false

  alias Quillex.Buffer.BufferManager
  alias Quillex.RadixCache.{DiffStore, PaneStore, Sources, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.Git.Exec

  # `work` has left main, and every kind of file is different on disk.
  setup do
    scratch = ScratchRepo.create!()

    ScratchRepo.commit_files(
      scratch,
      %{
        "a.txt" => "one\ntwo\nthree\n",
        "crlf.txt" => "one\r\ntwo\r\n",
        "gone.txt" => "was here\n",
        "old.txt" => "1\n2\n3\n4\n5\n",
        "binary" => <<0, 1>>,
        "big.txt" => String.duplicate("x\n", 50_001),
        "same.txt" => "same\n"
      },
      "base"
    )

    ScratchRepo.branch(scratch, "work")
    ScratchRepo.write(scratch, "a.txt", "one\nTWO\nthree\nfour\n")
    ScratchRepo.write(scratch, "crlf.txt", "one\r\n2\r\n")
    ScratchRepo.delete(scratch, "gone.txt")
    ScratchRepo.rename(scratch, "old.txt", "renamed.txt")
    ScratchRepo.write(scratch, "renamed.txt", "1\n2\n3\n4\n5\n6\n")
    ScratchRepo.write(scratch, "binary", <<0, 2>>)
    ScratchRepo.write(scratch, "big.txt", "small now\n")
    ScratchRepo.write(scratch, "new.txt", "fresh\n")

    on_exit(fn ->
      VcsStore.leave()
      VcsStore.show(:uncommitted)
      VcsStore.set_option(:whitespace, :all)
      VcsStore.set_option(:collapse_unchanged, false)
      VcsStore.sync()
      eventually(fn -> DiffStore.get_state().state == :none end)

      for %{path: path} = ref <- Quillex.Buffer.list(),
          is_binary(path) and String.starts_with?(path, scratch.path),
          do: BufferManager.close_buffer(ref)

      ScratchRepo.cleanup(scratch)
    end)

    # Among the branches, but for what says otherwise.
    VcsStore.show(:branches)
    VcsStore.enter(scratch.path)
    VcsStore.await_idle()
    {:ok, scratch: scratch}
  end

  defp eventually(check, tries \\ 300) do
    cond do
      result = check.() -> result
      tries == 0 -> flunk("never became true; diff: #{inspect(DiffStore.get_state())}")
      true -> Process.sleep(10) && eventually(check, tries - 1)
    end
  end

  defp open(scratch, path) do
    full = ScratchRepo.path(scratch, path)
    {:ok, ref} = BufferManager.open_buffer(%{filepath: full, source: %{filepath: full}})
    ref
  end

  # Select a file, with its tab open, and wait for its diff.
  defp show(scratch, path) do
    ref = open(scratch, path)
    VcsStore.select(path)
    {ref, wait_for(path, :ready)}
  end

  defp wait_for(path, state) do
    eventually(fn ->
      view = DiffStore.get_state()
      if view.path == path and view.state == state, do: view
    end)
  end

  defp edit(ref, actions), do: BufferManager.call_buffer(ref, {:action, actions})
  defp decorations(pane), do: Scenic.PubSub.get(Sources.decorations(pane))
  defp base_document, do: Scenic.PubSub.get(PaneStore.source(:base))

  defp receive_shown(shown) do
    assert_receive {{Scenic.PubSub, :data}, {:radix_diff_shown, received, _}}, 1_000
    if received != shown, do: receive_shown(shown)
  end

  defp unlisted_buffers do
    listed = MapSet.new(Quillex.Buffer.list(), & &1.uuid)

    for {_, pid, _, _} <- DynamicSupervisor.which_children(Quillex.BufferSupervisor),
        {:ok, buf} = GenServer.call(pid, :get_state),
        buf.uuid not in listed,
        do: buf.uuid
  end

  test "with nothing selected there is no diff and nothing is followed" do
    assert %{state: :none, left: nil, right: nil, hunks: []} = DiffStore.get_state()
    assert decorations(:main) == nil
    assert decorations(:base) == nil
    assert :sys.get_state(DiffStore).live == nil
  end

  test "a changed file is decorated on both sides", %{scratch: scratch} do
    {ref, view} = show(scratch, "a.txt")

    assert view.right == %{
             editable?: true,
             revision: nil,
             buffer_uuid: ref.uuid,
             line_ending: :lf,
             final_newline?: true
           }

    assert %{path: "a.txt", absent?: false, buffer_uuid: base_uuid} = view.left
    assert %{mode: :since_branching, final_newline?: true} = view.left
    assert view.left.label =~ ~r/\A[0-9a-f]+ · main\z/
    assert view.change_count == 2
    assert view.change_starts == [{2, 2}, {4, 4}]

    # Each says whose it is: the field may still be showing another document.
    assert decorations(:base) == %{
             buffer_id: base_uuid,
             line_count: 4,
             fill: %{4 => 1},
             line_bg: %{2 => :changed},
             marks: %{2 => "~"},
             ranges: %{},
             collapsed: %{},
             folded: %{}
           }

    assert decorations(:main) == %{
             buffer_id: ref.uuid,
             line_count: 5,
             fill: %{},
             line_bg: %{2 => :changed, 4 => :added},
             marks: %{2 => "~", 4 => "+"},
             ranges: %{},
             collapsed: %{},
             folded: %{}
           }

    assert %{uuid: ^base_uuid, data: ["one", "two", "three", ""], read_only?: true} =
             base_document()
  end

  test "the base document is in no buffer list and refuses edits", %{scratch: scratch} do
    {_ref, %{left: %{buffer_uuid: uuid}}} = show(scratch, "a.txt")

    refute Enum.any?(Quillex.Buffer.list(), &(&1.uuid == uuid))
    assert edit(%{uuid: uuid}, [{:insert, "x", :at_cursor}]) == {:error, :read_only}
    assert {:ok, %{cursor: %{line: 2}}} = edit(%{uuid: uuid}, [{:set_cursor, {2, 1}}])
  end

  test "typing is compared again, unsaved, and undo takes it back", %{scratch: scratch} do
    {ref, before} = show(scratch, "a.txt")
    first = decorations(:main)

    {:ok, _} = edit(ref, [{:set_cursor, {1, 1}}, {:insert, "zero\n", :at_cursor}])

    after_edit =
      eventually(fn ->
        view = DiffStore.get_state()
        if view.change_count == 3, do: view
      end)

    assert after_edit.state == :ready
    assert after_edit.generation > before.generation
    assert decorations(:base).fill == %{1 => 1, 4 => 1}
    assert decorations(:main).line_count == 6
    # The base is the same document, not a new one.
    assert after_edit.left.buffer_uuid == before.left.buffer_uuid

    {:ok, _} = edit(ref, [:undo])
    eventually(fn -> decorations(:main) == first end)
  end

  test "a burst of typing is one comparison, of the last text", %{scratch: scratch} do
    {ref, _view} = show(scratch, "a.txt")
    :ok = DiffStore.await_idle()
    calls = Exec.call_count()

    for _ <- 1..20, do: edit(ref, [{:insert, "x\n", :at_cursor}])

    eventually(fn -> decorations(:main).line_count == 25 end)
    :ok = DiffStore.await_idle()
    # Twenty edits take well under the debounce; allow for one slow machine.
    assert Exec.call_count() - calls <= 3
  end

  test "moving the cursor compares nothing", %{scratch: scratch} do
    {ref, _view} = show(scratch, "a.txt")
    :ok = DiffStore.await_idle()
    calls = Exec.call_count()
    edit(ref, [{:set_cursor, {3, 1}}])
    Process.sleep(100)
    assert Exec.call_count() == calls
  end

  test "a result for text that has since changed is dropped", %{scratch: scratch} do
    show(scratch, "a.txt")
    :ok = DiffStore.await_idle()
    state = :sys.get_state(DiffStore)
    task = %Task{ref: make_ref(), pid: self(), owner: self(), mfa: {__MODULE__, :x, 0}}
    old = state.view.generation - 1

    # Were it taken, matching on it would fail: it is not a result at all.
    assert {:noreply, after_late} =
             DiffStore.handle_info({task.ref, {old, :stale}}, %{state | comparing: task})

    assert after_late == state
    assert {:noreply, ^state} = DiffStore.handle_info({make_ref(), :anything}, state)
    assert {:noreply, ^state} = DiffStore.handle_info({:compare, make_ref()}, state)
  end

  test "an option is applied to the diff on show at once", %{scratch: scratch} do
    ScratchRepo.write(scratch, "same.txt", "same  \n")
    VcsStore.refresh()
    {_ref, %{change_count: 1}} = show(scratch, "same.txt")

    VcsStore.set_option(:whitespace, :eol)
    eventually(fn -> DiffStore.get_state().change_count == 0 end)
    assert DiffStore.get_state().state == :ready
    assert decorations(:main).line_bg == %{}
  end

  test "a new file is all additions against an empty side", %{scratch: scratch} do
    {_ref, view} = show(scratch, "new.txt")
    assert view.left.absent?
    assert decorations(:main).line_bg == %{1 => :added}
    assert decorations(:base).fill == %{1 => 1}
    assert base_document().data == [""]
  end

  test "a new file's blank lines are additions like the rest", %{scratch: scratch} do
    ScratchRepo.write(scratch, "gaps.txt", "\none\n\n\ntwo\n\n")
    ScratchRepo.write(scratch, "bare.txt", "one\n\ntwo")
    VcsStore.refresh()
    VcsStore.await_idle()

    {_ref, view} = show(scratch, "gaps.txt")
    assert decorations(:main).marks == Map.new(1..6, &{&1, "+"})
    assert decorations(:base).fill == %{1 => 6}
    assert view.change_starts == [{1, 1}]

    # Its last line has no newline, and is an addition all the same: there is
    # one empty row in the other pane, and it faces that line.
    {_ref, view} = show(scratch, "bare.txt")
    assert decorations(:main).marks == Map.new(1..3, &{&1, "+"})
    assert decorations(:base).fill == %{1 => 2}
    refute view.right.final_newline?

    # Nothing in it, nothing added.
    ScratchRepo.write(scratch, "empty.txt", "")
    VcsStore.refresh()
    VcsStore.await_idle()
    {_ref, view} = show(scratch, "empty.txt")
    assert view.change_count == 0
    assert decorations(:main).marks == %{}
  end

  test "a renamed file is compared with its old name", %{scratch: scratch} do
    {_ref, view} = show(scratch, "renamed.txt")
    assert view.left.path == "old.txt"
    assert view.change_starts == [{6, 6}]
  end

  test "line endings are reported and not compared", %{scratch: scratch} do
    {_ref, view} = show(scratch, "crlf.txt")
    assert view.left.line_ending == :crlf
    assert view.change_starts == [{2, 2}]
  end

  test "a file that does not differ is shown with no changes", %{scratch: scratch} do
    {_ref, view} = show(scratch, "same.txt")
    assert view.change_count == 0
  end

  test "what cannot be shown says why", %{scratch: scratch} do
    VcsStore.select("binary")
    assert wait_for("binary", {:unshowable, :binary}).left.buffer_uuid == nil

    VcsStore.select("big.txt")
    wait_for("big.txt", {:unshowable, :too_large})

    VcsStore.select("gone.txt")
    view = wait_for("gone.txt", {:unshowable, :absent})
    assert eventually(fn -> base_document().uuid == view.left.buffer_uuid end)
    assert base_document().data == ["was here", ""]
  end

  test "two revisions: the target is a read-only tab, there for as long as it is", context do
    %{scratch: scratch} = context
    ScratchRepo.add_all(scratch)
    ScratchRepo.commit(scratch, "all of it")
    mine = open(scratch, "same.txt")
    before = Enum.map(Quillex.Buffer.list(), & &1.uuid)

    VcsStore.set_target("work")
    VcsStore.select("a.txt")
    view = wait_for("a.txt", :ready)
    short = view.right.revision.short
    refute view.right.editable?
    assert view.target == "#{short} · work"
    assert view.change_starts == [{2, 2}, {4, 4}]

    tab = Quillex.Buffer.active()
    assert %{name: name, path: nil, read_only?: true} = tab
    assert name == "a.txt (#{short})"
    assert view.right.buffer_uuid == tab.uuid
    assert edit(tab, [{:insert, "x", :at_cursor}]) == {:error, :read_only}

    # The next file takes the tab over; one that is not there has none.
    VcsStore.select("crlf.txt")
    wait_for("crlf.txt", :ready)
    assert length(Quillex.Buffer.list()) == length(before) + 1
    VcsStore.select("gone.txt")
    assert wait_for("gone.txt", {:unshowable, :absent}).target == "#{short} · work"
    assert Enum.map(Quillex.Buffer.list(), & &1.uuid) == before
    VcsStore.select("binary")
    assert wait_for("binary", {:unshowable, :binary}).sizes == {2, 2}

    # Closed by hand it stays closed until it is asked for.
    VcsStore.select("a.txt")
    wait_for("a.txt", :ready)
    :ok = Quillex.Buffer.close(Quillex.Buffer.active())
    wait_for("a.txt", :waiting)
    DiffStore.show_target("a.txt")
    wait_for("a.txt", :ready)

    VcsStore.leave()
    eventually(fn -> DiffStore.get_state().state == :none end)
    assert Enum.map(Quillex.Buffer.list(), & &1.uuid) == before
    assert eventually(fn -> Quillex.Buffer.active().uuid == mine.uuid end)
  end

  test "a deleted file's base is all removals", %{scratch: scratch} do
    VcsStore.select("gone.txt")
    view = wait_for("gone.txt", {:unshowable, :absent})
    assert decorations(:base).marks == %{1 => "−"}
    assert decorations(:base).buffer_id == view.left.buffer_uuid
    assert decorations(:main) == nil
  end

  test "a binary file has its two sizes", %{scratch: scratch} do
    ScratchRepo.write(scratch, "added.bin", <<0, 1, 2>>)
    ScratchRepo.write(scratch, "binary", <<0, 2, 3, 4, 5>>)
    VcsStore.refresh()
    VcsStore.await_idle()

    VcsStore.select("binary")
    assert wait_for("binary", {:unshowable, :binary}).sizes == {2, 5}
    VcsStore.select("added.bin")
    assert wait_for("added.bin", {:unshowable, :binary}).sizes == {nil, 3}
    show(scratch, "a.txt")
    assert DiffStore.get_state().sizes == nil
  end

  test "what decides the layout is published apart, and typing does not touch it", %{
    scratch: scratch
  } do
    Scenic.PubSub.subscribe(Sources.diff_shown())
    {ref, view} = show(scratch, "a.txt")
    shown = Scenic.PubSub.get(Sources.diff_shown())
    assert shown == Map.take(view, [:path, :area, :state, :target, :left, :right, :sizes])
    # Every earlier one has been taken once this one has.
    receive_shown(shown)

    for _ <- 1..5, do: edit(ref, [{:insert, "x\n", :at_cursor}])
    eventually(fn -> decorations(:main).line_count == 10 end)
    :ok = DiffStore.await_idle()
    refute_received {{Scenic.PubSub, :data}, {:radix_diff_shown, _, _}}
  end

  test "while another tab is up the main pane is not decorated", %{scratch: scratch} do
    {_ref, %{left: %{buffer_uuid: base}}} = show(scratch, "a.txt")

    open(scratch, "same.txt")
    assert %{right: nil, left: %{buffer_uuid: ^base}} = wait_for("a.txt", :waiting)
    eventually(fn -> decorations(:main) == nil end)

    open(scratch, "a.txt")
    wait_for("a.txt", :ready)
    assert decorations(:main).line_count == 5
  end

  # A hundred lines, of which the first and the fifty-first are changed.
  defp show_long(scratch) do
    lines = for n <- 1..100, do: "#{n}\n"
    ScratchRepo.commit_files(scratch, %{"long.txt" => lines}, "long")
    changed = lines |> List.replace_at(0, "one\n") |> List.replace_at(50, "fifty-one\n")
    ScratchRepo.write(scratch, "long.txt", changed)
    VcsStore.set_mode(:direct)
    VcsStore.set_base("work")
    VcsStore.await_idle()
    show(scratch, "long.txt")
  end

  defp hidden(pane),
    do: Map.new(decorations(pane).collapsed, fn {at, run} -> {at, run.count} end)

  defp folded(pane), do: decorations(pane).folded |> Map.keys() |> Enum.sort()

  test "a block is folded on both sides, follows an edit, and opens for the caret", %{
    scratch: scratch
  } do
    ScratchRepo.write(scratch, "a.txt", "one\n  TWO\n  2\nthree\nhead\n  body\nfour\n")
    {ref, _view} = show(scratch, "a.txt")
    {:ok, _} = edit(ref, [{:set_cursor, {3, 1}}])
    eventually(fn -> :sys.get_state(DiffStore).caret == 3 end)

    DiffStore.fold(:right, {:toggle_fold, 1})
    eventually(fn -> hidden(:main) == %{2 => 2} end)
    assert hidden(:base) == %{2 => 1}
    assert {folded(:main), folded(:base)} == {[1], [1]}
    # The caret was in it.
    eventually(fn -> Scenic.PubSub.get!(Sources.pane(:main)).cursor.line == 1 end)

    # A header that faces nothing, moved by a line above it that is typed just before.
    DiffStore.fold(:right, {:toggle_fold, 5})
    eventually(fn -> hidden(:main) == %{2 => 2, 6 => 1} end)
    {:ok, _} = edit(ref, [{:set_cursor, {4, 1}}, {:insert, "zero\n", :at_cursor}])
    eventually(fn -> hidden(:main) == %{2 => 2, 7 => 1} end)

    {:ok, _} = edit(ref, [{:set_cursor, {7, 1}}])
    DiffStore.show_lines(:right, 7, :around)
    eventually(fn -> hidden(:main) == %{2 => 2} end)

    # Asked for before the text is compared, done after.
    {:ok, _} = edit(ref, [{:insert, "x", :at_cursor}])
    DiffStore.fold(:right, :unfold_all)
    eventually(fn -> hidden(:main) == %{} end)
    DiffStore.await_idle()
    assert hidden(:base) == %{}

    # Another file starts open, and so does this one when it is back.
    DiffStore.fold(:left, {:toggle_fold, 1})
    eventually(fn -> hidden(:main) != %{} end)
    show(scratch, "crlf.txt")
    show(scratch, "a.txt")
    assert hidden(:main) == %{}
  end

  test "unchanged lines are collapsed on both sides without a new comparison", %{
    scratch: scratch
  } do
    {_ref, view} = show_long(scratch)
    assert hidden(:main) == %{}

    VcsStore.set_option(:collapse_unchanged, true)
    eventually(fn -> hidden(:main) == %{5 => 43, 55 => 47} end)
    assert hidden(:base) == %{5 => 43, 55 => 47}
    assert DiffStore.get_state().generation == view.generation

    VcsStore.set_option(:collapse_unchanged, false)
    eventually(fn -> hidden(:main) == %{} end)
    assert hidden(:base) == %{}
  end

  test "what is opened stays open while the text is edited, until the option is set again", %{
    scratch: scratch
  } do
    {ref, _view} = show_long(scratch)
    VcsStore.set_option(:collapse_unchanged, true)
    eventually(fn -> hidden(:main) == %{5 => 43, 55 => 47} end)

    DiffStore.show_lines(:right, 60, :run)
    DiffStore.show_lines(:left, 20, :around)
    DiffStore.show_lines(:left, 51, :run)
    eventually(fn -> hidden(:main) == %{5 => 12, 24 => 24} end)

    edit(ref, [{:set_cursor, {1, 1}}, {:insert, "zero\n", :at_cursor}])
    eventually(fn -> hidden(:main) == %{6 => 12, 25 => 24} end)
    assert hidden(:base) == %{5 => 12, 24 => 24}

    VcsStore.set_option(:collapse_unchanged, false)
    VcsStore.set_option(:collapse_unchanged, true)
    eventually(fn -> hidden(:main) == %{6 => 43, 56 => 47} end)
  end

  test "it knows the edit that reverts a change, once the text has been compared", %{
    scratch: scratch
  } do
    {ref, _view} = show(scratch, "a.txt")
    assert DiffStore.reversal(1) == :no_change
    assert {:ok, {:replace_lines, 2, ["TWO"], ["two"], 5} = action} = DiffStore.reversal(2)

    edit(ref, [{:set_cursor, {1, 1}}, {:insert, "zero\n", :at_cursor}])
    # Worked out for the text before that line.
    edit(ref, [action])
    eventually(fn -> decorations(:main).line_count == 6 end)
    assert {:ok, {:replace_lines, 3, ["TWO"], ["two"], 6}} = DiffStore.reversal(3)

    show(scratch, "new.txt")
    assert DiffStore.reversal(1) == :not_in_base
  end

  test "a click that is late, or with nothing collapsed, shows nothing and harms nothing", %{
    scratch: scratch
  } do
    store = Process.whereis(DiffStore)
    DiffStore.show_lines(:right, 60, :run)
    {ref, _view} = show_long(scratch)
    DiffStore.show_lines(:right, 60, :run)
    VcsStore.set_option(:collapse_unchanged, true)
    eventually(fn -> hidden(:main) == %{5 => 43, 55 => 47} end)

    edit(ref, [:select_all, {:insert, "all of it", :at_cursor}])
    DiffStore.show_lines(:right, 60, :run)
    eventually(fn -> decorations(:main).line_count == 1 end)
    assert hidden(:main) == %{}
    assert Process.whereis(DiffStore) == store
  end

  test "a base that moves replaces the document without closing the diff", %{scratch: scratch} do
    {_ref, before} = show(scratch, "a.txt")
    VcsStore.set_mode(:direct)
    VcsStore.await_idle()
    ScratchRepo.commit_files(scratch, %{"a.txt" => "one\nTWO\nthree\n"}, "on work")
    Scenic.PubSub.subscribe(Sources.diff())

    VcsStore.set_base("work")

    moved =
      eventually(fn ->
        view = DiffStore.get_state()
        if view.left.revision.id == ScratchRepo.head(scratch), do: view
      end)

    assert moved.state == :ready
    assert moved.left.label =~ "work"
    assert moved.left.buffer_uuid != before.left.buffer_uuid
    assert base_document().data == ["one", "TWO", "three", ""]
    refute_received {{Scenic.PubSub, :data}, {:radix_diff, %{state: :loading}, _}}
    refute_received {{Scenic.PubSub, :data}, {:radix_diff, %{state: :none}, _}}
    assert [_only_one] = unlisted_buffers()
  end

  test "each base document is stopped when it is replaced or the mode is left", %{
    scratch: scratch
  } do
    show(scratch, "a.txt")
    assert [_] = unlisted_buffers()
    show(scratch, "renamed.txt")
    assert [_] = unlisted_buffers()

    VcsStore.leave()
    eventually(fn -> DiffStore.get_state().state == :none end)
    eventually(fn -> unlisted_buffers() == [] end)
    assert decorations(:main) == nil
    assert decorations(:base) == nil
    # The file itself is still open.
    assert Enum.any?(Quillex.Buffer.list(), &(&1.name == "renamed.txt"))
  end
end
