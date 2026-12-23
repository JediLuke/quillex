defmodule Quillex.VCS.Ref do
  @moduledoc "A named pointer to a revision, listed in the pickers. `name` is a revspec."

  @enforce_keys [:name, :kind, :revision, :committed_at, :subject]
  defstruct [:name, :kind, :revision, :committed_at, :subject, current?: false]

  @type t :: %__MODULE__{
          name: String.t(),
          kind: :branch | :remote | :tag | :bookmark | :head,
          revision: String.t(),
          committed_at: DateTime.t(),
          subject: String.t(),
          current?: boolean()
        }
end
