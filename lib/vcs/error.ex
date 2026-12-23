defmodule Quillex.VCS.Error do
  @moduledoc """
  Why a version-control operation failed. `message` is the first line of the
  system's own words; `detail` is all of them.
  """

  @enforce_keys [:kind, :message]
  defstruct [:kind, :message, detail: ""]

  @type kind ::
          :not_installed
          | :too_old
          | :bad_revision
          | :no_common_ancestor
          | :locked
          | :stale_patch
          | :refused
          | :no_identity
          | :commit_failed
          | :failed
          | :timeout
  @type t :: %__MODULE__{kind: kind(), message: String.t(), detail: String.t()}
end
