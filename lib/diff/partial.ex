defmodule Quillex.Diff.Partial do
  @moduledoc """
  A file with some of its changes made: what the index is to hold when part of a
  file is staged, or the file when part of what was done to it is discarded.

  The parts are hunks, or pieces of them, in the lines the editor shows. There a
  newline at the end of a file is an empty line after the last one, which is no
  line of the file. So a line without a newline gets one when another comes to
  stand after it, and a last line that was taken brings its own.

  Works on bytes, and each line keeps the ending it has. Pure.
  """

  alias Quillex.Diff.Hunk

  # Lines are kept with their endings. The last has none, and is empty as well
  # after a final newline.
  @end_of_file {"", ""}

  @doc """
  `base` with the `other` side's lines in place of its own, in the parts of the
  file that `hunks` names. `side` says which side of the hunks `base` is.

  nil is a file that is not there. `:all` is the answer when such a file would
  be made or left whole, which is a matter for the file and not for its lines;
  `:none` when nothing would change.
  """
  @spec take(binary() | nil, binary() | nil, [Hunk.t()], :old | :new) ::
          {:ok, binary()} | :all | :none
  def take(nil, other, hunks, side) when is_binary(other) do
    lines = other |> lines() |> written()
    count = length(lines)

    taken =
      for {_, _, at, n} <- parts(hunks, side),
          {line, i} <- at(lines),
          i in span(at, n, count),
          do: line

    cond do
      taken == [] -> :none
      length(taken) == count -> :all
      true -> {:ok, text(taken)}
    end
  end

  def take(base, nil, hunks, side) when is_binary(base) do
    lines = lines(base)
    count = length(written(lines))

    gone =
      for {at, n, _, _} <- parts(hunks, side), i <- span(at, n, count), into: MapSet.new(), do: i

    cond do
      MapSet.size(gone) == 0 -> :none
      MapSet.size(gone) == count -> :all
      true -> {:ok, text(for {line, i} <- at(lines), i not in gone, do: line)}
    end
  end

  def take(base, other, hunks, side) when is_binary(base) and is_binary(other) do
    own = lines(base)
    theirs = lines(other)

    {pieces, {rest, _next}} =
      Enum.map_reduce(parts(hunks, side), {own, 1}, fn {at, count, from, taken}, {own, next} ->
        {before, own} = Enum.split(own, at - next)
        {gone, rest} = Enum.split(own, count)
        facing = if from > 1, do: Enum.at(theirs, from - 2)
        end? = rest == [] and taken == 0 and gone != []

        piece =
          Enum.map(as_facing(before, facing, end?), &{&1, :own}) ++ taken(theirs, from, taken)

        {piece, {rest, at + count}}
      end)

    result = finish(Enum.concat(pieces) ++ Enum.map(rest, &{&1, :own}), List.last(own))
    ending = ending(own ++ theirs)

    case text(separate(result, ending)) do
      ^base -> :none
      text -> {:ok, text}
    end
  end

  defp taken(lines, from, count),
    do: lines |> Enum.slice(from - 1, count) |> Enum.map(&{&1, :taken})

  # The line above a part is the same on both sides, unless its ending is not.
  # An empty line that ends this file is a line of the other when more follows
  # it there; and a line that is the other's last is this one's too, when all
  # that followed it is gone.
  defp as_facing(before, facing, end?) do
    case {List.last(before), facing} do
      {@end_of_file, {"", ending}} when ending != "" -> List.replace_at(before, -1, facing)
      {{line, _ending}, {line, ""}} when end? -> List.replace_at(before, -1, facing)
      _ -> before
    end
  end

  # {first line of the base, how many, first line of the other side, how many}
  defp parts(hunks, :old),
    do: Enum.map(hunks, &{Hunk.first_old(&1), &1.old_count, Hunk.first_new(&1), &1.new_count})

  defp parts(hunks, :new),
    do: Enum.map(hunks, &{Hunk.first_new(&1), &1.new_count, Hunk.first_old(&1), &1.old_count})

  defp at(lines), do: Enum.with_index(lines, 1)
  defp span(at, count, last), do: at..min(at + count - 1, last)//1

  # ── Lines ──

  defp lines(text) do
    ~r/\r?\n/
    |> Regex.split(text, include_captures: true)
    |> Enum.chunk_every(2)
    |> Enum.map(fn
      [line, ending] -> {line, ending}
      [last] -> {last, ""}
    end)
  end

  defp written(lines),
    do: if(List.last(lines) == @end_of_file, do: Enum.drop(lines, -1), else: lines)

  # The end of the file is at the end, whatever was put after it. And when that
  # was taken away, so was the newline of the line before it.
  defp finish(lines, base_ended_in) do
    {before, last} = Enum.split(lines, -1)
    lines = Enum.reject(before, &(elem(&1, 0) == @end_of_file)) ++ last

    case last do
      [{{line, ending}, :own}] when ending != "" and base_ended_in == @end_of_file ->
        List.replace_at(lines, -1, {{line, ""}, :own})

      _ ->
        lines
    end
    |> Enum.map(&elem(&1, 0))
  end

  defp separate(lines, ending) do
    {before, last} = Enum.split(lines, -1)

    Enum.map(before, fn
      {line, ""} -> {line, ending}
      line -> line
    end) ++ last
  end

  # Two texts of one line each have none to go by, and are given a plain one.
  defp ending(lines),
    do: Enum.find_value(lines, "\n", fn {_, ending} -> ending != "" && ending end)

  defp text(lines), do: for({line, ending} <- lines, into: "", do: line <> ending)
end
