defmodule Quillex.Diff do
  @moduledoc """
  Two documents in, two level columns out. Knows nothing of version control:
  the texts may come from anywhere.
  """

  alias Quillex.Diff.{Alignment, Decorations, Engine, Hunk, Options}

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

  @doc """
  A document that has no other version: every line of it is an addition, the
  blank ones too. It faces an empty document, whose one empty line is level
  with this one's last.
  """
  @spec all_added([String.t()]) :: Alignment.t()
  def all_added(lines) do
    count = written(lines)

    left =
      Decorations.fill(%Decorations{line_count: 1}, 1, min(count, length(lines) - 1))

    %Alignment{
      hunks: whole(count, &%Hunk{old_start: 0, old_count: 0, new_start: 1, new_count: &1}),
      left: left,
      right: Decorations.mark(%Decorations{line_count: length(lines)}, 1, count, :added),
      change_starts: whole(count, fn _count -> {1, 1} end)
    }
  end

  @doc "How a document that is gone from the other side is drawn, by itself."
  @spec all_removed([String.t()]) :: Decorations.t()
  def all_removed(lines),
    do: Decorations.mark(%Decorations{line_count: length(lines)}, 1, written(lines), :removed)

  defp whole(0, _one), do: []
  defp whole(count, one), do: [one.(count)]

  # The empty line after a final newline is not one anybody wrote.
  defp written(lines), do: if(List.last(lines) == "", do: length(lines) - 1, else: length(lines))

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
