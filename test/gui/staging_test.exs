defmodule Quillex.GUI.StagingTest do
  use ExUnit.Case, async: true

  alias Quillex.GUI.Staging
  alias Quillex.VCS.{Change, Part}

  defp doc(selection), do: %{cursor: %{line: 7, col: 3}, selection: selection}

  test "without a selection it is the caret's change that is meant, else the lines" do
    assert Staging.pick(:right, doc(nil)) == {:line, :right, 7}
    assert Staging.pick(:left, doc(%{start: {2, 4}, end: {5, 1}})) == {:lines, :left, 2, 4}
    # Dragged upwards, and within one line.
    assert Staging.pick(:right, doc(%{start: {5, 2}, end: {3, 9}})) == {:lines, :right, 3, 5}
    assert Staging.pick(:right, doc(%{start: {5, 1}, end: {5, 9}})) == {:lines, :right, 5, 5}
  end

  test "a command says why it has nothing to do" do
    against_head = %{staging: %{index: 1}}
    assert Staging.refusal(%{staging: nil}, %{path: "a", area: nil}, :stage) =~ "HEAD"
    assert Staging.refusal(against_head, %{path: "a", area: :staged}, :stage) =~ "Unstaged"
    assert Staging.refusal(against_head, %{path: "a", area: :staged}, :discard) =~ "Unstage it"
    assert Staging.refusal(against_head, %{path: "a", area: :unstaged}, :unstage) =~ "Staged"
    assert Staging.refusal(against_head, %{path: "a", area: :unstaged}, :discard) == nil
  end

  test "the question names what will be lost" do
    change = %Change{path: "lib/a.ex", status: :modified, added: 3, removed: 1}
    part = %Part{change: change, hunks: [], left: [], right: []}
    assert {"Discard 12 lines in a.ex?", _} = Staging.question({:part, part}, 12)
    assert {"Discard 1 line in a.ex?", _} = Staging.question({:part, part}, 1)

    assert {"Discard the changes in a.ex?", message} = Staging.question({:files, [change]}, nil)
    assert message =~ "+3 −1 lines"

    new = %Change{path: "n\nl", status: :untracked}
    assert {"Delete n␊l?", message} = Staging.question({:files, [new]}, nil)
    assert message =~ "deletes the file"

    gone = %{change | status: :deleted}
    assert {"Bring back a.ex?", _} = Staging.question({:files, [gone]}, nil)

    assert {"Discard the changes in 5 files?", message} =
             Staging.question({:files, [new, change, change, change, change]}, nil)

    assert message =~ "n␊l, a.ex, a.ex and 2 more. 1 of them not tracked, and deleted."
  end

  test "the trust question speaks of filters and hooks" do
    {_title, message} = Staging.trust_question("/r/p")
    for word <- ["/r/p", "filters", "hooks", "once"], do: assert(message =~ word)
  end
end
