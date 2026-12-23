defmodule Quillex.Diff.Engine.GitNoIndex do
  @moduledoc """
  The diff engine: `git diff --no-index` over two temporary files.

  Every method and whitespace rule then means exactly what it does in a
  terminal. The files are in a private folder that is also git's working
  directory; run inside a repository, `--no-index` would apply that
  repository's line-ending rules to them.
  """

  @behaviour Quillex.Diff.Engine

  alias Quillex.Diff.{Hunk, Options}
  alias Quillex.VCS.Git.{DiffArgs, Exec}

  @impl true
  def diff(old, new, %Options{} = options) do
    args =
      ["-c", "core.attributesFile=/dev/null", "diff", "--no-index", "--text"] ++
        ["-U0", "--inter-hunk-context=0"] ++
        DiffArgs.for_options(options) ++ ["--", "base", "target"]

    case Exec.run_on_files(%{"base" => old, "target" => new}, args) do
      {:ok, %{status: 0}} -> {:ok, []}
      # 1 is "they differ", and also "could not read a file", which says so.
      {:ok, %{status: 1, stderr: "", stdout: diff}} -> {:ok, Hunk.parse(diff)}
      {:ok, result} -> {:error, Exec.failure(result)}
      {:error, _reason} = error -> error
    end
  end
end
