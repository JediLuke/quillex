defmodule Quillex.GUI.ChangesPaneModelTest do
  use ExUnit.Case, async: true

  alias Quillex.GUI.ChangesPaneModel, as: Model
  alias Quillex.RadixCache.VcsStore
  alias Quillex.VCS.{Change, Error, Repo, Revision, Status}

  @now ~U[2026-06-10 12:00:00Z]
  @left %Revision{
    id: String.duplicate("a", 40),
    short: "a4465ae",
    subject: "s",
    author: "x",
    committed_at: ~U[2026-06-07 11:00:00Z]
  }

  defp vcs(changes, extra \\ %{}) do
    counted = Enum.reject(changes, &is_nil(&1.added))

    VcsStore.initial()
    |> Map.merge(%{
      active?: true,
      repo: %Repo{system: :git, root: "/r", impl: Quillex.VCS.Git},
      availability: :ok,
      status: %Status{head: @left, branch: "work"},
      changes: changes,
      totals: %{
        files: length(changes),
        added: Enum.sum_by(counted, & &1.added),
        removed: Enum.sum_by(counted, & &1.removed)
      }
    })
    |> put_in([:comparison, :base], "main")
    |> put_in([:comparison, :left], @left)
    |> Map.merge(extra)
  end

  defp build(vcs, opts \\ []) do
    Model.build(vcs, Keyword.merge([folder: "/p", columns: 40, now: @now], opts))
  end

  defp change(path, status \\ :modified, extra \\ %{}),
    do: struct!(%Change{path: path, status: status, added: 1, removed: 1}, extra)

  defp texts(model), do: Enum.map(model.header.lines, & &1.text)
  defp labels(model), do: Enum.map(model.rows, &{&1.depth, &1.label})

  defp in_tree(vcs, view \\ %{}),
    do: %{vcs | view: Map.merge(vcs.view, Map.merge(%{layout: :tree}, view))}

  test "the order is the one asked for, and by path between equals" do
    vcs =
      vcs([
        change("b/z.ex", :modified, %{added: 5}),
        change("a/y.ex", :added, %{added: 9}),
        change("c/A.ex", :modified, %{added: 5}),
        change("bin", :modified, %{added: nil, removed: nil})
      ])

    in_order = fn sort -> Model.order(put_in(vcs.view.sort, sort)) end
    assert in_order.(:path) == ["a/y.ex", "b/z.ex", "bin", "c/A.ex"]
    assert in_order.(:name) == ["c/A.ex", "bin", "a/y.ex", "b/z.ex"]
    assert in_order.(:status) == ["b/z.ex", "bin", "c/A.ex", "a/y.ex"]
    assert in_order.(:most_changed) == ["a/y.ex", "b/z.ex", "c/A.ex", "bin"]
  end

  describe "the header" do
    test "says how far the base has moved, and leads to the direct comparison" do
      note = {:base_moved, %{base: "main", commits: 1_412, files: 2}}
      model = build(put_in(vcs([change("a")]).comparison.note, note), columns: 200)

      assert %{id: :compare_directly, tone: :warning, text: text} = Enum.at(model.header.lines, 1)

      assert text ==
               "main has moved 1,412 commits since this branch started. " <>
                 "Compare directly? (2 files)"
    end

    test "spells the comparison out" do
      model =
        build(
          vcs([
            change("a", :modified, %{added: 2_140, removed: 318}),
            change("b", :added, %{added: 0, removed: 0})
          ])
        )

      assert texts(model) == [
               "Working copy  vs  main",
               "since branching · a4465ae (3 days)",
               "2 files  +2,140  −318",
               "0 of 2 reviewed"
             ]

      assert Enum.map(model.header.lines, & &1.id) == [nil, :base, nil, nil]
      # Each name leads to the choice of that side.
      assert hd(model.header.lines).parts == [
               {"Working copy", :target},
               {"  vs  ", nil},
               {"main", :base}
             ]

      assert model.header.close?
    end

    test "says when the comparison is direct, and why" do
      note = {:no_common_ancestor, %{base: "main", target: :working_copy}}

      model =
        vcs([change("a")])
        |> put_in([:comparison, :mode], :direct)
        |> put_in([:comparison, :note], note)
        |> build()

      text = Enum.join(texts(model), " ")
      assert text =~ "main and this branch share no history; comparing directly"
      assert text =~ "directly · a4465ae"
      assert Enum.all?(texts(model), &(String.length(&1) <= 40)), "a sentence is wrapped, not cut"
    end

    test "names a base that is gone, over an empty list" do
      model =
        vcs([])
        |> put_in([:comparison, :left], nil)
        |> put_in([:comparison, :note], {:base_gone, %{base: "main"}})
        |> build()

      assert "The base 'main' no longer exists" in texts(model)
      assert model.empty == nil
    end

    test "asks for a base when there is none" do
      model =
        vcs([])
        |> put_in([:comparison, :base], nil)
        |> put_in([:comparison, :left], nil)
        |> build()

      assert Enum.join(texts(model), " ") == "No base chosen. Pick what to compare against."
      assert Enum.all?(model.header.lines, &(&1.id == :base))
    end

    test "gives ages in one unit" do
      for {seconds, words} <- [
            {5, "just now"},
            {60, "1 minute"},
            {7_300, "2 hours"},
            {86_400, "1 day"},
            {20 * 86_400, "2 weeks"},
            {100 * 86_400, "3 months"},
            {800 * 86_400, "2 years"}
          ],
          do: assert(Model.age(DateTime.add(@now, -seconds), @now) == words)

      # A commit from a machine whose clock is ahead.
      assert Model.age(DateTime.add(@now, 500), @now) == "just now"
    end
  end

  describe "the list" do
    test "has a letter for every kind of change, so it reads without colour" do
      statuses = [
        :modified,
        :added,
        :deleted,
        :renamed,
        :copied,
        :type_changed,
        :unmerged,
        :untracked
      ]

      rows = build(vcs(for s <- statuses, do: change("#{s}", s))).rows
      letters = Map.new(rows, &{&1.id, &1.badge.text})

      assert letters == %{
               "modified" => "M",
               "added" => "A",
               "deleted" => "D",
               "renamed" => "R",
               "copied" => "C",
               "type_changed" => "T",
               "unmerged" => "U",
               "untracked" => "?"
             }

      assert for(%{struck?: true, id: id} <- rows, do: id) == ["deleted"]
    end

    test "is sorted by path, with the folder beneath the name" do
      rows = build(vcs([change("z.ex"), change("lib/b/y.ex"), change("lib/a.ex")])).rows

      assert Enum.map(rows, &{&1.label, &1.sublabel}) == [
               {"a.ex", "lib"},
               {"y.ex", "lib/b"},
               {"z.ex", nil}
             ]
    end

    test "counts lines, leaves zeroes out, and says bin where there are none" do
      rows =
        build(
          vcs([
            change("a", :modified, %{added: 1_200, removed: 0}),
            change("b", :modified, %{added: nil, removed: nil, binary?: true}),
            change("c", :untracked, %{added: nil, removed: nil}),
            change("d", :modified, %{added: nil, removed: nil, new_mode: 0o160000})
          ])
        ).rows

      assert Enum.map(rows, fn row -> Enum.map(row.trailing, & &1.text) end) ==
               [["+1,200"], ["bin"], [], ["module"]]
    end

    test "says what a renamed file was" do
      rows =
        build(
          vcs([
            change("lib/new.ex", :renamed, %{old_path: "lib/old.ex"}),
            change("lib/x/same.ex", :renamed, %{old_path: "lib/y/same.ex"})
          ])
        ).rows

      assert Enum.map(rows, & &1.label) == ["new.ex ← old.ex", "same.ex ← lib/y/same.ex"]
    end

    test "dots what was touched, and lights what is selected" do
      vcs = vcs([change("a"), change("b")], %{touched: MapSet.new([{nil, "b"}])})
      assert Enum.map(build(vcs).rows, & &1.marker) == [nil, :dot]
      assert build(%{vcs | selected: "b"}).selected_id == "b"
      assert build(%{vcs | selected: "gone"}).selected_id == nil
    end

    test "lights the first file, not a folder, until one is chosen" do
      vcs = vcs([change("lib/b"), change("lib/a")])
      assert build(vcs).selected_id == "lib/a"
      assert build(in_tree(vcs)).selected_id == "lib/a"
      assert build(vcs([])).selected_id == nil
    end

    test "narrows by any part of the path, whatever its case" do
      vcs = vcs([change("lib/One.ex"), change("test/two.ex")])
      narrowed = put_in(vcs.view.filter, "LIB/o")
      assert Enum.map(build(narrowed).rows, & &1.id) == ["lib/One.ex"]

      nothing = build(put_in(vcs.view.filter, "xyz"))
      assert nothing.empty.text == "No changed file matches 'xyz'."
      assert nothing.empty.action.id == :clear_filter
      assert nothing.header.filter, "the field must stay, or the filter could not be changed"
    end

    test "can draw, and find again, a path that is not text" do
      odd = change(<<"caf", 0xE9, "/a", 0xFF, ".txt">>)
      vcs = vcs([odd])
      %{rows: [row], selected_id: lit} = build(%{vcs | selected: odd.path})
      assert lit == row.id
      assert row.label == "a\\377.txt"
      assert row.sublabel == "caf\\351"
      assert Model.find(vcs, row.id) == odd
      refute Model.openable?(odd)
    end

    test "knows which rows have a file to open" do
      assert Model.openable?(change("a"))
      assert Model.openable?(change("a", :untracked))
      refute Model.openable?(change("a", :deleted))
      refute Model.openable?(change("a", :modified, %{new_mode: 0o160000}))
      refute Model.openable?(change("a", :added, %{new_mode: 0o120000}))
    end
  end

  describe "the tree" do
    @paths ~w(lib/gui/scenes/root/a.ex lib/gui/scenes/root/b.ex lib/vcs/c.ex test/vcs/d.ex top.txt)

    test "gives a chain of single folders one row, and counts files" do
      model = @paths |> Enum.map(&change/1) |> vcs() |> in_tree() |> build()

      assert labels(model) == [
               {0, "lib"},
               {1, "gui/scenes/root"},
               {2, "a.ex"},
               {2, "b.ex"},
               {1, "vcs"},
               {2, "c.ex"},
               {0, "test/vcs"},
               {1, "d.ex"},
               {0, "top.txt"}
             ]

      assert hd(model.rows).trailing == [%{text: "3", tone: :dim}]
      assert Enum.all?(model.rows, &(&1.sublabel == nil))
      ids = Enum.map(model.rows, & &1.id)
      assert ids == Enum.uniq(ids)
    end

    test "leaves out what is under a shut folder, until a filter finds it" do
      vcs = @paths |> Enum.map(&change/1) |> vcs()
      shut = in_tree(vcs, %{collapsed: MapSet.new(["lib/"])})
      assert labels(build(shut)) == [{0, "lib"}, {0, "test/vcs"}, {1, "d.ex"}, {0, "top.txt"}]
      refute hd(build(shut).rows).expanded?

      found = in_tree(vcs, %{collapsed: MapSet.new(["lib/"]), filter: "c.ex"})
      assert labels(build(found)) == [{0, "lib/vcs"}, {1, "c.ex"}]
    end
  end

  describe "nothing to list" do
    test "is always a sentence" do
      for {vcs, expected} <- [
            {%{VcsStore.initial() | active?: true, load: :loading}, "Comparing…"},
            {%{VcsStore.initial() | active?: true, availability: :no_repository},
             "No repository found at /p"},
            {vcs([]), "No differences between the working copy and main."},
            {vcs([], %{status: %Status{}, comparison: VcsStore.initial().comparison}),
             "This repository has no commits yet, so there is nothing to compare with."}
          ],
          do: assert(build(vcs).empty.text == expected)
    end

    test "is git's own words when git failed, with the rest a click away" do
      error = %Error{kind: :failed, message: "fatal: bad", detail: "fatal: bad\nmore"}
      empty = build(vcs([], %{load: {:error, error}})).empty
      assert empty == %{text: "fatal: bad", action: %{id: :error_details, label: "Details"}}

      missing = %Error{kind: :not_installed, message: "Quillex needs git"}
      initial = VcsStore.initial()

      vcs = %{
        initial
        | active?: true,
          availability: {:unavailable, missing},
          load: {:error, missing}
      }

      assert build(vcs).empty == %{text: "Quillex needs git", action: nil}
    end
  end

  test "is busy only while a comparison runs" do
    assert build(vcs([change("a")], %{load: :loading})).busy?
    refute build(vcs([change("a")])).busy?
  end

  test "the model is one the pane accepts" do
    model = ["a", "lib/b"] |> Enum.map(&change/1) |> vcs() |> in_tree() |> build()

    state =
      ScenicWidgets.RowPane.State.new(%{
        id: :p,
        frame: Widgex.Frame.new(pin: {0, 0}, size: {300, 300}),
        model: model
      })

    assert ScenicWidgets.RowPane.State.row_count(state) == 3
  end

  describe "going through the files" do
    test "is in the order of the list, or of the tree with its folders open" do
      changes = [change("z.ex"), change("lib/b.ex"), change("a.ex")]
      assert Model.order(vcs(changes)) == ["a.ex", "lib/b.ex", "z.ex"]
      # In the tree folders come first, and a shut one is no reason to skip.
      shut = in_tree(vcs(changes), %{collapsed: MapSet.new(["lib/"])})
      assert Model.order(shut) == ["lib/b.ex", "a.ex", "z.ex"]
      assert Model.order(in_tree(vcs(changes), %{filter: "b."})) == ["lib/b.ex"]
    end

    test "stops at the ends, and starts there when no listed file is selected" do
      vcs = vcs([change("a"), change("b"), change("c")])
      ids = Model.order(vcs)
      on = &Model.beside(ids, %{vcs | selected: &1}, &2)
      assert on.("a", :next) == "b"
      assert on.("c", :next) == nil
      assert on.("b", :previous) == "a"
      assert on.("a", :previous) == nil
      assert on.(nil, :next) == "a"
      assert on.(nil, :previous) == "c"
      assert Model.beside([], vcs, :next) == nil
    end
  end

  describe "against the last commit" do
    defp staging(changes, extra \\ %{}) do
      vcs(changes, Map.merge(%{staging: %{index: 1}}, extra))
      |> put_in([:comparison, :base], "HEAD")
    end

    defp ids(vcs), do: Enum.map(build(vcs).rows, & &1.id)

    setup do
      {:ok,
       changes: [
         change("lib/a.ex", :modified, %{area: :staged}),
         change("lib/a.ex", :modified, %{area: :unstaged}),
         change("lib/b/c.ex", :deleted, %{area: :unstaged}),
         change("new", :untracked, %{area: :unstaged, added: nil, removed: nil})
       ]}
    end

    test "there is a section for each kind, and none that is empty", %{changes: changes} do
      assert ids(staging(changes)) == [
               {:section, :staged},
               {:staged, "lib/a.ex"},
               {:section, :unstaged},
               {:unstaged, "lib/a.ex"},
               {:unstaged, "lib/b/c.ex"},
               {:section, :untracked},
               {:unstaged, "new"}
             ]

      assert ids(staging(tl(changes))) |> hd() == {:section, :unstaged}
      assert "last commit · a4465ae (3 days)" in texts(build(staging(changes)))
      assert build(staging([])).empty.text =~ "Nothing to commit"
    end

    test "each row's buttons are what can be done there", %{changes: changes} do
      buttons =
        Map.new(build(staging(changes)).rows, &{&1.id, Enum.map(&1.actions, fn a -> a.id end)})

      assert buttons[{:section, :staged}] == [:unstage]
      assert buttons[{:section, :unstaged}] == [:stage]
      assert buttons[{:staged, "lib/a.ex"}] == [:unstage]
      assert buttons[{:unstaged, "new"}] == [:discard, :stage]
      assert Enum.all?(build(vcs([change("a")])).rows, &(&1.actions == []))
    end

    test "sections and folders shut apart, and stand for what is in them", %{changes: changes} do
      vcs = staging(changes)
      shut = put_in(vcs.view.collapsed, MapSet.new([{:section, :unstaged}]))
      assert {:section, :unstaged} in ids(shut)
      refute {:unstaged, "lib/a.ex"} in ids(shut)
      assert {:unstaged, "lib/a.ex"} in Model.order(shut)

      tree = in_tree(vcs, %{collapsed: MapSet.new([{:staged, "lib/"}])})
      assert {:unstaged, "lib/a.ex"} in ids(tree)
      refute {:staged, "lib/a.ex"} in ids(tree)

      paths = fn id -> Enum.map(Model.changes_of(tree, id), &{&1.area, &1.path}) end
      assert paths.({:unstaged, "lib/"}) == [unstaged: "lib/a.ex", unstaged: "lib/b/c.ex"]
      assert paths.({:section, :untracked}) == [unstaged: "new"]
      assert paths.({:staged, "lib/a.ex"}) == [staged: "lib/a.ex"]
      # Only what a filter leaves on show.
      filtered = put_in(vcs.view.filter, "c.ex")
      assert [%{path: "lib/b/c.ex"}] = Model.changes_of(filtered, {:section, :unstaged})
    end

    test "the next file after one that is staged is the one in its place", %{changes: changes} do
      vcs = staging(changes, %{selected: "lib/aa.ex", area: :unstaged})
      assert Model.beside(Model.order(vcs), vcs, :next) == {:unstaged, "lib/b/c.ex"}
      assert Model.beside(Model.order(vcs), vcs, :previous) == {:unstaged, "lib/a.ex"}
    end

    test "a discard is offered back, and its name gives way to that", %{changes: changes} do
      model = build(staging(changes, %{undo: %{label: String.duplicate("long", 20)}}))
      line = List.last(model.header.lines)
      assert {"  Undo discard", :undo_discard} = List.last(line.parts)
      assert String.length(line.text) <= 40
    end
  end

  describe "review ticks" do
    setup do
      changes = [
        change("a.ex"),
        change("lib/b.ex"),
        change("lib/c.ex"),
        change("sub/", :untracked)
      ]

      reviews = %{{nil, "a.ex"} => :reviewed, {nil, "lib/b.ex"} => :changed}
      {:ok, vcs: vcs(changes, %{reviews: reviews})}
    end

    test "each file has a box, and one that has changed since says so", %{vcs: vcs} do
      model = build(vcs)

      assert Enum.map(model.rows, &{&1.id, &1.check, &1.sublabel}) == [
               {"a.ex", true, nil},
               {"lib/b.ex", :mixed, "lib · changed since reviewed"},
               {"lib/c.ex", false, "lib"},
               {"sub/", nil, "sub"}
             ]

      line = List.last(model.header.lines)
      # Another repository is not counted: it cannot be ticked.
      assert line.text == "1 of 3 reviewed · 1 changed since  Hide"
      assert List.last(line.parts) == {"  Hide", :hide_reviewed}

      assert List.last(build(vcs, columns: 34).header.lines).text ==
               "1 of 3 reviewed · 1 changed  Hide"

      assert Enum.find(build(in_tree(vcs)).rows, &(&1.kind == :branch)).check == nil
    end

    test "hidden, they are still counted, and the next file is the one after", %{vcs: vcs} do
      vcs = put_in(vcs.view.hide_reviewed?, true)
      assert Model.order(vcs) == ["lib/b.ex", "lib/c.ex", "sub/"]
      assert List.last(build(vcs).header.lines).text =~ "1 of 3 reviewed"

      vcs = %{
        vcs
        | reviews: Map.put(vcs.reviews, {nil, "lib/b.ex"}, :reviewed),
          selected: "lib/b.ex"
      }

      assert Model.beside(Model.order(vcs), vcs, :next) == "lib/c.ex"
      assert Model.beside(Model.order(vcs), vcs, :previous) == nil
    end

    test "the next unreviewed one is after the selected, and round", %{vcs: vcs} do
      assert Model.next_unreviewed(vcs) == "lib/b.ex"
      assert Model.next_unreviewed(%{vcs | selected: "lib/b.ex"}) == "lib/c.ex"
      assert Model.next_unreviewed(%{vcs | selected: "lib/c.ex"}) == "lib/b.ex"
      reviews = Map.new(~w(a.ex lib/b.ex lib/c.ex), &{{nil, &1}, :reviewed})
      assert Model.next_unreviewed(%{vcs | reviews: reviews}) == nil
    end

    test "with nothing left the list says so", %{vcs: vcs} do
      vcs = %{vcs | changes: [hd(vcs.changes)], view: %{vcs.view | hide_reviewed?: true}}
      assert %{text: "Every file is reviewed.", action: %{id: :show_reviewed}} = build(vcs).empty
      # What was typed is the reason, if it matches nothing.
      vcs = put_in(vcs.view.filter, "zzz")
      assert build(vcs).empty.action.id == :clear_filter
    end
  end
end
