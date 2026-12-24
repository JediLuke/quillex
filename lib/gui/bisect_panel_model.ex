defmodule Quillex.GUI.BisectPanelModel do
  @moduledoc """
  What the panel of a bisect shows: the model `ScenicWidgets.RowPane` draws, made
  of a `Quillex.RadixCache.BisectStore` snapshot. Pure.

  A row's id is its commit's. What is known of a commit is said in words at the
  right of its row, for whoever does not see the colours.
  """

  alias Quillex.GUI.ChangesPaneModel
  alias Quillex.VCS.Bisect
  alias ScenicWidgets.DisplayText

  @doc """
  `:columns` is how many of the small characters a line holds, `:shown` the
  revision that is compared now, as `VcsStore` was given it, `:now` what the ages
  are counted from.
  """
  def build(%{session: %Bisect{} = session} = view, opts) do
    now = Keyword.fetch!(opts, :now)
    # The rows have a scroll bar beside them.
    columns = Keyword.fetch!(opts, :columns) - 1

    %{
      rows: Enum.map(session.commits, &row(&1, session, now, columns)),
      selected_id: shown(session, Keyword.fetch!(opts, :shown)),
      busy?: view.doing != nil,
      header: %{
        lines:
          [%{text: title(view), tone: :heading, id: nil}] ++
            about(view) ++ folder(session, Keyword.fetch!(opts, :columns)),
        close?: true,
        filter: nil,
        buttons: [],
        actions: actions(view)
      },
      empty:
        if(session.commits == [],
          do: %{text: "It has not been told both a good and a bad commit yet.", action: nil}
        )
    }
  end

  defp title(%{phase: :offered}), do: "This bisect has not finished"
  defp title(%{phase: :watching}), do: "A bisect in a terminal"
  defp title(%{session: %{result: {:found, _}}}), do: "First bad commit"
  defp title(%{session: %{result: {:one_of, _}}}), do: "Nothing left to test"
  defp title(%{session: session}), do: "Bisect, step #{Bisect.step(session)}"

  # Below the first line, which has the room of the cross less.
  defp about(%{phase: phase, session: session} = view) do
    [question(session)] ++
      left(session) ++
      run(view) ++
      if(phase == :watching, do: [line("Answer it there: here it is only shown", :dim)], else: [])
  end

  defp question(%{result: {:found, id}} = session), do: commit(session, id, :bad)

  defp question(%{result: {:one_of, ids}}),
    do: line("It is one of #{length(ids)}: the others were skipped", :text)

  defp question(%{current: nil}), do: line("Waiting for a good and a bad commit", :dim)
  defp question(%{current: id} = session), do: commit(session, id, :text)

  defp commit(session, id, tone) do
    # In a terminal any commit can be checked out while it goes on.
    case Bisect.commit(session, id) do
      nil -> line("Another commit is checked out", :dim)
      %{revision: revision} -> line("#{revision.short} #{shown_text(revision.subject)}", tone)
    end
  end

  defp left(%{result: nil, current: current} = session) when current != nil do
    steps = Bisect.steps_left(session)
    steps = "about #{steps} #{if steps == 1, do: "step", else: "steps"} left"
    [line("#{Bisect.suspects(session)} commits it can be, #{steps}", :dim)]
  end

  defp left(_over_or_not_begun), do: []

  defp run(%{run: nil}), do: []
  defp run(%{phase: phase}) when phase != :going, do: []

  defp run(%{run: %{state: :running, command: command}}),
    do: [line("Running  #{shown_text(command)}", :changed)]

  defp run(%{run: %{state: :cancelled}}), do: [line("The command was cancelled", :warning)]
  defp run(%{run: %{state: {:failed, message}}}), do: [line(message, :warning)]
  defp run(%{run: %{state: :done}}), do: []

  # Where to go to try it. Its end is what tells it from others; a click copies
  # the whole.
  defp folder(%{folder: folder}, columns) do
    text = "In " <> shown_text(folder)
    size = String.length(text)

    text =
      if size > columns, do: "…" <> String.slice(text, size - columns + 1, columns), else: text

    [line(text, :dim, :copy_folder)]
  end

  defp line(text, tone, id \\ nil), do: %{text: text, tone: tone, id: id}

  # ── What can be done ──

  defp actions(%{phase: :watching}), do: []

  defp actions(%{phase: :offered, doing: doing}) do
    [
      action(:resume, "Resume", doing == nil, "Go on where it was"),
      action(:stop, "Stop", doing == nil, "End it and delete the copy; its answers are kept")
    ]
  end

  defp actions(%{phase: :going, session: session, doing: doing, run: run}) do
    running? = match?(%{state: :running}, run)
    free? = doing == nil and not running?
    asked? = free? and session.result == nil
    stop? = doing == nil or running?

    [
      action(:good, "Good", asked?, "It works in this commit (g)", :good),
      action(:bad, "Bad", asked?, "It is broken in this commit (b)", :bad),
      action(:skip, "Skip", asked?, "This commit cannot be judged (s)")
    ] ++
      if(match?({:found, _}, session.result),
        do: [action(:copy_id, "Copy Id", true, "Copy the whole id of the first bad commit")],
        else: []
      ) ++
      [action(:undo, "Undo", free? and session.answers != [], "Take back the last answer (u)")] ++
      cond do
        running? ->
          [action(:cancel_run, "Cancel Run", doing == nil, "Stop the command, not the bisect")]

        session.result == nil ->
          [action(:run, "Run…", free?, "Let a command answer at each step")]

        true ->
          []
      end ++
      if(run != nil, do: [action(:output, "Output", true, "What the command printed")], else: []) ++
      [action(:stop, "Stop", stop?, "End it and delete the copy; its answers are kept")]
  end

  defp action(id, label, enabled?, tooltip, tone \\ :text),
    do: %{id: id, label: label, tone: tone, enabled?: enabled?, tooltip: tooltip}

  # ── The commits ──

  # In use is a short name; a comparison of the user's own is with none of these.
  defp shown(session, shown) do
    Enum.find_value(session.commits, fn %{revision: revision} ->
      revision.short == shown && revision.id
    end)
  end

  defp row(%{revision: revision, state: state}, session, now, columns) do
    %{
      id: revision.id,
      label: shown_text(revision.subject),
      sublabel: by(revision, ago(revision, now), columns),
      depth: 0,
      kind: :leaf,
      badge: nil,
      trailing: mark(state, revision.id, session.result),
      marker: if(state in [:current, :culprit], do: :dot),
      struck?: false,
      check: nil,
      actions: []
    }
  end

  defp mark(:bad, id, {:one_of, ids}),
    do: said(if(id in ids, do: "bad, or first bad", else: "bad"), :bad)

  defp mark(:good, _id, _result), do: said("good", :good)
  defp mark(:bad, _id, _result), do: said("bad", :bad)
  defp mark(:skipped, _id, _result), do: said("skipped", :changed)
  defp mark(:current, _id, _result), do: said("testing", :text)
  defp mark(:culprit, _id, _result), do: said("first bad", :bad)
  defp mark(:before, _id, _result), do: said("before a good one", :dim)
  defp mark(:after, _id, _result), do: said("after a bad one", :dim)
  defp mark(:untested, _id, _result), do: []

  defp said(text, tone), do: [%{text: text, tone: tone}]

  defp ago(revision, now) do
    case ChangesPaneModel.age(revision.committed_at, now) do
      "just now" -> "just now"
      age -> age <> " ago"
    end
  end

  # If something has to go, it is the end of the author's name.
  defp by(revision, ago, columns) do
    author = shown_text(revision.author)
    room = max(columns - String.length("#{revision.short} ·  · #{ago}"), 1)

    author =
      if String.length(author) > room,
        do: String.slice(author, 0, room - 1) <> "…",
        else: author

    "#{revision.short} · #{author} · #{ago}"
  end

  defp shown_text(text),
    do: if(String.valid?(text), do: DisplayText.visible(text), else: inspect(text))
end
