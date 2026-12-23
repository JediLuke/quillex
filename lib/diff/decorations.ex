defmodule Quillex.Diff.Decorations do
  @moduledoc """
  How one side of a comparison is drawn, in the text field's vocabulary.

    * `line_count` - lines in the document this was computed for
    * `fill` - blank rows before a line; `line_count + 1` is after the last
    * `line_bg` - what happened to a line: `:added`, `:removed` or `:changed`
    * `ranges` - `{from, to_exclusive, kind}` spans of a line, in graphemes from 0
    * `marks` - the character beside a line's number
    * `collapsed` - runs of lines drawn as one row, by the first of them
  """

  @enforce_keys [:line_count]
  defstruct [:line_count, fill: %{}, line_bg: %{}, ranges: %{}, marks: %{}, collapsed: %{}]

  @type kind :: :added | :removed | :changed
  @type t :: %__MODULE__{
          line_count: non_neg_integer(),
          fill: %{pos_integer() => pos_integer()},
          line_bg: %{pos_integer() => kind()},
          ranges: %{pos_integer() => [{non_neg_integer(), non_neg_integer(), kind()}]},
          marks: %{pos_integer() => String.t()},
          collapsed: %{pos_integer() => %{count: pos_integer(), label: String.t()}}
        }

  @marks %{added: "+", removed: "−", changed: "~"}

  @doc "Give `count` lines from `first` a background and its gutter mark."
  @spec mark(t(), pos_integer(), non_neg_integer(), kind()) :: t()
  def mark(%__MODULE__{} = decorations, first, count, kind) do
    Enum.reduce(first..(first + count - 1)//1, decorations, fn line, acc ->
      %{
        acc
        | line_bg: Map.put(acc.line_bg, line, kind),
          marks: Map.put(acc.marks, line, Map.fetch!(@marks, kind))
      }
    end)
  end

  @doc "Mark `{from, to_exclusive}` spans of a line, if there are any."
  @spec ranges(t(), pos_integer(), [{non_neg_integer(), pos_integer()}], kind()) :: t()
  def ranges(%__MODULE__{} = decorations, _line, [], _kind), do: decorations

  def ranges(%__MODULE__{} = decorations, line, spans, kind) do
    spans = for {from, to} <- spans, do: {from, to, kind}
    %{decorations | ranges: Map.put(decorations.ranges, line, spans)}
  end

  @doc "Put `count` blank rows before `line`."
  @spec fill(t(), pos_integer(), non_neg_integer()) :: t()
  def fill(%__MODULE__{} = decorations, _line, 0), do: decorations

  def fill(%__MODULE__{} = decorations, line, count),
    do: %{decorations | fill: Map.update(decorations.fill, line, count, &(&1 + count))}

  @doc "The plain map a decoration source publishes, for the document `buffer_id`."
  @spec payload(t(), String.t()) :: map()
  def payload(%__MODULE__{} = decorations, buffer_id),
    do: decorations |> Map.from_struct() |> Map.put(:buffer_id, buffer_id)
end
