defmodule Quillex.VCS.Git.Bisect do
  @moduledoc """
  `git bisect`, in a worktree of its own under `Quillex.CacheDir`, so that the
  user's files never move. There is one for each repository, whichever of its
  worktrees is open, and it is there for as long as the search is.

  Git keeps the state: what has been answered is in the worktree's own
  `BISECT_LOG`, and everything here is read from that. The log's comments name
  each commit with what was said of it, whoever wrote it.

  The search is begun with `--no-checkout`. An answer then moves no file, so what a
  test left behind in the copy cannot make it fail half way, with the answer
  written down and the next commit not there. The files are put there by a
  checkout after it, which throws away changes to tracked files; stopped before
  that, `resume/1` does it.

  See `docs/version-control/prototypes/GIT_MECHANICS.md`, part C.
  """

  alias Quillex.VCS.{Bisect, Error, Repo, Revision}
  alias Quillex.VCS.Git.Exec

  # A checkout can be of a whole large repository, and run its filters.
  @timeout_ms 10 * 60_000
  @list_timeout_ms 30_000

  # ── What there is ──

  @doc "The search that is going on, in the copy or else in the user's own folder."
  @spec read(Repo.t()) :: {:ok, Bisect.t() | nil} | {:error, Error.t()}
  def read(repo) do
    copy = copy(repo)

    with {:ok, nil} <- if(File.dir?(copy), do: read(repo, :copy, copy), else: {:ok, nil}) do
      if File.exists?(Path.join(repo.meta.git_dir, "BISECT_LOG")),
        do: read(repo, :checkout, repo.root),
        else: {:ok, nil}
    end
  end

  defp read(repo, where, folder) do
    case Exec.run_status(folder, ["bisect", "log"]) do
      {:ok, %{status: 0, stdout: log}} ->
        describe(repo, where, folder, parse(log, terms(repo, where)))

      # There is no search there.
      {:ok, %{status: _}} ->
        {:ok, nil}

      {:error, %Error{}} = error ->
        error
    end
  end

  # Somebody at a terminal can have had other words for good and bad.
  defp terms(_repo, :copy), do: {"bad", "good"}

  defp terms(repo, :checkout) do
    case File.read(Path.join(repo.meta.git_dir, "BISECT_TERMS")) do
      {:ok, content} ->
        [bad, good | _] = String.split(content, "\n")
        {bad, good}

      # Not written down until one of them is used.
      {:error, :enoent} ->
        {"bad", "good"}
    end
  end

  defp parse(log, {bad, good}) do
    said =
      for [_, term, id] <- Regex.scan(~r/^# (\S+): \[([0-9a-f]+)\]/m, log),
          answer = %{bad => :bad, good => :good, "skip" => :skip}[term],
          do: {answer, id}

    found = Regex.run(~r/^# first \S+ commit: \[([0-9a-f]+)\]/m, log, capture: :all_but_first)
    possible = Regex.scan(~r/^# possible first \S+ commit: \[([0-9a-f]+)\]/m, log)

    result =
      case {found, possible} do
        {[id], _} -> {:found, id}
        {nil, []} -> nil
        {nil, ids} -> {:one_of, for([_, id] <- ids, do: id)}
      end

    # The first of each is what it began with. All others are answers.
    {_, first_bad} = List.keyfind(said, :bad, 0, {:bad, nil})
    {_, first_good} = List.keyfind(said, :good, 0, {:good, nil})
    answers = said |> List.delete({:bad, first_bad}) |> List.delete({:good, first_good})

    %{bad: first_bad, good: first_good, answers: answers, result: result}
  end

  defp describe(repo, where, folder, %{bad: nil} = said), do: waiting(repo, where, folder, said)
  defp describe(repo, where, folder, %{good: nil} = said), do: waiting(repo, where, folder, said)

  defp describe(repo, where, folder, said) do
    bads = [said.bad | for({:bad, id} <- said.answers, do: id)]
    goods = [said.good | for({:good, id} <- said.answers, do: id)]

    with {:ok, current} <- if(said.result, do: {:ok, nil}, else: current(where, folder)),
         {:ok, [good]} <- commits(repo, ["--no-walk", said.good]),
         {:ok, commits} <- commits(repo, ["--topo-order", said.bad, "^" <> said.good]),
         {:ok, before} <- ids(repo, goods ++ ["^" <> said.good]),
         {:ok, left} <- ids(repo, [List.last(bads) | Enum.map(goods, &("^" <> &1))]) do
      state = fn id ->
        cond do
          said.result == {:found, id} -> :culprit
          id == current -> :current
          {:skip, id} in said.answers -> :skipped
          id in bads -> :bad
          id in goods -> :good
          MapSet.member?(before, id) -> :before
          MapSet.member?(left, id) -> :untested
          true -> :after
        end
      end

      commits = Enum.map(commits, &Map.put(&1, :state, state.(&1.revision.id)))

      bisect = %Bisect{
        where: where,
        folder: folder,
        good: good.revision,
        commits: commits,
        current: current,
        answers: said.answers,
        result: said.result
      }

      {:ok, %{bisect | bad: Bisect.commit(bisect, said.bad).revision}}
    end
  end

  # In a terminal one end can be given before the other.
  defp waiting(_repo, where, folder, _said), do: {:ok, %Bisect{where: where, folder: folder}}

  defp current(where, folder) do
    # In the user's folder it is what is checked out, unless that is left alone.
    case {Exec.run_status(folder, verify("BISECT_HEAD")), where} do
      {{:ok, %{status: 0, stdout: id}}, _} -> {:ok, String.trim(id)}
      {{:ok, %{status: 1}}, :checkout} -> head(folder)
      {{:ok, result}, :copy} -> {:error, Exec.failure(result)}
      {{:error, %Error{}} = error, _} -> error
    end
  end

  defp head(folder) do
    with {:ok, id} <- Exec.run(folder, verify("HEAD")), do: {:ok, String.trim(id)}
  end

  defp verify(name), do: ["rev-parse", "--verify", "--quiet", "--end-of-options", name]

  # Newest first. Subjects and authors hold no newline.
  defp commits(repo, revisions) do
    args = [
      "log",
      "--no-show-signature",
      "--no-color",
      "--format=%H%x00%h%x00%an%x00%ct%x00%P%x00%s"
    ]

    with {:ok, output} <-
           Exec.run(repo.root, args ++ revisions ++ ["--"], timeout: @list_timeout_ms) do
      {:ok,
       for line <- :binary.split(output, "\n", [:global, :trim_all]) do
         [id, short, author, time, parents, subject] = :binary.split(line, <<0>>, [:global])

         %{
           parents: String.split(parents, " ", trim: true),
           revision: %Revision{
             id: id,
             short: short,
             author: String.replace_invalid(author),
             committed_at: time |> String.to_integer() |> DateTime.from_unix!(),
             subject: String.replace_invalid(subject)
           }
         }
       end}
    end
  end

  defp ids(repo, revisions) do
    with {:ok, output} <-
           Exec.run(repo.root, ["rev-list" | revisions] ++ ["--"], timeout: @list_timeout_ms),
         do: {:ok, output |> String.split("\n", trim: true) |> MapSet.new()}
  end

  # ── Beginning ──

  @doc "Can it be searched between these two? Nothing is written."
  @spec range(Repo.t(), String.t(), String.t()) :: {:ok, Bisect.range()} | {:error, Error.t()}
  def range(repo, bad, good) do
    with :ok <- none(repo),
         {:ok, bad_revision} <- repo.impl.resolve(repo, bad),
         {:ok, good_revision} <- repo.impl.resolve(repo, good),
         {bad_id, good_id} = {bad_revision.id, good_revision.id},
         :ok <- different(bad_id, good_id, bad, good),
         :ok <- made_from(repo, {bad, bad_id}, {good, good_id}),
         {:ok, count} <- repo.impl.commits_since(repo, good_id, bad_id),
         do: {:ok, %{bad: bad_revision, good: good_revision, count: count}}
  end

  defp none(repo) do
    case read(repo) do
      {:ok, nil} -> :ok
      {:ok, %Bisect{where: :checkout}} -> refused(in_a_terminal())
      {:ok, %Bisect{}} -> refused("A bisect is already going on in this repository")
      {:error, %Error{}} = error -> error
    end
  end

  defp different(id, id, bad, good),
    do: refused("#{shown(good)} and #{shown(bad)} are the same commit")

  defp different(_bad_id, _good_id, _bad, _good), do: :ok

  defp made_from(repo, {bad, bad_id}, {good, good_id}) do
    with {:ok, false} <- ancestor?(repo, good_id, bad_id),
         {:ok, wrong_way?} <- ancestor?(repo, bad_id, good_id) do
      if wrong_way?,
        do:
          refused(
            "#{shown(good)} was made after #{shown(bad)}: the good one has to be the older. " <>
              "Is it the other way round?"
          ),
        else:
          refused(
            "#{shown(good)} is not one that #{shown(bad)} was made from, so there is no " <>
              "line of commits between them to search"
          )
    else
      {:ok, true} -> :ok
      {:error, %Error{}} = error -> error
    end
  end

  defp ancestor?(repo, one, other) do
    case Exec.run_status(repo.root, ["merge-base", "--is-ancestor", one, other]) do
      {:ok, %{status: status}} when status in [0, 1] -> {:ok, status == 0}
      {:ok, result} -> {:error, Exec.failure(result)}
      {:error, %Error{}} = error -> error
    end
  end

  @spec start(Repo.t(), Bisect.range()) :: {:ok, Bisect.t()} | {:error, Error.t()}
  def start(repo, %{bad: bad, good: good}) do
    copy = copy(repo)

    with :ok <- none(repo),
         # What a crash left of a copy that had not begun yet.
         :ok <- remove(repo, copy) do
      File.mkdir_p!(Path.dirname(copy))
      # Forced, for one that was deleted by hand and is still in git's books.
      add = ["worktree", "add", "--force", "--detach", "--no-checkout", copy, bad.id]

      with {:ok, _} <- write(repo.root, add),
           {:ok, _} <- write(copy, ["bisect", "start", "--no-checkout", bad.id, good.id]),
           {:ok, bisect} <- resume(repo) do
        {:ok, bisect}
      else
        {:error, %Error{}} = error ->
          remove(repo, copy)
          error
      end
    end
  end

  @doc "The same search, with the files in the copy those of the commit in question."
  @spec resume(Repo.t()) :: {:ok, Bisect.t()} | {:error, Error.t()}
  def resume(repo) do
    with {:ok, bisect} <- own(repo),
         {:ok, head} <- head(bisect.folder),
         wanted = wanted(bisect, head),
         {:ok, _} <-
           if(there?(bisect, head, wanted), do: {:ok, ""}, else: check_out(bisect, wanted)),
         do: {:ok, bisect}
  end

  # Until its first checkout a copy has no index.
  defp there?(bisect, head, wanted) do
    {:ok, index} = Exec.run(bisect.folder, ["rev-parse", "--git-path", "index"])
    head == wanted and File.exists?(Path.expand(String.trim(index), bisect.folder))
  end

  # With no single answer there is nothing better to have there than what is.
  defp wanted(%{result: {:found, id}}, _head), do: id
  defp wanted(%{result: {:one_of, _}}, head), do: head
  defp wanted(%{current: id}, _head), do: id

  defp check_out(bisect, id),
    do: write(bisect.folder, ["checkout", "--quiet", "--force", "--detach", id, "--"])

  # ── Going on ──

  @spec mark(Repo.t(), String.t(), Bisect.answer()) :: {:ok, Bisect.t()} | {:error, Error.t()}
  def mark(repo, id, answer) when answer in [:good, :bad, :skip] do
    with {:ok, %{current: current, folder: folder}} <- own(repo),
         :ok <- in_question(id, current),
         {:ok, _} <- write(folder, ["bisect", Atom.to_string(answer), id], [0, 2]),
         do: resume(repo)
  end

  defp in_question(id, id), do: :ok
  defp in_question(_id, _current), do: refused("The bisect is at another commit by now")

  @doc "The last answer is taken back: git has no such command, but plays a log again."
  @spec undo(Repo.t()) :: {:ok, Bisect.t()} | {:error, Error.t()}
  def undo(repo) do
    with {:ok, bisect} <- own(repo),
         [_ | _] = answers <- bisect.answers,
         # With the two ends in the one line, as git writes it: played again without
         # them, `--no-checkout` is forgotten.
         start = "git bisect start '--no-checkout' '#{bisect.bad.id}' '#{bisect.good.id}'\n",
         log = [start, commands(bisect, Enum.drop(answers, -1))],
         replay = ["bisect", "replay", {:input, "log"}],
         {:ok, _} <- write(bisect.folder, replay, [0, 2], %{"log" => log}) do
      resume(repo)
    else
      [] -> refused("There is no answer to take back")
      {:error, %Error{}} = error -> error
    end
  end

  # ── The end ──

  @doc "Ends it and deletes the copy. What was answered is kept: the file is returned."
  @spec stop(Repo.t()) :: {:ok, Path.t()} | {:error, Error.t()}
  def stop(repo) do
    with {:ok, bisect} <- own(repo) do
      file = keep(repo, bisect)

      with {:ok, _} <- write(bisect.folder, ["bisect", "reset"]),
           :ok <- remove(repo, bisect.folder),
           do: {:ok, file}
    end
  end

  defp keep(repo, bisect) do
    now = DateTime.utc_now()
    name = "#{Path.basename(bisect.folder)}-#{Calendar.strftime(now, "%Y%m%d-%H%M%S-%f")}.log"
    file = Path.join([folder(), "logs", name])
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, ["# #{repo.root}\n", log(bisect)])
    file
  end

  @doc "As `git bisect log` prints it, for `git bisect replay` to do again anywhere."
  @spec log(Bisect.t()) :: String.t()
  def log(bisect) do
    result =
      case bisect.result do
        nil -> []
        {:found, id} -> ["# first bad commit: ", named(bisect, id)]
        {:one_of, ids} -> for id <- ids, do: ["# possible first bad commit: ", named(bisect, id)]
      end

    said = [{:bad, bisect.bad.id}, {:good, bisect.good.id} | bisect.answers]
    IO.iodata_to_binary(["git bisect start\n", commands(bisect, said), result])
  end

  defp commands(bisect, answers) do
    for {answer, id} <- answers,
        do: ["# #{answer}: ", named(bisect, id), "git bisect #{answer} #{id}\n"]
  end

  defp named(%{good: %{id: id, subject: subject}}, id), do: "[#{id}] #{subject}\n"
  defp named(bisect, id), do: "[#{id}] #{Bisect.commit(bisect, id).revision.subject}\n"

  # ── The copy ──

  @doc "Where the copies are, and what is kept of searches that are over."
  def folder,
    do:
      Application.get_env(:quillex, :bisect_folder, Path.join(Quillex.CacheDir.path(), "bisect"))

  defp copy(repo) do
    [_, project] = Regex.run(~r{([^/]+)(?:/\.git)?/*\z}, repo.meta.common_dir)
    name = String.replace(project, ~r/[^A-Za-z0-9._-]/, "_")
    hash = :sha256 |> :crypto.hash(repo.meta.common_dir) |> Base.encode16(case: :lower)
    Path.join(folder(), "#{name}-#{binary_part(hash, 0, 12)}")
  end

  # Git forgets it first. A folder that git does not know, though it is where the
  # copy goes, is one whose repository was deleted and made again.
  defp remove(repo, copy) do
    if File.exists?(copy) do
      with {:ok, known} <- Exec.run(repo.root, ["worktree", "list", "--porcelain", "-z"]) do
        if ("worktree " <> copy) in :binary.split(known, <<0>>, [:global]) do
          with {:ok, _} <- write(repo.root, ["worktree", "remove", "--force", copy]), do: :ok
        else
          Exec.assert_writable!(copy)
          File.rm_rf!(copy)
          :ok
        end
      end
    else
      :ok
    end
  end

  defp own(repo) do
    case read(repo) do
      {:ok, %Bisect{where: :copy} = bisect} -> {:ok, bisect}
      {:ok, %Bisect{where: :checkout}} -> refused(in_a_terminal())
      {:ok, nil} -> refused("There is no bisect going on any more")
      {:error, %Error{}} = error -> error
    end
  end

  # Exit status 2 is how git says that only skipped commits are left.
  defp write(folder, args, fine \\ [0], inputs \\ %{}) do
    case Exec.run_status(folder, args, kind: :write, timeout: @timeout_ms, inputs: inputs) do
      {:ok, %{status: status, stdout: stdout} = result} ->
        if status in fine, do: {:ok, stdout}, else: {:error, Exec.failure(result)}

      {:error, %Error{}} = error ->
        error
    end
  end

  defp in_a_terminal,
    do: "A bisect begun in a terminal is going on in this folder. Finish it there first"

  defp shown(name), do: if(String.valid?(name), do: name, else: inspect(name))

  defp refused(message),
    do: {:error, %Error{kind: :refused, message: message, detail: message}}
end
