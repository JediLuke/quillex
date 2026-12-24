defmodule Quillex.GUI.ComparisonTest do
  # What the editor area does with each state of a diff, and what it says.
  use ExUnit.Case, async: true

  alias Quillex.GUI.Comparison
  alias Quillex.RadixCache.VcsStore
  alias Quillex.VCS.{Change, Error}

  defp left(extra \\ %{}) do
    Map.merge(
      %{
        label: "a4465ae · main",
        mode: :since_branching,
        revision: %{short: "a4465ae"},
        path: "lib/a.ex",
        absent?: false,
        line_ending: :lf,
        final_newline?: true
      },
      extra
    )
  end

  defp right(extra \\ %{}),
    do: Map.merge(%{line_ending: :lf, final_newline?: true}, extra)

  defp diff(extra) do
    Map.merge(
      %{
        path: "lib/a.ex",
        state: :ready,
        target: :working_copy,
        left: left(),
        right: right(),
        sizes: nil,
        change_starts: [],
        change_count: 0,
        areas: []
      },
      extra
    )
  end

  describe "layout" do
    test "both sides once they are there, and no blink between two files" do
      assert Comparison.layout(:off, diff(%{state: :ready}), nil, true) == :both

      for before <- [:both, :base_only, {:message, "x"}, :off] do
        assert Comparison.layout(before, diff(%{state: :loading}), nil, true) == before
        assert Comparison.layout(before, diff(%{state: :waiting}), nil, true) == before
      end

      assert Comparison.layout(:both, diff(%{state: :none}), nil, true) == :off
    end

    test "a tab that is not a change is not compared" do
      assert Comparison.layout(:both, diff(%{state: :waiting}), nil, false) == :off
    end

    test "a deleted file is its base alone; the rest are a sentence" do
      absent = diff(%{state: {:unshowable, :absent}})
      assert Comparison.layout(:both, absent, nil, true) == :base_only

      binary = diff(%{state: {:unshowable, :binary}, sizes: {14_541, 15_360}})

      assert Comparison.layout(:both, binary, nil, true) ==
               {:message, "Binary file. 14.2 KB → 15.0 KB."}
    end
  end

  describe "the sentence" do
    defp sentence(state, change \\ nil, extra \\ %{}) do
      {:message, text} =
        Comparison.layout(:off, diff(Map.merge(%{state: state}, extra)), change, true)

      text
    end

    test "for each kind of file that has no two sides" do
      assert sentence({:unshowable, :binary}, nil, %{sizes: {nil, 3}}) ==
               "Binary file, new. 3 bytes."

      assert sentence({:unshowable, :binary}, nil, %{sizes: {1, nil}}) ==
               "Binary file, deleted. It was 1 byte."

      assert sentence({:unshowable, :too_large}) =~ "Large file: "

      module = %Change{
        path: "lib/foo",
        status: :modified,
        old_id: String.duplicate("a1b2c3d4", 5),
        new_id: String.duplicate("0", 40)
      }

      assert sentence({:unshowable, :submodule}, module, %{path: "lib/foo"}) ==
               "Submodule lib/foo: a1b2c3d → working copy"

      assert sentence({:unshowable, :symlink}) =~ "symbolic link"
      assert sentence({:unshowable, :path_not_text}) =~ "name"
      assert sentence({:error, %Error{kind: :timeout, message: "too slow"}}) == "too slow"
    end
  end

  describe "the headers" do
    defp base(diff), do: diff |> diff() |> Comparison.header(:base, 1)
    defp working(diff, line \\ 1), do: diff |> diff() |> Comparison.header(:working, line)

    test "left: the revision, how it was chosen, and an old name" do
      assert base(%{}) == {"main, where your work branched off (a4465ae)", ""}
      assert base(%{left: left(%{mode: :direct})}) == {"main (a4465ae)", ""}

      assert base(%{target: "1234567 · feature"}) ==
               {"main, where feature branched off (a4465ae)", ""}

      # What is not committed is counted from the last commit, and says that.
      last = %{left: left(%{mode: nil, label: "a4465ae · HEAD"})}
      assert base(last) == {"Last commit (a4465ae)", ""}
      assert working(Map.put(last, :target, :index)) |> elem(0) == "What will be committed · a.ex"
      # A commit is compared with the one before it.
      assert base(%{left: left(%{mode: :direct, label: "a4465ae · beef123^"})}) ==
               {"Before beef123", ""}

      assert base(%{left: left(%{path: "lib/old.ex"})}) ==
               {"main, where your work branched off (a4465ae) · lib/old.ex", ""}

      assert base(%{left: left(%{absent?: true})}) == {"Not in main", ""}
    end

    test "right: the file, and which change the caret is in or after" do
      starts = [{10, 10}, {20, 25}, {30, 40}]
      with_changes = %{change_starts: starts, change_count: 3}
      assert working(with_changes, 1) == {"Your file · a.ex", "3 changes"}
      assert working(with_changes, 10) == {"Your file · a.ex", "change 1 of 3"}
      assert working(with_changes, 39) == {"Your file · a.ex", "change 2 of 3"}
      assert working(with_changes, 99) == {"Your file · a.ex", "change 3 of 3"}
      assert working(%{change_starts: [{1, 5}], change_count: 1}, 1) |> elem(1) == "1 change"
      assert working(%{}) == {"Your file · a.ex", "No differences"}
    end

    test "and whether that change is staged" do
      starts = [{10, 10}, {20, 25}, {30, 40}]
      areas = [:staged, :partly, :unstaged]
      diff = %{change_starts: starts, change_count: 3, areas: areas}
      assert working(diff, 1) |> elem(1) == "3 changes, 2 staged"
      assert working(diff, 10) |> elem(1) == "change 1 of 3, staged"
      assert working(diff, 26) |> elem(1) == "change 2 of 3, partly staged"
      assert working(diff, 40) |> elem(1) == "change 3 of 3"
    end

    test "what differs and is not a line is said" do
      crlf = %{right: right(%{line_ending: :crlf})}
      assert working(crlf) |> elem(1) == "Line endings: LF → CRLF · No differences in the text"

      bare = %{right: right(%{final_newline?: false})}
      assert working(bare) |> elem(1) =~ "No newline at end of file"
      assert base(%{left: left(%{final_newline?: false})}) |> elem(1) =~ "No newline at end"

      both = %{left: left(%{final_newline?: false}), right: right(%{final_newline?: false})}
      refute working(both) |> elem(1) =~ "newline"
      new = %{left: left(%{absent?: true}), right: right(%{line_ending: :crlf})}
      assert working(new) |> elem(1) == "No differences"
    end

    test "a file that is gone has no changes to count" do
      gone = %{state: {:unshowable, :absent}, right: nil}
      assert working(gone) == {"Your file · a.ex", ""}
      assert Comparison.gone(diff(gone)) == "You deleted this file"
    end

    test "a target that is a revision is named as the base is" do
      other = %{target: "1234567 · feature/x"}
      assert working(other) == {"feature/x (1234567) · a.ex", "No differences"}
      assert Comparison.gone(diff(other)) == "Not in feature/x"
    end
  end

  test "moving: the next and the previous change from a line" do
    starts = [{10, 10}, {20, 25}]
    assert Comparison.step(starts, 1, :next) == 10
    assert Comparison.step(starts, 10, :next) == 25
    assert Comparison.step(starts, 25, :next) == nil
    assert Comparison.step(starts, 25, :previous) == 10
    assert Comparison.step(starts, 12, :previous) == 10
    assert Comparison.step(starts, 10, :previous) == nil
  end

  test "the refusal names the revision" do
    diff = diff(%{target: "1234567 · feature"})

    assert Comparison.refusal(diff, :base) ==
             "This side is main as of a4465ae and cannot be edited"

    assert Comparison.refusal(diff, :target) ==
             "This side is feature as of 1234567 and cannot be edited"
  end

  test "it is quiet about a diff before there is one" do
    assert VcsStore.initial().selected == nil
    assert Comparison.header(diff(%{path: nil, left: nil, right: nil}), :base, 1) == {"", ""}
  end

  test "the line that was there before a line" do
    alias Quillex.Diff.Hunk
    hunk = &%Hunk{old_start: &1, old_count: &2, new_start: &3, new_count: &4}
    before = fn hunks, lines -> Enum.map(lines, &Comparison.line_before(hunks, &1)) end

    assert before.([], [1, 9]) == [1, 9]
    # Two lines became three.
    assert before.([hunk.(5, 2, 5, 3)], 4..8) == [4, 5, 6, 6, 7]
    # Two were added after the fourth.
    assert before.([hunk.(4, 0, 5, 2)], 4..7) == [4, 4, 4, 5]
    # Two were removed after the fourth.
    assert before.([hunk.(5, 2, 4, 0)], 3..5) == [3, 4, 7]
    # The whole file is new, or its start is gone.
    assert before.([hunk.(0, 0, 1, 3)], 1..3) == [1, 1, 1]
    assert before.([hunk.(1, 2, 0, 0)], 1..2) == [3, 4]
    # The last hunk above is the one that counts.
    assert before.([hunk.(2, 1, 2, 2), hunk.(9, 1, 10, 1)], [5, 10, 11]) == [4, 9, 10]
  end
end
