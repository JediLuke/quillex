defmodule Quillex.VCS.Git.Write do
  @moduledoc """
  What Quillex does to a git repository: stage, unstage, discard and commit.

  Part of a file is staged by working out what the index should hold
  (`Quillex.Diff.Partial`) and applying the difference to it as a patch, after
  checking that both sides are still what the user was looking at. Part of a
  file is discarded by writing those bytes, since `git apply` would convert the
  line endings of all the rest of it as well.

  Nothing is lost by a discard: the file as it was is put in the object
  database first, under `refs/quillex/discards/`.
  """

  import Bitwise

  alias Quillex.Diff.Partial
  alias Quillex.Files.TextFile
  alias Quillex.VCS.{Change, Discard, Error, Git, Part, Repo}
  alias Quillex.VCS.Git.{Exec, Patch}

  @timeout_ms 60_000
  # A hook may run a project's tests.
  @commit_timeout_ms 30 * 60_000
  # How long to wait for another git to let go of the index, and again.
  @lock_waits_ms [50, 100, 200, 400, 800]

  # ── Staging ──

  @spec stage(Repo.t(), Quillex.VCS.what()) :: :ok | {:error, Error.t()}
  def stage(repo, {:files, changes}) do
    with :ok <- each(changes, &stageable(repo, &1)),
         do: on_paths(repo, ["add", "--all"], names(changes))
  end

  def stage(repo, {:part, %Part{change: change} = part}) do
    with :ok <- regular(repo, change),
         {:ok, state} <- index_and_file(repo, change.path),
         {:ok, clean} <- cleaned(repo, state.cleaned),
         :ok <- text(state.staged),
         :ok <- text(clean),
         :ok <- same(state.staged, part.left),
         :ok <- same(state.disk, part.right),
         :ok <- unfiltered(clean, part.right) do
      case Partial.take(state.staged, clean, part.hunks, :old) do
        :none -> refused("There is nothing to stage here")
        :all -> stage(repo, {:files, [change]})
        {:ok, wanted} -> apply_to_index(repo, change, state, wanted, mode(repo, change))
      end
    end
  end

  @spec unstage(Repo.t(), Quillex.VCS.what()) :: :ok | {:error, Error.t()}
  def unstage(repo, {:files, changes}),
    do: on_paths(repo, ["restore", "--staged"], names(changes))

  def unstage(repo, {:part, %Part{change: change} = part}) do
    with :ok <- regular(repo, change),
         {:ok, entry} <- entry(repo, change.path),
         {:ok, staged} <- side(repo, :index, change.path),
         {:ok, head} <- side(repo, {:rev, "HEAD"}, old_path(change)),
         :ok <- text(staged),
         :ok <- text(head),
         :ok <- same(head, part.left),
         :ok <- same(staged, part.right) do
      case Partial.take(staged, head, part.hunks, :new) do
        :none ->
          refused("There is nothing to unstage here")

        :all ->
          unstage(repo, {:files, [change]})

        {:ok, wanted} ->
          state = %{staged: staged, entry: entry, cleaned: :not_looked_at}
          apply_to_index(repo, change, state, wanted, change.old_mode)
      end
    end
  end

  # Git tells nothing of an untracked file, and stores one bit of anybody's mode.
  defp mode(repo, %Change{status: :untracked, path: path}) do
    %{mode: mode} = File.stat!(on_disk(repo, path))
    if (mode &&& 0o100) == 0, do: 0o100644, else: 0o100755
  end

  defp mode(_repo, change), do: change.new_mode

  # A path that starts another repository is given with a slash at its end.
  defp stageable(repo, change) do
    cond do
      nested?(change) -> refused("#{shown(change)} is a repository of its own")
      change.status == :unmerged -> resolved(repo, change)
      true -> :ok
    end
  end

  defp resolved(repo, change) do
    case File.read(on_disk(repo, change.path)) do
      {:ok, content} ->
        if content =~ ~r/^(<{7}|>{7}) /m,
          do: refused("#{shown(change)} still has conflict markers in it"),
          else: :ok

      {:error, :enoent} ->
        :ok
    end
  end

  defp nested?(change), do: String.ends_with?(change.path, "/")

  # Both names of a rename, or half of it would be left behind.
  defp names(changes), do: Enum.flat_map(changes, &Enum.uniq([old_path(&1), &1.path]))

  defp old_path(%Change{old_path: nil, path: path}), do: path
  defp old_path(%Change{old_path: old_path}), do: old_path

  # In a file, because there can be more of them than a command line holds.
  defp on_paths(repo, command, paths) do
    args = command ++ ["--pathspec-file-nul", "--pathspec-from-file", {:input, "paths"}]
    inputs = %{"paths" => Enum.map(paths, &[&1, 0])}
    write(repo, args, inputs: inputs)
  end

  # ── Part of a file ──

  # Everything read here is looked at again just before anything is written.
  defp index_and_file(repo, path) do
    with {:ok, entry} <- entry(repo, path),
         {:ok, staged} <- side(repo, :index, path),
         {:ok, cleaned} <- cleaned_id(repo, path),
         do: {:ok, %{entry: entry, staged: staged, disk: disk(repo, path), cleaned: cleaned}}
  end

  # The mode and id the index has for a file, or nil.
  defp entry(repo, path) do
    with {:ok, output} <- Exec.run(repo.root, ["ls-files", "--stage", "-z", "--", path]) do
      case :binary.split(output, <<0>>, [:global, :trim_all]) do
        [] ->
          {:ok, nil}

        [one] ->
          [described, _path] = :binary.split(one, "\t")
          [mode, id, "0"] = String.split(described, " ")
          {:ok, {String.to_integer(mode, 8), id}}

        [_base, _ours | _theirs] ->
          refused(
            "#{String.replace_invalid(path)} is in conflict: resolve it, then stage it whole"
          )
      end
    end
  end

  defp side(repo, side, path) do
    case Git.read_file(repo, side, path) do
      {:ok, content} -> {:ok, content}
      {:error, :absent} -> {:ok, nil}
      {:error, %Error{}} = error -> error
    end
  end

  defp disk(repo, path) do
    case File.read(on_disk(repo, path)) do
      {:ok, content} -> content
      {:error, :enoent} -> nil
    end
  end

  # What git would store for the file: its line endings converted, and any
  # filter the repository names for it run.
  defp cleaned_id(repo, path) do
    if File.exists?(on_disk(repo, path)) do
      with {:ok, id} <- git(repo, ["hash-object", "-w", "--", path]), do: {:ok, chomp(id)}
    else
      {:ok, nil}
    end
  end

  defp cleaned(_repo, nil), do: {:ok, nil}
  defp cleaned(repo, id), do: Exec.run(repo.root, ["cat-file", "blob", id])

  defp text(content) when is_binary(content) do
    if :binary.match(content, <<0>>) == :nomatch,
      do: :ok,
      else: refused("A binary file can only be taken whole")
  end

  defp text(nil), do: :ok

  defp same(content, shown), do: if(lines(content) == shown, do: :ok, else: stale())

  defp unfiltered(content, shown) do
    if lines(content) == shown,
      do: :ok,
      else: refused("A filter of this repository rewrites this file: it can only be taken whole")
  end

  defp lines(nil), do: nil
  defp lines(content), do: content |> TextFile.split() |> elem(0)

  defp stale do
    message = "This change is out of date: the file has changed"
    {:error, %Error{kind: :stale_patch, message: message, detail: message}}
  end

  defp apply_to_index(repo, change, state, wanted, mode) do
    with {:ok, patch} <- Patch.build(change.path, state.staged, wanted, mode),
         :ok <- unmoved(repo, change.path, state) do
      args = ["apply", "--cached", "--whitespace=nowarn", "--no-ignore-whitespace"]
      write(repo, args ++ ["--", {:input, "patch"}], inputs: %{"patch" => patch})
    end
  end

  defp unmoved(repo, path, state) do
    with {:ok, entry} <- entry(repo, path),
         {:ok, cleaned} <- cleaned_again(repo, path, state.cleaned) do
      if {entry, cleaned} == {state.entry, state.cleaned}, do: :ok, else: stale()
    end
  end

  defp cleaned_again(_repo, _path, :not_looked_at), do: {:ok, :not_looked_at}
  defp cleaned_again(repo, path, _id), do: cleaned_id(repo, path)

  # ── Discarding ──

  @spec discard(Repo.t(), Quillex.VCS.what()) :: {:ok, [Discard.t()]} | {:error, Error.t()}
  def discard(repo, {:files, changes}) do
    {untracked, tracked} = Enum.split_with(changes, &(&1.status == :untracked))

    with :ok <- each(changes, &discardable(repo, &1)),
         {:ok, saved} <- map(changes, &save(repo, &1.path)),
         :ok <- restore(repo, tracked) do
      Enum.each(untracked, &File.rm!(on_disk(repo, &1.path)))
      {:ok, Enum.map(saved, &%{&1 | left: left(repo, &1.path)})}
    end
  end

  def discard(repo, {:part, %Part{change: change} = part}) do
    with :ok <- discardable(repo, change),
         {:ok, state} <- index_and_file(repo, change.path),
         {:ok, restored} <- restored(repo, change.path, state.entry),
         :ok <- text(state.disk),
         :ok <- text(restored),
         :ok <- same(state.staged, part.left),
         :ok <- same(state.disk, part.right),
         :ok <- unfiltered(restored, part.left) do
      case Partial.take(state.disk, restored, part.hunks, :new) do
        :none -> refused("There is nothing to discard here")
        :all -> discard(repo, {:files, [change]})
        {:ok, wanted} -> discard_to(repo, change, state, wanted)
      end
    end
  end

  defp discard_to(repo, change, state, wanted) do
    with {:ok, saved} <- save(repo, change.path),
         :ok <- unmoved(repo, change.path, state) do
      File.write!(on_disk(repo, change.path), wanted)
      {:ok, [%{saved | left: wanted}]}
    end
  end

  defp discardable(repo, change) do
    cond do
      nested?(change) or Change.submodule?(change) ->
        refused("#{shown(change)} is a repository of its own")

      change.status == :unmerged ->
        refused("#{shown(change)} is in conflict: resolve it first")

      Change.symlink?(change) or symlink?(repo, change) ->
        refused("#{shown(change)} is a symbolic link, which cannot be saved first")

      true ->
        :ok
    end
  end

  defp regular(repo, change) do
    if Change.submodule?(change) or Change.symlink?(change) or nested?(change) or
         symlink?(repo, change),
       do: refused("#{shown(change)} can only be taken whole"),
       else: :ok
  end

  defp symlink?(repo, change),
    do: match?({:ok, %{type: :symlink}}, File.lstat(on_disk(repo, change.path)))

  defp restore(_repo, []), do: :ok
  defp restore(repo, changes), do: on_paths(repo, ["restore", "--worktree"], names(changes))

  # What a checkout would write for the file.
  defp restored(_repo, _path, nil), do: {:ok, nil}

  defp restored(repo, path, {_mode, id}),
    do: Exec.run(repo.root, ["cat-file", "--filters", "--path=" <> path, id])

  defp save(repo, path) do
    case File.stat(on_disk(repo, path)) do
      {:ok, %{type: :regular, mode: mode}} ->
        with {:ok, id} <- git(repo, ["hash-object", "-w", "--no-filters", "--", path]),
             blob = chomp(id),
             ref = "refs/quillex/discards/" <> stamp(),
             {:ok, ""} <- git(repo, ["update-ref", ref, blob, ""]) do
          discard = %Discard{
            path: path,
            blob: blob,
            ref: ref,
            mode: mode &&& 0o777,
            left: :absent
          }

          note(repo, discard)
          {:ok, discard}
        end

      {:error, :enoent} ->
        {:ok, %Discard{path: path, blob: nil, ref: nil, mode: nil, left: :absent}}
    end
  end

  defp stamp do
    now = DateTime.utc_now()
    count = System.unique_integer([:positive, :monotonic])
    Calendar.strftime(now, "%Y%m%dT%H%M%S%f") <> "-#{count}"
  end

  # For whoever goes looking for the file by hand.
  defp note(repo, discard) do
    path = Path.join(repo.meta.git_dir, "quillex/discards.log")
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, [discard.ref, ?\t, ?", Patch.escape(discard.path), ?", ?\n], [:append])
  end

  defp left(repo, path) do
    case disk(repo, path) do
      nil -> :absent
      content -> content
    end
  end

  @spec undo_discard(Repo.t(), [Discard.t()]) :: :ok | {:error, Error.t()}
  def undo_discard(repo, discards) do
    with :ok <- each(discards, &untouched(repo, &1)),
         {:ok, contents} <- map(discards, &saved(repo, &1)) do
      Exec.assert_writable!(repo.root)
      discards |> Enum.zip(contents) |> Enum.each(&put_back(repo, &1))
    end
  end

  defp untouched(repo, discard) do
    if left(repo, discard.path) == discard.left,
      do: :ok,
      else:
        refused("#{String.replace_invalid(discard.path)} has changed since: nothing was put back")
  end

  defp put_back(repo, {%Discard{blob: nil} = discard, _none}),
    do: File.rm!(on_disk(repo, discard.path))

  defp put_back(repo, {discard, content}) do
    path = on_disk(repo, discard.path)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
    File.chmod!(path, discard.mode)
  end

  @spec saved(Repo.t(), Discard.t()) :: {:ok, binary()} | {:error, Error.t()}
  def saved(_repo, %Discard{blob: nil}), do: {:ok, ""}
  def saved(repo, %Discard{blob: blob}), do: Exec.run(repo.root, ["cat-file", "blob", blob])

  # ── Committing ──

  @spec commit(Repo.t(), String.t(), amend: boolean()) ::
          {:ok, Quillex.VCS.Revision.t()} | {:error, Error.t()}
  def commit(repo, message, opts) do
    amend? = Keyword.get(opts, :amend, false)

    with :ok <- worded(message),
         :ok <- something_staged(repo, amend?),
         :ok <- identity(repo),
         :ok <- run_commit(repo, message, if(amend?, do: ["--amend"], else: [])),
         do: Git.resolve(repo, "HEAD")
  end

  defp worded(message),
    do: if(String.trim(message) == "", do: refused("Write a commit message first"), else: :ok)

  # A merge whose outcome is no change is still to be committed.
  defp something_staged(_repo, true), do: :ok

  defp something_staged(repo, false) do
    merging? = File.exists?(Path.join(repo.meta.git_dir, "MERGE_HEAD"))

    case Exec.run_status(repo.root, ["diff", "--cached", "--quiet"], timeout: @timeout_ms) do
      {:ok, %{status: 0}} when not merging? -> refused("Nothing is staged")
      {:ok, %{status: status}} when status in [0, 1] -> :ok
      {:ok, result} -> {:error, Exec.failure(result)}
      {:error, %Error{}} = error -> error
    end
  end

  defp identity(repo) do
    case Exec.run(repo.root, ["var", "GIT_AUTHOR_IDENT"]) do
      {:ok, _identity} ->
        :ok

      {:error, %Error{kind: :failed} = error} ->
        message = "git does not know your name and email"

        how =
          "#{message}. Tell it, in a terminal:\n\n" <>
            "  git config --global user.name \"Your Name\"\n" <>
            "  git config --global user.email you@example.com\n\n#{error.detail}"

        {:error, %Error{kind: :no_identity, message: message, detail: how}}

      {:error, %Error{}} = error ->
        error
    end
  end

  defp run_commit(repo, message, extra) do
    args = ["commit", "--cleanup=whitespace", "-F", {:input, "message"}] ++ extra
    opts = [hooks: :user, timeout: @commit_timeout_ms, inputs: %{"message" => message}]

    case patiently(fn -> outcome(repo, args, opts) end) do
      {:ok, _stdout} -> :ok
      {:error, %Error{kind: :failed} = error} -> {:error, %{error | kind: :commit_failed}}
      {:error, %Error{}} = error -> error
    end
  end

  # Some of what git and the hooks have to say about a commit is on stdout.
  defp outcome(repo, args, opts) do
    case Exec.run_status(repo.root, args, [kind: :write] ++ opts) do
      {:ok, %{status: 0, stdout: stdout}} -> {:ok, stdout}
      {:ok, result} -> {:error, Exec.failure(%{result | stderr: result.stderr <> result.stdout})}
      {:error, %Error{}} = error -> error
    end
  end

  # ── Running git ──

  defp write(repo, args, opts) do
    with {:ok, _output} <- patiently(fn -> git(repo, args, opts) end), do: :ok
  end

  defp git(repo, args, opts \\ []),
    do: Exec.run(repo.root, args, [kind: :write, timeout: @timeout_ms] ++ opts)

  # The lock is somebody else's, so it is waited for and never removed.
  defp patiently(run, waits \\ @lock_waits_ms) do
    case {run.(), waits} do
      {{:error, %Error{kind: :locked}}, [wait | waits]} ->
        Process.sleep(wait)
        patiently(run, waits)

      {result, _waits} ->
        result
    end
  end

  defp refused(message),
    do: {:error, %Error{kind: :refused, message: message, detail: message}}

  defp on_disk(repo, path), do: Path.join(repo.root, path)
  defp shown(change), do: String.replace_invalid(change.path)
  defp chomp(output), do: binary_part(output, 0, byte_size(output) - 1)

  defp each(items, check) do
    Enum.reduce_while(items, :ok, fn item, :ok ->
      case check.(item) do
        :ok -> {:cont, :ok}
        {:error, %Error{}} = error -> {:halt, error}
      end
    end)
  end

  defp map(items, fun) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, done} ->
      case fun.(item) do
        {:ok, result} -> {:cont, {:ok, [result | done]}}
        {:error, %Error{}} = error -> {:halt, error}
      end
    end)
    |> then(&with {:ok, done} <- &1, do: {:ok, Enum.reverse(done)})
  end
end
