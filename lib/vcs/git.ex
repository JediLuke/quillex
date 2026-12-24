defmodule Quillex.VCS.Git do
  @moduledoc """
  `Quillex.VCS` for git, 2.31 or newer. What writes is in `Quillex.VCS.Git.Write`.

  Output is handled as bytes and split on NUL: a path may hold a newline, or
  not be text at all. Revisions are resolved to full ids before they are used
  beside anything else, and always follow `--end-of-options`, so nothing typed
  into a picker can be read as an option.
  """

  @behaviour Quillex.VCS

  alias Quillex.Diff.Options
  alias Quillex.VCS.{Change, Error, Ref, Repo, Revision, Status}
  alias Quillex.VCS.Git.{Bisect, Blame, DiffArgs, Exec, Write}

  # Reading a large working copy is allowed longer than a lookup.
  @changes_timeout_ms 30_000

  # ── Where, and what ──

  @impl true
  def detect(path) do
    with :ok <- Exec.check_version(),
         {:ok, root} <- rev_parse(path, ["--show-toplevel"]),
         {:ok, git_dir} <- rev_parse(path, ["--path-format=absolute", "--git-dir"]),
         {:ok, common_dir} <- rev_parse(path, ["--path-format=absolute", "--git-common-dir"]) do
      {:ok,
       %Repo{
         system: :git,
         root: root,
         impl: __MODULE__,
         meta: %{git_dir: git_dir, common_dir: common_dir}
       }}
    else
      # Exit 128 covers every failure there is, so this one is told by its text.
      {:error, %Error{message: "fatal: not a git repository" <> _}} -> :none
      {:error, %Error{}} = error -> error
    end
  end

  # One answer per call: a folder's name may itself contain a newline.
  defp rev_parse(path, args) do
    with {:ok, output} <- Exec.run(path, ["rev-parse" | args]), do: {:ok, chomp(output)}
  end

  @impl true
  def capabilities(%Repo{}), do: MapSet.new([:staging, :blame, :bisect])

  @impl true
  defdelegate stage(repo, what), to: Write

  @impl true
  defdelegate unstage(repo, what), to: Write

  @impl true
  defdelegate discard(repo, what), to: Write

  @impl true
  defdelegate undo_discard(repo, discards), to: Write

  @impl true
  defdelegate saved(repo, discard), to: Write

  @impl true
  defdelegate commit(repo, message, opts), to: Write

  @impl true
  defdelegate bisect(repo), to: Bisect, as: :read

  @impl true
  defdelegate bisect_range(repo, bad, good), to: Bisect, as: :range

  @impl true
  defdelegate bisect_start(repo, range), to: Bisect, as: :start

  @impl true
  defdelegate bisect_resume(repo), to: Bisect, as: :resume

  @impl true
  defdelegate bisect_mark(repo, id, answer), to: Bisect, as: :mark

  @impl true
  defdelegate bisect_undo(repo), to: Bisect, as: :undo

  @impl true
  defdelegate bisect_stop(repo), to: Bisect, as: :stop

  @impl true
  defdelegate bisect_log(bisect), to: Bisect, as: :log

  @impl true
  def status(%Repo{} = repo) do
    with {:ok, head} <- head(repo),
         {:ok, current} <- current_ref(repo),
         {:ok, shallow} <- rev_parse(repo.root, ["--is-shallow-repository"]) do
      {:ok,
       %Status{
         head: head,
         branch: branch_name(current),
         in_progress: in_progress(repo.meta.git_dir),
         shallow?: shallow == "true"
       }}
    end
  end

  # No commit yet is a state a repository can be in, not a failure.
  defp head(repo) do
    case resolve(repo, "HEAD") do
      {:error, %Error{kind: :bad_revision}} -> {:ok, nil}
      found_or_failed -> found_or_failed
    end
  end

  # The full name of the ref HEAD points at, or nil when it is detached.
  defp current_ref(repo) do
    case Exec.run_status(repo.root, ["symbolic-ref", "--quiet", "HEAD"]) do
      {:ok, %{status: 0, stdout: ref}} -> {:ok, chomp(ref)}
      {:ok, %{status: 1}} -> {:ok, nil}
      {:ok, result} -> {:error, Exec.failure(result)}
      {:error, %Error{}} = error -> error
    end
  end

  defp branch_name(nil), do: nil
  defp branch_name("refs/heads/" <> name), do: text(name)

  # A rebase that stops on a conflict also leaves CHERRY_PICK_HEAD, and any of
  # them can happen in the middle of a bisect: the outermost question first.
  @markers [
    {"rebase-merge", :rebase},
    {"rebase-apply", :rebase},
    {"MERGE_HEAD", :merge},
    {"CHERRY_PICK_HEAD", :cherry_pick},
    {"REVERT_HEAD", :revert},
    {"BISECT_LOG", :bisect}
  ]

  defp in_progress(git_dir) do
    Enum.find_value(@markers, fn {file, operation} ->
      if File.exists?(Path.join(git_dir, file)), do: operation
    end)
  end

  @impl true
  def fingerprint(%Repo{meta: %{git_dir: git_dir, common_dir: common_dir}}) do
    # logs/HEAD grows with every commit, checkout and reset; the folders and
    # packed-refs change when a branch moves without one (a fetch, another
    # worktree). Size and inode as well as time, which counts whole seconds.
    own = Enum.map(["HEAD", "index", "logs/HEAD"], &Path.join(git_dir, &1))

    shared =
      Enum.map(
        ["refs", "refs/heads", "refs/remotes", "refs/tags", "packed-refs", "FETCH_HEAD"],
        &Path.join(common_dir, &1)
      )

    Enum.map(own ++ shared, &stamp/1)
  end

  defp stamp(path) do
    case File.stat(path, time: :posix) do
      {:ok, stat} -> {stat.mtime, stat.size, stat.inode}
      {:error, reason} -> reason
    end
  end

  # ── Revisions ──

  # `*` is the commit behind an annotated tag, and empty for anything else.
  @ref_format Enum.join(
                [
                  "%(refname)",
                  "%(refname:short)",
                  "%(symref)",
                  "%(HEAD)",
                  "%(objecttype)",
                  "%(objectname)",
                  "%(committerdate:unix)",
                  "%(contents:subject)",
                  "%(*objecttype)",
                  "%(*objectname)",
                  "%(*committerdate:unix)",
                  "%(*contents:subject)"
                ],
                "%00"
              )

  @impl true
  def refs(%Repo{} = repo) do
    args = ["for-each-ref", "--format=#{@ref_format}", "refs/heads", "refs/remotes", "refs/tags"]

    with {:ok, output} <- Exec.run(repo.root, args) do
      {:ok,
       output
       |> lines()
       |> Enum.flat_map(&(&1 |> :binary.split(<<0>>, [:global]) |> ref()))
       |> Enum.sort_by(&{-DateTime.to_unix(&1.committed_at), &1.name})}
    end
  end

  # origin/HEAD and its like are another name for a ref that is listed itself.
  defp ref([_name, _short, symref | _rest]) when symref != "", do: []

  defp ref([name, short, "", head, "commit", id, time, subject, "", "", "", ""]),
    do: [ref(name, short, head, id, time, subject)]

  defp ref([name, short, "", head, "tag", _tag, _, _, "commit", id, time, subject]),
    do: [ref(name, short, head, id, time, subject)]

  # A tag can name a file, a folder or another tag, none of which can be compared.
  defp ref([_name, _short, "", _head, _type | _rest]), do: []

  defp ref(name, short, head, id, time, subject) do
    %Ref{
      name: text(short),
      kind: ref_kind(name),
      revision: id,
      committed_at: time(time),
      subject: text(subject),
      current?: head == "*"
    }
  end

  defp ref_kind("refs/heads/" <> _), do: :branch
  defp ref_kind("refs/remotes/" <> _), do: :remote
  defp ref_kind("refs/tags/" <> _), do: :tag

  @ancestors 12

  # A repository with no commit has no HEAD for --merged to name.
  @impl true
  def ancestors(%Repo{} = repo) do
    args = [
      "for-each-ref",
      "--merged=HEAD",
      "--sort=-committerdate",
      "--count=#{@ancestors}",
      "--format=%(refname:short)%00%(symref)%00%(HEAD)%00%(objectname)",
      "refs/heads",
      "refs/remotes"
    ]

    with {:ok, %{} = _head} <- head(repo),
         {:ok, output} <- Exec.run(repo.root, args) do
      output
      |> lines()
      |> Enum.map(&:binary.split(&1, <<0>>, [:global]))
      |> Enum.reject(fn [_name, symref, head, _id] -> symref != "" or head == "*" end)
      |> count_behind(repo)
    else
      {:ok, nil} -> {:ok, %{}}
      {:error, %Error{}} = error -> error
    end
  end

  defp count_behind(refs, repo) do
    Enum.reduce_while(refs, {:ok, %{}}, fn [name, _symref, _head, id], {:ok, found} ->
      case Exec.run(repo.root, ["rev-list", "--count", "--end-of-options", "#{id}..HEAD"]) do
        {:ok, count} ->
          {:cont, {:ok, Map.put(found, text(name), count |> chomp() |> String.to_integer())}}

        {:error, %Error{}} = error ->
          {:halt, error}
      end
    end)
  end

  @impl true
  def default_base(%Repo{} = repo) do
    with {:ok, current} <- current_ref(repo),
         candidates = ["refs/remotes/origin/HEAD", "refs/heads/main", "refs/heads/master"],
         {:ok, output} <- Exec.run(repo.root, base_query(candidates ++ List.wrap(current))) do
      # full name => {the name to use for it, the ref it stands for, its upstream}
      found =
        output
        |> lines()
        |> Map.new(fn line ->
          [name | rest] = :binary.split(line, <<0>>, [:global])
          {name, rest}
        end)

      (Enum.map(candidates, &candidate(&1, found[&1])) ++ [upstream(found[current])])
      |> Enum.find(fn choice -> choice != nil and elem(choice, 0) != current end)
      |> case do
        nil -> :none
        {_full_name, short_name} -> {:ok, short_name}
      end
    end
  end

  defp base_query(refs) do
    format =
      "%(refname)%00%(refname:short)%00%(symref)%00%(symref:short)" <>
        "%00%(upstream)%00%(upstream:short)%00%(upstream:track)"

    ["for-each-ref", "--format=#{format}" | refs]
  end

  # origin/HEAD stands for another ref; main and master for themselves.
  defp candidate(_name, nil), do: nil
  defp candidate(name, [short, "", "", _, _, _]), do: {name, short}
  defp candidate(_name, [_, target, target_short, _, _, _]), do: {target, target_short}

  defp upstream(nil), do: nil
  defp upstream([_, _, _, "", _, _]), do: nil
  defp upstream([_, _, _, _, _, "[gone]"]), do: nil
  defp upstream([_, _, _, upstream, upstream_short, _]), do: {upstream, upstream_short}

  @impl true
  def resolve(%Repo{} = repo, revspec) when is_binary(revspec) do
    args = ["rev-parse", "--verify", "--quiet", "--end-of-options", revspec <> "^{commit}"]

    case Exec.run_status(repo.root, args) do
      {:ok, %{status: 0, stdout: id}} ->
        describe(repo, chomp(id))

      # --quiet usually says nothing for a name that does not exist.
      {:ok, %{status: 1, stderr: ""}} ->
        message = "'#{text(revspec)}' does not name a revision"
        {:error, %Error{kind: :bad_revision, message: message}}

      {:ok, %{status: 1} = result} ->
        {:error, %{Exec.failure(result) | kind: :bad_revision}}

      {:ok, result} ->
        {:error, Exec.failure(result)}

      {:error, %Error{}} = error ->
        error
    end
  end

  defp describe(repo, id) do
    args = [
      "log",
      "-1",
      "--no-show-signature",
      "--no-color",
      "--format=%H%x00%h%x00%an%x00%ct%x00%s"
    ]

    with {:ok, output} <- Exec.run(repo.root, args ++ ["--end-of-options", id, "--"]) do
      [id, short, author, time, subject] = output |> chomp() |> :binary.split(<<0>>, [:global])

      {:ok,
       %Revision{
         id: id,
         short: short,
         author: text(author),
         committed_at: time(time),
         subject: text(subject)
       }}
    end
  end

  @impl true
  def fork_point(%Repo{} = repo, one, other) do
    case Exec.run_status(repo.root, ["merge-base", "--end-of-options", one, other]) do
      {:ok, %{status: 0, stdout: id}} -> describe(repo, chomp(id))
      {:ok, %{status: 1, stdout: "", stderr: ""}} -> :none
      {:ok, result} -> {:error, Exec.failure(result)}
      {:error, %Error{}} = error -> error
    end
  end

  @impl true
  def commits_since(%Repo{} = repo, from, tip) do
    # `^from tip` and not `from..tip`, whose ends could hold an option.
    args = ["rev-list", "--count", "--end-of-options", tip, "^" <> from, "--"]

    with {:ok, output} <- Exec.run(repo.root, args),
         do: {:ok, output |> chomp() |> String.to_integer()}
  end

  # ── Files ──

  @impl true
  def count_files(%Repo{} = repo, {:rev, from}, to) do
    args =
      ["diff", "--name-only", "-z", "--no-renames", "--ignore-submodules=dirty"] ++
        ["--end-of-options", from] ++ to_revision(to) ++ ["--"]

    with {:ok, output} <- Exec.run(repo.root, args, timeout: @changes_timeout_ms),
         do: {:ok, output |> nul_separated() |> length()}
  end

  @impl true
  def changes(%Repo{} = repo, from, to, opts) do
    with {:ok, output} <-
           Exec.run(repo.root, diff_args(from, to, opts), timeout: @changes_timeout_ms),
         {:ok, unmerged} <- unmerged(repo, to),
         {:ok, untracked} <- untracked(repo, to, Keyword.get(opts, :include_untracked, false)) do
      {:ok,
       output
       |> parse_changes()
       |> mark_unmerged(to, unmerged)
       |> add_untracked(untracked)
       |> Enum.sort_by(& &1.path)}
    end
  end

  # One process gives both halves: --raw has the kind, modes and ids of every
  # change, --numstat the line counts.
  defp diff_args(from, to, opts) do
    ["diff", "--raw", "--numstat", "-z", "--no-abbrev", "--ignore-submodules=dirty"] ++
      renames(Keyword.get(opts, :renames, true), Keyword.get(opts, :copies, false)) ++
      DiffArgs.for_options(Keyword.get(opts, :diff, %Options{})) ++
      sides(from, to) ++ ["--"]
  end

  # Without a revision, git compares the index with the working copy.
  defp sides(:index, :working_copy), do: []
  defp sides({:rev, from}, :index), do: ["--cached", "--end-of-options", from]
  defp sides({:rev, from}, to), do: ["--end-of-options", from] ++ to_revision(to)

  defp renames(false, false), do: ["--no-renames"]
  defp renames(true, false), do: ["--find-renames"]
  defp renames(_renames, true), do: ["--find-copies"]

  defp to_revision(:working_copy), do: []
  defp to_revision({:rev, revspec}), do: [revspec]

  # A diff from a commit shows a conflicted file as merely modified, so the
  # conflicts are asked for by name.
  defp unmerged(repo, :working_copy) do
    with {:ok, output} <- Exec.run(repo.root, ["ls-files", "--unmerged", "-z", "--"]) do
      {:ok,
       output
       |> nul_separated()
       |> Enum.map(fn entry ->
         [_mode_id_and_stage, path] = :binary.split(entry, "\t")
         path
       end)
       |> Enum.uniq()}
    end
  end

  defp unmerged(_repo, _revision_or_index), do: {:ok, []}

  defp untracked(repo, :working_copy, true) do
    args = ["ls-files", "--others", "--exclude-standard", "-z", "--"]

    with {:ok, output} <- Exec.run(repo.root, args, timeout: @changes_timeout_ms),
         do: {:ok, nul_separated(output)}
  end

  defp untracked(_repo, _to, _include_untracked), do: {:ok, []}

  # A conflict is not staged, whatever the index holds of it: it is listed with
  # what there is still to do.
  defp mark_unmerged(changes, :index, []), do: Enum.reject(changes, &(&1.status == :unmerged))

  defp mark_unmerged(changes, _to, unmerged) do
    marked =
      Enum.map(changes, fn change ->
        if change.path in unmerged, do: %{change | status: :unmerged}, else: change
      end)

    # In conflict and yet identical to the base on disk: still in conflict.
    listed = MapSet.new(changes, & &1.path)

    marked ++
      for path <- unmerged, path not in listed do
        %Change{path: path, status: :unmerged, added: 0, removed: 0}
      end
  end

  # A file dropped from the index but still on disk comes out of git twice, as
  # deleted and as untracked. It is one file, on both sides.
  defp add_untracked(changes, untracked) do
    on_disk = MapSet.new(untracked)

    {both, changes} =
      Enum.split_with(changes, &(&1.status == :deleted and &1.path in on_disk))

    accounted_for = MapSet.new(both, & &1.path)

    changes ++
      Enum.map(both, &%{&1 | status: :modified, added: nil, removed: nil}) ++
      for path <- untracked, path not in accounted_for do
        %Change{path: path, status: :untracked}
      end
  end

  @doc false
  # The bytes of `git diff --raw --numstat -z`: every raw record, then every
  # count. The order of the two names of a rename is old, new in both (it is
  # the other way about in `git status`).
  def parse_changes(output) do
    {changes, counts} = raw_records(output, [])
    counts = numstat_records(counts, %{})
    Enum.map(changes, &with_counts(&1, counts))
  end

  defp raw_records(<<":", record::binary>>, acc) do
    [header, rest] = :binary.split(record, <<0>>)
    [old_mode, new_mode, old_id, new_id, <<letter, score::binary>>] = String.split(header, " ")

    change = %Change{
      path: nil,
      status: change_status(letter),
      old_mode: mode(old_mode),
      new_mode: mode(new_mode),
      old_id: id(old_id),
      new_id: id(new_id)
    }

    if letter in ~c"RC" do
      [old_path, path, rest] = :binary.split(rest, <<0>>) |> split_second()
      change = %{change | path: path, old_path: old_path, similarity: String.to_integer(score)}
      raw_records(rest, [change | acc])
    else
      [path, rest] = :binary.split(rest, <<0>>)
      raw_records(rest, [%{change | path: path} | acc])
    end
  end

  defp raw_records(counts, acc), do: {collapse_unmerged(Enum.reverse(acc)), counts}

  defp split_second([first, rest]), do: [first | :binary.split(rest, <<0>>)]

  # An unmerged file can be listed as unmerged and again as modified.
  defp collapse_unmerged(changes) do
    unmerged = for %{status: :unmerged, path: path} <- changes, into: MapSet.new(), do: path

    Enum.reject(changes, &(&1.status != :unmerged and &1.path in unmerged))
  end

  defp numstat_records("", acc), do: acc

  defp numstat_records(output, acc) do
    [added, rest] = :binary.split(output, "\t")
    [removed, rest] = :binary.split(rest, "\t")

    {path, rest} =
      case rest do
        <<0, names::binary>> ->
          [_old_path, path, rest] = :binary.split(names, <<0>>) |> split_second()
          {path, rest}

        _ ->
          [path, rest] = :binary.split(rest, <<0>>)
          {path, rest}
      end

    numstat_records(rest, Map.put(acc, path, {added, removed}))
  end

  defp with_counts(change, counts) do
    # The one line git counts for a submodule is the commit id, not text.
    if Change.submodule?(change),
      do: change,
      else: put_counts(change, Map.fetch(counts, change.path))
  end

  defp put_counts(change, {:ok, {"-", "-"}}), do: %{change | binary?: true}

  defp put_counts(change, {:ok, {added, removed}}),
    do: %{change | added: String.to_integer(added), removed: String.to_integer(removed)}

  # Git lists a file whose only differences are of an ignored kind, but leaves
  # it out of the counts.
  defp put_counts(change, :error), do: %{change | added: 0, removed: 0}

  defp change_status(?M), do: :modified
  defp change_status(?A), do: :added
  defp change_status(?D), do: :deleted
  defp change_status(?R), do: :renamed
  defp change_status(?C), do: :copied
  defp change_status(?T), do: :type_changed
  defp change_status(?U), do: :unmerged

  defp mode("000000"), do: nil
  defp mode(octal), do: String.to_integer(octal, 8)

  # All zeros is "nothing there", or "on disk and not hashed".
  defp id(id), do: if(id =~ ~r/^0+$/, do: nil, else: id)

  @impl true
  def read_file(%Repo{} = repo, side, path) do
    cat_file(repo, ["blob"], side, path)
  end

  # Many folders to a command, but no more than a command line has room for.
  @folders_at_once 200

  @impl true
  def folders(%Repo{} = repo, revspec, folders) do
    {root, below} = Enum.split_with(folders, &(&1 == ""))
    questions = Enum.map(root, fn "" -> [] end) ++ Enum.chunk_every(below, @folders_at_once)
    none = Map.new(folders, &{&1, MapSet.new()})

    with {:ok, inside} <-
           Enum.reduce_while(questions, {:ok, none}, fn question, {:ok, inside} ->
             case ls_tree(repo, [], revspec, question) do
               {:ok, entries} -> {:cont, {:ok, Enum.reduce(entries, inside, &put_entry/2)}}
               {:error, _} = error -> {:halt, error}
             end
           end),
         do: {:ok, Map.new(inside, fn {folder, entries} -> {folder, Enum.to_list(entries)} end)}
  end

  # Asked for a folder and for one in it, git goes into the second and does not say
  # that it is in the first: so every folder on the way to an entry is put in too.
  defp put_entry({path, kind}, inside) do
    folder = if Path.dirname(path) == ".", do: "", else: Path.dirname(path) <> "/"

    inside =
      if is_map_key(inside, folder),
        do: Map.update!(inside, folder, &MapSet.put(&1, {Path.basename(path), kind})),
        else: inside

    if folder == "",
      do: inside,
      else: put_entry({String.trim_trailing(folder, "/"), :folder}, inside)
  end

  @impl true
  def files(%Repo{} = repo, revspec) do
    with {:ok, entries} <- ls_tree(repo, ["-r"], revspec, []),
         do: {:ok, for({path, _kind} <- entries, do: path)}
  end

  defp ls_tree(repo, how, revspec, paths) do
    args = ["ls-tree", "-z", "--full-tree"] ++ how ++ ["--end-of-options", revspec] ++ paths

    with {:ok, output} <- Exec.run(repo.root, args, timeout: @changes_timeout_ms) do
      {:ok,
       for entry <- nul_separated(output) do
         [about, path] = :binary.split(entry, "\t")
         [_mode, type, _id] = String.split(about, " ", trim: true)
         {path, if(type == "tree", do: :folder, else: :file)}
       end}
    end
  end

  @impl true
  def blame(%Repo{} = repo, revspec, path, opts) do
    # Asked for first: git has no exit status for a file that is not there.
    with {:ok, _size} <- file_size(repo, {:rev, revspec}, path),
         {:ok, id} <-
           rev_parse(repo.root, ["--verify", "--end-of-options", revspec <> "^{commit}"]),
         do: Blame.run(repo, id, path, opts)
  end

  @impl true
  defdelegate blame_fingerprint(repo), to: Blame, as: :fingerprint

  @impl true
  def file_size(%Repo{} = repo, side, path) do
    with {:ok, size} <- cat_file(repo, ["-s"], side, path),
         do: {:ok, size |> chomp() |> String.to_integer()}
  end

  defp cat_file(repo, how, side, path) do
    args = ["cat-file"] ++ how ++ ["--end-of-options", object(side, path)]

    case Exec.run_status(repo.root, args) do
      {:ok, %{status: 0, stdout: stdout}} -> {:ok, stdout}
      {:ok, %{status: 128} = result} -> absent_or_failed(repo, side, path, result)
      {:ok, result} -> {:error, Exec.failure(result)}
      {:error, %Error{}} = error -> error
    end
  end

  defp object({:rev, revspec}, path), do: <<revspec::binary, ":", path::binary>>
  defp object(:index, path), do: <<":0:", path::binary>>

  # cat-file exits 128 for a missing file and for everything else that can go
  # wrong; a listing prints nothing, and succeeds, only for a missing file.
  defp absent_or_failed(repo, side, path, result) do
    case Exec.run(repo.root, listing(side) ++ ["--", path]) do
      {:ok, ""} -> {:error, :absent}
      {:ok, _listed} -> {:error, Exec.failure(result)}
      {:error, %Error{}} = error -> error
    end
  end

  defp listing({:rev, revspec}),
    do: ["ls-tree", "--full-tree", "-z", "--end-of-options", revspec]

  defp listing(:index), do: ["ls-files", "--stage", "-z"]

  @impl true
  def last_message(%Repo{} = repo) do
    with {:ok, output} <-
           Exec.run(repo.root, ["log", "-1", "--no-show-signature", "--no-color", "--format=%B"]),
         do: {:ok, output |> chomp() |> text()}
  end

  # ── Bytes ──

  defp lines(output), do: :binary.split(output, "\n", [:global, :trim_all])
  defp nul_separated(output), do: :binary.split(output, <<0>>, [:global, :trim_all])

  # Exactly the newline git added; the rest may belong to the answer.
  defp chomp(output), do: binary_part(output, 0, byte_size(output) - 1)

  defp time(seconds), do: seconds |> String.to_integer() |> DateTime.from_unix!()

  # Names, authors and subjects are for reading, and history holds old encodings.
  defp text(bytes), do: String.replace_invalid(bytes)
end
