defmodule Quillex.Diff.Options do
  @moduledoc """
  How two texts are compared: the line-matching method and what counts as a
  difference. The end-of-line character never does (a buffer's line ending is
  tracked and shown separately), so there is no option for it.

  `intraline` is whether the words that differ in an edited line are looked for.
  It changes nothing about which lines differ.
  """

  @algorithms [:patience, :histogram, :myers, :minimal]
  @whitespace [:all, :eol, :amount, :ignore]

  defstruct algorithm: :patience, whitespace: :all, ignore_blank_lines: false, intraline: true

  @type algorithm :: :patience | :histogram | :myers | :minimal
  @typedoc "`:all` shows every change; `:eol`, `:amount` and `:ignore` hide progressively more."
  @type whitespace :: :all | :eol | :amount | :ignore
  @type t :: %__MODULE__{
          algorithm: algorithm(),
          whitespace: whitespace(),
          ignore_blank_lines: boolean(),
          intraline: boolean()
        }

  def algorithms, do: @algorithms
  def whitespace_choices, do: @whitespace
end
