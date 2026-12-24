defmodule Quillex.RadixCache.BlameStoreTest do
  use ExUnit.Case, async: false

  alias Quillex.Buffer.BufferManager
  alias Quillex.RadixCache.{BlameStore, DiffStore, Sources, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.Git.Exec

  @first "one\ntwo\nthree\nfour\nfive\n"
  @second "one\nTWO\nthree\nfour\nfive\n"

  setup do
    scratch = ScratchRepo.create!()
    first = ScratchRepo.commit_files(scratch, %{"a.txt" => @first}, "First")
    second = ScratchRepo.commit_files(scratch, %{"a.txt" => @second}, "Second\n\nBecause.")
    ScratchRepo.write(scratch, "new.txt", "fresh\n")

    on_exit(fn ->
      VcsStore.leave()
      VcsStore.show(:uncommitted)
      VcsStore.sync()
      eventually(fn -> DiffStore.get_state().state == :none end)

      for %{path: path} = ref <- Quillex.Buffer.list(),
          is_binary(path) and String.starts_with?(path, scratch.path),
          do: BufferManager.close_buffer(ref)

      ScratchRepo.cleanup(scratch)
    end)

    VcsStore.show(:branches)
    VcsStore.enter(scratch.path)
    VcsStore.await_idle()
    {:ok, scratch: scratch, first: first, second: second}
  end

  defp eventually(check, tries \\ 300) do
    cond do
      result = check.() -> result
      tries == 0 -> flunk("never became true; blame: #{inspect(payload(:main))}")
      true -> Process.sleep(10) && eventually(check, tries - 1)
    end
  end

  # The poll that would see a commit made elsewhere is not waited for.
  defp look do
    VcsStore.refresh()
    VcsStore.await_idle()
  end

  # Reading through a subscription waits for what has been published.
  defp published do
    VcsStore.await_idle()
    Scenic.PubSub.subscribe(Sources.vcs())
    VcsStore.get_state()
  end

  defp payload(pane), do: Scenic.PubSub.get(Sources.annotations(pane))

  defp open(scratch, path) do
    full = ScratchRepo.path(scratch, path)
    {:ok, ref} = BufferManager.open_buffer(%{filepath: full, source: %{filepath: full}})
    ref
  end

  defp edit(ref, actions), do: BufferManager.call_buffer(ref, {:action, actions})

  # The key each line has, once the blame is there.
  defp runs(pane, check \\ fn _runs -> true end) do
    eventually(fn ->
      case payload(pane) do
        %{runs: [{1, _, key} | _] = runs} when key != :reading -> if check.(runs), do: runs
        _ -> nil
      end
    end)
  end

  test "nothing is run or followed until it is asked for, or after", c do
    open(c.scratch, "a.txt")
    BlameStore.await_idle()
    before = Exec.call_count()
    assert payload(:main) == nil
    assert :sys.get_state(BlameStore).following == nil

    VcsStore.set_blame(:pane, :main)
    runs(:main)
    assert Exec.call_count() > before

    VcsStore.set_blame(:pane, nil)
    eventually(fn -> payload(:main) == nil end)
    assert :sys.get_state(BlameStore).following == nil
  end

  test "each line has its commit, and what is typed is not committed", c do
    %{first: first, second: second} = c
    ref = open(c.scratch, "a.txt")
    VcsStore.set_blame(:pane, :main)
    assert runs(:main) == [{1, 1, first}, {2, 2, second}, {3, 5, first}]
    %{notes: notes, buffer_id: id, line_count: 6} = payload(:main)
    assert id == ref.uuid
    assert notes[second].text =~ String.slice(second, 0, 7)
    assert ["Second", "", "Because.", "" | _] = notes[second].tip

    read = :sys.get_state(BlameStore).kept
    edit(ref, [{:set_cursor, {4, 1}}, {:insert, "x\ny", :at_cursor}])
    typed = runs(:main, &(length(&1) == 5))

    assert typed == [
             {1, 1, first},
             {2, 2, second},
             {3, 3, first},
             {4, 5, :uncommitted},
             {6, 6, first}
           ]

    BlameStore.await_idle()
    # The history was not read again for it.
    assert :sys.get_state(BlameStore).kept == read
    assert BlameStore.at(:main, 4) == :uncommitted
    assert {:ok, %{commit: %{id: ^first}, path: "a.txt", line: 5}} = BlameStore.at(:main, 6)
    # Nothing is on the line after the last newline.
    assert BlameStore.at(:main, 7) == :nothing
  end

  test "it is the same as git makes of the text with the edits in it", c do
    ref = open(c.scratch, "a.txt")
    VcsStore.set_blame(:pane, :main)
    runs(:main)
    edit(ref, [{:set_cursor, {1, 1}}, {:insert, "zero\n", :at_cursor}])
    edit(ref, [{:set_cursor, {5, 5}}, {:insert, "!", :at_cursor}])
    typed = runs(:main, &(length(&1) > 4))
    contents = Path.join(System.tmp_dir!(), "blame_#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm!(contents) end)
    {:ok, %{lines: lines}} = Quillex.Buffer.fetch(ref)
    File.write!(contents, Enum.join(lines, "\n"))

    {:ok, output} =
      Exec.run(
        c.scratch.path,
        ["blame", "-s", "-l", "--contents", contents, "HEAD", "--", "a.txt"],
        []
      )

    oracle =
      for line <- String.split(output, "\n", trim: true) do
        [id | _] = String.split(line, " ")
        if String.trim(id, "0") == "", do: :uncommitted, else: String.trim_leading(id, "^")
      end

    ours = for {first, last, key} <- typed, _ <- first..last, do: key
    # Without a commit before it, git shortens an id by the ^ it puts there.
    assert Enum.zip_with(ours, oracle, &same?/2) |> Enum.all?()
    assert length(ours) == length(oracle)
  end

  defp same?(:uncommitted, theirs), do: theirs == :uncommitted
  defp same?(id, theirs), do: is_binary(theirs) and String.starts_with?(id, theirs)

  test "a file that is in no commit, and a document that is none of the repository's", c do
    open(c.scratch, "new.txt")
    VcsStore.set_blame(:pane, :main)
    assert runs(:main) == [{1, 1, :uncommitted}]
    {:ok, ref} = BufferManager.new_buffer(%{name: "elsewhere", data: ["x"]})
    on_exit(fn -> BufferManager.close_buffer(ref) end)
    assert [{1, 1, :nothing}] = runs(:main, &match?([{_, _, :nothing}], &1))
    assert BlameStore.at(:main, 1) == :nothing
  end

  test "a file staged under another name is followed to the old one", c do
    ScratchRepo.rename(c.scratch, "a.txt", "b.txt")
    ScratchRepo.add_all(c.scratch)
    open(c.scratch, "b.txt")
    VcsStore.set_blame(:pane, :main)
    assert [{1, 1, first} | _] = runs(:main)
    assert first == c.first
    BlameStore.await_idle()
    assert {:ok, %{path: "a.txt"}} = BlameStore.at(:main, 1)
  end

  test "a commit is read once, and again when there is another", c do
    ref = open(c.scratch, "a.txt")
    VcsStore.set_blame(:pane, :main)
    runs(:main)
    VcsStore.set_blame(:pane, nil)
    eventually(fn -> payload(:main) == nil end)
    before = Exec.call_count()
    VcsStore.set_blame(:pane, :main)
    runs(:main)
    assert Exec.call_count() == before

    third = ScratchRepo.commit_files(c.scratch, %{"a.txt" => "ONE\n" <> @second}, "Third")
    edit(ref, [{:set_cursor, {1, 1}}, {:insert, "ONE\n", :at_cursor}])
    VcsStore.refresh()
    assert [{1, 1, ^third} | _] = runs(:main, &match?([{1, 1, ^third} | _], &1))
  end

  test "the options are the blame's, and apply at once", c do
    spaced =
      ScratchRepo.commit_files(
        c.scratch,
        %{"a.txt" => String.replace(@second, "three", "  three")},
        "Spaces"
      )

    look()

    open(c.scratch, "a.txt")
    VcsStore.set_blame(:pane, :main)
    assert {3, 3, spaced} in runs(:main)
    VcsStore.set_blame(:ignore_whitespace?, true)
    refute {3, 3, spaced} in runs(:main, &({3, 3, spaced} not in &1))
  end

  describe "a commit" do
    test "opens against the one before it, with the way back", c do
      open(c.scratch, "a.txt")
      VcsStore.select("a.txt")
      VcsStore.await_idle()
      before = published().comparison
      VcsStore.set_blame(:pane, :main)
      runs(:main)
      BlameStore.await_idle()
      {:ok, at} = BlameStore.at(:main, 2)
      VcsStore.open_commit(at.commit, at.path, nil)
      VcsStore.await_idle()

      view = published()
      assert view.load == :idle
      assert %{left: %{id: left}, right: %{id: right}, mode: :direct} = view.comparison
      assert {left, right} == {c.first, c.second}
      assert view.selected == "a.txt"
      assert view.back.commit.subject == "Second"
      assert view.blame.pane == nil

      VcsStore.back()
      VcsStore.await_idle()
      view = published()
      assert view.back == nil
      assert view.comparison == before
      assert view.selected == "a.txt"
      assert view.blame.pane == :main
    end

    test "with the blame on what was there before it", c do
      third = ScratchRepo.commit_files(c.scratch, %{"a.txt" => String.upcase(@second)}, "Shout")
      look()
      open(c.scratch, "a.txt")
      VcsStore.select("a.txt")
      VcsStore.set_blame(:pane, :main)
      runs(:main)
      BlameStore.await_idle()
      {:ok, %{commit: %{id: ^third}} = at} = BlameStore.at(:main, 1)
      VcsStore.open_commit(at.commit, at.path, :base)
      VcsStore.await_idle()
      assert [{1, 1, first}, {2, 2, second}, {3, 5, first}] = runs(:base)
      assert {first, second} == {c.first, c.second}
      assert payload(:main) == nil
      assert published().blame.pane == :base
    end

    test "the first has none before it, and that is said", c do
      open(c.scratch, "a.txt")
      VcsStore.set_blame(:pane, :main)
      runs(:main)
      BlameStore.await_idle()
      {:ok, at} = BlameStore.at(:main, 1)
      before = published().comparison
      VcsStore.open_commit(at.commit, at.path, nil)
      VcsStore.await_idle()
      view = published()
      assert view.comparison == before
      assert view.back == nil
      assert %{ok?: false, message: message} = view.review_news
      assert message =~ "is the first commit"
    end

    test "leaving, or choosing something else to compare, forgets the way back", c do
      open(c.scratch, "a.txt")
      VcsStore.set_blame(:pane, :main)
      runs(:main)
      BlameStore.await_idle()
      {:ok, at} = BlameStore.at(:main, 2)
      VcsStore.open_commit(at.commit, at.path, nil)
      VcsStore.await_idle()
      VcsStore.set_target(:working_copy)
      VcsStore.await_idle()
      assert published().back == nil

      VcsStore.set_base("main")
      VcsStore.open_commit(at.commit, at.path, nil)
      VcsStore.await_idle()
      VcsStore.leave()
      VcsStore.sync()
      view = published()
      assert view.back == nil
      assert view.comparison.base == "main"
      assert view.comparison.target == :working_copy
      assert view.blame.pane == nil
    end
  end
end
