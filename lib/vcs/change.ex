defmodule Quillex.VCS.Change do
  @moduledoc """
  One file that differs between the two sides of a comparison.

  Paths are relative to the repository's root and are raw bytes: they are not
  assumed to be UTF-8, so check before drawing one.

  `added` and `removed` are nil where lines were not counted: binary files,
  submodules, untracked files, and a file that is no longer tracked but is
  still on disk.

  `area` says which of the two lists a file is in when what is staged is told
  apart from what is not, and is nil otherwise. The same file can be in both.
  """

  import Bitwise

  @enforce_keys [:path, :status]
  defstruct [
    :path,
    :status,
    area: nil,
    old_path: nil,
    similarity: nil,
    added: nil,
    removed: nil,
    binary?: false,
    old_mode: nil,
    new_mode: nil,
    old_id: nil,
    new_id: nil
  ]

  @type status ::
          :modified
          | :added
          | :deleted
          | :renamed
          | :copied
          | :type_changed
          | :unmerged
          | :untracked

  @type area :: :staged | :unstaged | nil

  @type t :: %__MODULE__{
          path: binary(),
          status: status(),
          area: area(),
          old_path: binary() | nil,
          similarity: 0..100 | nil,
          added: non_neg_integer() | nil,
          removed: non_neg_integer() | nil,
          binary?: boolean(),
          old_mode: non_neg_integer() | nil,
          new_mode: non_neg_integer() | nil,
          old_id: String.t() | nil,
          new_id: String.t() | nil
        }

  @doc "What tells one entry of a list from every other."
  @spec key(t()) :: {area(), binary()}
  def key(%__MODULE__{area: area, path: path}), do: {area, path}

  @file_type_mask 0o170000

  @doc "Is either side another repository, rather than a file?"
  @spec submodule?(t()) :: boolean()
  def submodule?(%__MODULE__{} = change), do: either_type?(change, 0o160000)

  @doc "Is either side a symbolic link?"
  @spec symlink?(t()) :: boolean()
  def symlink?(%__MODULE__{} = change), do: either_type?(change, 0o120000)

  defp either_type?(change, type),
    do: Enum.any?([change.old_mode, change.new_mode], &(&1 && (&1 &&& @file_type_mask) == type))
end
