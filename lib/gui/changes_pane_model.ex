defmodule Quillex.GUI.ChangesPaneModel do
  @moduledoc """
  Turns a `Quillex.RadixCache.VcsStore` snapshot into the model
  `ScenicWidgets.RowPane` draws: the changed files, as the file navigator has
  files, under a slim section that looks like the one of a search.

  Pure. The rows are the whole list, filtered and laid out here; the pane only
  draws them.

  ## Ids

  A file's row has its path as its id, and a folder's (tree layout) its path
  with a `/` after it. A path that is not text has no such id: `row_id/1` gives
  one that can be drawn, and `find/2` leads back from any of them to the
  `Quillex.VCS.Change`.

  The list is in parts, each with a bar over it: against the last commit
  `{:section, :staged}` and `{:section, :unstaged}`, always both, and of branches
  `{:section, :changes}`. The same file can be staged and not, so against the last
  commit the ids of files and folders are pairs, `{:staged | :unstaged, path}`, and
  rows have buttons, in sight all the time: `:stage`, `:unstage` and `:discard`.
  `changes_of/2` is what a row's button is for.

  Over the list is the switch between what is not committed yet and two branches,
  whose ids are `:show_uncommitted` and `:show_branches`; and for branches the two
  sides, `:base` and `:target`. What exactly is compared, and how much
  of it there is, is said by the switch when the pointer is on it. A line under them
  is there only for what is out of the ordinary: `:back` from a commit that was
  opened, a comparison that could only be made another way, and `:undo_discard`.
  The other ids of the header are `:clear_filter`, `:error_details` and
  `:show_reviewed`, of the buttons in an empty list.

  Behind the gear are the settings, whose ids are `:show_unmodified`, `:filter`,
  `:commit`, `:layout`, `:sort`, `:include_untracked`, `:checklist`,
  `:hide_reviewed`, and of branches `:swap` and `:everything`: all that differs, and not only
  what came since they parted.

  With the review checklist on a file has a box to tick it as reviewed, neither
  ticked nor not (`:mixed`) when it has changed since. With the reviewed ones
  hidden they are left out, and still counted.

  ## Every file

  With `view.show_unmodified?` the list is always a tree, of all the files that
  `Quillex.RadixCache.TreeStore` has found, with the changes in their places. A
  folder with a change in it is open unless it was shut, as it is without the
  others; any other is shut unless it was opened, which is when it is read.
  `unmodified/2` is what a row with no change is of.
  """

  alias ScenicWidgets.DisplayText
  alias ScenicWidgets.Menu.Model.{Item, Segmented, Select, Toggle}
  alias Quillex.RadixCache.TreeStore
  alias Quillex.Utils.FileTree
  alias Quillex.VCS.{Change, Reviews}

  @letters %{
    modified: "M",
    added: "A",
    deleted: "D",
    renamed: "R",
    copied: "C",
    type_changed: "T",
    unmerged: "U",
    untracked: "?"
  }

  @tones %{
    modified: :changed,
    added: :added,
    deleted: :removed,
    renamed: :changed,
    copied: :added,
    type_changed: :changed,
    unmerged: :conflict,
    untracked: :dim
  }

  @sorts [
    path: "Path",
    name: "Name",
    status: "Kind of change",
    most_changed: "Most changed"
  ]

  @doc """
  The pane's model.

    * `:folder` — the project folder, named when it holds no repository
    * `:columns` — how many characters of small type fit across the header;
      sentences longer than that take several lines
    * `:now` — what a commit's age is counted from
    * `:tree` — `Quillex.RadixCache.TreeStore`'s snapshot
    * `:option_width` — how wide the box of a choice among the settings is
    * `:open` — the file in the editor, by its path in the repository, or nil
  """
  def build(vcs, opts) do
    columns = Keyword.fetch!(opts, :columns)
    now = Keyword.fetch!(opts, :now)
    settings = settings(vcs, Keyword.fetch!(opts, :option_width))
    vcs = in_tree(vcs, Keyword.fetch!(opts, :tree))
    rows = rows(vcs)

    %{
      rows: rows,
      check_key: if(vcs.view.checklist?, do: :key_v),
      actions: :always,
      sublabels: :inline,
      selected_id: selected_id(vcs, rows, Keyword.fetch!(opts, :open)),
      busy?: vcs.load == :loading or vcs.tree.looking?,
      header: %{
        title: "VERSION CONTROL",
        settings: settings,
        controls: controls(vcs, now),
        lines: lines(vcs, columns, now),
        close?: true,
        filter: if(vcs.repo != nil and vcs.view.filter?, do: %{placeholder: "filter files…"}),
        buttons: []
      },
      empty: if(rows == [], do: empty(vcs, Keyword.fetch!(opts, :folder)))
    }
  end

  # Is the list of every file, and is there anything to compare them with?
  defp every_file?(%{view: %{show_unmodified?: on?}, comparison: %{left: left}}),
    do: on? and left != nil

  defp in_tree(vcs, tree) do
    vcs = Map.put(vcs, :tree, tree)

    if every_file?(vcs),
      do: put_in(vcs.view.layout, :tree),
      else: put_in(vcs.view.show_unmodified?, false)
  end

  # ── Behind the gear ──

  defp settings(%{repo: nil}, _option_width), do: []

  defp settings(%{view: view} = vcs, option_width) do
    [
      %Toggle{
        id: :show_unmodified,
        label: "Show unmodified files",
        checked?: view.show_unmodified?,
        tooltip: "The whole project, with what is changed in its place"
      },
      %Toggle{
        id: :filter,
        label: "Filter files",
        checked?: view.filter?,
        tooltip: "A field to type a part of a name in"
      },
      %Toggle{
        id: :commit,
        label: "Show commit section",
        checked?: view.commit?,
        tooltip: "A box to write a message in and commit, under the list"
      }
    ] ++
      arranged(view, option_width) ++
      [
        %Toggle{
          id: :include_untracked,
          label: "Include untracked files",
          checked?: vcs.options.include_untracked,
          tooltip: "Files that are not under version control yet"
        },
        %Toggle{
          id: :checklist,
          label: "Review checklist",
          checked?: view.checklist?,
          tooltip: "A box beside each file, to tick what you have been through"
        }
      ] ++
      if(view.checklist?,
        do: [
          %Toggle{
            id: :hide_reviewed,
            label: "Hide reviewed files",
            checked?: view.hide_reviewed?,
            tooltip: "Only what is not ticked, or has changed since"
          }
        ],
        else: []
      ) ++ swap(vcs) ++ everything(vcs)
  end

  # Every file there is comes as a tree, and by name: there is nothing to choose.
  defp arranged(%{show_unmodified?: true}, _option_width), do: []

  defp arranged(view, option_width) do
    [
      %Segmented{
        id: :layout,
        label: "Show files as",
        value: view.layout,
        options: [:tree, :list]
      },
      %Select{
        id: :sort,
        label: "Sorted by",
        value: view.sort,
        options: @sorts,
        option_width: option_width,
        closed_caret: :left
      }
    ]
  end

  # Your files are no side to start from, so there it is not offered.
  defp swap(%{showing: :branches, over: nil, comparison: %{base: base, target: target}})
       when base != nil and target != :working_copy,
       do: [%Item{id: :swap, label: "Swap From and To", tooltip: "Compare the other way round"}]

  defp swap(_one_side_is_your_files), do: []

  # Where nothing else can be asked of them it is on, and cannot be turned off.
  defp everything(%{showing: :branches, over: nil, comparison: comparison}) do
    [
      %Toggle{
        id: :everything,
        label: "Everything that differs",
        checked?: comparison.mode == :direct,
        enabled?: not only_directly?(comparison),
        tooltip: "Not only what was added since the two parted"
      }
    ]
  end

  defp everything(_uncommitted_or_opened), do: []

  defp only_directly?(%{note: {reason, _}}) when reason in [:no_common_ancestor, :shallow],
    do: true

  defp only_directly?(_comparison), do: false

  @doc "The id of a change's row."
  def row_id(%Change{area: nil, path: path}), do: printable(path)
  def row_id(%Change{area: area, path: path}), do: {area, printable(path)}

  @doc "The change a row's id stands for, or nil for a folder's."
  def find(vcs, id), do: Enum.find(vcs.changes, &(row_id(&1) == id))

  @doc """
  What to open for a file's row that is there with every file on, and is not one of
  the changes: `{:file, path}`, or `{:staged, change}` when all that was done to it
  is staged. nil for any other row.
  """
  def unmodified(%{view: %{show_unmodified?: true}} = vcs, id) do
    path = if is_tuple(id), do: elem(id, 1), else: id
    staged = Enum.find(vcs.changes, &(&1.area == :staged and printable(&1.path) == path))

    cond do
      find(vcs, id) != nil or String.ends_with?(path, "/") -> nil
      staged != nil -> {:staged, staged}
      true -> {:file, path}
    end
  end

  def unmodified(_vcs, _id), do: nil

  @doc "The view field to set, and to what, for a folder or a section to shut or to open."
  def toggle(%{view: view} = vcs, id) do
    field = if every_file?(vcs) and not changed_inside?(vcs, id), do: :opened, else: :collapsed
    set = Map.fetch!(view, field)
    {field, if(MapSet.member?(set, id), do: MapSet.delete(set, id), else: MapSet.put(set, id))}
  end

  defp changed_inside?(_vcs, {:section, _section}), do: true
  defp changed_inside?(vcs, {:staged, _folder}), do: vcs.staging != nil

  defp changed_inside?(vcs, id) do
    folder = if is_tuple(id), do: elem(id, 1), else: id
    Enum.any?(vcs.changes, &String.starts_with?(printable(&1.path), folder))
  end

  @doc "The folders of the tree of every file whose files are in sight, by their paths."
  def open_folders(vcs) do
    section = if vcs.staging, do: :unstaged
    of_changes = vcs.changes |> Enum.flat_map(&folders_of(&1.path)) |> Enum.uniq()

    opened =
      for id <- vcs.view.opened,
          {^section, folder} <- [if(is_tuple(id), do: id, else: {nil, id})],
          do: folder

    opened ++ Enum.reject(of_changes, &MapSet.member?(vcs.view.collapsed, folder_id(section, &1)))
  end

  # "lib/gui/a.ex" is in "lib/" and in "lib/gui/".
  defp folders_of(path) do
    for {at, 1} <- :binary.matches(path, "/"), do: binary_part(path, 0, at + 1)
  end

  defp folder_id(nil, folder), do: printable(folder)
  defp folder_id(section, folder), do: {section, printable(folder)}

  @doc "The changes a row stands for: a file's one, or all in a section or a folder."
  def changes_of(vcs, {:section, section}),
    do: Enum.filter(shown(vcs), &(&1.area == section))

  def changes_of(vcs, {section, path} = id) do
    if String.ends_with?(path, "/") and find(vcs, id) == nil,
      do:
        Enum.filter(
          shown(vcs),
          &(&1.area == section and String.starts_with?(printable(&1.path), path))
        ),
      else: List.wrap(find(vcs, id))
  end

  @doc """
  Is there a file in the working copy for an ordinary tab to show? Not for one
  that was deleted, for another repository, or for a link, whose tab would be
  the file it leads to.
  """
  def openable?(%Change{} = change) do
    change.status != :deleted and String.valid?(change.path) and
      not Change.submodule?(change) and not Change.symlink?(change)
  end

  @doc """
  The ids of the files in the order they are listed. Those a filter leaves out
  are left out; those in a folder that is shut are not.
  """
  def order(vcs) do
    vcs = in_tree(put_in(vcs.view.collapsed, MapSet.new()), TreeStore.initial())
    for %{kind: :leaf, id: id} <- rows(vcs), do: id
  end

  @doc """
  The id in `ids` before or after the selected file's, or nil at the end. With
  none selected, or one that is not listed, it is the first or the last; but
  where it was listed until it was staged or discarded, the one that is there by
  now, or was before it; and where it is only hidden, the ones about it.
  """
  def beside(ids, vcs, step) do
    case {Enum.find_index(ids, &(&1 == selected_id(vcs))), step} do
      {nil, step} ->
        beside_missing(ids, vcs, step)

      {0, :previous} ->
        nil

      {index, :previous} ->
        Enum.at(ids, index - 1)

      {index, :next} ->
        Enum.at(ids, index + 1)
    end
  end

  defp beside_missing(ids, vcs, step) do
    all = order(put_in(vcs.view.hide_reviewed?, false))

    case {Enum.find_index(all, &(&1 == selected_id(vcs))), step} do
      {nil, step} when vcs.area != nil ->
        beside_gap(ids, {vcs.area, printable(vcs.selected)}, step)

      {nil, :next} ->
        List.first(ids)

      {nil, :previous} ->
        List.last(ids)

      {index, :next} ->
        all |> Enum.drop(index) |> Enum.find(&(&1 in ids))

      {index, :previous} ->
        all |> Enum.take(index) |> Enum.reverse() |> Enum.find(&(&1 in ids))
    end
  end

  defp beside_gap(ids, {area, path}, step) do
    {before, after_it} =
      for({^area, _} = id <- ids, do: id)
      |> Enum.split_with(&(by_path(elem(&1, 1)) < by_path(path)))

    if step == :next, do: List.first(after_it), else: List.last(before)
  end

  @doc """
  The id of the next file, after the selected one and round to it again, that is
  not reviewed as it is now; nil when all are.
  """
  def next_unreviewed(vcs) do
    vcs = put_in(vcs.view.hide_reviewed?, false)
    ids = order(vcs)
    {before, after_it} = Enum.split(ids, place_of(ids, selected_id(vcs)))

    left =
      for change <- vcs.changes,
          reviewed(vcs, change) in [false, :mixed],
          into: MapSet.new(),
          do: row_id(change)

    Enum.find(after_it ++ before, &MapSet.member?(left, &1))
  end

  # How many of `ids` there are up to and with this one.
  defp place_of(ids, id) do
    case Enum.find_index(ids, &(&1 == id)) do
      nil -> 0
      index -> index + 1
    end
  end

  @doc "Is a change's tick on, off, or out of date (`:mixed`)? nil where there can be none."
  def reviewed(%{view: %{checklist?: false}}, _change), do: nil

  def reviewed(vcs, change) do
    if Reviews.tickable?(change) do
      case vcs.reviews[Change.key(change)] do
        nil -> false
        :reviewed -> true
        :changed -> :mixed
      end
    end
  end

  # Until a file is chosen the first one is lit, and only lit.
  # A file with no changes has a row to be at only among all of them.
  defp selected_id(vcs, rows, open) do
    area = if vcs.staging, do: :unstaged
    at = if every_file?(vcs) and open != nil, do: folder_id(area, open)

    cond do
      at != nil and find(vcs, at) == nil and unmodified(vcs, at) == {:file, open} -> at
      vcs.selected == nil -> Enum.find_value(rows, &if(&1.kind == :leaf, do: &1.id))
      selected_change(vcs) == nil and every_file?(vcs) -> folder_id(area, vcs.selected)
      true -> selected_id(vcs)
    end
  end

  defp selected_id(vcs) do
    case selected_change(vcs) do
      nil -> nil
      change -> row_id(change)
    end
  end

  @doc """
  The change that is selected, or nil when none in the list is. A file whose last
  section was staged stays on show, and then its other row is the one.
  """
  def selected_change(%{selected: path} = vcs),
    do:
      Enum.find(vcs.changes, &(Change.key(&1) == {vcs.area, path})) ||
        Enum.find(vcs.changes, &(vcs.area == :unstaged and Change.key(&1) == {:staged, path}))

  # ── The header ──

  # Neither is lit while something else is on show; either is then the way out.
  defp controls(%{repo: nil}, _now), do: []

  defp controls(%{showing: showing, over: over} = vcs, now) do
    on? = &(over == nil and showing == &1)
    # Of the one in force, exactly what it is; of the other, what it would be.
    about = &if(on?.(&1), do: compared(vcs, now), else: &2)

    [
      %{
        kind: :segmented,
        options: [
          %{
            id: :show_uncommitted,
            label: "Uncommitted",
            active?: on?.(:uncommitted),
            tooltip:
              about.(
                :uncommitted,
                "What you changed since the last commit, to stage and commit"
              )
          },
          %{
            id: :show_branches,
            label: "Branches",
            active?: on?.(:branches),
            tooltip: about.(:branches, "Compare two branches, tags or commits")
          }
        ]
      }
    ] ++ if(on?.(:branches), do: sides(vcs.comparison), else: [])
  end

  defp sides(%{base: base, target: target}) do
    [
      %{
        kind: :picker,
        id: :base,
        caption: "From",
        label: if(base, do: printable(base), else: "choose…"),
        tooltip: "Choose what to compare with",
        beside: nil
      },
      %{
        kind: :picker,
        id: :target,
        caption: "To",
        label: target_name(target),
        tooltip: "Choose what to see the changes in",
        beside: nil
      }
    ]
  end

  # Only what is out of the ordinary.
  defp lines(%{availability: :ok, over: over} = vcs, columns, now) when over != nil,
    do: instead(vcs, columns, now) ++ undo(vcs, columns)

  defp lines(%{availability: :ok} = vcs, columns, _now),
    do: note(vcs.comparison, columns) ++ undo(vcs, columns)

  defp lines(_vcs, _columns, _now), do: []

  # What is compared, and how much there is of it, a line each.
  defp compared(%{showing: :uncommitted, status: %{} = status} = vcs, _now),
    do: Enum.join([since_commit(status) | totals(vcs)], "\n")

  defp compared(%{showing: :branches, comparison: %{base: base} = comparison} = vcs, now)
       when base != nil do
    ([question(vcs)] ++
       at(comparison, now) ++ totals(vcs) ++ same_as_uncommitted(vcs) ++ moved(comparison))
    |> Enum.join("\n")
  end

  defp compared(_nothing_yet, _now), do: nil

  # In the words of whoever thinks of files, and of whoever thinks of git.
  defp since_commit(%{head: nil, branch: branch}), do: "#{printable(branch)} · no commits yet"

  defp since_commit(%{head: head, branch: nil}),
    do: "No branch · since commit #{head.short} (HEAD)"

  defp since_commit(%{head: head, branch: branch}),
    do: "#{printable(branch)} · since its last commit (HEAD #{head.short})"

  # What the two sides are asked.
  defp question(%{comparison: %{base: base, target: target, mode: mode}, status: status}) do
    base = printable(base)
    here = status && status.branch

    case {mode, target} do
      {:since_branching, :working_copy} ->
        "What #{if(here, do: printable(here), else: "your work")} added since it left " <>
          "#{base}, uncommitted work included"

      {:since_branching, target} ->
        "What #{printable(target)} added since it left #{base}"

      {:direct, :working_copy} ->
        "Everything that differs between #{base} and your files"

      {:direct, target} ->
        "Everything that differs between #{base} and #{printable(target)}"
    end
  end

  # A base that was kept or found can be the branch one is on by now.
  defp same_as_uncommitted(%{
         comparison: %{target: :working_copy, base: base},
         status: %{branch: base}
       }),
       do: ["#{printable(base)} is the branch you are on: Uncommitted shows the same"]

  defp same_as_uncommitted(_vcs), do: []

  # The commit really on the left, whichever way it was chosen.
  defp at(%{left: nil}, _now), do: []

  defp at(%{mode: mode, left: left}, now) do
    how = if mode == :since_branching, do: "left at", else: "now at"
    ["#{how} #{left.short} · #{age(left.committed_at, now)}"]
  end

  defp moved(%{note: {:base_moved, %{base: base, commits: commits, files: files}}}) do
    [
      "#{printable(base)} has moved #{commits(commits)} since. Everything that differs: " <>
        files(files)
    ]
  end

  defp moved(_comparison), do: []

  # What is on show in place of either: a commit that was opened, or what a bisect
  # is at.
  defp instead(%{over: :commit, back: %{commit: commit, to: to}}, columns, now) do
    where =
      case to do
        %{over: :commit, target: target} -> "commit #{printable(target)}"
        %{over: :step} -> "the bisect"
        %{showing: :uncommitted} -> "Uncommitted"
        %{showing: :branches} -> "Branches"
      end

    [
      link(cut("‹ Back to #{where}", columns), :back),
      line(cut("Commit #{commit.short}, and what it changed", columns), :text),
      line(cut(printable(commit.subject), columns), :text),
      line(cut("#{printable(commit.author)} · #{age(commit.authored_at, now)}", columns), :dim)
    ]
  end

  defp instead(%{over: :step, comparison: %{target: target}}, columns, _now),
    do: sentence("Bisect: what commit #{printable(target)} changed", nil, :text, columns)

  defp cut(text, columns) do
    if String.length(text) <= columns, do: text, else: String.slice(text, 0, columns - 1) <> "…"
  end

  # The way back from a discard, for as long as there is one. The name gives way
  # to it.
  defp undo(%{undo: nil}, _columns), do: []

  defp undo(%{undo: %{label: label}}, columns) do
    {before, undo} = {"Discarded ", "  Undo discard"}
    room = max(columns - String.length(before <> undo), 4)
    label = printable(label)

    label =
      if String.length(label) <= room, do: label, else: String.slice(label, 0, room - 1) <> "…"

    parts = [{before <> label, nil}, {undo, :undo_discard}]
    [Map.put(line(Enum.map_join(parts, &elem(&1, 0)), :text), :parts, parts)]
  end

  defp note(%{note: {:no_common_ancestor, %{base: base}}}, columns) do
    sentence(
      "#{printable(base)} and this branch share no history; comparing directly",
      :base,
      :warning,
      columns
    )
  end

  defp note(%{note: {:shallow, _}}, columns) do
    sentence(
      "This clone's history is too shallow to find where the branch started; " <>
        "comparing directly",
      :base,
      :warning,
      columns
    )
  end

  # Of the others the switch tells, or the list that is empty for it.
  defp note(_comparison, _columns), do: []

  defp commits(1), do: "1 commit"
  defp commits(n), do: "#{thousands(n)} commits"

  defp totals(%{changes: []}), do: []

  defp totals(%{totals: totals}),
    do: [Enum.join([files(totals.files) | counts(totals)], "  ")]

  defp files(1), do: "1 file"
  defp files(n), do: "#{thousands(n)} files"

  defp counts(%{added: added, removed: removed}),
    do: for({sign, n} <- [{"+", added}, {"−", removed}], n > 0, do: sign <> thousands(n))

  defp thousands(n) do
    n
    |> Integer.digits()
    |> Enum.reverse()
    |> Enum.chunk_every(3)
    |> Enum.map_join(",", &Enum.join/1)
    |> String.reverse()
  end

  defp line(text, tone, id \\ nil), do: %{text: text, tone: tone, id: id}
  defp link(text, id), do: Map.put(line(text, :text, id), :link?, true)

  defp sentence(text, id, tone, columns),
    do: for(part <- wrap(text, columns), do: line(part, tone, id))

  # A commit stays with the word before it: "HEAD" at the end of a line is another.
  defp wrap(text, columns) do
    text
    |> String.split(~r/(?<!HEAD) /)
    |> Enum.chunk_while(
      nil,
      fn
        word, nil ->
          {:cont, word}

        word, line ->
          longer = line <> " " <> word
          if String.length(longer) <= columns, do: {:cont, longer}, else: {:cont, line, word}
      end,
      &{:cont, &1, nil}
    )
  end

  @doc "How long ago, in one unit: `3 days`."
  def age(%DateTime{} = at, %DateTime{} = now) do
    seconds = max(DateTime.diff(now, at), 0)

    cond do
      seconds < 60 -> "just now"
      seconds < 3_600 -> units(div(seconds, 60), "minute")
      seconds < 86_400 -> units(div(seconds, 3_600), "hour")
      seconds < 14 * 86_400 -> units(div(seconds, 86_400), "day")
      seconds < 60 * 86_400 -> units(div(seconds, 7 * 86_400), "week")
      seconds < 730 * 86_400 -> units(div(seconds, 30 * 86_400), "month")
      true -> units(div(seconds, 365 * 86_400), "year")
    end
  end

  defp units(1, unit), do: "1 #{unit}"
  defp units(n, unit), do: "#{n} #{unit}s"

  # ── The rows ──

  # What a filter leaves nothing of is said once, for the whole list; so is that two
  # branches do not differ.
  defp rows(%{staging: nil} = vcs) do
    changes = shown(vcs)

    case rows(vcs, changes, nil) do
      [] -> []
      inside -> part(:changes, "Changes", changes, inside, vcs)
    end
  end

  defp rows(vcs) do
    by_section = Enum.group_by(shown(vcs), & &1.area)

    parts =
      for {section, title} <- [staged: "Staged", unstaged: "Changes"],
          changes = Map.get(by_section, section, []),
          do: {section, title, changes, rows(vcs, changes, section)}

    looked_for? = vcs.changes != [] or vcs.view.filter != ""

    if looked_for? and Enum.all?(parts, fn {_, _, _, inside} -> inside == [] end),
      do: [],
      else:
        Enum.flat_map(parts, fn {section, title, changes, inside} ->
          part(section, title, changes, inside, vcs)
        end)
  end

  defp part(section, title, changes, inside, vcs) do
    bar = section_row(section, title, changes, vcs)
    [bar | if(bar.expanded?, do: inside, else: [])]
  end

  defp note_row(id, label),
    do: %{branch_row(id, label, 0, false, 0) | kind: :note, trailing: []}

  defp rows(%{view: %{layout: :list}} = vcs, changes, _section),
    do: Enum.map(changes, &list_row(&1, vcs))

  defp rows(%{view: %{show_unmodified?: true}} = vcs, changes, section) when section != :staged,
    do: every_file(vcs, changes, section)

  defp rows(%{view: %{layout: :tree}} = vcs, changes, section) do
    changes
    |> Enum.map(
      &{&1.path |> Path.dirname() |> Path.split() |> Enum.reject(fn p -> p == "." end), &1}
    )
    |> level("", 0, vcs, section)
  end

  # What a filter finds is shown, whatever was shut before it.
  defp open?(%{view: %{filter: "", collapsed: collapsed}}, id),
    do: not MapSet.member?(collapsed, id)

  defp open?(_filtered, _id), do: true

  # What of it there is, and with the checklist on how far one is through it.
  defp section_row(section, title, changes, vcs) do
    id = {:section, section}
    actions = for action <- section_actions(section), action.id != :discard, do: action
    count = Enum.frequencies_by(changes, &reviewed(vcs, &1))

    reviewed =
      for {state, words} <- [{true, "reviewed"}, {:mixed, "changed since"}],
          n = Map.get(count, state, 0),
          n > 0,
          do: %{text: "· #{thousands(n)} #{words}", tone: :dim}

    %{
      branch_row(id, title, 0, open?(vcs, id), 0)
      | kind: :section,
        trailing: [%{text: thousands(length(changes)), tone: :dim} | reviewed],
        actions: if(changes == [], do: [], else: all(actions, "all"))
    }
  end

  defp section_actions(:changes), do: []
  defp section_actions(section), do: actions(section)

  defp all(actions, what),
    do: for(action <- actions, do: %{action | tooltip: with_all(action.tooltip, what)})

  defp with_all("Discard…", what), do: "Discard #{what}…"
  defp with_all(tooltip, what), do: "#{tooltip} #{what}"

  # A key is the one that does the same to the change the caret is in, in the
  # comparison itself: see Quillex.Commands.
  @stage %{id: :stage, glyph: "+", tooltip: "Stage", key: :key_s}
  @unstage %{id: :unstage, glyph: "−", tooltip: "Unstage", key: :key_u}
  @discard %{id: :discard, glyph: "↺", tooltip: "Discard…", key: :key_k}

  defp actions(nil), do: []
  defp actions(:staged), do: [@unstage]
  defp actions(:unstaged), do: [@discard, @stage]

  @statuses [
    :unmerged,
    :modified,
    :added,
    :deleted,
    :renamed,
    :copied,
    :type_changed,
    :untracked
  ]

  # What is equal otherwise is by path. Folders in a tree are always by name.
  # Names in capitals are among the others, as they are in the navigator.
  defp place(change, :path), do: by_path(change.path)

  defp place(change, :name),
    do: {change.path |> Path.basename() |> String.downcase(), change.path}

  defp place(change, :status),
    do: {Enum.find_index(@statuses, &(&1 == change.status)), change.path}

  # Those whose lines were not counted are last.
  defp place(%{added: nil} = change, :most_changed), do: {1, 0, change.path}
  defp place(change, :most_changed), do: {0, -(change.added + change.removed), change.path}

  defp by_path(path), do: {String.downcase(path), path}

  defp shown(%{changes: changes, view: %{filter: filter, sort: sort} = view} = vcs) do
    wanted = String.downcase(filter)

    changes
    |> Enum.reject(&(view.checklist? and view.hide_reviewed? and reviewed(vcs, &1) == true))
    |> Enum.filter(&String.contains?(String.downcase(printable(&1.path)), wanted))
    |> Enum.sort_by(&place(&1, if(every_file?(vcs), do: :name, else: sort)))
  end

  defp list_row(change, vcs) do
    folder = change.path |> Path.dirname() |> printable()
    since = if reviewed(vcs, change) == :mixed, do: ["changed since reviewed"], else: []
    about = if(folder == ".", do: [], else: [folder]) ++ since
    file_row(change, vcs, 0, if(about != [], do: Enum.join(about, " · ")))
  end

  defp file_row(change, vcs, depth, sublabel) do
    %{
      id: row_id(change),
      label: label(change),
      sublabel: sublabel,
      depth: depth,
      kind: :leaf,
      expanded?: false,
      badge: %{
        text: Map.fetch!(@letters, change.status),
        tone: Map.fetch!(@tones, change.status)
      },
      trailing: trailing(change),
      marker: if(MapSet.member?(vcs.touched, Change.key(change)), do: :dot),
      struck?: change.status == :deleted,
      check: reviewed(vcs, change),
      actions: actions(change.area),
      tone: name_tone(change.status)
    }
  end

  # As its letter, for a tree is read by its names. What is not tracked has no
  # colour of its own, and is as easy to read as any.
  defp name_tone(:untracked), do: :text
  defp name_tone(status), do: Map.fetch!(@tones, status)

  defp label(%{old_path: nil, path: path}), do: path |> Path.basename() |> printable()

  # Moved without being renamed, only the old folder says what happened.
  defp label(%{old_path: old, path: path}) do
    old = if Path.basename(old) == Path.basename(path), do: old, else: Path.basename(old)
    "#{path |> Path.basename() |> printable()} ← #{printable(old)}"
  end

  defp trailing(change) do
    cond do
      Change.submodule?(change) -> [%{text: "module", tone: :dim}]
      change.binary? -> [%{text: "bin", tone: :dim}]
      change.added == nil -> []
      true -> for text <- counts(change), do: %{text: text, tone: count_tone(text)}
    end
  end

  defp count_tone("+" <> _), do: :added
  defp count_tone("−" <> _), do: :removed

  # ── The tree ──

  # Folders before files, one row to each folder, as in the navigator.
  defp level(entries, prefix, depth, vcs, section) do
    {files, nested} = Enum.split_with(entries, fn {folders, _change} -> folders == [] end)

    folders =
      nested
      |> Enum.group_by(fn {[first | _], _} -> first end, fn {[_ | rest], change} ->
        {rest, change}
      end)
      |> Enum.sort_by(fn {name, _inside} -> FileTree.place({name, :folder}) end)
      |> Enum.flat_map(fn {name, inside} ->
        folder(name, inside, prefix, depth, vcs, section)
      end)

    folders ++ for {[], change} <- files, do: file_row(change, vcs, depth, nil)
  end

  defp folder(name, inside, prefix, depth, vcs, section) do
    path = prefix <> name <> "/"
    id = if section, do: {section, printable(path)}, else: printable(path)
    open? = open?(vcs, id)
    row = branch_row(id, printable(name), depth, open?, length(inside))

    [
      %{row | actions: all(actions(section), "all in this folder")}
      | if(open?, do: level(inside, path, depth + 1, vcs, section), else: [])
    ]
  end

  # ── Every file ──

  defp every_file(%{tree: tree, view: view} = vcs, changes, section) do
    there = if view.filter == "", do: tree.folders, else: nested(found(tree.found, view.filter))

    changed = for change <- vcs.changes, change.area == section, do: change.path
    staged = for change <- vcs.changes, change.area == :staged, do: change.path
    inside = changes |> Enum.flat_map(&folders_of(&1.path)) |> Enum.frequencies()

    about = %{
      section: section,
      there: there,
      changes: Map.new(changes, &{&1.path, &1}),
      nested: changes |> Enum.map(& &1.path) |> nested(),
      # Changed, and left out of the list: it is not to be taken for unmodified.
      left_out: MapSet.new(changed -- Enum.map(changes, & &1.path)),
      staged: MapSet.new(staged),
      inside: inside,
      open: vcs |> open_folders() |> MapSet.new()
    }

    all_in("", 0, vcs, about) ++ more_found(tree.found)
  end

  # A filter that has just changed has at first what the one before it found.
  defp found(nil, _filter), do: []
  defp found(%{filter: filter, paths: paths}, filter), do: paths

  defp found(%{paths: paths}, filter) do
    wanted = String.downcase(filter)
    Enum.filter(paths, &String.contains?(String.downcase(&1), wanted))
  end

  defp more_found(%{more?: true, paths: paths}),
    do: [note_row({:note, :found}, "More than #{length(paths)}: type more")]

  defp more_found(_all), do: []

  # %{folder => what is directly in it}, as TreeStore has the folders it has read.
  defp nested(paths) do
    paths
    |> Enum.flat_map(fn path ->
      folders = folders_of(path)

      [{folder_of(path), {Path.basename(path), :file}}] ++
        for folder <- folders do
          folder = String.trim_trailing(folder, "/")
          {folder_of(folder), {Path.basename(folder), :folder}}
        end
    end)
    |> Enum.uniq()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  defp folder_of(path) do
    case Path.dirname(path) do
      "." -> ""
      folder -> folder <> "/"
    end
  end

  defp all_in(folder, depth, vcs, about) do
    # Not read yet, or gone: what is changed in it is known all the same.
    entries = Map.get(about.there, folder, []) ++ Map.get(about.nested, folder, [])

    entries
    |> Enum.uniq()
    |> Enum.sort_by(&FileTree.place/1)
    |> Enum.flat_map(fn {name, kind} -> entry(kind, folder <> name, name, depth, vcs, about) end)
  end

  defp entry(:file, path, name, depth, vcs, about) do
    cond do
      is_map_key(about.changes, path) -> [file_row(about.changes[path], vcs, depth, nil)]
      MapSet.member?(about.left_out, path) -> []
      true -> [plain_row(path, name, depth, about)]
    end
  end

  # A repository in this one is a folder, and one of the changes.
  defp entry(:folder, path, _name, _depth, _vcs, %{changes: changes})
       when is_map_key(changes, path),
       do: []

  defp entry(:folder, path, name, depth, vcs, %{section: section} = about) do
    path = path <> "/"
    count = Map.get(about.inside, path, 0)
    open? = vcs.view.filter != "" or MapSet.member?(about.open, path)
    row = branch_row(folder_id(section, path), printable(name), depth, open?, count)

    row =
      if count == 0,
        do: %{row | trailing: []},
        else: %{
          row
          | trailing: Enum.map(row.trailing, &%{&1 | tone: :changed}),
            actions: all(actions(section), "all in this folder")
        }

    [row | if(open?, do: all_in(path, depth + 1, vcs, about), else: [])]
  end

  defp plain_row(path, name, depth, %{section: section, staged: staged}) do
    %{
      id: folder_id(section, path),
      label: printable(name),
      sublabel: nil,
      depth: depth,
      kind: :leaf,
      expanded?: false,
      badge: nil,
      trailing:
        if(MapSet.member?(staged, path), do: [%{text: "staged", tone: :staged}], else: []),
      marker: nil,
      struck?: false,
      check: nil,
      actions: []
    }
  end

  defp branch_row(id, label, depth, open?, count) do
    %{
      id: id,
      label: label,
      sublabel: nil,
      depth: depth,
      kind: :branch,
      expanded?: open?,
      badge: nil,
      # Of what is in sight below it there is nothing to count.
      trailing: if(open?, do: [], else: [%{text: thousands(count), tone: :dim}]),
      marker: nil,
      struck?: false,
      check: nil,
      actions: []
    }
  end

  # ── Nothing to list ──

  @choose_base %{id: :base, label: "Choose a base"}

  defp empty(%{availability: :no_repository}, folder),
    do: message("No repository found at #{printable(folder)}")

  defp empty(%{availability: {:unavailable, error}}, _folder), do: message(error.message)

  defp empty(%{load: {:error, %{detail: detail} = error}}, _folder) do
    action = if detail not in [nil, ""], do: %{id: :error_details, label: "Details"}
    message(error.message, action)
  end

  defp empty(
         %{changes: [_ | _], view: %{filter: "", checklist?: true, hide_reviewed?: true}},
         _folder
       ),
       do: message("Every file is reviewed.", %{id: :show_reviewed, label: "Show them"})

  defp empty(%{tree: %{looking?: true}, view: %{filter: filter}}, _folder),
    do: message("Looking for '#{filter}'…")

  defp empty(%{changes: changes, view: %{filter: filter} = view}, _folder)
       when changes != [] or (view.show_unmodified? and filter != "") do
    what = if view.show_unmodified?, do: "file", else: "changed file"

    message("No #{what} matches '#{filter}'.", %{
      id: :clear_filter,
      label: "Clear the filter"
    })
  end

  defp empty(%{load: :loading}, _folder), do: message("Comparing…")

  defp empty(%{status: %{head: nil}}, _folder),
    do: message("This repository has no commits yet, so there is nothing to compare with.")

  defp empty(%{comparison: %{base: nil}}, _folder),
    do: message("No base chosen. Pick what to compare against.", @choose_base)

  defp empty(%{comparison: %{note: {:base_gone, %{base: base}}}}, _folder),
    do: message("The base '#{printable(base)}' no longer exists.", @choose_base)

  # Not known yet.
  defp empty(%{comparison: %{left: nil}}, _folder), do: nil

  defp empty(%{comparison: %{target: target, base: base}}, _folder) do
    target = if target == :working_copy, do: "your files", else: printable(target)
    message("No differences between #{target} and #{printable(base)}.")
  end

  defp message(text, action \\ nil), do: %{text: text, action: action}

  # ── Names ──

  @doc "What is compared, in words."
  def target_name(:working_copy), do: "Your files now"
  def target_name(revspec), do: printable(revspec)

  # Names come from git as bytes. One that is not UTF-8 is shown with its odd
  # bytes written out, as git itself does; one with a newline stays one line.
  defp printable(name) do
    if String.valid?(name),
      do: DisplayText.visible(name),
      else: for(<<byte <- name>>, into: "", do: escape(byte))
  end

  defp escape(byte) when byte in 0x20..0x7E, do: <<byte>>
  defp escape(byte), do: "\\" <> (byte |> Integer.to_string(8) |> String.pad_leading(3, "0"))
end
