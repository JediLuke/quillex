defmodule Quillex.Diff.StagedTest do
  @moduledoc "What of a file is staged, told from the three texts alone."
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Quillex.Diff.{Hunk, Options, Partial, Staged}

  @options %Options{}

  defp seen(head, index, file, options \\ @options) do
    {:ok, staged} = Staged.staged(head, index, options)
    {:ok, unstaged} = Staged.since(head, index, file, options)
    Staged.sections(staged, unstaged) |> Staged.align(head, file, options)
  end

  # `{areas, left, right}`, with the kinds of the marked lines of each side.
  defp view(head, index, file) do
    {aligned, sections} = seen(head, index, file)
    {Enum.map(sections, & &1.area), aligned.left.line_bg, aligned.right.line_bg}
  end

  defp counts(head, file), do: {length(head || [""]), length(file)}

  defp pick(head, index, file, area, pick) do
    {_aligned, sections} = seen(head, index, file)
    Staged.pick(sections, area, pick, counts(head, file))
  end

  @head ~w(1 2 3 4 5 6 7 8)

  describe "sections that do not meet" do
    test "each is one or the other, where it is" do
      index = ~w(1 two 3 4 5 6 7 8)
      file = ~w(1 two 3 4 five 6 8)

      assert view(@head, index, file) ==
               {[:staged, :unstaged, :unstaged], %{2 => :staged, 5 => :changed, 7 => :removed},
                %{2 => :staged, 5 => :changed}}
    end

    test "with nothing staged, and with everything, it is all of one kind" do
      file = ~w(1 two 3 4 5 x 6 7 8)
      assert {[:unstaged, :unstaged], _, _} = view(@head, @head, file)

      assert {[:staged, :staged], %{2 => :staged}, %{2 => :staged, 6 => :staged}} =
               view(@head, file, file)
    end

    test "lines that only touch stay apart" do
      # Of three added lines the middle one is staged.
      assert {[:unstaged, :staged, :unstaged], left, %{3 => :added, 4 => :staged, 5 => :added}} =
               view(@head, ~w(1 2 b 3 4 5 6 7 8), ~w(1 2 a b c 3 4 5 6 7 8))

      assert left == %{}

      # Of two replaced lines the second.
      assert view(@head, ~w(1 2 3 four 5 6 7 8), ~w(1 2 three four 5 6 7 8)) ==
               {[:unstaged, :staged], %{3 => :changed, 4 => :staged},
                %{3 => :changed, 4 => :staged}}

      # Of three removed lines the middle one.
      assert {[:unstaged, :staged, :unstaged], %{3 => :removed, 4 => :staged, 5 => :removed}, _} =
               view(@head, ~w(1 2 3 5 6 7 8), ~w(1 2 6 7 8))
    end

    test "lines staged as gone, with others put in their place, are both" do
      assert {[:staged, :unstaged], %{3 => :staged}, %{3 => :added}} =
               view(@head, ~w(1 2 4 5 6 7 8), ~w(1 2 x 4 5 6 7 8))
    end
  end

  describe "one made to the other" do
    test "a staged line that is edited again" do
      {aligned, [section]} = seen(@head, ~w(1 two 3 4 5 6 7 8), ~w(1 zwei 3 4 5 6 7 8))
      assert section.area == :partly
      assert aligned.left.line_bg == %{2 => :staged}
      assert aligned.right.line_bg == %{2 => :changed}
      assert aligned.left.marks == %{2 => "✓"}
      assert Staged.pick([section], :staged, {:line, :right, 2}, {8, 8}) == {:ok, section.staged}

      assert Staged.pick([section], :unstaged, {:line, :right, 2}, {8, 8}) ==
               {:ok, section.unstaged}
    end

    test "one of the lines of a staged change" do
      assert view(@head, ~w(1 a b c 5 6 7 8), ~w(1 a x c 5 6 7 8)) ==
               {[:partly], %{2 => :staged, 3 => :staged, 4 => :staged},
                %{2 => :staged, 3 => :changed, 4 => :staged}}
    end

    test "lines put among staged ones, and staged ones taken out" do
      assert {[:staged, :unstaged, :staged], _, %{3 => :staged, 4 => :added, 5 => :staged}} =
               view(@head, ~w(1 2 a c 3 4 5 6 7 8), ~w(1 2 a b c 3 4 5 6 7 8))

      assert view(@head, ~w(1 2 three 4 5 6 7 8), ~w(1 2 a b c 4 5 6 7 8)) ==
               {[:partly], %{3 => :staged}, %{3 => :changed, 4 => :added, 5 => :added}}
    end

    test "changed, staged, and changed back: both sides say what they are" do
      assert view(@head, ~w(1 two 3 4 5 6 7 8), @head) ==
               {[:partly], %{2 => :staged}, %{2 => :changed}}
    end

    test "staged text that is gone again has a place, a row and both its parts" do
      index = ~w(1 2 x y 3 4 5 6 7 8)
      {aligned, [section]} = seen(@head, index, @head)
      assert Staged.gone?(section)
      assert section.area == :partly
      assert aligned.left.fill == %{3 => 1} and aligned.right.fill == %{3 => 1}
      assert aligned.left.line_bg == %{}
      assert aligned.rows == 9
      assert aligned.change_rows == [{3, 1}]
      assert aligned.change_starts == [{3, 3}]

      {:ok, unstage} = Staged.pick([section], :staged, {:line, :right, 3}, {8, 8})
      assert take(index, @head, unstage, :new) == @head
      # Staging what was done since: that it is gone.
      {:ok, stage} = Staged.pick([section], :unstaged, {:section, Staged.key(section)}, {8, 8})
      assert take(index, @head, stage, :old) == @head
    end

    test "a line put back that is staged as gone" do
      {aligned, sections} = seen(@head, ~w(1 2 4 5 6 7 8), @head)
      assert [:staged, :unstaged] = Enum.map(sections, & &1.area)
      assert aligned.left.line_bg == %{3 => :staged}
      assert aligned.right.line_bg == %{3 => :added}
    end
  end

  describe "a file that is not everywhere" do
    test "new, and partly staged" do
      {aligned, sections} = seen(nil, ["a", "c", ""], ["a", "b", "c", ""])
      assert Enum.map(sections, & &1.area) == [:staged, :unstaged, :staged]
      assert aligned.right.line_bg == %{1 => :staged, 2 => :added, 3 => :staged}
      assert aligned.left.line_count == 1
      assert aligned.left.fill == %{1 => 3}
      assert aligned.rows == 4
    end

    test "new, with a staged line that is gone, and with no newline at its end" do
      {aligned, sections} = seen(nil, ["a", "x", "b", ""], ["a", "b"])
      assert Enum.any?(sections, &Staged.gone?/1) or Enum.any?(sections, &(&1.area == :partly))
      left = aligned.left.fill |> Map.values() |> Enum.sum()
      right = aligned.right.fill |> Map.values() |> Enum.sum()
      assert aligned.rows == 1 + left
      assert aligned.rows == 2 + right
    end

    test "not staged at all" do
      assert {[:unstaged], %{}, %{1 => :added, 2 => :added}} = view(nil, nil, ["a", "b", ""])
    end

    test "staged as gone, and there" do
      {aligned, sections} = seen(["a", "b", ""], nil, ["a", "c"])
      assert Enum.map(sections, & &1.area) == [:staged, :unstaged]
      assert aligned.left.line_bg == %{1 => :staged, 2 => :staged, 3 => :staged}
      assert aligned.right.line_bg == %{1 => :added, 2 => :added}
    end
  end

  test "words that differ are in the colour of their line" do
    head = ["say hello to you"]
    {aligned, _} = seen(head, ["say goodbye to you"], ["say goodbye to you"])
    assert [{4, 9, :staged}] = aligned.left.ranges[1]
    assert [{4, 11, :staged}] = aligned.right.ranges[1]
  end

  test "blank lines that are not to be seen are not, and the sides are level" do
    options = %Options{ignore_blank_lines: true}
    {aligned, sections} = seen(~w(1 2 3), ["1", "", "2", "3"], ["1", "", "2", "x", "3"], options)
    assert [%{area: :unstaged}] = sections
    assert aligned.right.line_bg == %{4 => :added}
    assert aligned.left.fill == %{2 => 1, 3 => 1}
  end

  test "it says when what is there is all the other kind" do
    file = ~w(1 two 3 4 5 6 7 8)
    assert pick(@head, file, file, :unstaged, {:line, :right, 2}) == {:only, :staged}
    assert pick(@head, @head, file, :staged, {:line, :right, 2}) == {:only, :unstaged}
    assert pick(@head, @head, file, :staged, {:lines, :right, 1, 3}) == {:only, :unstaged}
    assert pick(@head, @head, file, :staged, {:line, :right, 5}) == :none
    assert pick(@head, @head, file, :unstaged, {:lines, :right, 5, 6}) == :none
  end

  # ── Three texts of lines that are all different, so that what each line is can
  #    be told by looking for it ──

  defp edits(length) do
    list_of(
      frequency([
        {5, constant(:keep)},
        {2, constant(:drop)},
        {2, constant(:add)},
        {1, constant(:change)}
      ]),
      length: length
    )
  end

  defp edited(lines, edits, name) do
    lines
    |> Enum.zip(edits)
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {{line, :keep}, _} -> [line]
      {{_line, :drop}, _} -> []
      {{line, :add}, i} -> [line, "#{name}#{i}"]
      {{_line, :change}, i} -> ["#{name}#{i}"]
    end)
  end

  defp texts do
    gen all(
          count <- integer(1..12),
          head = Enum.map(1..count, &"h#{&1}"),
          first <- edits(count),
          index = edited(head, first, "i"),
          second <- edits(length(index))
        ) do
      # Every document has a line.
      last = ["end"]
      {head ++ last, index ++ last, edited(index, second, "f") ++ last}
    end
  end

  defp take(base, other, hunks, side) do
    case Partial.take(Enum.join(base, "\n"), Enum.join(other, "\n"), hunks, side) do
      {:ok, text} -> String.split(text, "\n")
      :none -> base
    end
  end

  defp kinds(line_bg, lines),
    do:
      for(
        {line, n} <- Enum.with_index(lines, 1),
        kind = line_bg[n],
        into: %{},
        do: {line, kind == :staged}
      )

  property "every line says what it is" do
    check all({head, index, file} <- texts()) do
      {aligned, _sections} = seen(head, index, file)

      # Where nothing was done to it a line is in all three.
      left =
        for line <- head,
            line not in index or line not in file,
            into: %{},
            do: {line, line not in index}

      right =
        for line <- file,
            line not in index or line not in head,
            into: %{},
            do: {line, line in index}

      assert kinds(aligned.left.line_bg, head) == left
      assert kinds(aligned.right.line_bg, file) == right
      assert length(aligned.change_starts) == length(aligned.change_rows)
    end
  end

  property "the sections of one kind are whole, and all of them make the file or the commit" do
    check all({head, index, file} <- texts()) do
      {_aligned, sections} = seen(head, index, file)

      for %{area: area} = section <- sections do
        assert area == :staged == (section.unstaged == [])
        assert area == :unstaged == (section.staged == [])
        assert %Hunk{} = section.hunk
      end

      keys = Enum.map(sections, &Staged.key/1)
      assert keys == Enum.uniq(keys)
      at = counts(head, file)

      case Staged.pick(sections, :unstaged, :all, at) do
        {:ok, hunks} -> assert take(index, file, hunks, :old) == file
        _nothing -> assert index == file
      end

      case Staged.pick(sections, :staged, :all, at) do
        {:ok, hunks} -> assert take(index, head, hunks, :new) == head
        _nothing -> assert index == head
      end
    end
  end

  property "one section staged is staged, and the others are as they were" do
    check all({head, index, file} <- texts(), n <- integer(0..20)) do
      {_aligned, sections} = seen(head, index, file)

      if sections != [] do
        section = Enum.at(sections, rem(n, length(sections)))
        others = Enum.reject(sections, &(&1 == section))

        case Staged.pick(sections, :unstaged, {:section, Staged.key(section)}, counts(head, file)) do
          {:ok, hunks} ->
            index = take(index, file, hunks, :old)
            for line <- on(section, :right, file), do: assert(line in index)
            for line <- on(section, :left, head), do: refute(line in index)
            for other <- others, do: unmoved(other, head, index, file)

          {:only, :staged} ->
            assert section.area == :staged
        end
      end
    end
  end

  property "selected lines are staged, and no others" do
    check all({head, index, file} <- texts(), one <- integer(1..30), other <- integer(1..30)) do
      count = length(file)
      [first, last] = Enum.sort([rem(one, count) + 1, rem(other, count) + 1])
      selected = Enum.slice(file, (first - 1)..(last - 1))
      new = file -- index

      case pick(head, index, file, :unstaged, {:lines, :right, first, last}) do
        {:ok, hunks} -> assert take(index, file, hunks, :old) -- index == new -- (new -- selected)
        _nothing -> assert selected -- (selected -- new) == []
      end
    end
  end

  property "selected lines are unstaged from the last commit's side, and no others" do
    check all({head, index, file} <- texts(), one <- integer(1..30), other <- integer(1..30)) do
      count = length(head)
      [first, last] = Enum.sort([rem(one, count) + 1, rem(other, count) + 1])
      selected = Enum.slice(head, (first - 1)..(last - 1))
      gone = head -- index

      case pick(head, index, file, :staged, {:lines, :left, first, last}) do
        {:ok, hunks} ->
          assert take(index, head, hunks, :new) -- index == gone -- (gone -- selected)

        _nothing ->
          assert selected -- (selected -- gone) == []
      end
    end
  end

  defp on(section, side, lines) do
    {first, count} =
      if side == :left,
        do: {Hunk.first_old(section.hunk), section.hunk.old_count},
        else: {Hunk.first_new(section.hunk), section.hunk.new_count}

    Enum.slice(lines, first - 1, count)
  end

  defp unmoved(section, head, index, file) do
    lines = Enum.with_index(file, 1)

    for {line, n} <- lines,
        line in on(section, :right, file),
        do: assert(n in section.right == line in index)

    for {line, n} <- Enum.with_index(head, 1),
        line in on(section, :left, head),
        do: assert(n in section.left == line not in index)
  end
end
