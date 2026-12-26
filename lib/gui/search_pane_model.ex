defmodule Quillex.GUI.SearchPaneModel do
  @moduledoc """
  Turns a `Quillex.RadixCache.ProjectSearchStore` snapshot into the model
  `ScenicWidgets.SearchPane` draws.

  This replaces the old `ProjectSearchTree`, which had to smuggle actions
  through synthetic `qlx-search://…` item ids because a `SideNav` row's only
  outbound event is `{:sidebar, :navigate, id}`. The pane speaks in matches and
  files, so there is nothing left to encode.

  The one thing worth care here is the excerpt. A result row shows the line the
  match is on, trimmed to fit a sidebar — and it also has to *mark* the matched
  text inside that line, so the trim has to report where the match ended up.
  Hence `match_start`, a grapheme offset into the excerpt, rather than the
  flattened string the old tree produced.
  """

  alias ScenicWidgets.DisplayText
  alias ScenicWidgets.SideNav.Item

  # About as much of a line as a sidebar-width pane can show.
  @max_excerpt_chars 72
  # When the line is too long, keep this much context before the match.
  @lead_context 12

  @doc """
  The model for a store snapshot.

  `previous` is the last model built, if there is one. Its scope tree is
  reused whenever the project and the exclusions have not changed — which is
  nearly always, because results land far more often than the shape of the
  project does. Building it means walking the whole tree (8.9ms on Quillex
  itself), and a search that publishes as it goes publishes several times per
  keystroke; without this, most of the work of showing a partial result was
  re-answering a question nobody had asked again.
  """
  def build(snapshot, previous \\ nil) do
    %{
      status: snapshot.status,
      # So an empty pane can say which project it is about to search, rather
      # than describing what searching is.
      root: snapshot.root,
      error: snapshot.error,
      case_sensitive: snapshot.case_sensitive,
      regex: snapshot.regex,
      open_buffers_only: snapshot.open_buffers_only,
      results_view: Quillex.RadixCache.ViewStore.get_state().search_results_view,
      show_ignored_files: Map.get(snapshot, :show_ignored_files, false),
      apply_custom_excludes: Map.get(snapshot, :apply_custom_excludes, true),
      active_match: Map.get(snapshot, :active_match),
      skipped: Map.get(snapshot, :dismissed, MapSet.new()),
      total_matches: count_matches(snapshot.files),
      eligible_matches:
        eligible_count(snapshot.files, Map.get(snapshot, :dismissed, MapSet.new())),
      eligible_files:
        eligible_file_count(snapshot.files, Map.get(snapshot, :dismissed, MapSet.new())),
      scope_key: scope_key(snapshot),
      scope: scope(snapshot, previous),
      files: filename_group(snapshot) ++ files(snapshot)
    }
  end

  @doc """
  The pseudo-path of the "Files matching by name" group.

  Filename matches live in the snapshot's `filename_matches`, never in
  `files` — a filename is not something a replace can touch — but the pane
  only draws file groups, so they are presented as one synthetic group under
  this path. It is not a real file: the root scene recognises it in
  `:open_match` events and opens the actual file the row names, and every
  replace path ignores it because the store's `files` never contains it.
  """
  def filename_matches_path, do: "qlx://filename-matches"

  # Filename matches as the pane's first group: for exploration, "there is a
  # file CALLED this" is often the whole answer, and it is known before the
  # text search has read a single file. Each row's `line` is its index into
  # the snapshot's `filename_matches` — which the root scene uses to find the
  # real path again — so the gutter numbers read as a plain enumeration.
  #
  # The group's dismiss button works like any other file's: unwanted, the
  # whole section goes with one click (and comes back with the next search,
  # like every dismissal).
  defp filename_group(snapshot) do
    rows = Map.get(snapshot, :filename_matches, [])
    path = filename_matches_path()
    dismissed = Map.get(snapshot, :dismissed, MapSet.new())

    if rows == [] or MapSet.member?(Map.get(snapshot, :dismissed_files, MapSet.new()), path) do
      []
    else
      [
        %{
          path: path,
          label: "Files matching by name",
          # Not one of the "N of M" the pane counts, nor a stop for ‹ ›.
          navigable?: false,
          matches:
            Enum.map(Enum.with_index(rows, 1), fn {row, idx} ->
              label = DisplayText.visible(row.label)
              {text, match_start} = filename_text(label, row.match_start)

              %{
                line: idx,
                col: 1,
                text: text,
                match_start: match_start,
                match_len: row.match_len,
                whole: %{text: label, match_start: row.match_start},
                current?: false,
                skipped?: MapSet.member?(dismissed, {path, idx, 1})
              }
            end)
        }
      ]
    end
  end

  @doc "The model for a scene that has not received its first snapshot yet."
  def empty do
    %{
      status: :idle,
      root: nil,
      error: nil,
      case_sensitive: false,
      regex: false,
      open_buffers_only: false,
      show_ignored_files: false,
      apply_custom_excludes: true,
      active_match: nil,
      skipped: MapSet.new(),
      total_matches: 0,
      eligible_matches: 0,
      eligible_files: 0,
      results_view: :tree,
      scope_key: nil,
      scope: [],
      files: []
    }
  end

  # A filename row's text is the relative path, trimmed from the FRONT when
  # it will not fit: the match is in the basename, so it is the tail that
  # matters. The shift keeps the highlight on the matched span; the clamp
  # only ever fires on a basename longer than the pane, where there is no
  # good answer left to be exact about.
  defp filename_text(label, match_start) do
    len = String.length(label)

    if len <= @max_excerpt_chars do
      {label, match_start}
    else
      dropped = len - @max_excerpt_chars + 1
      {"…" <> String.slice(label, dropped, len - dropped), max(match_start - dropped + 1, 0)}
    end
  end

  # What the scope tree is built FROM. Anything else in a snapshot — results,
  # status, options — leaves the tree exactly as it was.
  defp scope_key(%{root: nil}), do: nil
  defp scope_key(%{root: root, excluded: excluded}), do: {root, excluded}

  defp scope(snapshot, %{scope_key: key, scope: scope}) when is_map(snapshot) do
    if scope_key(snapshot) == key and key != nil, do: scope, else: scope(snapshot)
  end

  defp scope(snapshot, _previous), do: scope(snapshot)

  defp scope(%{root: nil}), do: []

  # Files as well as directories. Narrowing a search is mostly "not that
  # folder", but often enough it is "not THAT file" — a fixture, a generated
  # module, the one file that matches everything. Leaving files out meant the
  # only way to say so was a glob typed into a text field, which is a
  # programming language for a job that wants pointing at things.
  #
  # The whole tree is walked either way: FileTree.build/1 already visits every
  # file to construct the directory items, and the old filter simply threw
  # them away.
  #
  # The project itself is the FIRST row, with everything under it. Without it
  # the only way to say "search nothing but this one folder" — or to put a
  # narrowed search back the way it was — is a click per top-level entry, and
  # there is nothing in the tree that stands for the whole of what is being
  # searched.
  defp scope(%{root: root, excluded: excluded}) do
    root_excluded? = MapSet.member?(excluded, root)

    children =
      root
      |> Quillex.Utils.FileTree.build()
      |> Enum.map(&scope_node(&1, excluded, root_excluded?))

    [
      %{
        id: root,
        label: Path.basename(root),
        included?: not root_excluded?,
        children: children
      }
    ]
  end

  # Exclusion is INHERITED: a directory that is not being searched cannot have
  # anything under it that is. The tree used to tick each node purely on its
  # own entry in the exclude set, which meant unticking a folder left every
  # file inside it drawn with a tick beside it — a row saying it is being
  # searched, sitting under the row that says it is not.
  defp scope_node(%Item{id: path, title: name, children: children}, excluded, inherited?) do
    excluded? = inherited? or MapSet.member?(excluded, path)

    %{
      id: path,
      label: DisplayText.visible(name),
      included?: not excluded?,
      children: Enum.map(children, &scope_node(&1, excluded, excluded?))
    }
  end

  defp files(%{files: files, root: root} = snapshot) do
    Enum.map(files, fn {path, matches} ->
      %{
        path: path,
        # A newline or tab in a name is drawn as its picture, on one line (QA B-338).
        label: DisplayText.visible(Path.relative_to(path, root || "/")),
        matches: Enum.map(matches, &match_row(&1, snapshot))
      }
    end)
  end

  defp count_matches(files), do: Enum.sum(for {_path, matches} <- files, do: length(matches))

  defp eligible_count(files, skipped) do
    files
    |> Enum.flat_map(&elem(&1, 1))
    |> Enum.count(fn match ->
      not MapSet.member?(skipped, {match.path, match.line, match.col})
    end)
  end

  defp eligible_file_count(files, skipped) do
    Enum.count(files, fn {_path, matches} ->
      Enum.any?(matches, fn match ->
        not MapSet.member?(skipped, {match.path, match.line, match.col})
      end)
    end)
  end

  defp match_row(
         %Quillex.Search.Match{path: path, line: line, col: col, text: text, matched: matched},
         snapshot
       ) do
    {excerpt, offset} = excerpt(text, col)

    %{
      line: line,
      col: col,
      text: excerpt,
      match_start: offset,
      match_len: String.length(matched),
      whole: whole(text, col),
      current?: Map.get(snapshot, :active_match) == {path, line, col},
      skipped?: MapSet.member?(Map.get(snapshot, :dismissed, MapSet.new()), {path, line, col})
    }
  end

  # The line itself, for the row to be moved along (Shift+scroll), and where the match
  # is in it. As it is in the file but for its indentation: a line can be a megabyte,
  # and this way it is not copied for each match in it.
  defp whole(text, col) do
    trimmed = String.trim_leading(text)
    indentation = String.length(text) - String.length(trimmed)
    %{text: trimmed, match_start: max(col - 1 - indentation, 0)}
  end

  @doc """
  The line trimmed to fit the pane around the match, and where the match starts
  inside the result.

  Both values are in graphemes, because that is the unit `col` counts in and
  the unit the pane measures its highlight rectangle in.
  """
  def excerpt(text, col) do
    %{text: trimmed, match_start: match_idx} = whole(text, col)

    # Measured in cells, not graphemes: a zero-width character draws nothing,
    # and counting it cut a line that fits behind a "…" (QA B-376).
    if cells(String.graphemes(trimmed)) <= @max_excerpt_chars do
      {shown(trimmed), match_idx}
    else
      lead =
        trimmed
        |> String.slice(0, match_idx)
        |> String.graphemes()
        |> Enum.reverse()
        |> fit_cells(@lead_context)
        |> length()

      start = match_idx - lead

      piece =
        trimmed
        |> String.slice(start..-1//1)
        |> String.graphemes()
        |> fit_cells(@max_excerpt_chars)
        |> Enum.join()

      ellipsis = if start > 0, do: "…", else: ""
      {ellipsis <> shown(piece) <> "…", lead + String.length(ellipsis)}
    end
  end

  # Graphemes that draw zero-wide: the BOM, zero-width space / (non-)joiner
  # and word joiner, as the pane counts them (QA B-372).
  @zero_width [0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF]

  defp cells(graphemes) do
    Enum.count(graphemes, fn g -> not Enum.all?(String.to_charlist(g), &(&1 in @zero_width)) end)
  end

  # The leading graphemes that draw in `n` cells.
  defp fit_cells(graphemes, n) do
    graphemes
    |> Enum.reduce_while({[], 0}, fn g, {kept, used} ->
      used = used + cells([g])
      if used > n, do: {:halt, {kept, used}}, else: {:cont, {[g | kept], used}}
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  # A tab is one grapheme, as the match offsets count it, but the pane's font
  # has no glyph for it: sent raw it was drawn as a box (QA B-264). One space
  # keeps every offset, and so the highlight, where it was.
  defp shown(text), do: String.replace(text, "\t", " ")
end
