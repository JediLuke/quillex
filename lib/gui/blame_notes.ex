defmodule Quillex.GUI.BlameNotes do
  @moduledoc """
  What blame says beside the text, as `ScenicWidgets.TextField.Annotations` takes
  it: a commit's short id, its author and its age, and the rest of it to read on
  hover. Pure.
  """

  alias Quillex.VCS.Blame

  # "a4465ae Firstname… 11mo": wider takes more of the text than it is worth.
  @columns 23
  @id 7
  @author 10

  # What is read in passing. The commit itself is a click away.
  @message_lines 12
  @line_length 300

  @co_author ~r/\Aco-authored-by:/i

  @doc """
  The notes for `live`'s text, where `lines` has what each line is: a line of the
  blame, `:uncommitted`, or nil. `now` is what an age is counted from.
  """
  def payload(answer, lines, live, now) do
    payload(
      live,
      runs(lines),
      Map.merge(commits(answer, lines, now), %{uncommitted: uncommitted()})
    )
  end

  @doc "One note at the top, where there is no blame."
  def only({key, note}, live),
    do: payload(live, [{1, 1, key}], %{key => note, :uncommitted => uncommitted()})

  def reading, do: {:reading, note("Reading blame…", :dim)}
  def outside, do: {:nothing, note("Not in this project", :dim)}

  def failed(message),
    do: {:failed, %{note("No blame", :strong) | tip: message |> String.split("\n")}}

  defp uncommitted, do: note("Not committed", :dim)

  defp note(text, tone), do: %{text: text, tone: tone, tip: []}

  defp payload(live, runs, notes) do
    %{
      buffer_id: live.uuid,
      line_count: length(live.lines),
      columns: @columns,
      edited: :uncommitted,
      runs: runs,
      notes: notes
    }
  end

  defp runs(lines) do
    lines
    |> Enum.with_index(1)
    |> Enum.chunk_by(fn {line, _number} -> key(line) end)
    |> Enum.flat_map(fn [{line, first} | _] = run ->
      case key(line) do
        nil -> []
        key -> [{first, first + length(run) - 1, key}]
      end
    end)
  end

  defp key(%{commit: id}), do: id
  defp key(other), do: other

  defp commits(:uncommitted, _lines, _now), do: %{}

  defp commits(%Blame{commits: commits}, lines, now) do
    used = for %{commit: id} <- lines, uniq: true, do: id
    Map.new(used, &{&1, commit(Map.fetch!(commits, &1), now)})
  end

  defp commit(commit, now) do
    id = String.slice(commit.short, 0, @id)
    author = commit.author |> printable() |> cut(@author) |> String.pad_trailing(@author)
    %{text: "#{id} #{author} #{age(commit.authored_at, now)}", tone: :text, tip: tip(commit, now)}
  end

  # Who else is named in it is said beside the author, where a long message is
  # cut before it comes to that.
  defp tip(commit, now) do
    {others, message} =
      commit.message
      |> String.split("\n")
      |> Enum.map(&printable/1)
      |> Enum.split_with(&(&1 =~ @co_author))

    message =
      message
      |> Enum.join("\n")
      |> String.trim_trailing()
      |> String.split("\n")
      |> Enum.map(&cut(&1, @line_length))

    more = length(message) - @message_lines

    message =
      if more > 0,
        do: Enum.take(message, @message_lines) ++ ["… #{more} more"],
        else: message

    date = Calendar.strftime(commit.authored_at, "%Y-%m-%d %H:%M UTC")
    author = "#{printable(commit.author)} · #{long_age(commit.authored_at, now)}"
    others = for other <- others, do: "with " <> String.trim(Regex.replace(@co_author, other, ""))
    message ++ ["", author, date] ++ others ++ [commit.id]
  end

  @units [{31_536_000, "y", "year"}, {2_592_000, "mo", "month"}, {604_800, "w", "week"}] ++
           [{86_400, "d", "day"}, {3_600, "h", "hour"}, {60, "m", "minute"}]

  @doc "How long ago, in a few characters: `3d`."
  def age(at, now) do
    case unit(at, now) do
      nil -> "now"
      {count, short, _long} -> "#{count}#{short}"
    end
  end

  @doc "How long ago, in words: `3 days ago`."
  def long_age(at, now) do
    case unit(at, now) do
      nil -> "just now"
      {1, _short, long} -> "1 #{long} ago"
      {count, _short, long} -> "#{count} #{long}s ago"
    end
  end

  # An author whose clock is ahead has only just written it.
  defp unit(at, now) do
    seconds = DateTime.diff(now, at)

    Enum.find_value(@units, fn {size, short, long} ->
      if seconds >= size, do: {div(seconds, size), short, long}
    end)
  end

  defp cut(text, room),
    do: if(String.length(text) <= room, do: text, else: String.slice(text, 0, room - 1) <> "…")

  defp printable(text), do: ScenicWidgets.DisplayText.visible(text)
end
