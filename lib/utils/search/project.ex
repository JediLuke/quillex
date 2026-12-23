defmodule Quillex.Search.Project do
  @moduledoc """
  Project-wide find and replace: the operations behind the project search
  pane, independent of any GUI process.

  `search/3` runs the configured `Quillex.Search.Backend`. `replace_all/4`
  applies a replacement to every match: files that are open in the editor are
  edited through their buffer (so unsaved work is kept and Undo works there);
  everything else is rewritten on disk, and `Quillex.Files.ExternalFileSync`
  picks the change up like any external edit.
  """

  alias Quillex.Search.{Backend, Match}
  alias Quillex.Buffer.Core.Search
  alias Quillex.Files.TextFile

  # How often a search in progress reports in. Short enough that a slow search
  # visibly fills up, long enough that filling up is not itself the slow part.
  @partial_interval_ms 60

  @doc "Search `root` for `query`; matches grouped by file, in path order."
  @spec search(Path.t(), String.t(), [Backend.option()]) ::
          {:ok, [{Path.t(), [Match.t()]}]} | {:error, term()}
  def search(root, query, opts \\ []) do
    cond do
      # The scope tree's root row has been unticked: nothing is in scope, so
      # there is nothing to search. Answered here rather than in a backend
      # because the two would answer it differently — ripgrep is told what to
      # skip in globs, and the glob for the root ("!/.") excludes nothing at
      # all, so the same click would clear the results under one backend and
      # be ignored under the other.
      Backend.scope_excluded?(root, root, Keyword.get(opts, :excludes, [])) ->
        {:ok, []}

      Keyword.get(opts, :open_buffers_only, false) ->
        # No disk walk at all. For when you know the thing is in one of the
        # files already in front of you, and the rest of the project is noise —
        # and it is instant, because there is nothing to walk.
        {:ok, root |> open_buffer_matches(query, opts) |> group_by_file()}

      true ->
        with {:ok, matches} <- Backend.pick().search(root, query, opts) do
          {:ok, matches |> overlay_dirty_buffers(root, query, opts) |> group_by_file()}
        end
    end
  end

  @doc """
  The same search, reporting what it has found as it finds it.

  `on_partial` is called with the results so far, grouped by file, and then
  the finished set comes back the way `search/3` returns it. It is called for
  the first match as soon as there is one, and no more than once every
  #{@partial_interval_ms}ms after that: results are useful the moment they
  exist, and a pane redrawn on every match found would spend the search
  redrawing instead of drawing.

  Partial sets carry the DISK results only — the overlay of unsaved buffers
  happens once, at the end. Doing it per batch would fold the same buffer's
  matches in again on every call, and a provisional answer that is wrong in a
  way the final one is not is worse than a provisional answer that is merely
  incomplete.
  """
  @spec search_streaming(Path.t(), String.t(), [Backend.option()], ([{Path.t(), [Match.t()]}] ->
                                                                      any)) ::
          {:ok, [{Path.t(), [Match.t()]}]} | {:error, term()}
  def search_streaming(root, query, opts, on_partial) when is_function(on_partial, 1) do
    cond do
      Backend.scope_excluded?(root, root, Keyword.get(opts, :excludes, [])) ->
        {:ok, []}

      # Nothing to stream: there is no tree walk, so it is over before a
      # partial result could mean anything.
      Keyword.get(opts, :open_buffers_only, false) ->
        search(root, query, opts)

      true ->
        with {:ok, stream} <- Backend.pick().stream(root, query, opts) do
          matches = consume(stream, on_partial)
          {:ok, matches |> overlay_dirty_buffers(root, query, opts) |> group_by_file()}
        end
    end
  end

  defp consume(stream, on_partial) do
    {reversed, _last} =
      Enum.reduce(stream, {[], nil}, fn match, {acc, last} ->
        acc = [match | acc]
        now = System.monotonic_time(:millisecond)

        if last == nil or now - last >= @partial_interval_ms do
          on_partial.(acc |> Enum.reverse() |> group_by_file())
          {acc, now}
        else
          {acc, last}
        end
      end)

    Enum.reverse(reversed)
  end

  # Every open buffer with a path under the root — saved or not, since what is
  # on screen is what the person is searching.
  defp open_buffer_matches(root, query, opts) do
    canonical_root = Quillex.Buffer.PathIdentity.canonical(root)
    excludes = Keyword.get(opts, :excludes, [])
    globs = opts |> Keyword.get(:exclude_globs, []) |> Quillex.Search.Glob.compile_list()
    unignore = opts |> Keyword.get(:unignore_globs, []) |> Quillex.Search.Glob.compile_list()

    Quillex.Buffer.list()
    |> Enum.filter(fn ref ->
      is_binary(ref.path) and
        String.starts_with?(ref.path, canonical_root <> "/") and
        not Backend.excluded?(ref.path, canonical_root, excludes, globs, unignore)
    end)
    |> Enum.flat_map(&buffer_matches(&1, query, opts))
    |> Enum.sort_by(&{&1.path, &1.line, &1.col})
  end

  # Backends read the disk; a file with unsaved edits is searched as the
  # editor holds it, so the pane and the document agree (and a project
  # replace that just rewrote an open buffer shows its new text, not the old).
  defp overlay_dirty_buffers(matches, root, query, opts) do
    excludes = Keyword.get(opts, :excludes, [])
    globs = opts |> Keyword.get(:exclude_globs, []) |> Quillex.Search.Glob.compile_list()
    unignore = opts |> Keyword.get(:unignore_globs, []) |> Quillex.Search.Glob.compile_list()
    canonical_root = Quillex.Buffer.PathIdentity.canonical(root)

    dirty = dirty_buffers_under(canonical_root, excludes, globs, unignore)

    if dirty == [] do
      matches
    else
      dirty_paths = MapSet.new(dirty, & &1.path)

      kept =
        Enum.reject(matches, fn m ->
          MapSet.member?(dirty_paths, Quillex.Buffer.PathIdentity.canonical(m.path))
        end)

      from_buffers = Enum.flat_map(dirty, &buffer_matches(&1, query, opts))

      Enum.sort_by(kept ++ from_buffers, &{&1.path, &1.line, &1.col})
    end
  end

  # The same exclusion the disk walk applied, negations included: without
  # them a `!keep.log` file was searched from disk while it had unsaved edits
  # (QA B-269).
  defp dirty_buffers_under(canonical_root, excludes, globs, unignore) do
    Quillex.Buffer.list()
    |> Enum.filter(fn ref ->
      ref.dirty? and is_binary(ref.path) and
        String.starts_with?(ref.path, canonical_root <> "/") and
        not Backend.excluded?(ref.path, canonical_root, excludes, globs, unignore)
    end)
  end

  @doc """
  Re-search only the buffers with unsaved edits, and fold the result into an
  existing grouped result set.

  This is what makes the pane live as you type in the editor without a tree
  walk on every keystroke: the disk results stay exactly as the last search
  left them, and only the handful of files the editor is actually holding are
  looked at again.
  """
  @spec refresh_dirty([{Path.t(), [Match.t()]}], Path.t(), String.t(), [Backend.option()]) ::
          [{Path.t(), [Match.t()]}]
  def refresh_dirty(files, root, query, opts \\ [])

  def refresh_dirty(files, _root, "", _opts), do: files

  def refresh_dirty(files, root, query, opts) do
    excludes = Keyword.get(opts, :excludes, [])
    globs = opts |> Keyword.get(:exclude_globs, []) |> Quillex.Search.Glob.compile_list()
    unignore = opts |> Keyword.get(:unignore_globs, []) |> Quillex.Search.Glob.compile_list()
    canonical_root = Quillex.Buffer.PathIdentity.canonical(root)
    dirty = dirty_buffers_under(canonical_root, excludes, globs, unignore)

    if dirty == [] do
      files
    else
      dirty_paths = MapSet.new(dirty, &Quillex.Buffer.PathIdentity.canonical(&1.path))

      kept =
        Enum.reject(files, fn {path, _matches} ->
          MapSet.member?(dirty_paths, Quillex.Buffer.PathIdentity.canonical(path))
        end)

      dirty
      |> Enum.flat_map(&buffer_matches(&1, query, opts))
      |> then(&Enum.concat(kept, group_by_file(&1)))
      |> Enum.sort_by(fn {path, _matches} -> path end)
    end
  end

  defp buffer_matches(ref, query, opts) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    # Looked up per match: Enum.at/2 walked the list each time (QA B-248).
    by_number = List.to_tuple(snapshot.lines)

    snapshot.lines
    |> Search.matches(query, opts)
    |> Enum.map(fn {line, col, matched} ->
      %Match{
        path: ref.path,
        line: line,
        col: col,
        text: elem(by_number, line - 1),
        matched: matched
      }
    end)
  end

  @doc false
  def group_by_file(matches) do
    matches
    |> Enum.chunk_by(& &1.path)
    |> Enum.map(fn [%Match{path: path} | _] = group -> {path, group} end)
  end

  @doc """
  Replace every occurrence of `query` with `replacement` in the given files.

  Returns `{:ok, %{files: n, matches: m}}` — the number of files touched and
  occurrences replaced. Open buffers are edited in place; other files on disk.
  """
  @spec replace_all([Path.t()], String.t(), String.t(), [Backend.option()]) ::
          {:ok, %{files: non_neg_integer(), matches: non_neg_integer()}} | {:error, term()}
  def replace_all(paths, query, replacement, opts \\ [])
      when is_list(paths) and is_binary(query) and query != "" and is_binary(replacement) do
    # Validate once, up front. Halfway through rewriting a project is the worst
    # possible moment to discover the pattern does not compile.
    with {:ok, _regex} <- Search.compile(query, opts) do
      open = open_buffers_by_path()

      totals =
        Enum.reduce(paths, %{files: 0, matches: 0}, fn path, acc ->
          case Map.fetch(open, Quillex.Buffer.PathIdentity.canonical(path)) do
            {:ok, buf_ref} -> replace_in_buffer(buf_ref, query, replacement, opts, acc)
            :error -> replace_on_disk(path, query, replacement, opts, acc)
          end
        end)

      {:ok, totals}
    else
      {:error, message} -> {:error, {:bad_pattern, message}}
    end
  end

  @doc """
  Replace exactly the given matches — the pane's per-match, per-file and
  Replace All buttons all land here.

  `files` is the grouped result set, already filtered to what the pane is
  showing: a match the user dismissed is simply not in the list, which is what
  makes dismissal a real safety valve rather than a cosmetic one. Open buffers
  are edited through their process (one undo step each), everything else on
  disk. `search` is the `{query, opts}` the matches were found with: with
  Regex on, `replacement` is a template (`Search.replacer/4`). `skipped`
  counts the matches on disk that were no longer where the search found them;
  `failed` lists the files that could not be read or written, with the reason.
  """
  @spec replace_matches([{Path.t(), [Match.t()]}], String.t(), {String.t(), keyword()}) ::
          {:ok,
           %{
             files: non_neg_integer(),
             matches: non_neg_integer(),
             skipped: non_neg_integer(),
             unsaved: non_neg_integer(),
             failed: [{Path.t(), File.posix()}]
           }}
  def replace_matches(files, replacement, search \\ {"", []})
      when is_list(files) and is_binary(replacement) do
    open = open_buffers_by_path()
    none = %{files: 0, matches: 0, skipped: 0, unsaved: 0, failed: []}

    # A symlink, or a file seen again through a symlinked folder, is a second
    # result for the SAME file (QA B-103). Its matches carry the columns of
    # the text before the first rewrite, so splicing them again cut into it:
    # only the first path to a file is rewritten.
    {totals, _written} =
      Enum.reduce(files, {none, MapSet.new()}, fn
        {path, matches}, {acc, written} ->
          occurrences = Enum.map(matches, &{&1.line, &1.col, &1.matched})

          case Map.fetch(open, Quillex.Buffer.PathIdentity.canonical(path)) do
            {:ok, buf_ref} ->
              {splice_buffer(buf_ref, occurrences, replacement, search, acc), written}

            # A path whose matches were all dismissed writes nothing, and must
            # not stand in for another path to the same file.
            :error when occurrences == [] ->
              {acc, written}

            :error ->
              case file_identity(path) do
                {:ok, identity} ->
                  if MapSet.member?(written, identity) do
                    {acc, written}
                  else
                    {splice_file(path, occurrences, replacement, search, acc),
                     MapSet.put(written, identity)}
                  end

                {:error, reason} ->
                  {failed(acc, path, reason), written}
              end
          end
      end)

    {:ok, totals}
  end

  # The disk is a boundary (QA B-128): a result file deleted or made
  # read-only since the search raised inside the search store, after the
  # files before it were already rewritten. It is reported instead.
  defp file_identity(path) do
    with {:ok, %File.Stat{major_device: device, inode: inode}} <- File.stat(path) do
      {:ok, {device, inode}}
    end
  end

  defp failed(acc, path, reason), do: %{acc | failed: acc.failed ++ [{path, reason}]}

  defp splice_buffer(_buf_ref, [], _replacement, _search, acc), do: acc

  # The rows refresh 400 ms after an edit: until then an open buffer's
  # matches may have moved under them. As on disk (QA B-104), a match no
  # longer where it was found is left alone; spliced blind, it cut into the
  # text (QA B-142).
  defp splice_buffer(buf_ref, occurrences, replacement, {query, opts} = search, acc) do
    {:ok, snapshot} = Quillex.Buffer.fetch(buf_ref)

    by_number = List.to_tuple(snapshot.lines)

    {current, stale} =
      Enum.split_with(occurrences, &Search.found_at?(by_number, &1, query, opts))

    acc = %{acc | skipped: acc.skipped + length(stale)}

    if current == [] do
      acc
    else
      {:ok, _snapshot} =
        Quillex.Buffer.dispatch(buf_ref, [{:replace_matches, current, replacement, search}])

      # Changed in its tab, not on disk: the message says so (QA B-077).
      %{
        acc
        | files: acc.files + 1,
          matches: acc.matches + length(current),
          unsaved: acc.unsaved + 1
      }
    end
  end

  defp splice_file(_path, [], _replacement, _search, acc), do: acc

  # Read and written through TextFile, as the editor opens and saves: a result
  # file another program swapped for a FIFO since the search would hold the
  # node's file server forever (QA B-105, B-236), and one that stopped being
  # UTF-8 text is not the text that was searched. Both are reported, not spliced.
  defp splice_file(path, occurrences, replacement, {query, opts}, acc) do
    case TextFile.read(path) do
      {:ok, text} ->
        # Split and joined as the editor loads and saves, so a CRLF file's
        # "\r"s are line endings, not text a pattern can match (QA B-206).
        {lines, ending} = TextFile.split(text)

        # Another program may have changed the file since the search (QA B-104):
        # a match no longer where it was found is left alone, not spliced blind.
        by_number = List.to_tuple(lines)

        {current, stale} =
          Enum.split_with(occurrences, &Search.found_at?(by_number, &1, query, opts))

        acc = %{acc | skipped: acc.skipped + length(stale)}

        if current == [] do
          acc
        else
          write_spliced(path, {lines, ending}, current, replacement, {query, opts}, acc)
        end

      {:error, reason} ->
        failed(acc, path, reason)
    end
  end

  defp write_spliced(path, {lines, ending}, occurrences, replacement, {query, opts}, acc) do
    text_for = Search.replacer(lines, query, opts, replacement)

    new_lines = Search.splice_lines(lines, Enum.map(occurrences, &{&1, text_for.(&1)}))

    case TextFile.write(path, TextFile.join(new_lines, ending)) do
      :ok -> %{acc | files: acc.files + 1, matches: acc.matches + length(occurrences)}
      {:error, reason} -> failed(acc, path, reason)
    end
  end

  defp open_buffers_by_path do
    Quillex.Buffer.list()
    |> Enum.filter(&is_binary(&1.path))
    |> Map.new(&{Quillex.Buffer.PathIdentity.canonical(&1.path), &1})
  end

  # Through the buffer: one undoable step there, and no clash with unsaved
  # edits. The trailing :clear_search keeps a hidden buffer from lighting up
  # with highlights the user never asked for.
  defp replace_in_buffer(buf_ref, query, replacement, opts, acc) do
    {:ok, snapshot} = Quillex.Buffer.fetch(buf_ref)
    count = snapshot.lines |> Search.matches(query, opts) |> length()

    if count == 0 do
      acc
    else
      {:ok, _snapshot} =
        Quillex.Buffer.dispatch(buf_ref, [
          {:search, query, opts},
          {:replace_all, replacement},
          :clear_search
        ])

      %{acc | files: acc.files + 1, matches: acc.matches + count}
    end
  end

  defp replace_on_disk(path, query, replacement, opts, acc) do
    {lines, ending} = path |> File.read!() |> TextFile.split()
    matches = Search.matches(lines, query, opts)

    if matches == [] do
      acc
    else
      text_for = Search.replacer(lines, query, opts, replacement)

      # Spliced exactly as the buffer does.
      new_lines = Search.splice_lines(lines, Enum.map(matches, &{&1, text_for.(&1)}))

      File.write!(path, TextFile.join(new_lines, ending))
      %{acc | files: acc.files + 1, matches: acc.matches + length(matches)}
    end
  end
end
