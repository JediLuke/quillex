defmodule Quillex.GUI.ChangesPaneModelTest do
  use ExUnit.Case, async: true

  alias Quillex.GUI.ChangesPaneModel, as: Model
  alias Quillex.RadixCache.TreeStore
  alias Quillex.RadixCache.{TreeStore, VcsStore}
  alias Quillex.VCS.{Change, Error, Repo, Revision, Status}

  @now ~U[2026-06-10 12:00:00Z]
  @left %Revision{
    id: String.duplicate("a", 40),
    short: "a4465ae",
    subject: "s",
    author: "x",
    committed_at: ~U[2026-06-07 11:00:00Z]
  }

  # A comparison of branches, as a list, and with staging/2 what is not committed yet.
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
    |> Map.put(:showing, :branches)
    |> put_in([:comparison, :base], "main")
    |> put_in([:comparison, :mode], :since_branching)
    |> put_in([:comparison, :left], @left)
    |> put_in([:view, :layout], :list)
    |> Map.merge(extra)
  end

  defp build(vcs, opts \\ []) do
    given = [
      folder: "/p",
      columns: 40,
      now: @now,
      tree: TreeStore.initial(),
      open: nil,
      option_width: 130
    ]

    Model.build(vcs, Keyword.merge(given, opts))
  end

  # Of every file, with those of `folders` read.
  defp tree(vcs, folders, opts \\ []) do
    {found, opts} = Keyword.pop(opts, :found)
    tree = %{folders: folders, found: found, looking?: false}
    build(put_in(vcs.view.show_unmodified?, true), [tree: tree] ++ opts)
  end

  defp change(path, status \\ :modified, extra \\ %{}),
    do: struct!(%Change{path: path, status: status, added: 1, removed: 1}, extra)

  defp texts(model), do: Enum.map(model.header.lines, & &1.text)
  # Without the bars over the parts of the list.
  defp files(model), do: Enum.reject(model.rows, &(&1.kind == :section))
  defp labels(model), do: model |> files() |> Enum.map(&{&1.depth, &1.label})

  defp bar(model, section), do: Enum.find(model.rows, &(&1.id == {:section, section}))
  defp counted(model, section), do: Enum.map(bar(model, section).trailing, & &1.text)
  defp setting(model, id), do: Enum.find(model.header.settings, &(&1.id == id))

  # What the switch says of itself, a line each.
  defp compared(model) do
    options = hd(model.header.controls).options
    options |> Enum.find(& &1.active?) |> Map.fetch!(:tooltip) |> String.split("\n")
  end

  defp control(model, id) do
    Enum.find_value(model.header.controls, fn
      %{kind: :segmented, options: options} -> Enum.find(options, &(&1.id == id))
      %{id: ^id} = picker -> picker
      _another -> nil
    end)
  end

  defp said(model), do: Enum.join(texts(model), " ")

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
    test "is a title, the switch, and nothing in words" do
      for vcs <- [vcs([change("a")]), staging([change("a", :modified, %{area: :unstaged})])] do
        header = build(vcs).header
        assert header.title == "VERSION CONTROL"
        assert header.close? and header.lines == [] and header.buttons == []
        assert header.filter == nil
      end

      vcs = put_in(vcs([]).view.filter?, true)
      assert build(vcs).header.filter, "asked for, it is there with nothing to filter too"
      assert %{controls: [], settings: []} = build(%{VcsStore.initial() | active?: true}).header
    end

    test "has the settings behind the gear" do
      ids = fn vcs -> Enum.map(build(vcs).header.settings, & &1.id) end
      all = ~w(show_unmodified filter commit layout sort include_untracked checklist)a
      vcs = staging([])
      assert ids.(vcs) == all
      assert ids.(vcs([])) == all ++ [:everything]
      assert ids.(put_in(vcs.view.checklist?, true)) == all ++ [:hide_reviewed]
      # Every file comes as a tree, by name.
      assert ids.(put_in(vcs.view.show_unmodified?, true)) == all -- [:layout, :sort]

      model = build(vcs)

      for id <- ~w(show_unmodified filter commit checklist)a,
          do: refute(setting(model, id).checked?)

      assert setting(model, :include_untracked).checked?
      assert setting(model, :layout).value == :list
      assert %{value: :path, option_width: 130} = setting(model, :sort)
      assert VcsStore.initial().view.layout == :tree
    end

    test "the switch says how far the base has moved" do
      note = {:base_moved, %{base: "main", commits: 1_412, files: 2}}
      model = build(put_in(vcs([change("a")]).comparison.note, note))
      assert model.header.lines == []

      assert List.last(compared(model)) ==
               "main has moved 1,412 commits since. Everything that differs: 2 files"
    end

    test "of branches: two buttons, and what is asked of them" do
      changes = [
        change("a", :modified, %{added: 2_140, removed: 318}),
        change("b", :added, %{added: 0, removed: 0})
      ]

      model = build(vcs(changes))

      assert compared(model) == [
               "What work added since it left main, uncommitted work included",
               "left at a4465ae · 3 days",
               "2 files  +2,140  −318"
             ]

      assert %{active?: true} = control(model, :show_branches)

      assert %{active?: false, tooltip: "What you changed" <> _} =
               control(model, :show_uncommitted)

      assert %{label: "main", caption: "From"} = control(model, :base)
      assert %{label: "Your files now", beside: nil} = control(model, :target)
      # Your files are no side to start from.
      assert setting(model, :swap) == nil
      assert %{checked?: false, enabled?: true} = setting(model, :everything)

      direct = build(put_in(vcs(changes).comparison.mode, :direct))
      assert hd(compared(direct)) == "Everything that differs between main and your files"
      assert setting(direct, :everything).checked?

      two = build(put_in(vcs(changes).comparison.target, "feature"))
      assert hd(compared(two)) == "What feature added since it left main"
      assert control(two, :target).beside == nil
      assert %{label: "Swap From and To", enabled?: true} = setting(two, :swap)
    end

    test "of what is not committed: the branch, and the commit as git has it" do
      line = fn status ->
        [change("a", :modified, %{area: :unstaged})]
        |> staging(%{status: status})
        |> build()
        |> compared()
        |> hd()
      end

      assert line.(%Status{head: @left, branch: "work"}) ==
               "work · since its last commit (HEAD a4465ae)"

      assert line.(%Status{head: @left}) == "No branch · since commit a4465ae (HEAD)"
      assert line.(%Status{branch: "main"}) == "main · no commits yet"

      model = build(staging([]))
      assert %{active?: true} = control(model, :show_uncommitted)
      assert control(model, :base) == nil
    end

    test "says what is on show in place of either, and neither is lit" do
      commit = %{
        short: "beef123",
        subject: "Told 4",
        author: "Ann",
        authored_at: ~U[2026-06-07 11:00:00Z]
      }

      back = %{commit: commit, to: %{showing: :uncommitted, over: nil, target: :working_copy}}
      model = build(vcs([change("a")], %{over: :commit, back: back}))

      assert ["‹ Back to Uncommitted", "Commit beef123, and what it changed", "Told 4" | _] =
               texts(model)

      assert hd(model.header.lines).id == :back
      for id <- [:show_uncommitted, :show_branches], do: refute(control(model, id).active?)
      assert control(model, :base) == nil

      step = put_in(vcs([change("a")], %{over: :step}).comparison.target, "abc1234")
      assert said(build(step)) =~ "Bisect: what commit abc1234 changed"
    end

    test "says of the branch one is on that Uncommitted is the same" do
      model = build(put_in(vcs([change("a")]).comparison.base, "work"))
      assert List.last(compared(model)) =~ "work is the branch you are on"
    end

    test "says why the comparison can only be direct" do
      note = {:no_common_ancestor, %{base: "main", target: :working_copy}}

      model =
        vcs([change("a")])
        |> put_in([:comparison, :mode], :direct)
        |> put_in([:comparison, :note], note)
        |> build()

      assert said(model) =~ "main and this branch share no history; comparing directly"
      assert hd(compared(model)) =~ "Everything that differs between main and your files"
      assert %{checked?: true, enabled?: false} = setting(model, :everything)
      assert Enum.all?(texts(model), &(String.length(&1) <= 40)), "a sentence is wrapped, not cut"
    end

    test "names a base that is gone, in the empty list" do
      model =
        vcs([])
        |> put_in([:comparison, :left], nil)
        |> put_in([:comparison, :note], {:base_gone, %{base: "main"}})
        |> build()

      assert %{text: "The base 'main' no longer exists.", action: %{id: :base}} = model.empty
    end

    test "asks for a base when there is none" do
      model =
        vcs([])
        |> put_in([:comparison, :base], nil)
        |> put_in([:comparison, :left], nil)
        |> build()

      assert %{text: "No base chosen. Pick what to compare against."} = model.empty
      assert model.empty.action.id == :base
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

      rows = files(build(vcs(for s <- statuses, do: change("#{s}", s))))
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
      # A name is in its letter's colour, but for one there is no telling about yet.
      for row <- rows, row.id != "untracked", do: assert(row.tone == row.badge.tone)
      assert List.last(rows).tone == :text
    end

    test "is sorted by path, with the folder after the name" do
      model = build(vcs([change("z.ex"), change("lib/b/y.ex"), change("lib/a.ex")]))
      assert model.sublabels == :inline
      rows = files(model)

      assert Enum.map(rows, &{&1.label, &1.sublabel}) == [
               {"a.ex", "lib"},
               {"y.ex", "lib/b"},
               {"z.ex", nil}
             ]
    end

    test "counts lines, leaves zeroes out, and says bin where there are none" do
      rows =
        files(
          build(
            vcs([
              change("a", :modified, %{added: 1_200, removed: 0}),
              change("b", :modified, %{added: nil, removed: nil, binary?: true}),
              change("c", :untracked, %{added: nil, removed: nil}),
              change("d", :modified, %{added: nil, removed: nil, new_mode: 0o160000})
            ])
          )
        )

      assert Enum.map(rows, fn row -> Enum.map(row.trailing, & &1.text) end) ==
               [["+1,200"], ["bin"], [], ["module"]]
    end

    test "says what a renamed file was" do
      rows =
        files(
          build(
            vcs([
              change("lib/new.ex", :renamed, %{old_path: "lib/old.ex"}),
              change("lib/x/same.ex", :renamed, %{old_path: "lib/y/same.ex"})
            ])
          )
        )

      assert Enum.map(rows, & &1.label) == ["new.ex ← old.ex", "same.ex ← lib/y/same.ex"]
    end

    test "dots what was touched, and lights what is selected" do
      vcs = vcs([change("a"), change("b")], %{touched: MapSet.new([{nil, "b"}])})
      assert Enum.map(files(build(vcs)), & &1.marker) == [nil, :dot]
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
      assert Enum.map(files(build(narrowed)), & &1.id) == ["lib/One.ex"]

      nothing = build(put_in(vcs.view.filter, "xyz"))
      assert nothing.empty.text == "No changed file matches 'xyz'."
      assert nothing.empty.action.id == :clear_filter
    end

    test "can draw, and find again, a path that is not text" do
      odd = change(<<"caf", 0xE9, "/a", 0xFF, ".txt">>)
      vcs = vcs([odd])
      %{selected_id: lit} = model = build(%{vcs | selected: odd.path})
      [row] = files(model)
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

    test "has a row for each folder, as the navigator has" do
      model = @paths |> Enum.map(&change/1) |> vcs() |> in_tree() |> build()

      assert labels(model) == [
               {0, "lib"},
               {1, "gui"},
               {2, "scenes"},
               {3, "root"},
               {4, "a.ex"},
               {4, "b.ex"},
               {1, "vcs"},
               {2, "c.ex"},
               {0, "test"},
               {1, "vcs"},
               {2, "d.ex"},
               {0, "top.txt"}
             ]

      assert Enum.all?(model.rows, &(&1.sublabel == nil))
      ids = Enum.map(model.rows, & &1.id)
      assert ids == Enum.uniq(ids)
    end

    test "leaves out what is under a shut folder, until a filter finds it" do
      vcs = @paths |> Enum.map(&change/1) |> vcs()
      shut = in_tree(vcs, %{collapsed: MapSet.new(["lib/"])})

      assert labels(build(shut)) == [
               {0, "lib"},
               {0, "test"},
               {1, "vcs"},
               {2, "d.ex"},
               {0, "top.txt"}
             ]

      [lib, test | _] = files(build(shut))
      refute lib.expanded?
      assert lib.trailing == [%{text: "3", tone: :dim}], "it is counted while it is out of sight"
      assert test.expanded? and test.trailing == []

      found = in_tree(vcs, %{collapsed: MapSet.new(["lib/"]), filter: "c.ex"})
      assert labels(build(found)) == [{0, "lib"}, {1, "vcs"}, {2, "c.ex"}]
    end
  end

  describe "nothing to list" do
    test "is always a sentence" do
      for {vcs, expected} <- [
            {%{VcsStore.initial() | active?: true, load: :loading}, "Comparing…"},
            {%{VcsStore.initial() | active?: true, availability: :no_repository},
             "No repository found at /p"},
            {vcs([]), "No differences between your files and main."},
            {vcs([], %{
               status: %Status{branch: "main"},
               showing: :uncommitted,
               comparison: VcsStore.initial().comparison
             }), "This repository has no commits yet, so there is nothing to compare with."}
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
    vcs = ["a", "lib/b"] |> Enum.map(&change/1) |> vcs()
    accepted(tree(vcs, %{"" => [{"c", :file}]}), 5)
    accepted(vcs |> in_tree() |> build(), 4)
  end

  defp accepted(model, count) do
    state =
      ScenicWidgets.RowPane.State.new(%{
        id: :p,
        frame: Widgex.Frame.new(pin: {0, 0}, size: {300, 300}),
        model: model
      })

    assert ScenicWidgets.RowPane.State.row_count(state) == count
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
      vcs(changes, Map.merge(%{staging: %{index: 1}, showing: :uncommitted}, extra))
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

    test "there is what is staged and what is not, untracked files with it", %{changes: changes} do
      assert ids(staging(changes)) == [
               {:section, :staged},
               {:staged, "lib/a.ex"},
               {:section, :unstaged},
               {:unstaged, "lib/a.ex"},
               {:unstaged, "lib/b/c.ex"},
               {:unstaged, "new"}
             ]
    end

    test "both places are always there, and an empty one says no more than that", %{
      changes: changes
    } do
      model = build(staging(tl(changes)))
      assert [{:section, :staged}, {:section, :unstaged} | _] = Enum.map(model.rows, & &1.id)
      assert counted(model, :staged) == ["0"] and counted(model, :unstaged) == ["3"]
      assert bar(model, :staged).actions == []
      assert ids(staging([])) == [{:section, :staged}, {:section, :unstaged}]
      assert build(staging([])).empty == nil

      # A filter that finds nothing at all says that once.
      filtered = staging(changes)
      model = build(put_in(filtered.view.filter, "c.ex"))
      assert counted(model, :staged) == ["0"] and counted(model, :unstaged) == ["1"]
      assert build(put_in(filtered.view.filter, "zzz")).rows == []
      assert Model.order(staging([])) == []
    end

    test "of branches there is one part, and none when they do not differ" do
      model = build(vcs([change("a"), change("b")]))
      assert %{kind: :section, label: "Changes", actions: []} = hd(model.rows)
      assert counted(model, :changes) == ["2"]
      vcs = vcs([change("a")])

      assert [{:section, :changes}] =
               ids(put_in(vcs.view.collapsed, MapSet.new([{:section, :changes}])))

      assert build(vcs([])).rows == []
    end

    test "each row's buttons are what can be done there", %{changes: changes} do
      buttons =
        Map.new(build(staging(changes)).rows, &{&1.id, Enum.map(&1.actions, fn a -> a.id end)})

      assert buttons[{:section, :staged}] == [:unstage]
      assert buttons[{:section, :unstaged}] == [:stage]
      assert buttons[{:staged, "lib/a.ex"}] == [:unstage]
      assert buttons[{:unstaged, "new"}] == [:discard, :stage]
      assert build(staging(changes)).actions == :always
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
      assert length(paths.({:section, :unstaged})) == 3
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
      vcs = vcs(changes, %{reviews: reviews})
      {:ok, vcs: put_in(vcs.view.checklist?, true)}
    end

    test "with the checklist off there is nothing of it", %{vcs: vcs} do
      vcs = %{vcs | view: %{vcs.view | checklist?: false, hide_reviewed?: true}}
      model = build(vcs)
      assert Enum.map(files(model), & &1.check) == [nil, nil, nil, nil]
      assert counted(model, :changes) == ["4"]
      assert Enum.map(files(model), & &1.sublabel) == [nil, "lib", "lib", "sub"]
      assert Model.next_unreviewed(vcs) == nil
    end

    test "each file has a box, and one that has changed since says so", %{vcs: vcs} do
      model = build(vcs)

      assert Enum.map(files(model), &{&1.id, &1.check, &1.sublabel}) == [
               {"a.ex", true, nil},
               {"lib/b.ex", :mixed, "lib · changed since reviewed"},
               {"lib/c.ex", false, "lib"},
               {"sub/", nil, "sub"}
             ]

      assert counted(model, :changes) == ["4", "· 1 reviewed", "· 1 changed since"]

      assert Enum.find(build(in_tree(vcs)).rows, &(&1.kind == :branch)).check == nil
    end

    test "hidden, they are still counted, and the next file is the one after", %{vcs: vcs} do
      vcs = put_in(vcs.view.hide_reviewed?, true)
      assert Model.order(vcs) == ["lib/b.ex", "lib/c.ex", "sub/"]
      assert counted(build(vcs), :changes) == ["3", "· 1 changed since"]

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

  describe "every file" do
    @folders %{
      "" => [{"docs", :folder}, {"lib", :folder}, {"b.txt", :file}, {"A.txt", :file}],
      "lib/" => [{"gui", :folder}, {"a.ex", :file}, {"z.ex", :file}]
    }

    test "has the changes in their places, folders first, and opens to them" do
      changes = [change("lib/a.ex"), change("old/gone.ex", :deleted), change("b.txt")]
      model = vcs(changes) |> tree(@folders)

      assert labels(model) == [
               {0, "docs"},
               {0, "lib"},
               {1, "gui"},
               {1, "a.ex"},
               {1, "z.ex"},
               {0, "old"},
               {1, "gone.ex"},
               {0, "A.txt"},
               {0, "b.txt"}
             ]

      rows = Map.new(model.rows, &{&1.id, &1})
      assert rows["lib/"].trailing == [] and rows["lib/"].expanded?
      assert rows["docs/"].trailing == [] and not rows["docs/"].expanded?
      assert rows["old/gone.ex"].struck?
      assert %{badge: %{text: "M"}} = rows["lib/a.ex"]
      assert %{badge: nil, trailing: [], actions: []} = rows["lib/z.ex"]
      assert setting(model, :show_unmodified).checked?

      shut = put_in(vcs(changes).view.collapsed, MapSet.new(["lib/"]))
      row = Enum.find(tree(shut, @folders).rows, &(&1.id == "lib/"))
      assert row.trailing == [%{text: "1", tone: :changed}]
    end

    test "opens a folder without changes when asked, and shuts one with them" do
      vcs = put_in(vcs([change("lib/a.ex")]).view.show_unmodified?, true)
      assert Model.open_folders(vcs) == ["lib/"]
      assert {:opened, opened} = Model.toggle(vcs, "docs/")
      assert {:collapsed, collapsed} = Model.toggle(vcs, "lib/")
      vcs = %{vcs | view: %{vcs.view | opened: opened, collapsed: collapsed}}
      assert Model.open_folders(vcs) == ["docs/"]
      assert {:opened, empty} = Model.toggle(vcs, "docs/")
      assert MapSet.size(empty) == 0

      # Not among the changes alone: there every folder has one.
      assert {:collapsed, _} =
               put_in(vcs.view.show_unmodified?, false) |> Model.toggle("docs/")
    end

    test "says of a file that is staged that it is, and leads to what is" do
      vcs =
        staging([
          change("b.txt", :modified, %{area: :staged}),
          change("lib/a.ex", :modified, %{area: :unstaged})
        ])

      model = tree(vcs, @folders)
      assert [%{id: {:section, :staged}}, %{id: {:staged, "b.txt"}} | below] = model.rows
      assert [%{id: {:section, :unstaged}} | _] = below
      row = Enum.find(below, &(&1.id == {:unstaged, "b.txt"}))
      assert %{badge: nil, trailing: [%{text: "staged"}], actions: []} = row

      vcs = put_in(vcs.view.show_unmodified?, true)
      assert {:staged, %{path: "b.txt"}} = Model.unmodified(vcs, {:unstaged, "b.txt"})
      assert Model.unmodified(vcs, {:unstaged, "A.txt"}) == {:file, "A.txt"}
      assert Model.unmodified(vcs, {:unstaged, "lib/a.ex"}) == nil
      assert Model.unmodified(vcs, {:unstaged, "docs/"}) == nil
    end

    test "goes through the changes in the order they are in there" do
      changes = for path <- ["a.txt", "B.txt", "lib/z.ex", "lib/Y.ex"], do: change(path)
      vcs = put_in(vcs(changes).view.show_unmodified?, true)
      assert Model.order(vcs) == ["lib/Y.ex", "lib/z.ex", "a.txt", "B.txt"]
    end

    test "is narrowed to what was found, and says when that is not all" do
      vcs = put_in(vcs([change("lib/a.ex"), change("b.txt")]).view.filter, "a")
      found = %{filter: "a", paths: ["docs/deep/a.md", "A.txt"], more?: true}
      model = tree(vcs, @folders, found: found)

      assert Enum.map(files(model), & &1.id) ==
               [
                 "docs/",
                 "docs/deep/",
                 "docs/deep/a.md",
                 "lib/",
                 "lib/a.ex",
                 "A.txt",
                 {:note, :found}
               ]

      none =
        tree(put_in(vcs.view.filter, "q"), @folders, found: %{found | paths: [], more?: false})

      assert none.empty.text == "No file matches 'q'."
    end

    test "lights the file in the editor" do
      vcs = %{vcs([change("lib/a.ex")]) | selected: "lib/a.ex"}
      assert tree(vcs, @folders).selected_id == "lib/a.ex"
      assert tree(vcs, @folders, open: "A.txt").selected_id == "A.txt"
      assert tree(vcs, @folders, open: "lib/a.ex").selected_id == "lib/a.ex"
      assert build(vcs, open: "A.txt").selected_id == "lib/a.ex"
    end
  end
end
