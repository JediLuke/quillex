defmodule Quillex.VCS.Discard do
  @moduledoc """
  A file as it was just before a change of it was discarded.

  `blob` is what it held, or nil if it was not there (its deletion was what was
  discarded), and `ref` the name that keeps that from being cleaned away.
  `left` is what the discard left in its place, to tell whether anything has
  been done to it since.
  """

  @enforce_keys [:path, :blob, :ref, :mode, :left]
  defstruct [:path, :blob, :ref, :mode, :left]

  @type t :: %__MODULE__{
          path: binary(),
          blob: String.t() | nil,
          ref: String.t() | nil,
          mode: non_neg_integer() | nil,
          left: binary() | :absent
        }
end
