defmodule Quillex.Diff.Hunk do
  @moduledoc """
  One contiguous difference: `old_count` lines from `old_start` were replaced
  by `new_count` lines from `new_start`.

  Lines count from 1. A count of 0 follows git's convention: the start is then
  the line BEFORE the gap (0 at the top of the file). `first_old/1` and
  `first_new/1` give the line the change begins at without that special case.
  """

  @enforce_keys [:old_start, :old_count, :new_start, :new_count]
  defstruct [:old_start, :old_count, :new_start, :new_count]

  @type t :: %__MODULE__{
          old_start: non_neg_integer(),
          old_count: non_neg_integer(),
          new_start: non_neg_integer(),
          new_count: non_neg_integer()
        }

  @header ~r/\A@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/

  @doc """
  The hunks of a zero-context diff, read from its `@@` headers alone. The rest
  is text in whatever encoding the files had, and is not looked at.
  """
  @spec parse(binary()) :: [t()]
  def parse(diff) when is_binary(diff) do
    # Every line of content starts with +, - or \, so only a header starts @@.
    for <<"@@ ", _::binary>> = line <- :binary.split(diff, "\n", [:global]), do: header(line)
  end

  defp header(line) do
    [old_start, old_count, new_start, new_count] =
      Regex.run(@header, line, capture: [1, 2, 3, 4])

    %__MODULE__{
      old_start: String.to_integer(old_start),
      old_count: count(old_count),
      new_start: String.to_integer(new_start),
      new_count: count(new_count)
    }
  end

  # The count is left out when it is one.
  defp count(""), do: 1
  defp count(digits), do: String.to_integer(digits)

  @doc "What was done to the old text."
  @spec kind(t()) :: :added | :removed | :changed
  def kind(%__MODULE__{old_count: 0}), do: :added
  def kind(%__MODULE__{new_count: 0}), do: :removed
  def kind(%__MODULE__{}), do: :changed

  @doc "The first old line the change covers, or the one it comes before."
  @spec first_old(t()) :: pos_integer()
  def first_old(%__MODULE__{old_start: start, old_count: 0}), do: start + 1
  def first_old(%__MODULE__{old_start: start}), do: start

  @doc "The first new line the change covers, or the one it comes before."
  @spec first_new(t()) :: pos_integer()
  def first_new(%__MODULE__{new_start: start, new_count: 0}), do: start + 1
  def first_new(%__MODULE__{new_start: start}), do: start
end
