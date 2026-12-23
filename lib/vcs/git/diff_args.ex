defmodule Quillex.VCS.Git.DiffArgs do
  @moduledoc """
  The arguments every `git diff` Quillex runs is given.

  Each option is passed outright because the user's configuration changes what
  a bare `git diff` prints, and the menu says which method is in force.
  """

  alias Quillex.Diff.Options

  @fixed [
    "--no-color",
    "--no-ext-diff",
    "--no-textconv",
    "--indent-heuristic",
    "--ignore-cr-at-eol"
  ]

  @spec for_options(Options.t()) :: [String.t()]
  def for_options(%Options{} = options) do
    @fixed ++
      ["--diff-algorithm=#{algorithm(options.algorithm)}"] ++
      whitespace(options.whitespace) ++ blank_lines(options.ignore_blank_lines)
  end

  defp algorithm(name) when name in [:patience, :histogram, :myers, :minimal],
    do: Atom.to_string(name)

  defp whitespace(:all), do: []
  defp whitespace(:eol), do: ["--ignore-space-at-eol"]
  defp whitespace(:amount), do: ["--ignore-space-change"]
  defp whitespace(:ignore), do: ["--ignore-all-space"]

  defp blank_lines(true), do: ["--ignore-blank-lines"]
  defp blank_lines(false), do: []
end
