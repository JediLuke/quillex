defmodule Quillex.GUI.BasePickerModelTest do
  use ExUnit.Case, async: true

  alias Quillex.GUI.BasePickerModel, as: Model
  alias Quillex.RadixCache.VcsStore
  alias Quillex.VCS.Ref

  @now ~U[2026-07-10 12:00:00Z]

  defp ref(name, kind, days, opts \\ []) do
    struct!(
      %Ref{
        name: name,
        kind: kind,
        revision: "abc",
        committed_at: DateTime.add(@now, -days, :day),
        subject: "x"
      },
      opts
    )
  end

  defp vcs(refs) do
    initial = VcsStore.initial()
    %{initial | refs: refs, comparison: %{initial.comparison | base: "main"}}
  end

  @refs [
    {"work", :branch, 0},
    {"half", :branch, 1},
    {"main", :branch, 3},
    {"origin/main", :remote, 3},
    {"v1.0", :tag, 36}
  ]

  defp loaded(changes \\ %{}) do
    refs = for {name, kind, days} <- @refs, do: ref(name, kind, days, current?: name == "work")

    vcs(
      {:ok,
       Map.merge(%{refs: refs, behind: %{"half" => 3, "main" => 5}, default: "main"}, changes)}
    )
  end

  defp build(vcs, picker \\ %{}),
    do: Model.build(vcs, Map.merge(Model.new(:base), picker), now: @now)

  defp ids(model), do: Enum.map(model.rows, & &1.id)
  defp row(model, id), do: Enum.find(model.rows, &(&1.id == id))
  defp said(row), do: Enum.map(row.trailing, & &1.text)

  test "the default first, then the branches this one contains, the nearest first, then HEAD" do
    model = build(loaded())

    assert [:suggested, {:suggested, "main"}, {:suggested, "half"}, {:suggested, "HEAD"} | _] =
             ids(model)

    assert said(row(model, {:suggested, "main"})) == ["where this branch started", "3 days"]
    assert said(row(model, {:suggested, "half"})) == ["3 commits behind HEAD", "1 day"]
    assert said(row(model, {:suggested, "HEAD"})) == ["last commit: uncommitted work only"]
  end

  test "every name is under its kind, with its age, and the base in use is marked" do
    model = build(loaded())

    assert Enum.drop(ids(model), 4) == [
             :branch,
             {:branch, "work"},
             {:branch, "half"},
             {:branch, "main"},
             :remote,
             {:remote, "origin/main"},
             :tag,
             {:tag, "v1.0"}
           ]

    assert said(row(model, {:tag, "v1.0"})) == ["5 weeks"]
    assert said(row(model, {:branch, "work"})) == ["this branch", "just now"]
    assert row(model, {:branch, "main"}).marker == :dot
    assert row(model, {:branch, "half"}).marker == nil
  end

  test "a section that is shut keeps its row; one with nothing in it has none" do
    model = build(loaded(), %{collapsed: MapSet.new([:branch])})
    refute row(model, :branch).expanded?
    refute {:branch, "half"} in ids(model)
    refs = {:ok, %{refs: [ref("main", :branch, 1)], behind: %{}, default: nil}}
    assert ids(build(vcs(refs))) == [:suggested, {:suggested, "HEAD"}, :branch, {:branch, "main"}]
  end

  test "a filter leaves the names with it, and offers what was typed as a revision" do
    model = build(loaded(), %{filter: "MAI"})

    assert ids(model) == [
             :suggested,
             {:suggested, "main"},
             :branch,
             {:branch, "main"},
             :remote,
             {:remote, "origin/main"},
             {:typed, "MAI"}
           ]

    assert model.selected_id == {:suggested, "main"}

    model = build(loaded(), %{filter: " HEAD~3 "})
    assert ids(model) == [{:typed, "HEAD~3"}]
    assert model.selected_id == {:typed, "HEAD~3"}
    # The name typed in full is taken before one that only has it in it.
    assert build(loaded(), %{filter: "origin/main"}).selected_id == {:remote, "origin/main"}
    # A name in the list needs no second row.
    refute {:typed, "half"} in ids(build(loaded(), %{filter: "half"}))
  end

  test "what a row stands for" do
    assert Model.revision(loaded(), {:branch, "half"}) == "half"
    assert Model.revision(loaded(), {:suggested, "HEAD"}) == "HEAD"
    assert Model.revision(loaded(), {:typed, "HEAD~3"}) == "HEAD~3"
  end

  test "for the target the working copy is first, and it is the one in use" do
    model = build(loaded(), Model.new(:target))
    assert hd(model.header.lines).text == "Show the changes in"

    assert [:suggested, {:suggested, "Working copy"}, {:suggested, "HEAD"}, :branch | _] =
             ids(model)

    assert model.selected_id == {:suggested, "Working copy"}
    assert row(model, {:suggested, "Working copy"}).marker == :dot
    assert row(model, {:branch, "main"}).marker == nil
    assert Model.revision(loaded(), {:suggested, "Working copy"}) == :working_copy

    other = put_in(loaded().comparison.target, "half")
    assert row(build(other, Model.new(:target)), {:branch, "half"}).marker == :dot
  end

  test "a revision that was refused is said to be, until something else is typed" do
    refused = %{side: :base, revspec: "mian", message: "'mian' does not name a revision"}
    vcs = %{loaded() | refused: refused}
    says = fn picker -> List.last(build(vcs, picker).header.lines) end

    assert %{text: "'mian' does not name a revision", tone: :warning} = says.(%{filter: "mian"})
    assert %{tone: :dim} = says.(%{filter: "mia"})
    assert %{tone: :dim} = says.(%{Model.new(:target) | filter: "mian"})
  end

  test "while the names are read, and when they cannot be" do
    assert build(vcs(:loading)).empty.text =~ "Reading"
    error = %Quillex.VCS.Error{kind: :failed, message: "git said no", detail: ""}
    assert build(vcs({:error, error})).empty.text == "git said no"
  end

  describe "the two ends of a bisect" do
    test "the broken one is the last commit unless something else is said" do
      model = Model.build(loaded(), Model.new(:bad), now: @now)
      assert [:suggested, {:suggested, "HEAD"}, :branch | _] = ids(model)
      assert model.selected_id == {:suggested, "HEAD"}
      assert hd(model.header.lines).text =~ "broken"
    end

    test "the good one is the newest tag, then where the branch started; and what was said is there" do
      picker = Map.put(Model.new(:good), :bad, "HEAD")
      model = Model.build(loaded(), picker, now: @now)

      assert [:suggested, {:suggested, "v1.0"}, {:suggested, "main"}, {:suggested, "half"} | _] =
               ids(model)

      assert model.selected_id == {:suggested, "v1.0"}
      assert Model.revision(loaded(), {:suggested, "v1.0"}) == "v1.0"
      line = Enum.find(model.header.lines, &(&1.id == :bad))
      assert line.text =~ "HEAD"
    end

    test "why it cannot be is said until something else is asked" do
      picker = Map.put(Model.new(:good), :bad, "HEAD")
      model = Model.build(loaded(), picker, now: @now, refused: "They are the same commit")
      assert %{tone: :warning} = Enum.find(model.header.lines, &(&1.text =~ "the same commit"))
    end
  end
end
