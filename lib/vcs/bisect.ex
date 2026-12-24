defmodule Quillex.VCS.Bisect do
  @moduledoc """
  A search for the commit that broke something, as it stands: read from the
  repository every time, never remembered, so that it outlives the editor.

    * `:where` - `:copy`, in a copy of the repository beside it that is Quillex's
      own, or `:checkout`, in the user's own folder, where a terminal began it.
      Quillex only looks at the second kind
    * `:folder` - that folder: where to run things
    * `:bad`, `:good` - the two it began with, as revisions. nil for one that has
      not been said yet, in a terminal
    * `:commits` - all there are between them, the newest first, the good one left
      out; each with what is known of it
    * `:current` - the id of the commit in question, nil when there is a result
    * `:answers` - the answers since the beginning, the first one first
    * `:result` - `{:found, id}`, or `{:one_of, ids}` when all that is left was
      skipped
  """

  alias Quillex.VCS.Revision

  defstruct [
    :where,
    :folder,
    :bad,
    :good,
    :current,
    :result,
    commits: [],
    answers: []
  ]

  @type answer :: :good | :bad | :skip

  @typedoc """
  What is known of a commit: that somebody said so (`:good`, `:bad`, `:skipped`);
  that it follows, from what it came before or after (`:before` a good one, `:after`
  a bad one); that it is in question now (`:current`), can still be the one
  (`:untested`), or is (`:culprit`).
  """
  @type state ::
          :good | :bad | :skipped | :before | :after | :current | :untested | :culprit

  @type commit :: %{revision: Revision.t(), parents: [String.t()], state: state()}
  @type t :: %__MODULE__{
          where: :copy | :checkout,
          folder: Path.t(),
          bad: Revision.t() | nil,
          good: Revision.t() | nil,
          current: String.t() | nil,
          commits: [commit()],
          answers: [{answer(), String.t()}],
          result: nil | {:found, String.t()} | {:one_of, [String.t()]}
        }

  @typedoc "Two ends that can be searched between, and how many commits there are."
  @type range :: %{bad: Revision.t(), good: Revision.t(), count: pos_integer()}

  @doc """
  How many commits it can still be. The last one that was said to be bad is one of
  them: it may be the first.
  """
  @spec suspects(t()) :: non_neg_integer()
  def suspects(%__MODULE__{result: {:found, _}}), do: 1
  def suspects(%__MODULE__{result: {:one_of, ids}}), do: length(ids)

  def suspects(%__MODULE__{commits: commits} = bisect) do
    last_bad = last_bad(bisect)

    Enum.count(commits, fn %{state: state, revision: %{id: id}} ->
      state in [:current, :untested, :skipped] or id == last_bad
    end)
  end

  defp last_bad(%{bad: bad, answers: answers}) do
    case for {:bad, id} <- answers, do: id do
      [] -> bad && bad.id
      ids -> List.last(ids)
    end
  end

  @doc "About how many answers it takes from here, the one that is due included."
  @spec steps_left(t()) :: non_neg_integer()
  def steps_left(%__MODULE__{result: nil, current: current} = bisect) when current != nil,
    do: bisect |> suspects() |> max(2) |> :math.log2() |> ceil()

  def steps_left(%__MODULE__{}), do: 0

  @doc "Which answer is due: the first is step 1."
  @spec step(t()) :: pos_integer()
  def step(%__MODULE__{answers: answers}), do: length(answers) + 1

  @spec commit(t(), String.t()) :: commit() | nil
  def commit(%__MODULE__{commits: commits}, id), do: Enum.find(commits, &(&1.revision.id == id))
end
