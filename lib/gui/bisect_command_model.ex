defmodule Quillex.GUI.BisectCommandModel do
  @moduledoc """
  The two questions before a command answers for the user in a bisect: which
  (`:command`), and what has to be run before it at each commit (`:prepare`). The
  model `ScenicWidgets.RowPane` draws, its filter being the command line. Pure.

  What was typed is the row `{:typed, text}`, a suggestion `{:suggested, text}`,
  and `:nothing` is that nothing has to be prepared.
  """

  alias ScenicWidgets.DisplayText

  @doc "The dialog as it opens. `last` is what was run last, or nil."
  def new(side, last) when side in [:command, :prepare],
    do: %{side: side, filter: "", last: last}

  @doc "The command line a row stands for."
  def command({_from, text}), do: text
  def command(:nothing), do: ""

  @doc "`:mix?` is whether the project is one of Mix's."
  def build(picker, opts) do
    rows = rows(picker, Keyword.fetch!(opts, :mix?))

    %{
      rows: rows,
      selected_id: List.first(Enum.map(rows, & &1.id)),
      busy?: false,
      header: %{
        lines: lines(picker.side),
        close?: true,
        filter: %{placeholder: placeholder(picker.side)},
        buttons: []
      },
      empty: if(rows == [], do: %{text: "Type the command, and press Enter.", action: nil})
    }
  end

  defp lines(:command) do
    [
      %{text: "Run a command at each step", tone: :heading, id: nil},
      %{text: "Exit status 0: good. 125: skip. Any other up to 124: bad", tone: :dim, id: nil}
    ]
  end

  defp lines(:prepare) do
    [
      %{text: "And before it, to prepare the commit?", tone: :heading, id: nil},
      %{text: "The copy has no build and no dependencies of yours", tone: :dim, id: nil},
      %{text: "A commit that cannot be prepared is skipped", tone: :dim, id: nil}
    ]
  end

  defp placeholder(:command), do: "a command, as in a terminal…"
  defp placeholder(:prepare), do: "a command that prepares it…"

  defp rows(%{side: side, filter: filter, last: last}, mix?) do
    typed = String.trim(filter)
    known = Enum.uniq(for({text, note} <- known(side, last, mix?), text != "", do: {text, note}))

    suggested =
      for {text, note} <- Enum.uniq_by(known, &elem(&1, 0)),
          String.contains?(text, typed) and text != typed,
          do: row({:suggested, text}, text, note)

    cond do
      typed != "" -> [row({:typed, typed}, typed, "as typed") | suggested]
      side == :command -> suggested
      last not in [nil, ""] or mix? -> suggested ++ [nothing()]
      true -> [nothing()]
    end
  end

  defp known(side, last, mix?) do
    if(last, do: [{last, "the last one"}], else: []) ++
      cond do
        not mix? -> []
        side == :command -> [{"mix test", "the project's tests"}]
        side == :prepare -> [{"mix deps.get && mix compile", "what a Mix project needs"}]
      end
  end

  defp nothing, do: row(:nothing, "Nothing", "run the command at once")

  defp row(id, label, note) do
    %{
      id: id,
      label: DisplayText.visible(label),
      sublabel: nil,
      depth: 0,
      kind: :leaf,
      badge: nil,
      trailing: [%{text: note, tone: :dim}],
      marker: nil,
      struck?: false,
      check: nil,
      actions: []
    }
  end

  @doc "The question before it runs, with both in full: `{title, message}`."
  def consent(command, prepare, folder) do
    first = if prepare == "", do: "", else: "#{DisplayText.visible(prepare)}\n\nand then\n\n"

    {"Run this at each step?",
     first <>
       DisplayText.visible(command) <>
       "\n\nThey are run by the shell, as you, in #{DisplayText.visible(folder)}, once for each " <>
       "commit that is tested. What they do outside that folder is not undone."}
  end
end
