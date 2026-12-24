defmodule Quillex.GUI.CommitBoxTest do
  use ExUnit.Case, async: true

  alias Quillex.GUI.CommitBox

  @view %{count: 0, amend: nil, committing?: false, outcome: nil}

  defp failed(message, detail),
    do: %{@view | outcome: %{ok?: false, kind: :commit_failed, message: message, detail: detail}}

  test "the button counts what is staged" do
    assert CommitBox.label(@view) == "Commit"
    assert CommitBox.label(%{@view | count: 1}) == "Commit 1 file"
    assert CommitBox.label(%{@view | count: 12}) == "Commit 12 files"
    assert CommitBox.label(%{@view | amend: %{message: "m", short: "abc"}}) == "Amend last commit"
    assert CommitBox.label(%{@view | amend: :loading, count: 1}) == "Commit 1 file"
    assert CommitBox.label(%{@view | count: 1, committing?: true}) == "Committing…"

    # Where that does not fit.
    assert CommitBox.label(%{@view | count: 12}, 15) == "Commit 12 files"
    assert CommitBox.label(%{@view | count: 12}, 14) == "Commit"
    assert CommitBox.label(%{@view | amend: %{message: "m", short: "abc"}}, 8) == "Amend"
    assert CommitBox.label(%{@view | committing?: true}, 8) == "Wait…"
  end

  test "of a hook's output the end is shown, in as many columns as there are" do
    output = Enum.map_join(1..9, "\n", &"finding #{&1}") <> "\n"

    assert CommitBox.result(failed("Not committed: finding 1", output), 40) ==
             [bad: "Not committed: finding 1", dim: "finding 8", dim: "finding 9"]

    assert CommitBox.result(failed("Not committed: finding 1", output), 8) ==
             [bad: "Not com…", dim: "finding…", dim: "finding…"]
  end

  test "what has no more to say says it once" do
    assert CommitBox.result(failed("Nothing is staged", "Nothing is staged"), 40) ==
             [bad: "Nothing is staged"]

    # What a hook prints is not drawn as it is.
    assert [bad: "␛[31mno"] = CommitBox.result(failed("\e[31mno", "\e[31mno"), 40)
  end

  test "of a snapshot it takes the commits, and no other write's outcome" do
    changes = [%{area: :staged}, %{area: :unstaged}, %{area: :staged}]
    outcome = %{id: 1, action: :stage, ok?: true, kind: nil, message: "Staged", detail: ""}
    vcs = %{changes: changes, amend: nil, writing: :commit, outcome: outcome}

    assert CommitBox.view(vcs) == %{count: 2, amend: nil, committing?: true, outcome: nil}
    assert CommitBox.view(%{vcs | outcome: %{outcome | action: :commit}}).outcome.id == 1
  end
end
