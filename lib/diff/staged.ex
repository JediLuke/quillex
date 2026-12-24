defmodule Quillex.Diff.Staged do
  @moduledoc """
  What was done to a file since the last commit, with what is staged of it told
  from what is not. Pure, but for the engine that finds the differing lines.

  It is worked out from the three texts: the last commit's, the index's and the
  file's. The last commit is compared with the index (`staged/3`), the index with
  the file (`since/4`), and the two are laid over each other in the index's lines,
  which both count in (`sections/2`). So whoever staged it, and however, a line
  says what it is:

    * a line of the file is not staged if the index has not got it, and otherwise
      it is staged if the last commit has not got it
    * a line of the last commit is staged, as gone, if the index has not got it,
      and otherwise it is not staged if the file has not got it

  Changes that only touch each other stay apart. Where one was made to what the
  other had made, as when a staged line is edited again, they are one section that
  is `:partly` staged, whose lines still each say their own; but where the whole
  section is lines that were added, or lines that were removed, it is cut into runs
  that are each one or the other.

  Text that was staged and is gone from the file again is on neither side. A
  section of no lines is left at its place, with a row for it.
  """

  alias Quillex.Diff
  alias Quillex.Diff.{Alignment, Decorations, Hunk, Options, Pick}

  defmodule Section do
    @moduledoc """
    One change as it is shown. `hunk` is between the last commit and the file;
    `staged` are the hunks, or pieces of them, between the last commit and the
    index that it is made of, `unstaged` those between the index and the file.
    `left` and `right` are the lines of it that are staged, on each side, and
    `index` its first line in the index, for lines to be found there.
    """
    @enforce_keys [:hunk, :area, :staged, :unstaged, :index]
    defstruct [:hunk, :area, :staged, :unstaged, :index, left: [], right: []]

    @type t :: %__MODULE__{
            hunk: Hunk.t(),
            area: :staged | :unstaged | :partly,
            staged: [Hunk.t()],
            unstaged: [Hunk.t()],
            index: pos_integer(),
            left: [pos_integer()],
            right: [pos_integer()]
          }
  end

  @typedoc "A document's lines, or nil for a file that is not there."
  @type text :: [String.t()] | nil

  @typedoc "Every hunk, and those of them that are not to be marked."
  @type found :: {[Hunk.t()], MapSet.t(Hunk.t())}

  @type area :: :staged | :unstaged

  @doc "What is staged: the last commit's text against the index's."
  @spec staged(text(), text(), Options.t()) :: {:ok, found()} | {:error, term()}
  def staged(same, same, _options), do: {:ok, {[], MapSet.new()}}
  def staged(nil, index, _options), do: {:ok, added(Diff.written(index))}

  def staged(head, nil, _options),
    do: {:ok, all(%Hunk{old_start: 1, old_count: length(head), new_start: 0, new_count: 0})}

  def staged(head, index, options), do: Diff.hunks(head, index, options)

  @doc "What is not staged: the index's text against the file's. `head` is the last commit's."
  @spec since(text(), text(), [String.t()], Options.t()) :: {:ok, found()} | {:error, term()}
  def since(_head, same, same, _options), do: {:ok, {[], MapSet.new()}}
  def since(nil, nil, file, _options), do: {:ok, added(Diff.written(file))}
  def since(_head, nil, file, _options), do: {:ok, added(length(file))}
  def since(_head, index, file, options), do: Diff.hunks(index, file, options)

  defp added(0), do: {[], MapSet.new()}
  defp added(count), do: all(%Hunk{old_start: 0, old_count: 0, new_start: 1, new_count: count})
  defp all(hunk), do: {[hunk], MapSet.new()}

  # ── One over the other ──

  @doc """
  The sections there are, in order, and the hunks of them that are not to be marked.
  """
  @spec sections(found(), found()) :: {[Section.t()], MapSet.t(Hunk.t())}
  def sections({staged, not_marked}, {unstaged, nor_marked}) do
    changes =
      Enum.map(staged, &{Hunk.first_new(&1), Hunk.first_new(&1) + &1.new_count, 0, &1}) ++
        Enum.map(unstaged, &{Hunk.first_old(&1), Hunk.first_old(&1) + &1.old_count, 1, &1})

    ignored = MapSet.union(not_marked, nor_marked)

    {sections, _shift} =
      changes
      |> Enum.sort_by(fn {from, to, which, _hunk} -> {from, to, which} end)
      |> Enum.chunk_while(nil, &together/2, &{:cont, &1, nil})
      |> Enum.reject(&is_nil/1)
      |> Enum.flat_map_reduce({0, 0}, &place/2)

    ignored_sections =
      for section <- sections,
          Enum.all?(section.staged ++ section.unstaged, &(&1 in ignored)),
          into: MapSet.new(),
          do: section.hunk

    {sections, ignored_sections}
  end

  # `{from, to, staged, unstaged}`, in the index's lines, `to` not among them.
  defp together(change, nil), do: {:cont, begin(change)}

  defp together({from, to, which, hunk}, {first, last, staged, unstaged}) when from < last do
    last = max(last, to)

    if which == 0,
      do: {:cont, {first, last, staged ++ [hunk], unstaged}},
      else: {:cont, {first, last, staged, unstaged ++ [hunk]}}
  end

  defp together(change, group), do: {:cont, group, begin(change)}

  defp begin({from, to, 0, hunk}), do: {from, to, [hunk], []}
  defp begin({from, to, 1, hunk}), do: {from, to, [], [hunk]}

  # `{left, right}` is how far the lines of each side are from the index's here.
  defp place({from, to, staged, unstaged}, {left, right}) do
    left_count = to - from - grown(staged)
    right_count = to - from + grown(unstaged)
    group = %{from: from, to: to, staged: staged, unstaged: unstaged}
    at = {from + left, from + right}

    sections =
      cond do
        staged == [] or unstaged == [] -> [whole(group, at, left_count, right_count)]
        left_count == 0 -> runs(unstaged, group, at, :added)
        right_count == 0 -> runs(staged, group, at, :removed)
        true -> [whole(group, at, left_count, right_count)]
      end

    {sections, {left - grown(staged), right + grown(unstaged)}}
  end

  defp grown(hunks), do: Enum.sum_by(hunks, &(&1.new_count - &1.old_count))

  defp whole(%{staged: staged, unstaged: unstaged, from: from}, {left, right}, old, new) do
    gone = for hunk <- staged, line <- lines(hunk, :left), do: line
    fresh = for hunk <- unstaged, line <- lines(hunk, :right), into: MapSet.new(), do: line

    %Section{
      hunk: hunk(left, old, right, new),
      area: area(staged, unstaged),
      staged: staged,
      unstaged: unstaged,
      index: from,
      left: gone,
      right: Enum.reject(right..(right + new - 1)//1, &(&1 in fresh))
    }
  end

  defp area(_staged, []), do: :staged
  defp area([], _unstaged), do: :unstaged
  defp area(_staged, _unstaged), do: :partly

  # Lines that are all on one side. `hunks` are what cuts the rest of them: the
  # index's lines that they leave alone are the other kind.
  defp runs(hunks, group, at, what) do
    {pieces, next} =
      Enum.flat_map_reduce(hunks, group.from, fn hunk, next ->
        {first, count} = in_index(hunk, what)
        {[{:rest, next, first - next}, {hunk, first, count}], first + count}
      end)

    {sections, _at} =
      (pieces ++ [{:rest, next, group.to - next}])
      |> Enum.reject(&match?({:rest, _first, 0}, &1))
      |> Enum.map_reduce(at, fn piece, {left, right} ->
        section = run(piece, group, {left, right}, what)
        {section, {left + section.hunk.old_count, right + section.hunk.new_count}}
      end)

    sections
  end

  defp in_index(hunk, :added), do: {Hunk.first_old(hunk), hunk.old_count}
  defp in_index(hunk, :removed), do: {Hunk.first_new(hunk), hunk.new_count}

  defp run({:rest, first, count}, group, at, :added) do
    staged = Pick.within(group.staged, :right, first, first + count - 1)
    whole(%{staged: staged, unstaged: [], from: first}, at, 0, count)
  end

  defp run({:rest, first, count}, group, at, :removed) do
    unstaged = Pick.within(group.unstaged, :left, first, first + count - 1)
    whole(%{staged: [], unstaged: unstaged, from: first}, at, count, 0)
  end

  defp run({hunk, first, count}, group, at, :added) do
    staged =
      if count > 0, do: Pick.within(group.staged, :right, first, first + count - 1), else: []

    whole(%{staged: staged, unstaged: [hunk], from: first}, at, 0, hunk.new_count)
  end

  defp run({hunk, first, count}, group, at, :removed) do
    unstaged =
      if count > 0, do: Pick.within(group.unstaged, :left, first, first + count - 1), else: []

    whole(%{staged: [hunk], unstaged: unstaged, from: first}, at, hunk.old_count, 0)
  end

  # Of no lines, it starts at the line before.
  defp hunk(left, old, right, new) do
    %Hunk{
      old_start: if(old == 0, do: left - 1, else: left),
      old_count: old,
      new_start: if(new == 0, do: right - 1, else: right),
      new_count: new
    }
  end

  defp lines(hunk, :left), do: span(Hunk.first_old(hunk), hunk.old_count)
  defp lines(hunk, :right), do: span(Hunk.first_new(hunk), hunk.new_count)
  defp span(first, count), do: first..(first + count - 1)//1

  @doc "Text that is staged and gone from the file again: a section with no lines."
  @spec gone?(Section.t()) :: boolean()
  def gone?(%Section{hunk: hunk}), do: hunk.old_count == 0 and hunk.new_count == 0

  # ── How it is drawn ──

  @doc """
  The last commit's text and the file's, level, with the lines that are staged
  marked as that. `head` is nil when the file is not in the last commit.
  """
  @spec align({[Section.t()], MapSet.t(Hunk.t())}, text(), [String.t()], Options.t()) ::
          {Alignment.t(), [Section.t()]}
  def align({sections, ignored}, head, file, options) do
    hunks = Enum.map(sections, & &1.hunk)
    shown = Enum.reject(sections, &(&1.hunk in ignored))

    aligned =
      if head do
        aligned = Alignment.build(hunks, length(head), length(file), ignored)
        if options.intraline, do: Diff.mark_words(aligned, head, file), else: aligned
      else
        Alignment.with_nothing(hunks, length(file), ignored)
      end

    left = Enum.flat_map(shown, & &1.left)
    right = Enum.flat_map(shown, & &1.right)

    {%{
       aligned
       | left: Decorations.as_staged(aligned.left, left),
         right: Decorations.as_staged(aligned.right, right)
     }, shown}
  end

  # ── What is meant ──

  @doc """
  What `pick` takes of the sections, for a file with `counts` lines on its left
  and right: the hunks to be staged or discarded (`:unstaged`), or to be unstaged
  (`:staged`). A pick is

    * `{:line, side, line}` - the section that line is in, or is beside
    * `{:lines, side, first, last}` - what those lines have of any section
    * `{:section, key}` - the one with that `key/1`
    * `:all`

  Or `{:only, area}` when what is there is all the other kind, `:none` when
  nothing is.
  """
  @spec pick([Section.t()], area(), term(), {pos_integer(), pos_integer()}) ::
          {:ok, [Hunk.t()]} | {:only, area()} | :none
  def pick(sections, area, {:line, side, line}, counts) do
    has = Enum.filter(sections, &(part(&1, area) != []))
    found(List.wrap(at(has, side, line, counts) || at(sections, side, line, counts)), area)
  end

  def pick(sections, area, {:section, key}, _counts),
    do: sections |> Enum.filter(&(key(&1) == key)) |> found(area)

  def pick(sections, area, :all, _counts), do: found(sections, area)

  def pick(sections, area, {:lines, side, first, last}, _counts) do
    case Enum.flat_map(sections, &within(&1, area, side, first, last)) do
      [] ->
        # The other kind may be there, and that is worth saying.
        other = Enum.flat_map(sections, &within(&1, other(area), side, first, last))
        if other == [], do: :none, else: {:only, other(area)}

      hunks ->
        {:ok, hunks}
    end
  end

  @doc "What a section goes by on the screen."
  def key(%Section{hunk: hunk}),
    do: {hunk.old_start, hunk.old_count, hunk.new_start, hunk.new_count}

  defp found([], _area), do: :none

  defp found(sections, area) do
    case Enum.flat_map(sections, &part(&1, area)) do
      [] -> {:only, other(area)}
      hunks -> {:ok, hunks}
    end
  end

  defp part(section, :staged), do: section.staged
  defp part(section, :unstaged), do: section.unstaged

  defp other(:staged), do: :unstaged
  defp other(:unstaged), do: :staged

  defp at(sections, side, line, {left, right}) do
    hunk =
      Pick.at(Enum.map(sections, & &1.hunk), side, line, if(side == :left, do: left, else: right))

    Enum.find(sections, &(&1.hunk == hunk))
  end

  # All of a section that is selected whole, or that has no line on this side and
  # lies inside the selection. Else what those lines are in the index: there both
  # kinds can be found.
  defp within(section, area, side, first, last) do
    %{hunk: hunk} = section

    {from, count} =
      if side == :left,
        do: {Hunk.first_old(hunk), hunk.old_count},
        else: {Hunk.first_new(hunk), hunk.new_count}

    to = from + count - 1

    cond do
      count == 0 -> if first < from and last >= from, do: part(section, area), else: []
      last < from or first > to -> []
      first <= from and last >= to -> part(section, area)
      true -> piece(section, area, side, max(first, from)..min(last, to))
    end
  end

  # The last commit's lines are the left of what is staged, and the file's the
  # right of what is not.
  defp piece(section, :staged, :left, first..last//_),
    do: Pick.within(section.staged, :left, first, last)

  defp piece(section, :unstaged, :right, first..last//_),
    do: Pick.within(section.unstaged, :right, first, last)

  defp piece(section, area, side, lines) do
    case lines |> Enum.map(&index_line(section, side, &1)) |> Enum.reject(&is_nil/1) do
      [] ->
        []

      found ->
        across = if area == :staged, do: :right, else: :left
        Pick.within(part(section, area), across, hd(found), List.last(found))
    end
  end

  # Where a line of the section is in the index, or nil if it is not there.
  defp index_line(section, side, line) do
    {from, hunks, own, theirs} =
      if side == :left,
        do: {Hunk.first_old(section.hunk), section.staged, :left, :right},
        else: {Hunk.first_new(section.hunk), section.unstaged, :right, :left}

    unless Enum.any?(hunks, &(line in lines(&1, own))) do
      before = Enum.filter(hunks, &(lines(&1, own).first <= line))
      moved = Enum.sum_by(before, &(Range.size(lines(&1, theirs)) - Range.size(lines(&1, own))))
      section.index + line - from + moved
    end
  end
end
