defmodule Quillex.Diff do
  @moduledoc """
  Two documents in, two level columns out. Knows nothing of version control:
  the texts may come from anywhere.
  """

  alias Quillex.Diff.{Alignment, Decorations, Engine, Hunk, Intraline, Options}

  # What is worth looking into, in lines that face each other: a longer hunk
  # was rewritten, not edited, and past the total nobody is reading word by word.
  @max_hunk 200
  @max_total 2_000

  @doc """
  Compare two documents, each a list of lines as a buffer holds it.

  Every line is given to the engine with its newline, the last one included.
  So the engine's line numbers are the editor's, and a missing newline at the
  end of a file is what it looks like in the editor: one empty line fewer.
  """
  @spec compute([String.t()], [String.t()], Options.t(), module()) ::
          {:ok, Alignment.t()} | {:error, term()}
  def compute(left, right, %Options{} = options, engine \\ Engine.GitNoIndex) do
    with {:ok, {hunks, ignored}} <- hunks(left, right, options, engine) do
      aligned = Alignment.build(hunks, length(left), length(right), ignored)
      {:ok, if(options.intraline, do: mark_words(aligned, left, right), else: aligned)}
    end
  end

  @doc "Every hunk of a comparison, and those of them that are not to be marked."
  @spec hunks([String.t()], [String.t()], Options.t(), module()) ::
          {:ok, {[Hunk.t()], MapSet.t(Hunk.t())}} | {:error, term()}
  def hunks(left, right, %Options{} = options, engine \\ Engine.GitNoIndex) do
    # Asked to ignore blank lines, an engine leaves those hunks out, and then
    # nothing says where the two sides stopped being level. So it is asked for
    # all of them, and the blank ones are left unmarked here.
    all = %{options | ignore_blank_lines: false}

    with {:ok, hunks} <- engine.diff(text(left), text(right), all) do
      ignored = if options.ignore_blank_lines, do: blank_hunks(hunks, left, right), else: []
      {:ok, {hunks, MapSet.new(ignored)}}
    end
  end

  @doc """
  An alignment with the words that differ marked, in the lines of each hunk that
  face each other.
  """
  @spec mark_words(Alignment.t(), [String.t()], [String.t()]) :: Alignment.t()
  def mark_words(aligned, left, right) do
    {left, right} = {List.to_tuple(left), List.to_tuple(right)}

    pairs =
      for %Hunk{} = hunk <- aligned.hunks,
          paired = min(hunk.old_count, hunk.new_count),
          paired <= @max_hunk,
          offset <- 0..(paired - 1)//1,
          do: {hunk.old_start + offset, hunk.new_start + offset}

    pairs
    |> Enum.take(@max_total)
    |> Enum.reduce(aligned, fn {old, new}, aligned ->
      case Intraline.ranges(elem(left, old - 1), elem(right, new - 1)) do
        :whole_line ->
          aligned

        {old_spans, new_spans} ->
          %{
            aligned
            | left: Decorations.ranges(aligned.left, old, old_spans, :changed),
              right: Decorations.ranges(aligned.right, new, new_spans, :changed)
          }
      end
    end)
  end

  @doc """
  A document that has no other version: every line of it is an addition, the
  blank ones too. It faces an empty document, whose one empty line is level
  with this one's last.
  """
  @spec all_added([String.t()]) :: Alignment.t()
  def all_added(lines) do
    hunks = whole(written(lines), &%Hunk{old_start: 0, old_count: 0, new_start: 1, new_count: &1})
    Alignment.with_nothing(hunks, length(lines), MapSet.new())
  end

  @doc "How a document that is gone from the other side is drawn, by itself."
  @spec all_removed([String.t()]) :: Decorations.t()
  def all_removed(lines),
    do: Decorations.mark(%Decorations{line_count: length(lines)}, 1, written(lines), :removed)

  defp whole(0, _one), do: []
  defp whole(count, one), do: [one.(count)]

  @doc "How many lines somebody wrote: not the empty one after a final newline."
  def written(lines), do: if(List.last(lines) == "", do: length(lines) - 1, else: length(lines))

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
