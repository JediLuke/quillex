defmodule Quillex.GUI.BasePickerModel do
  @moduledoc """
  What the dialog that asks for one side of the comparison shows, the base
  ("Compare against") or the target ("Show the changes in"): the model `ScenicWidgets.RowPane`
  draws, made of a `Quillex.RadixCache.VcsStore` snapshot (whose `refs` are the
  names git knows) and the picker's own state. Pure.

  A section's row has its kind as its id: `:suggested`, `:branch`, `:remote` or
  `:tag`. A name's is `{section, name}`, for the same branch can be suggested
  and in its own section. What was typed is `{:typed, text}`.
  """

  alias Quillex.GUI.ChangesPaneModel
  alias ScenicWidgets.DisplayText

  @sections [suggested: "SUGGESTED", branch: "BRANCHES", remote: "REMOTE BRANCHES", tag: "TAGS"]

  @working_copy "Working copy"

  @doc """
  The picker as it opens, for `:base` or `:target`. `trying` is the revision
  that was typed and is being looked up.
  """
  def new(side) when side in [:base, :target],
    do: %{side: side, filter: "", collapsed: MapSet.new(), trying: nil}

  @doc "Shut a section, or open it."
  def toggle(%{collapsed: collapsed} = picker, section) do
    change = if MapSet.member?(collapsed, section), do: &MapSet.delete/2, else: &MapSet.put/2
    %{picker | collapsed: change.(collapsed, section)}
  end

  @doc "The revision a row stands for, as git is to be given it, or `:working_copy`."
  def revision(_vcs, {:typed, text}), do: text
  def revision(_vcs, {:suggested, "HEAD"}), do: "HEAD"
  def revision(_vcs, {:suggested, @working_copy}), do: :working_copy

  def revision(%{refs: {:ok, %{refs: refs}}}, {_section, shown}),
    do: Enum.find(refs, &(printable(&1.name) == shown)).name

  @doc "`:now` is what the ages are counted from."
  def build(vcs, picker, opts) do
    in_use = shown_name(Map.fetch!(vcs.comparison, picker.side))
    rows = rows(vcs, picker, in_use, Keyword.fetch!(opts, :now))

    %{
      rows: rows,
      selected_id: selected(rows, picker, in_use),
      busy?: false,
      header: %{
        lines: [
          %{text: title(picker.side), tone: :heading, id: nil},
          advice(vcs.refused, picker)
        ],
        close?: true,
        filter: %{placeholder: "filter, or a revision…"},
        buttons: []
      },
      empty: if(rows == [], do: empty(vcs.refs))
    }
  end

  defp title(:base), do: "Compare against"
  defp title(:target), do: "Show the changes in"

  # Until something else is typed, that this was not a revision.
  defp advice(%{side: side, revspec: typed, message: message}, %{side: side, filter: filter}) do
    if String.trim(filter) == typed,
      do: %{text: message, tone: :warning, id: nil},
      else: advice(nil, nil)
  end

  defp advice(_nothing_refused, _picker),
    do: %{text: "Or type any revision: a commit id, HEAD~3, a tag", tone: :dim, id: nil}

  # A side as its row is called; nil when there is none.
  defp shown_name(nil), do: nil
  defp shown_name(:working_copy), do: @working_copy
  defp shown_name(revspec), do: printable(revspec)

  defp empty({:error, error}), do: %{text: error.message, action: nil}
  defp empty({:ok, _none}), do: %{text: "There is no branch or tag here.", action: nil}
  defp empty(_not_yet), do: %{text: "Reading the branches and tags…", action: nil}

  # What Enter takes: the first name that matches, or else what was typed.
  # Before anything is typed it is the base in use.
  defp selected(rows, %{filter: ""}, base) do
    names = for %{kind: :leaf, id: {_, name} = id} <- rows, do: {name, id}

    case List.keyfind(names, base, 0, List.first(names)) do
      nil -> nil
      {_name, id} -> id
    end
  end

  defp selected(rows, _filtered, _base) do
    case Enum.find(rows, &(&1.kind == :leaf)) do
      nil -> nil
      row -> row.id
    end
  end

  defp rows(vcs, picker, in_use, now) do
    typed = String.trim(picker.filter)
    named = named_rows(vcs, picker, in_use, String.downcase(typed), now)
    known? = Enum.any?(named, &match?(%{id: {_, ^typed}}, &1))

    if typed == "" or known?,
      do: named,
      else: named ++ [row({:typed, typed}, "Use '#{printable(typed)}'", ["as a revision"], false)]
  end

  defp named_rows(%{refs: {:ok, names}}, picker, in_use, wanted, now) do
    Enum.flat_map(@sections, fn {section, title} ->
      # What a filter finds is shown, whatever was shut before it.
      open? = wanted != "" or not MapSet.member?(picker.collapsed, section)

      section
      |> section_rows(picker.side, names, in_use, now)
      |> Enum.filter(fn %{id: {_, name}} -> String.contains?(String.downcase(name), wanted) end)
      |> case do
        [] -> []
        found -> [section_row(section, title, open?) | if(open?, do: found, else: [])]
      end
    end)
  end

  defp named_rows(_no_names, _picker, _in_use, _wanted, _now), do: []

  defp section_rows(:suggested, :target, _names, in_use, _now) do
    for {name, note} <- [
          {@working_copy, "the files as they are now"},
          {"HEAD", "the last commit"}
        ],
        do: row({:suggested, name}, name, [note], in_use == name)
  end

  defp section_rows(:suggested, :base, %{refs: refs, behind: behind, default: default}, base, now) do
    started = for ref <- refs, ref.name == default, do: {ref, "where this branch started"}

    contained =
      for ref <- refs,
          ref.name != default,
          commits = behind[ref.name],
          do: {commits, ref}

    behind =
      for {commits, ref} <- Enum.sort_by(contained, &elem(&1, 0)), do: {ref, behind(commits)}

    names =
      for {ref, why} <- started ++ behind,
          do: name_row(:suggested, ref, [why, ChangesPaneModel.age(ref.committed_at, now)], base)

    head =
      row({:suggested, "HEAD"}, "HEAD", ["last commit: uncommitted work only"], base == "HEAD")

    names ++ [head]
  end

  defp section_rows(kind, _side, %{refs: refs}, base, now) do
    refs
    |> Enum.filter(&(&1.kind == kind))
    |> Enum.sort_by(& &1.committed_at, {:desc, DateTime})
    |> Enum.map(fn ref ->
      here = if ref.current?, do: ["this branch"], else: []
      name_row(kind, ref, here ++ [ChangesPaneModel.age(ref.committed_at, now)], base)
    end)
  end

  defp behind(0), do: "the same commit as HEAD"
  defp behind(1), do: "1 commit behind HEAD"
  defp behind(n), do: "#{n} commits behind HEAD"

  defp name_row(section, ref, notes, base) do
    name = printable(ref.name)
    row({section, name}, name, notes, name == base)
  end

  defp row(id, label, notes, in_use?) do
    %{
      id: id,
      label: label,
      sublabel: nil,
      depth: 1,
      kind: :leaf,
      expanded?: false,
      badge: nil,
      trailing: for(note <- notes, do: %{text: note, tone: :dim}),
      marker: if(in_use?, do: :dot),
      struck?: false,
      check: nil,
      actions: []
    }
  end

  defp section_row(section, title, open?) do
    %{row(section, title, [], false) | depth: 0, kind: :branch, expanded?: open?}
  end

  defp printable(name),
    do: if(String.valid?(name), do: DisplayText.visible(name), else: inspect(name))
end
