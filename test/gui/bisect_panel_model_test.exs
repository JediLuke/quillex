defmodule Quillex.GUI.BisectPanelModelTest do
  # What the panel says in each state of a search. Words, not colours only.
  use ExUnit.Case, async: true

  alias Quillex.GUI.BisectPanelModel
  alias Quillex.RadixCache.BisectStore
  alias Quillex.VCS.{Bisect, Revision}

  @now ~U[2026-06-01 12:00:00Z]

  defp revision(n) do
    %Revision{
      id: "id#{n}",
      short: "s#{n}",
      subject: "c#{n}",
      author: "Ann",
      committed_at: DateTime.add(@now, -n, :day)
    }
  end

  defp session(states, more \\ %{}) do
    commits =
      for {n, state} <- states, do: %{revision: revision(n), parents: [], state: state}

    struct!(
      %Bisect{
        where: :copy,
        folder: "/home/me/.cache/quillex/bisect/project-0123456789ab",
        bad: revision(9),
        good: revision(1),
        commits: commits,
        current: Enum.find_value(states, fn {n, state} -> state == :current && "id#{n}" end)
      },
      more
    )
  end

  defp build(view, columns \\ 60),
    do:
      BisectPanelModel.build(Map.merge(BisectStore.initial(), view),
        columns: columns,
        shown: "s5",
        now: @now
      )

  defp said(model), do: Enum.map_join(model.header.lines, "\n", & &1.text)
  defp actions(model), do: Map.new(model.header.actions, &{&1.id, &1.enabled?})

  @states [{9, :bad}, {7, :after}, {5, :current}, {4, :skipped}, {3, :untested}, {2, :good}]

  test "going, it asks about one commit and can be answered" do
    model = build(%{phase: :going, session: session(@states, %{answers: [{:skip, "id4"}]})})
    assert said(model) =~ "s5 c5"
    assert said(model) =~ "about 2 steps"
    assert said(model) =~ "project-0123456789ab"

    assert actions(model) ==
             %{good: true, bad: true, skip: true, undo: true, run: true, stop: true}

    marks = for row <- model.rows, do: {row.label, Enum.map(row.trailing, & &1.text)}

    assert marks == [
             {"c9", ["bad"]},
             {"c7", ["after a bad one"]},
             {"c5", ["testing"]},
             {"c4", ["skipped"]},
             {"c3", []},
             {"c2", ["good"]}
           ]

    assert hd(model.rows).sublabel == "s9 · Ann · 9 days ago"
    # What was passed over is not marked as what is broken is.
    tones = for %{trailing: [mark]} <- model.rows, into: %{}, do: {mark.text, mark.tone}
    refute tones["skipped"] == tones["bad"]
    assert tones["skipped"] == :changed
    assert model.selected_id == "id5"
  end

  test "nothing can be asked for while something is being done, but that it stops" do
    model = build(%{phase: :going, session: session(@states), doing: :good})
    refute Enum.any?(Map.values(actions(model)))
    assert model.busy?

    run = %{command: "mix test", prepare: "", state: :running}
    model = build(%{phase: :going, session: session(@states), run: run})
    assert %{good: false, bad: false, undo: false, cancel_run: true, stop: true} = actions(model)
    refute Map.has_key?(actions(model), :run)
    assert said(model) =~ "mix test"

    model =
      build(%{
        phase: :going,
        session: session(@states),
        run: %{run | state: {:failed, "It could not be run"}}
      })

    assert said(model) =~ "It could not be run"
    assert %{good: true, output: true} = actions(model)
  end

  test "found, it says which, and its id can be copied" do
    states = [{9, :bad}, {5, :culprit}, {3, :good}]
    answers = [{:bad, "id5"}, {:good, "id3"}]
    session = session(states, %{result: {:found, "id5"}, answers: answers})
    model = build(%{phase: :going, session: session})
    assert said(model) =~ "First bad commit"
    assert said(model) =~ "s5 c5"
    assert %{good: false, copy_id: true, undo: true, stop: true} = actions(model)
    assert Enum.find(model.rows, &(&1.id == "id5")).trailing == [%{text: "first bad", tone: :bad}]
  end

  test "where there is no room for the whole name, the id and the age are still there" do
    named =
      put_in(
        session([{9, :bad}]).commits,
        [Access.at(0), :revision, Access.key(:author)],
        "Bartholomew Longname"
      )

    session = %{session([{9, :bad}]) | commits: named}
    [row] = build(%{phase: :going, session: session}, 30).rows
    assert row.sublabel == "s9 · Bartholome… · 9 days ago"
    assert String.length(row.sublabel) == 30 - 1
  end

  test "one of several, when the others were skipped" do
    states = [{9, :bad}, {5, :skipped}, {4, :skipped}, {3, :good}]
    session = session(states, %{result: {:one_of, ["id9", "id5", "id4"]}})
    model = build(%{phase: :going, session: session})
    assert said(model) =~ "one of 3"
    marks = for row <- model.rows, do: Enum.map(row.trailing, & &1.text)
    assert marks == [["bad, or first bad"], ["skipped"], ["skipped"], ["good"]]
  end

  test "one from before can be taken up or stopped, and nothing else" do
    model = build(%{phase: :offered, session: session(@states)})
    assert said(model) =~ "has not finished"
    assert actions(model) == %{resume: true, stop: true}
  end

  test "a terminal's has no buttons" do
    model = build(%{phase: :watching, session: session(@states, %{where: :checkout})})
    assert said(model) =~ "terminal"
    assert actions(model) == %{}
    # And may not have both its ends yet.
    empty = %Bisect{where: :checkout, folder: "/project"}
    model = build(%{phase: :watching, session: empty})
    assert model.rows == []
    assert model.empty.text =~ "good and a bad"
  end

  test "a long folder keeps the end, and names are never broken over lines" do
    model = build(%{phase: :going, session: session(@states)}, 30)
    line = Enum.find(model.header.lines, &(&1.id == :copy_folder))
    assert String.length(line.text) <= 30
    assert line.text =~ "0123456789ab"
  end
end
