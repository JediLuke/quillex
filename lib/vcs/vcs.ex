defmodule Quillex.VCS do
  @moduledoc """
  What Quillex asks of a version control system, and the dispatcher that finds
  the one a folder uses.

  Above this module nothing knows which system it is talking to. A *revision*
  is an immutable snapshot with an id; a *revspec* is a string the system
  resolves to one (a branch, a tag, an id, something the user typed); a *ref*
  is a named pointer. `:working_copy` is a distinguished side, not a revision,
  and its content is never read through here: Quillex has it already, in the
  buffer or on disk.

  See `docs/version-control/ARCHITECTURE.md`, section 3.
  """

  alias Quillex.VCS.{Change, Error, Ref, Repo, Revision, Status}

  @type repo :: Repo.t()
  @type revspec :: String.t()
  @type side :: {:rev, revspec()} | :working_copy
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

  @callback changes(repo(), from :: {:rev, revspec()}, to :: side(), changes_opts()) ::
              {:ok, [Change.t()]} | error()

  @doc "The committed bytes of a file, with no conversion applied."
  @callback read_file(repo(), {:rev, revspec()}, path :: binary()) ::
              {:ok, binary()} | {:error, :absent} | error()

  @doc "The size in bytes of a committed file, without reading it."
  @callback file_size(repo(), {:rev, revspec()}, path :: binary()) ::
              {:ok, non_neg_integer()} | {:error, :absent} | error()

  @doc "A cheap term that differs once the repository has moved. Starts no process."
  @callback fingerprint(repo()) :: term()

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
