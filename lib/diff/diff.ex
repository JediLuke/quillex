defmodule Quillex.Diff do
  @moduledoc """
  Two documents in, two level columns out. Knows nothing of version control:
  the texts may come from anywhere.
  """

  alias Quillex.Diff.{Alignment, Engine, Options}

  @doc """
  Compare two documents, each a list of lines as a buffer holds it.

  Every line is given to the engine with its newline, the last one included.
  So the engine's line numbers are the editor's, and a missing newline at the
  end of a file is what it looks like in the editor: one empty line fewer.
  """
  @spec compute([String.t()], [String.t()], Options.t(), module()) ::
          {:ok, Alignment.t()} | {:error, term()}
  def compute(left, right, %Options{} = options, engine \\ Engine.GitNoIndex) do
    # Asked to ignore blank lines, an engine leaves those hunks out, and then
    # nothing says where the two sides stopped being level. So it is asked for
    # all of them, and the blank ones are left unmarked here.
    all = %{options | ignore_blank_lines: false}

    with {:ok, hunks} <- engine.diff(text(left), text(right), all) do
      ignored = if options.ignore_blank_lines, do: blank_hunks(hunks, left, right), else: []

      {:ok, Alignment.build(hunks, length(left), length(right), MapSet.new(ignored))}
    end
  end

  defp text(lines), do: IO.iodata_to_binary(Enum.map(lines, &[&1, ?\n]))

  defp blank_hunks(hunks, left, right) do
    {left, right} = {List.to_tuple(left), List.to_tuple(right)}

    Enum.filter(hunks, fn hunk ->
      blank?(left, hunk.old_start, hunk.old_count) and
        blank?(right, hunk.new_start, hunk.new_count)
    end)
  end

  defp blank?(lines, start, count) do
    Enum.all?(start..(start + count - 1)//1, &(String.trim(elem(lines, &1 - 1)) == ""))
  end
end
