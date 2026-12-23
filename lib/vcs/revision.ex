defmodule Quillex.VCS.Revision do
  @moduledoc "One immutable snapshot of the repository, by its full id."

  @enforce_keys [:id, :short, :subject, :author, :committed_at]
  defstruct [:id, :short, :subject, :author, :committed_at]

  @type t :: %__MODULE__{
          id: String.t(),
          short: String.t(),
          subject: String.t(),
          author: String.t(),
          committed_at: DateTime.t()
        }
end
