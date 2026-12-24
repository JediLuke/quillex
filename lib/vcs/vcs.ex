defmodule Quillex.VCS do
  @moduledoc """
  What Quillex asks of a version control system, and the dispatcher that finds
  the one a folder uses.

  Above this module nothing knows which system it is talking to. A *revision*
  is an immutable snapshot with an id; a *revspec* is a string the system
  resolves to one (a branch, a tag, an id, something the user typed); a *ref*
  is a named pointer. `:working_copy` is a distinguished side, not a revision,
  and its content is never read through here: Quillex has it already, in the
  buffer or on disk. `:index` is what the next commit will hold, in a system
  that has such a thing (the `:staging` capability).

  What writes to the repository is called from one place, `Quillex.RadixCache.VcsStore`,
  which lets one write finish before the next begins. A bisect writes to a copy of
  its own, and is called from `Quillex.RadixCache.BisectStore`, which does the same.

  See `docs/version-control/ARCHITECTURE.md`, section 3.
  """

  alias Quillex.VCS.{Bisect, Blame, Change, Discard, Error, Part, Ref, Repo, Revision, Status}

  @type repo :: Repo.t()
  @type revspec :: String.t()
  @type side :: {:rev, revspec()} | :index | :working_copy

  @typedoc "Whole files, as `c:changes/4` lists them, or part of one."
  @type what :: {:files, [Change.t()]} | {:part, Part.t()}
  @type error :: {:error, Error.t()}

  @typedoc """
  Options of `c:changes/4`, all with stated defaults:

    * `:diff` - a `Quillex.Diff.Options`, which decides the line counts
    * `:renames` - pair a deleted file with the added one it became (true)
    * `:copies` - also find where an added file was copied from (false)
    * `:include_untracked` - list files the system does not track (false);
      only means anything against the working copy
  """
  @type changes_opts :: [
          diff: Quillex.Diff.Options.t(),
          renames: boolean(),
          copies: boolean(),
          include_untracked: boolean()
        ]

  @callback detect(Path.t()) :: {:ok, repo()} | :none | error()

  @doc "What this repository can do beyond the callbacks here."
  @callback capabilities(repo()) :: MapSet.t(atom())

  @callback status(repo()) :: {:ok, Status.t()} | error()

  @doc "Every ref, newest commit first."
  @callback refs(repo()) :: {:ok, [Ref.t()]} | error()

  @doc """
  The branches the current revision contains, itself aside, and how many
  commits behind it each is: the branches below this one in a stack.
  Only the most recent few.
  """
  @callback ancestors(repo()) :: {:ok, %{String.t() => non_neg_integer()}} | error()

  @doc "What to compare against when nobody has said. Never guesses the current revision."
  @callback default_base(repo()) :: {:ok, revspec()} | :none | error()

  @callback resolve(repo(), revspec()) :: {:ok, Revision.t()} | error()

  @doc "Where two lines of history parted; `:none` when they share nothing."
  @callback fork_point(repo(), revspec(), revspec()) :: {:ok, Revision.t()} | :none | error()

  @doc "How many commits `tip` has that `from` has not."
  @callback commits_since(repo(), from :: revspec(), tip :: revspec()) ::
              {:ok, non_neg_integer()} | error()

  @doc "How many files differ. Untracked ones are not counted, nor renames told."
  @callback count_files(repo(), from :: {:rev, revspec()}, to :: side()) ::
              {:ok, non_neg_integer()} | error()

  @callback changes(repo(), from :: {:rev, revspec()} | :index, to :: side(), changes_opts()) ::
              {:ok, [Change.t()]} | error()

  @doc "The committed or staged bytes of a file, with no conversion applied."
  @callback read_file(repo(), {:rev, revspec()} | :index, path :: binary()) ::
              {:ok, binary()} | {:error, :absent} | error()

  @doc "The size in bytes of such a file, without reading it."
  @callback file_size(repo(), {:rev, revspec()} | :index, path :: binary()) ::
              {:ok, non_neg_integer()} | {:error, :absent} | error()

  @doc """
  What is directly in each of these folders in a revision, by name and in no
  order. A folder's path ends in `/`, and the root's is empty. One that is not
  there has nothing in it.
  """
  @callback folders(repo(), revspec(), folders :: [binary()]) ::
              {:ok, %{binary() => [{name :: binary(), :folder | :file}]}} | error()

  @doc "The path of every file in a revision."
  @callback files(repo(), revspec()) :: {:ok, [binary()]} | error()

  @doc """
  Who last changed each line of a file as it is in a revision, for a repository
  with the `:blame` capability. `ignore_whitespace: true` looks past changes of
  spaces, `follow_moves: true` past lines that were moved or copied.
  """
  @callback blame(repo(), revspec(), path :: binary(),
              ignore_whitespace: boolean(),
              follow_moves: boolean()
            ) :: {:ok, Blame.t()} | {:error, :absent} | error()

  @doc "A cheap term that differs when `c:blame/4` may answer otherwise than it did."
  @callback blame_fingerprint(repo()) :: term()

  @doc "A cheap term that differs once the repository has moved. Starts no process."
  @callback fingerprint(repo()) :: term()

  # ── Writing, for a repository with the `:staging` capability ──

  @doc "Put changes of the working copy into the index."
  @callback stage(repo(), what()) :: :ok | error()

  @doc "Take changes out of the index. The working copy is not touched."
  @callback unstage(repo(), what()) :: :ok | error()

  @doc """
  Put the index's text back in the working copy. What is lost is saved first,
  and the answer names where. An untracked file is deleted.
  """
  @callback discard(repo(), what()) :: {:ok, [Discard.t()]} | error()

  @doc "Put back all that was lost, or nothing if any of the files moved on."
  @callback undo_discard(repo(), [Discard.t()]) :: :ok | error()

  @doc "The file as it was before a discard."
  @callback saved(repo(), Discard.t()) :: {:ok, binary()} | error()

  @doc "Commit what is staged. The repository's hooks run. `amend: true` replaces the last one."
  @callback commit(repo(), message :: String.t(), amend: boolean()) ::
              {:ok, Revision.t()} | error()

  @doc "The message of the last commit."
  @callback last_message(repo()) :: {:ok, String.t()} | error()

  # ── Finding the commit that broke something, with the `:bisect` capability ──

  @doc "The search that is going on in this repository, if there is one."
  @callback bisect(repo()) :: {:ok, Bisect.t() | nil} | error()

  @doc "Can it be searched between these two? The reason why not is a sentence."
  @callback bisect_range(repo(), bad :: revspec(), good :: revspec()) ::
              {:ok, Bisect.range()} | error()

  @doc "Begin, in a copy of the repository: the user's files stay as they are."
  @callback bisect_start(repo(), Bisect.range()) :: {:ok, Bisect.t()} | error()

  @doc "Go on with one that was interrupted, whatever it was in the middle of."
  @callback bisect_resume(repo()) :: {:ok, Bisect.t()} | error()

  @doc "Answer for the commit in question, which is named: an answer meant for another is refused."
  @callback bisect_mark(repo(), id :: String.t(), Bisect.answer()) :: {:ok, Bisect.t()} | error()

  @doc "Take back the last answer."
  @callback bisect_undo(repo()) :: {:ok, Bisect.t()} | error()

  @doc "End it, and delete the copy. Returns the file its answers are kept in."
  @callback bisect_stop(repo()) :: {:ok, Path.t()} | error()

  @doc "Its answers, as the system itself can play them again."
  @callback bisect_log(Bisect.t()) :: String.t()

  @optional_callbacks bisect: 1,
                      bisect_range: 3,
                      bisect_start: 2,
                      bisect_resume: 1,
                      bisect_mark: 3,
                      bisect_undo: 1,
                      bisect_stop: 1,
                      bisect_log: 1,
                      blame: 4,
                      blame_fingerprint: 1,
                      stage: 2,
                      unstage: 2,
                      discard: 2,
                      undo_discard: 2,
                      saved: 2,
                      commit: 3,
                      last_message: 1

  @implementations [Quillex.VCS.Git]

  @doc "The repository `path` (a folder) belongs to. The first system to claim it wins."
  @spec detect(Path.t()) :: {:ok, repo()} | :none | error()
  def detect(path) when is_binary(path) do
    Enum.reduce_while(@implementations, :none, fn impl, :none ->
      case impl.detect(path) do
        :none -> {:cont, :none}
        found_or_failed -> {:halt, found_or_failed}
      end
    end)
  end
end
