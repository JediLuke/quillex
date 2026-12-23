defmodule Quillex.VCS.Status do
  @moduledoc """
  Where the working copy stands. `head` is nil before the first commit;
  `branch` is nil when no branch is checked out.
  """

  defstruct head: nil, branch: nil, in_progress: nil, shallow?: false

  @type t :: %__MODULE__{
          head: Quillex.VCS.Revision.t() | nil,
          branch: String.t() | nil,
          in_progress: nil | :merge | :rebase | :bisect | :cherry_pick | :revert,
          shallow?: boolean()
        }
end
