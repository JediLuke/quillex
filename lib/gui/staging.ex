defmodule Quillex.GUI.Staging do
  @moduledoc """
  What a command to stage, unstage or discard is about, from where the caret and
  the selection are; and the sentences about it. Pure.
  """

  alias Quillex.VCS.Change
  alias ScenicWidgets.DisplayText

  @doc """
  The part of a file a command means, as `Quillex.RadixCache.DiffStore.part/2`
  takes it: the selected lines, or without a selection the change the caret is
  in. `document` is what the pane shows. A selection that ends before the first
  character of a line does not take that line in.
  """
  def pick(side, %{selection: nil, cursor: %{line: line}}), do: {:line, side, line}

  def pick(side, %{selection: %{start: one, end: other}}) do
    {{first, _}, {last, column}} = Enum.min_max([one, other])
    {:lines, side, first, if(column == 1 and last > first, do: last - 1, else: last)}
  end

  @doc "Why the command does nothing with the file on show, or nil if it can."
  def refusal(%{staging: nil}, _diff, _action),
    do: "Staging is under Uncommitted, at the top of the list"

  def refusal(_vcs, %{path: nil}, _action), do: "Choose a file first"

  def refusal(_vcs, %{area: :staged} = diff, :stage),
    do: "#{name(diff.path)} is on show as it will be committed: choose it under Changes"

  def refusal(_vcs, %{area: :staged}, :discard),
    do: "What is staged is not discarded. Unstage it first"

  def refusal(_vcs, _diff, _action), do: nil

  @doc "What there is to say when `part/2` gives none."
  def no_part(:no_change, action), do: "There is no change here to #{action}"
  def no_part(:comparing, _action), do: "The text has just changed. Try again"
  def no_part({:only, :staged}, :discard), do: "What is staged is not discarded. Unstage it first"
  def no_part({:only, :staged}, _action), do: "This is staged already"
  def no_part({:only, :unstaged}, _action), do: "This is not staged"

  @doc """
  The question before a discard: `{title, message}`. `lines` is how many a part
  adds and removes.
  """
  def question({:part, part}, lines) do
    {"Discard #{lines(lines)} in #{name(part.change.path)}?",
     "The text there goes back to what is staged, or else to the last commit's. #{way_back()}"}
  end

  def question({:files, [%Change{status: :untracked} = change]}, nil) do
    {"Delete #{name(change.path)}?",
     "It is not tracked, so discarding it deletes the file. #{way_back()}"}
  end

  def question({:files, [%Change{status: :deleted} = change]}, nil),
    do: {"Bring back #{name(change.path)}?", "What is discarded is its deletion. #{way_back()}"}

  def question({:files, [change]}, nil) do
    {"Discard the changes in #{name(change.path)}?",
     "#{lost(change)} that is not staged is lost. #{way_back()}"}
  end

  def question({:files, changes}, nil) do
    deleted =
      case Enum.count(changes, &(&1.status == :untracked)) do
        0 -> ""
        n -> "#{n} of them not tracked, and deleted. "
      end

    {"Discard the changes in #{length(changes)} files?",
     "#{few(changes)}. #{deleted}#{way_back()}"}
  end

  defp way_back, do: "The file as it is now is kept, and Undo Discard puts it back."

  defp lost(%{added: nil}), do: "All"
  defp lost(%{added: added, removed: removed}), do: "Everything (+#{added} −#{removed} lines)"

  defp lines(1), do: "1 line"
  defp lines(n), do: "#{n} lines"

  defp few(changes) do
    {named, more} = Enum.split(changes, 3)
    names = Enum.map_join(named, ", ", &name(&1.path))
    if more == [], do: names, else: "#{names} and #{length(more)} more"
  end

  @doc """
  The question before the first write to a repository. It names what a write can
  set off that Quillex does not decide.
  """
  def trust_question(root) do
    {"Write to this repository?",
     "Quillex will change what is staged, the files you discard, and make commits in " <>
       "#{shown(root)}\n\n" <>
       "The repository's configuration can name programs, and git runs them: filters when " <>
       "files are staged or put back (and already when they are compared), hooks when you " <>
       "commit. A clone brings none with it; a folder you copied or unpacked may. " <>
       "You are asked once for each repository."}
  end

  @doc "The same question, for somebody who begins a bisect."
  def bisect_trust_question(root) do
    {title, message} = trust_question(root)

    {title,
     "A bisect is made in a copy of the repository beside it. It asks for no more than this:\n\n" <>
       message}
  end

  defp name(path), do: path |> Path.basename() |> shown()

  defp shown(text),
    do: if(String.valid?(text), do: DisplayText.visible(text), else: inspect(text))
end
