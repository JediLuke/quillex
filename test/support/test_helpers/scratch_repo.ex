defmodule Quillex.TestHelpers.ScratchRepo do
  @moduledoc """
  Throwaway git repositories for tests, each in its own temporary directory.

  Every test that needs a repository builds it here, so no test can run a
  writing git command in a real one. Each command names its directory, refuses
  one that is not a scratch directory, and cannot walk up out of it
  (`GIT_CEILING_DIRECTORIES`).

  Identity and dates are fixed and passed by environment, and the machine's
  own git configuration is not read, so a repository is the same everywhere.
  The repository has the identity in its own configuration too, with hooks of its
  own and no signing, for the commits Quillex makes in it.
  Commits are one minute apart, in the order they are made.
  """

  @enforce_keys [:path, :clock]
  defstruct [:path, :clock]

  @type t :: %__MODULE__{path: Path.t(), clock: :counters.counters_ref()}

  @prefix "quillex-scratch-"
  @epoch 1_750_000_000

  @doc "An empty repository on branch `main`. The test calls `cleanup/1` in `on_exit`."
  @spec create!() :: t()
  def create! do
    repo = %__MODULE__{path: folder!(), clock: :counters.new(1, [])}
    git!(repo, ["init", "--quiet", "-b", "main"])

    # For the commands Quillex itself runs here, which do read the machine's
    # configuration: what the repository says goes before it.
    for {key, value} <- [
          {"user.name", "Scratch Author"},
          {"user.email", "author@example.invalid"},
          {"core.hooksPath", path(repo, ".git/hooks")},
          {"commit.gpgSign", "false"}
        ],
        do: git!(repo, ["config", "--local", key, value])

    repo
  end

  @doc "An empty scratch folder that is not a repository."
  @spec folder!() :: Path.t()
  def folder! do
    name = @prefix <> Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)
    path = Path.join(tmp_root(), name)
    File.mkdir!(path)
    path
  end

  @doc "Delete a scratch repository, or a folder from `folder!/0`."
  def cleanup(%__MODULE__{path: path}), do: cleanup(path)

  def cleanup(path) when is_binary(path) do
    assert_scratch!(path)
    File.rm_rf!(path)
    :ok
  end

  @doc "Delete the folder this run keeps its copies for bisecting in, and the logs."
  def cleanup_bisects, do: cleanup(Application.fetch_env!(:quillex, :bisect_folder))

  @doc "The absolute path of a file in the repository."
  def path(%__MODULE__{path: root}, relative), do: Path.join(root, relative)

  @doc "Write a file (raw bytes in both name and content), making its folders."
  def write(%__MODULE__{} = repo, relative, content) do
    full = path(repo, relative)
    File.mkdir_p!(Path.dirname(full))
    File.write!(full, content)
    repo
  end

  @doc "Delete a file from disk only."
  def delete(%__MODULE__{} = repo, relative) do
    File.rm!(path(repo, relative))
    repo
  end

  @doc "Rename a file, and record the rename in the index."
  def rename(%__MODULE__{} = repo, from, to) do
    File.mkdir_p!(Path.dirname(path(repo, to)))
    git!(repo, ["mv", "--", from, to])
    repo
  end

  @doc "Record everything on disk in the index."
  def add_all(%__MODULE__{} = repo) do
    git!(repo, ["add", "--all"])
    repo
  end

  @doc "Commit everything on disk. Returns the new commit's id."
  @spec commit(t(), String.t()) :: String.t()
  def commit(%__MODULE__{} = repo, message) do
    add_all(repo)
    :counters.add(repo.clock, 1, 1)
    git!(repo, ["commit", "--quiet", "--allow-empty", "-m", message])
    head(repo)
  end

  @doc "Write the files (`%{path => content}`), then commit."
  def commit_files(%__MODULE__{} = repo, files, message) do
    Enum.each(files, fn {relative, content} -> write(repo, relative, content) end)
    commit(repo, message)
  end

  @doc "As `commit_files/3`, by `author`, `days` ago by the clock on the wall."
  def commit_as(%__MODULE__{} = repo, files, message, author, days) do
    Enum.each(files, fn {relative, content} -> write(repo, relative, content) end)
    add_all(repo)
    date = DateTime.utc_now() |> DateTime.add(-days, :day) |> DateTime.to_iso8601()
    who = "#{author} <author@example.invalid>"
    git!(repo, ["commit", "--quiet", "-m", message, "--author", who, "--date", date])
    head(repo)
  end

  @doc "Give the repository a hook: the lines of a shell script."
  def hook(%__MODULE__{} = repo, name, script) do
    write(repo, ".git/hooks/#{name}", "#!/bin/sh\n" <> script)
    File.chmod!(path(repo, ".git/hooks/#{name}"), 0o755)
    repo
  end

  @doc "The bytes the index has for a file, or nil if it has none."
  def staged(%__MODULE__{} = repo, relative) do
    case git(repo, ["cat-file", "blob", ":0:" <> relative]) do
      {content, 0} -> content
      {_error, 128} -> nil
    end
  end

  @doc "The id HEAD names."
  def head(%__MODULE__{} = repo), do: repo |> git!(["rev-parse", "HEAD"]) |> String.trim()

  @doc "Make a branch at HEAD and switch to it."
  def branch(%__MODULE__{} = repo, name) do
    git!(repo, ["checkout", "--quiet", "-b", name])
    repo
  end

  @doc "Switch to a branch, or detach at a commit id."
  def checkout(%__MODULE__{} = repo, revision) do
    git!(repo, ["checkout", "--quiet", revision])
    repo
  end

  @doc "Run any git command in the scratch repository and return its output."
  @spec git!(t(), [String.t()]) :: binary()
  def git!(%__MODULE__{} = repo, args) do
    {output, status} = git(repo, args)

    if status != 0, do: raise("git #{inspect(args)} exited with #{status}: #{output}")
    output
  end

  @doc "As `git!/2`, but returns `{output, exit_status}`: a merge that conflicts exits 1."
  def git(%__MODULE__{path: path, clock: clock}, args) do
    assert_scratch!(path)

    System.cmd("git", args,
      cd: path,
      env: environment(path, :counters.get(clock, 1)),
      stderr_to_stdout: true
    )
  end

  defp environment(path, minutes) do
    date = "#{@epoch + minutes * 60} +0000"

    [
      {"GIT_AUTHOR_NAME", "Scratch Author"},
      {"GIT_AUTHOR_EMAIL", "author@example.invalid"},
      {"GIT_AUTHOR_DATE", date},
      {"GIT_COMMITTER_NAME", "Scratch Committer"},
      {"GIT_COMMITTER_EMAIL", "committer@example.invalid"},
      {"GIT_COMMITTER_DATE", date},
      {"GIT_CONFIG_GLOBAL", "/dev/null"},
      {"GIT_CONFIG_SYSTEM", "/dev/null"},
      {"GIT_CONFIG_NOSYSTEM", "1"},
      {"GIT_CEILING_DIRECTORIES", Path.dirname(path)},
      {"GIT_TERMINAL_PROMPT", "0"},
      {"GIT_EDITOR", "false"},
      {"GIT_DIR", nil},
      {"GIT_WORK_TREE", nil},
      {"GIT_INDEX_FILE", nil},
      {"LC_ALL", "C"}
    ]
  end

  # The guard that keeps every writing command out of a real repository.
  defp assert_scratch!(path) do
    if Path.dirname(path) != tmp_root() or not String.starts_with?(Path.basename(path), @prefix),
      do: raise(ArgumentError, "not a scratch repository: #{inspect(path)}")
  end

  # Resolved, because git reports a repository's root with symlinks followed.
  defp tmp_root do
    tmp = System.tmp_dir!() |> Path.expand()

    case :file.read_link_all(tmp) do
      {:ok, target} -> Path.expand(List.to_string(target), Path.dirname(tmp))
      {:error, _not_a_link} -> tmp
    end
  end
end
