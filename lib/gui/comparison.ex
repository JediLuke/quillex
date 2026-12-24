defmodule Quillex.GUI.Comparison do
  @moduledoc """
  How a `Quillex.RadixCache.DiffStore` snapshot is put on the screen: which of
  the two panes there are, and every sentence about them. Pure.
  """

  alias Quillex.VCS.{Change, Error}
  alias ScenicWidgets.DisplayText

  @typedoc """
  The editor area while a file is compared:

    * `:off` - the editor, as it is without a comparison
    * `:both` - the base and the working copy, side by side
    * `:base_only` - the file is gone from the working copy
    * `{:message, sentence}` - there is nothing of it to show as text
  """
  @type layout :: :off | :both | :base_only | {:message, String.t()}

  @doc """
  The layout after `before`, for what `shown` (`DiffStore`'s, or the part of it
  on `Sources.diff_shown/0`) now says. `change` is the file's `VCS.Change`, or
  nil; `active_is_change?` whether the document in the editor is in the list.

  Between two files the layout stays what it was, or it would close and open
  again with each one.
  """
  @spec layout(layout(), map(), Change.t() | nil, boolean()) :: layout()
  def layout(_before, %{state: :none}, _change, _active_is_change?), do: :off
  def layout(_before, %{state: :ready}, _change, _active_is_change?), do: :both
  def layout(before, %{state: :loading}, _change, _active_is_change?), do: before
  def layout(before, %{state: :waiting}, _change, true), do: before
  # The user has gone to a file that is no part of the comparison.
  def layout(_before, %{state: :waiting}, _change, false), do: :off
  def layout(_before, %{state: {:unshowable, :absent}}, _change, _active?), do: :base_only

  def layout(_before, %{state: {:unshowable, reason}} = shown, change, _active?),
    do: {:message, sentence(reason, shown, change)}

  def layout(_before, %{state: {:error, %Error{message: message}}}, _change, _active?),
    do: {:message, message}

  @doc "Is the document out of sight, under a sentence or an empty side?"
  @spec covered?(layout()) :: boolean()
  def covered?(layout), do: layout not in [:off, :both]

  # ── Files that cannot be shown side by side ──

  defp sentence(:binary, %{sizes: {before, now}}, _change) do
    cond do
      before == nil -> "Binary file, new. #{size(now)}."
      now == nil -> "Binary file, deleted. It was #{size(before)}."
      true -> "Binary file. #{size(before)} → #{size(now)}."
    end
  end

  defp sentence(:too_large, _shown, _change),
    do: "Large file: more than 2 MB or 50,000 lines, so it is not compared side by side."

  defp sentence(:submodule, %{path: path}, change) do
    "Submodule #{printable(path)}: #{commit(change.old_id)} → #{commit(change.new_id)}"
  end

  defp sentence(:symlink, %{path: path}, _change),
    do: "#{printable(path)} is a symbolic link, and is not compared as text."

  defp sentence(:path_not_text, _shown, _change),
    do: "The editor cannot open a file whose name is not text."

  # All zeros is git's way to say "not looked at": it is what is on disk.
  defp commit(nil), do: "nothing"

  defp commit(id) do
    if String.trim(id, "0") == "", do: "working copy", else: String.slice(id, 0, 7)
  end

  defp size(1), do: "1 byte"
  defp size(bytes) when bytes < 1_024, do: "#{bytes} bytes"
  defp size(bytes) when bytes < 1_048_576, do: "#{one_place(bytes / 1_024)} KB"
  defp size(bytes), do: "#{one_place(bytes / 1_048_576)} MB"

  defp one_place(number), do: :erlang.float_to_binary(number, decimals: 1)

  # ── The headers ──

  @doc """
  A side's header: what the side is, and what is to be noted about it.
  `line` is the caret's, on the right.
  """
  @spec header(map(), :base | :working, pos_integer()) :: {String.t(), String.t()}
  def header(%{path: nil}, _side, _line), do: {"", ""}

  def header(%{left: %{absent?: true} = left}, :base, _line), do: {"Not in #{base(left)}", ""}

  def header(%{left: left} = diff, :base, _line) do
    renamed = if left.path != diff.path, do: " · #{printable(left.path)}", else: ""
    {"#{old_side(diff)}#{renamed}", no_newline(left, diff.right)}
  end

  def header(diff, :working, line) do
    name = diff.path |> Path.basename() |> printable()
    {"#{target(diff)} · #{name}", diff |> notes(line) |> Enum.join(" · ")}
  end

  # In the words of the list's own header.
  defp old_side(%{left: %{mode: nil} = left}), do: "Last commit (#{commit_of(left)})"

  defp old_side(%{left: %{mode: :since_branching} = left} = diff),
    do: "#{base(left)}, where #{who_left(diff)} branched off (#{commit_of(left)})"

  defp old_side(%{left: %{mode: :direct, label: label}}), do: side(label)

  defp who_left(%{target: :working_copy}), do: "your work"
  defp who_left(%{target: label}), do: revspec(label)

  defp target(%{target: :working_copy}), do: "Your file"
  defp target(%{target: :index}), do: "What will be committed"
  defp target(%{target: label}), do: side(label)

  # A commit that goes by its own id is named once.
  defp side(label) do
    [commit, name] = String.split(label, " · ", parts: 2)

    cond do
      commit == name -> printable(name)
      String.ends_with?(name, "^") -> "Before #{printable(String.trim_trailing(name, "^"))}"
      true -> "#{printable(name)} (#{commit})"
    end
  end

  defp commit_of(%{label: label}), do: label |> String.split(" · ", parts: 2) |> hd()

  defp base(%{label: label}), do: revspec(label)

  # A side's name: what is before it in the label is the commit.
  defp revspec(:index), do: "what will be committed"

  defp revspec(label) do
    case String.split(label, " · ", parts: 2) do
      [_commit, "HEAD"] -> "the last commit"
      [_commit, revspec] -> printable(revspec)
    end
  end

  @doc "What stands where a file's text would, on the side it is gone from."
  @spec gone(map()) :: String.t()
  def gone(%{target: :working_copy}), do: "You deleted this file"
  def gone(%{target: label}), do: "Not in #{revspec(label)}"

  # Between two files the counts are the last one's, or nobody's.
  defp notes(%{right: nil}, _line), do: []

  defp notes(diff, line) do
    endings = line_endings(diff)

    [endings, no_newline(diff.right, diff.left), changes(diff, line, endings)]
    |> Enum.reject(&(&1 == ""))
  end

  defp changes(%{change_count: 0}, _line, ""), do: "No differences"
  defp changes(%{change_count: 0}, _line, _endings), do: "No differences in the text"

  # Of what is staged and what is not, that of the change the caret is at. The
  # colour says it as well, and not to everybody.
  defp changes(%{change_count: count, change_starts: starts, areas: areas}, line, _endings) do
    case Enum.count(starts, fn {_left, right} -> right <= line end) do
      0 when count == 1 -> "1 change" <> staged(areas)
      0 -> "#{count} changes" <> staged(areas)
      reached -> "change #{reached} of #{count}" <> area(Enum.at(areas, reached - 1))
    end
  end

  defp staged(areas) do
    case Enum.count(areas, &(&1 != :unstaged)) do
      0 -> ""
      n -> ", #{n} staged"
    end
  end

  defp area(:staged), do: ", staged"
  defp area(:partly), do: ", partly staged"
  defp area(_unstaged_or_not_told), do: ""

  defp line_endings(%{left: %{absent?: true}}), do: ""
  defp line_endings(%{left: %{line_ending: same}, right: %{line_ending: same}}), do: ""

  defp line_endings(%{left: left, right: right}),
    do: "Line endings: #{ending(left)} → #{ending(right)}"

  defp ending(%{line_ending: :lf}), do: "LF"
  defp ending(%{line_ending: :crlf}), do: "CRLF"

  defp no_newline(%{final_newline?: false}, %{final_newline?: true}),
    do: "No newline at end of file"

  defp no_newline(_this, _other), do: ""

  @doc "What the status line says when a side that is a revision is typed into."
  @spec refusal(map(), :base | :target) :: String.t()
  def refusal(%{left: left}, :base), do: refused(left.label)
  def refusal(%{target: target}, :target), do: refused(target)

  defp refused(:index),
    do: "This is what will be committed, and cannot be edited. Your file is under Changes"

  defp refused(label) do
    case String.split(label, " · ", parts: 2) do
      [same, same] -> "This side is #{printable(same)} and cannot be edited"
      [commit, "HEAD"] -> "This side is the last commit (#{commit}) and cannot be edited"
      [commit, _name] -> "This side is #{revspec(label)} as of #{commit} and cannot be edited"
    end
  end

  @doc """
  The left side's line that faces `line` of the right, or the one nearest to where
  that would be: what a line was before it was changed.
  """
  @spec line_before([Quillex.Diff.Hunk.t()], pos_integer()) :: pos_integer()
  def line_before(hunks, line) do
    case hunks |> Enum.reverse() |> Enum.find(&(&1.new_start <= line)) do
      nil -> line
      hunk -> before(hunk, line - hunk.new_start)
    end
  end

  # An empty side is counted from the line before it.
  defp before(%{new_count: 0} = hunk, 0), do: max(hunk.old_start - 1, 1)
  defp before(%{new_count: 0} = hunk, past), do: hunk.old_start + hunk.old_count + past - 1

  defp before(%{new_count: count} = hunk, past) when past < count,
    do: max(hunk.old_start + min(past, max(hunk.old_count - 1, 0)), 1)

  defp before(%{old_count: 0} = hunk, past), do: hunk.old_start + 1 + past - hunk.new_count
  defp before(hunk, past), do: hunk.old_start + hunk.old_count + past - hunk.new_count

  @doc "Why the change under the caret was not reverted: see `DiffStore.reversal/1`."
  @spec not_reverted(:no_change | :not_in_base | :comparing, map()) :: String.t()
  def not_reverted(:no_change, _diff), do: "There is no change here to revert"

  def not_reverted(:not_in_base, %{left: left} = diff),
    do:
      "#{printable(Path.basename(diff.path))} is not in #{base(left)}: there is no text to put back"

  def not_reverted(:comparing, _diff), do: "The text has just changed. Try again"

  # ── Moving ──

  @doc "The working copy's line of the change after or before `line`, or nil."
  @spec step([{pos_integer(), pos_integer()}], pos_integer(), :next | :previous) ::
          pos_integer() | nil
  def step(change_starts, line, :next),
    do: Enum.find_value(change_starts, fn {_left, right} -> if right > line, do: right end)

  def step(change_starts, line, :previous),
    do:
      change_starts |> Enum.reverse() |> Enum.find_value(&if(elem(&1, 1) < line, do: elem(&1, 1)))

  defp printable(name) do
    if String.valid?(name), do: DisplayText.visible(name), else: inspect(name)
  end
end
