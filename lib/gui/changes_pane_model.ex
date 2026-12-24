defmodule Quillex.GUI.ChangesPaneModel do
  @moduledoc """
  Turns a `Quillex.RadixCache.VcsStore` snapshot into the model
  `ScenicWidgets.RowPane` draws: the changed files, under a header that says
  in words what is being compared with what.

  Pure. The rows are the whole list, filtered and laid out here; the pane only
  draws them.

  ## Ids

  A file's row has its path as its id, and a folder's (tree layout) its path
  with a `/` after it. A path that is not text has no such id: `row_id/1` gives
  one that can be drawn, and `find/2` leads back from any of them to the
  `Quillex.VCS.Change`.

  Against the last commit there are sections, `{:section, name}`, for what is
  staged, what is not, and what is untracked. The same file can be in two, so the
  ids of files and folders are then pairs, `{:staged | :unstaged, path}` (and
  `{:untracked, path}` for a folder), and rows have buttons: `:stage`, `:unstage`
  and `:discard`. `changes_of/2` is what a row's button is for.

  The header's clickable ids are `:target`, `:base` (its name, and every other
  line about what is compared), `:compare_directly`, `:layout`, `:clear_filter`,
  `:error_details`, `:undo_discard`, `:back` (from a commit that was opened), `:hide_reviewed` and `:show_reviewed`.

  A file has a box to tick it as reviewed, neither ticked nor not (`:mixed`) when
  it has changed since. With the reviewed ones hidden they are left out, and
  still counted.
  """

  alias ScenicWidgets.DisplayText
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

  @doc """
  The pane's model.

    * `:folder` — the project folder, named when it holds no repository
    * `:columns` — how many characters of small type fit across the header;
      sentences longer than that take several lines
    * `:now` — what a commit's age is counted from
  """
  def build(vcs, opts) do
    columns = Keyword.fetch!(opts, :columns)
    rows = rows(vcs)

    %{
      rows: rows,
      check_key: :key_v,
      selected_id: selected_id(vcs, rows),
      busy?: vcs.load == :loading,
      header: %{
        lines: lines(vcs, columns, Keyword.fetch!(opts, :now)),
        close?: true,
        filter: if(vcs.changes != [], do: %{placeholder: "filter files…"}),
        buttons: if(vcs.changes != [], do: [layout_button(vcs.view.layout)], else: [])
      },
      empty: if(rows == [], do: empty(vcs, Keyword.fetch!(opts, :folder)))
    }
  end

  @doc "The id of a change's row."
  def row_id(%Change{area: nil, path: path}), do: printable(path)
  def row_id(%Change{area: area, path: path}), do: {area, printable(path)}

  @doc "The change a row's id stands for, or nil for a folder's."
  def find(vcs, id), do: Enum.find(vcs.changes, &(row_id(&1) == id))

  @doc "The changes a row stands for: a file's one, or all in a section or a folder."
  def changes_of(vcs, {:section, section}),
    do: Enum.filter(shown(vcs), &(section_of(&1) == section))

  def changes_of(vcs, {section, path} = id) do
    if String.ends_with?(path, "/") and find(vcs, id) == nil,
      do:
        Enum.filter(
          shown(vcs),
          &(section_of(&1) == section and String.starts_with?(printable(&1.path), path))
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
    for %{kind: :leaf, id: id} <- rows(put_in(vcs.view.collapsed, MapSet.new())), do: id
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
      for({^area, _} = id <- ids, do: id) |> Enum.split_with(&(elem(&1, 1) < path))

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
  defp selected_id(%{selected: nil}, rows),
    do: Enum.find_value(rows, &if(&1.kind == :leaf, do: &1.id))

  defp selected_id(vcs, _rows), do: selected_id(vcs)

  defp selected_id(vcs) do
    case selected_change(vcs) do
      nil -> nil
      change -> row_id(change)
    end
  end

  @doc "The change that is selected, or nil when none in the list is."
  def selected_change(%{selected: path} = vcs),
    do: Enum.find(vcs.changes, &(Change.key(&1) == {vcs.area, path}))

  # ── The header ──

  defp lines(%{availability: :ok, comparison: %{base: base}} = vcs, columns, now)
       when base != nil do
    back(vcs, columns, now) ++
      comparison(vcs.comparison) ++
      note(vcs.comparison, columns) ++
      commit(vcs, now) ++ totals(vcs) ++ review(vcs, columns) ++ undo(vcs, columns)
  end

  defp lines(%{availability: :ok, status: %{head: head}, load: load}, columns, _now)
       when head != nil and load in [:idle, :loading],
       do: sentence("No base chosen. Pick what to compare against.", :base, :text, columns)

  defp lines(_vcs, _columns, _now), do: [line("Version Control", :heading)]

  defp comparison(%{target: target, base: base}) do
    parts = [{target_name(target), :target}, {"  vs  ", nil}, {printable(base), :base}]
    [Map.put(line(Enum.map_join(parts, &elem(&1, 0)), :text), :parts, parts)]
  end

  # A commit was opened from another comparison: which, and the way back to it.
  defp back(%{back: nil}, _columns, _now), do: []

  defp back(%{back: %{commit: commit, to: to}}, columns, now) do
    base = if to.base, do: printable(to.base), else: "base"
    way = cut("‹ Back to #{target_name(to.target)} vs #{base}", columns)

    [
      Map.put(line(way, :text), :parts, [{way, :back}]),
      line(cut(printable(commit.subject), columns), :text),
      line(cut("#{printable(commit.author)} · #{age(commit.authored_at, now)}", columns), :dim)
    ]
  end

  defp cut(text, columns) do
    if String.length(text) <= columns, do: text, else: String.slice(text, 0, columns - 1) <> "…"
  end

  # The commit really on the left, whichever way it was chosen.
  defp commit(%{comparison: %{left: nil}}, _now), do: []

  defp commit(%{comparison: %{mode: mode, left: left}, staging: staging}, now) do
    how =
      cond do
        staging != nil -> "last commit"
        mode == :since_branching -> "since branching"
        true -> "directly"
      end

    [line("#{how} · #{left.short} (#{age(left.committed_at, now)})", :dim, :base)]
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

  defp note(%{note: nil}, _columns), do: []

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

  defp note(%{note: {:base_gone, %{base: base}}}, columns),
    do: sentence("The base '#{printable(base)}' no longer exists", :base, :warning, columns)

  defp note(%{note: {:base_moved, %{base: base, commits: commits, files: files}}}, columns) do
    sentence(
      "#{printable(base)} has moved #{commits(commits)} since this branch started. " <>
        "Compare directly? (#{files(files)})",
      :compare_directly,
      :warning,
      columns
    )
  end

  defp commits(1), do: "1 commit"
  defp commits(n), do: "#{thousands(n)} commits"

  defp totals(%{changes: []}), do: []

  defp totals(%{totals: totals}) do
    counts = for text <- counts(totals), do: "  " <> text
    [line("#{files(totals.files)}#{counts}", :dim)]
  end

  defp review(%{changes: []}, _columns), do: []

  defp review(vcs, columns) do
    count = Enum.frequencies_by(vcs.changes, &reviewed(vcs, &1))
    [ticked, gone, never] = for state <- [true, :mixed, false], do: Map.get(count, state, 0)

    counted = "#{thousands(ticked)} of #{thousands(ticked + gone + never)} reviewed"

    toggle =
      cond do
        vcs.view.hide_reviewed? -> [{"  Show", :show_reviewed}]
        ticked > 0 -> [{"  Hide", :hide_reviewed}]
        true -> []
      end

    # In full if there is room beside what can be clicked.
    since =
      if gone > 0 do
        all = " · #{thousands(gone)} changed since"
        room = columns - String.length(counted) - String.length("  Hide")
        [{if(String.length(all) <= room, do: all, else: " · #{thousands(gone)} changed"), nil}]
      else
        []
      end

    parts = [{counted, nil}] ++ since ++ toggle
    [Map.put(line(Enum.map_join(parts, &elem(&1, 0)), :dim), :parts, parts)]
  end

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

  defp layout_button(layout) do
    %{
      id: :layout,
      glyph: "≡",
      tooltip: if(layout == :list, do: "Show as a tree", else: "Show as a list"),
      active?: layout == :tree
    }
  end

  defp line(text, tone, id \\ nil), do: %{text: text, tone: tone, id: id}

  defp sentence(text, id, tone, columns),
    do: for(part <- wrap(text, columns), do: line(part, tone, id))

  defp wrap(text, columns) do
    text
    |> String.split(" ")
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

  defp rows(%{staging: nil} = vcs), do: rows(vcs, shown(vcs), nil)

  defp rows(vcs) do
    by_section = Enum.group_by(shown(vcs), &section_of/1)

    for {section, title} <- [staged: "Staged", unstaged: "Unstaged", untracked: "Untracked"],
        changes = by_section[section],
        row = section_row(section, title, changes, vcs),
        row <- [row | if(row.expanded?, do: rows(vcs, changes, section), else: [])],
        do: row
  end

  defp rows(%{view: %{layout: :list}} = vcs, changes, _section),
    do: Enum.map(changes, &list_row(&1, vcs))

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

  defp section_of(%{status: :untracked}), do: :untracked
  defp section_of(%{area: area}), do: area

  defp section_row(section, title, changes, vcs) do
    id = {:section, section}
    actions = for action <- actions(section), action.id != :discard, do: action

    id
    |> branch_row(title, 0, open?(vcs, id), length(changes))
    |> Map.put(:actions, Enum.map(actions, &%{&1 | tooltip: &1.tooltip <> " all"}))
  end

  # A key is the one that does the same to the change the caret is in, in the
  # comparison itself: see Quillex.Commands.
  @stage %{id: :stage, glyph: "+", tooltip: "Stage", key: :key_s}
  @unstage %{id: :unstage, glyph: "−", tooltip: "Unstage", key: :key_u}
  @discard %{id: :discard, glyph: "↺", tooltip: "Discard…", key: :key_k}

  defp actions(nil), do: []
  defp actions(:staged), do: [@unstage]
  defp actions(section) when section in [:unstaged, :untracked], do: [@discard, @stage]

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
  defp place(change, :path), do: change.path

  defp place(change, :name),
    do: {change.path |> Path.basename() |> String.downcase(), change.path}

  defp place(change, :status),
    do: {Enum.find_index(@statuses, &(&1 == change.status)), change.path}

  # Those whose lines were not counted are last.
  defp place(%{added: nil} = change, :most_changed), do: {1, 0, change.path}
  defp place(change, :most_changed), do: {0, -(change.added + change.removed), change.path}

  defp shown(%{changes: changes, view: %{filter: filter, sort: sort} = view} = vcs) do
    wanted = String.downcase(filter)

    changes
    |> Enum.reject(&(view.hide_reviewed? and reviewed(vcs, &1) == true))
    |> Enum.filter(&String.contains?(String.downcase(printable(&1.path)), wanted))
    |> Enum.sort_by(&place(&1, sort))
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
      actions: actions(change.area)
    }
  end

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

  # Folders before files, and a folder holding nothing but one folder shares
  # its row with it: lib/gui/scenes/root is one row, not four.
  defp level(entries, prefix, depth, vcs, section) do
    {files, nested} = Enum.split_with(entries, fn {folders, _change} -> folders == [] end)

    folders =
      nested
      |> Enum.group_by(fn {[first | _], _} -> first end, fn {[_ | rest], change} ->
        {rest, change}
      end)
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.flat_map(fn {name, inside} ->
        {name, inside} = compact(name, inside)
        folder(name, inside, prefix, depth, vcs, section)
      end)

    folders ++ for {[], change} <- files, do: file_row(change, vcs, depth, nil)
  end

  defp compact(name, inside) do
    case inside |> Enum.map(fn {folders, _change} -> List.first(folders) end) |> Enum.uniq() do
      [only] when only != nil ->
        compact(name <> "/" <> only, for({[_ | rest], change} <- inside, do: {rest, change}))

      _several_or_files ->
        {name, inside}
    end
  end

  defp folder(name, inside, prefix, depth, vcs, section) do
    path = prefix <> name <> "/"
    id = if section, do: {section, printable(path)}, else: printable(path)
    open? = open?(vcs, id)
    row = branch_row(id, printable(name), depth, open?, length(inside))

    [
      %{row | actions: actions(section)}
      | if(open?, do: level(inside, path, depth + 1, vcs, section), else: [])
    ]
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
      trailing: [%{text: Integer.to_string(count), tone: :dim}],
      marker: nil,
      struck?: false,
      check: nil,
      actions: []
    }
  end

  # ── Nothing to list ──

  defp empty(%{availability: :no_repository}, folder),
    do: message("No repository found at #{printable(folder)}")

  defp empty(%{availability: {:unavailable, error}}, _folder), do: message(error.message)

  defp empty(%{load: {:error, %{detail: detail} = error}}, _folder) do
    action = if detail not in [nil, ""], do: %{id: :error_details, label: "Details"}
    message(error.message, action)
  end

  defp empty(%{changes: [_ | _], view: %{filter: "", hide_reviewed?: true}}, _folder),
    do: message("Every file is reviewed.", %{id: :show_reviewed, label: "Show them"})

  defp empty(%{changes: [_ | _], view: %{filter: filter}}, _folder) do
    message("No changed file matches '#{filter}'.", %{
      id: :clear_filter,
      label: "Clear the filter"
    })
  end

  defp empty(%{load: :loading}, _folder), do: message("Comparing…")

  defp empty(%{status: %{head: nil}}, _folder),
    do: message("This repository has no commits yet, so there is nothing to compare with.")

  # The header has said why there is no list.
  defp empty(%{comparison: %{left: nil}}, _folder), do: nil

  defp empty(%{staging: %{}}, _folder),
    do: message("Nothing to commit: the working copy is as the last commit left it.")

  defp empty(%{comparison: %{target: target, base: base}}, _folder) do
    target = if target == :working_copy, do: "the working copy", else: printable(target)
    message("No differences between #{target} and #{printable(base)}.")
  end

  defp message(text, action \\ nil), do: %{text: text, action: action}

  # ── Names ──

  @doc "What is compared, in words."
  def target_name(:working_copy), do: "Working copy"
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
