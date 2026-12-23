defmodule Quillex.VCS.Part do
  @moduledoc """
  Part of what was done to a file: some of its hunks, or lines of them, to be
  staged, unstaged or discarded.

  `left` and `right` are the lines of the two sides as they were shown, nil for
  a side the file is not on. The hunks count in those lines, so they mean
  nothing once either side has changed; a part that is out of date is refused.
  """

  @enforce_keys [:change, :hunks, :left, :right]
  defstruct [:change, :hunks, :left, :right]

  @type t :: %__MODULE__{
          change: Quillex.VCS.Change.t(),
          hunks: [Quillex.Diff.Hunk.t()],
          left: [String.t()] | nil,
          right: [String.t()] | nil
        }
end
