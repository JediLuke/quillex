defmodule Quillex.Diff.Engine do
  @moduledoc "Something that finds the differing lines of two texts."

  @callback diff(old :: binary(), new :: binary(), Quillex.Diff.Options.t()) ::
              {:ok, [Quillex.Diff.Hunk.t()]} | {:error, term()}
end
