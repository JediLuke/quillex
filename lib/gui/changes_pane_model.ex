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

  The header's clickable ids are `:target`, `:base` (its name, and every other
  line about what is compared), `:compare_directly`, `:layout`, `:clear_filter`
  and `:error_details`.
  """

  alias ScenicWidgets.DisplayText
  alias Quillex.VCS.Change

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
  def row_id(%Change{path: path}), do: printable(path)

  @doc "The change a row's id stands for, or nil for a folder's."
  def find(vcs, id), do: Enum.find(vcs.changes, &(row_id(&1) == id))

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
  none selected, or one that is not listed, it is the first or the last.
  """
  def beside(ids, vcs, step) do
    case {Enum.find_index(ids, &(&1 == selected_id(vcs))), step} do
      {nil, :next} -> List.first(ids)
      {nil, :previous} -> List.last(ids)
      {0, :previous} -> nil
      {index, :previous} -> Enum.at(ids, index - 1)
      {index, :next} -> Enum.at(ids, index + 1)
    end
  end

  # Until a file is chosen the first one is lit, and only lit.
  defp selected_id(%{selected: nil}, rows),
    do: Enum.find_value(rows, &if(&1.kind == :leaf, do: &1.id))

  defp selected_id(vcs, _rows), do: selected_id(vcs)

  defp selected_id(%{selected: path} = vcs) do
    case Enum.find(vcs.changes, &(&1.path == path)) do
      nil -> nil
      change -> row_id(change)
    end
  end

  # ── The header ──

  defp lines(%{availability: :ok, comparison: %{base: base}} = vcs, columns, now)
       when base != nil do
    comparison(vcs.comparison) ++
      note(vcs.comparison, columns) ++ commit(vcs.comparison, now) ++ totals(vcs)
  end

  defp lines(%{availability: :ok, status: %{head: head}, load: load}, columns, _now)
       when head != nil and load in [:idle, :loading],
       do: sentence("No base chosen. Pick what to compare against.", :base, :text, columns)

  defp lines(_vcs, _columns, _now), do: [line("Version Control", :heading)]

  defp comparison(%{target: target, base: base}) do
    parts = [{target_name(target), :target}, {"  vs  ", nil}, {printable(base), :base}]
    [Map.put(line(Enum.map_join(parts, &elem(&1, 0)), :text), :parts, parts)]
  end

  # The commit really on the left, whichever way it was chosen.
  defp commit(%{left: nil}, _now), do: []

  defp commit(%{mode: mode, left: left}, now) do
    how = if mode == :since_branching, do: "since branching", else: "directly"
    [line("#{how} · #{left.short} (#{age(left.committed_at, now)})", :dim, :base)]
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

  defp rows(%{view: %{layout: :list}} = vcs), do: Enum.map(shown(vcs), &list_row(&1, vcs))

  # What a filter finds is shown, whatever was shut before it.
  defp rows(%{view: %{layout: :tree, filter: "", collapsed: collapsed}} = vcs),
    do: tree_rows(vcs, collapsed)

  defp rows(%{view: %{layout: :tree}} = vcs), do: tree_rows(vcs, MapSet.new())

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

  defp shown(%{changes: changes, view: %{filter: filter, sort: sort}}) do
    wanted = String.downcase(filter)

    changes
    |> Enum.filter(&String.contains?(String.downcase(printable(&1.path)), wanted))
    |> Enum.sort_by(&place(&1, sort))
  end

  defp list_row(change, vcs) do
    folder = change.path |> Path.dirname() |> printable()
    file_row(change, vcs, 0, if(folder == ".", do: nil, else: folder))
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
      check: nil,
      actions: []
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
  defp tree_rows(vcs, collapsed) do
    vcs
    |> shown()
    |> Enum.map(
      &{&1.path |> Path.dirname() |> Path.split() |> Enum.reject(fn p -> p == "." end), &1}
    )
    |> level("", 0, vcs, collapsed)
  end

  defp level(entries, prefix, depth, vcs, collapsed) do
    {files, nested} = Enum.split_with(entries, fn {folders, _change} -> folders == [] end)

    folders =
      nested
      |> Enum.group_by(fn {[first | _], _} -> first end, fn {[_ | rest], change} ->
        {rest, change}
      end)
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.flat_map(fn {name, inside} ->
        {name, inside} = compact(name, inside)
        folder(name, inside, prefix, depth, vcs, collapsed)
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

  defp folder(name, inside, prefix, depth, vcs, collapsed) do
    path = prefix <> name <> "/"
    id = printable(path)
    open? = not MapSet.member?(collapsed, id)

    row = %{
      id: id,
      label: printable(name),
      sublabel: nil,
      depth: depth,
      kind: :branch,
      expanded?: open?,
      badge: nil,
      trailing: [%{text: Integer.to_string(length(inside)), tone: :dim}],
      marker: nil,
      struck?: false,
      check: nil,
      actions: []
    }

    [row | if(open?, do: level(inside, path, depth + 1, vcs, collapsed), else: [])]
  end

  # ── Nothing to list ──

  defp empty(%{availability: :no_repository}, folder),
    do: message("No repository found at #{printable(folder)}")

  defp empty(%{availability: {:unavailable, error}}, _folder), do: message(error.message)

  defp empty(%{load: {:error, %{detail: detail} = error}}, _folder) do
    action = if detail not in [nil, ""], do: %{id: :error_details, label: "Details"}
    message(error.message, action)
  end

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
