defmodule Quillex.VCS.Repo do
  @moduledoc """
  A repository found by `Quillex.VCS.detect/1`. `impl` is the module that
  answers for it; `meta` is that module's own and means nothing to anyone else.
  """

  @enforce_keys [:system, :root, :impl]
  defstruct [:system, :root, :impl, meta: %{}]

  @type t :: %__MODULE__{system: atom(), root: Path.t(), impl: module(), meta: map()}
end
