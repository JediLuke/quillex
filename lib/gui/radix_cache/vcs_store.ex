defmodule Quillex.RadixCache.VcsStore do
  @moduledoc """
  The version control RadixCache store: what is being compared with what, and
  the files that differ, published as a full snapshot on the retained
  `:radix_vcs` source.

  It is idle until `enter/0`: no process has been started, no timer is running
  and nothing has been read. `leave/0` returns it to that.

  Speaks `Quillex.VCS` only; which system answers is not known here.

  ## Snapshot

      %{
        active?: boolean,                # is the mode on
        repo: Quillex.VCS.Repo | nil,
        availability: :unknown | :ok | :no_repository | {:unavailable, VCS.Error},
        capabilities: MapSet of atoms,
        status: Quillex.VCS.Status | nil,
        showing: :uncommitted | :branches, # which of the two the user has chosen
        over: nil | :commit | :step,     # what is on show in its place for now: a commit
                                         # that was opened, or what a bisect is at
        branches: %{base:, target:, mode:}, # the sides of Branches, on show or not
        comparison: %{
          base: revspec | nil,           # as chosen, or the default; nil: ask
          target: :working_copy | revspec,
          mode: :since_branching | :direct,        # the mode IN FORCE, see below
          left: VCS.Revision | nil,      # the revision really on the left
          right: VCS.Revision | nil,     # nil when the target is the working copy
          note: nil | {:no_common_ancestor | :shallow | :base_gone | :base_moved, map}
        },
        options: %{algorithm:, whitespace:, ignore_blank_lines:, intraline:,
                   collapse_unchanged:, change_marks:, renames:, include_untracked:},
        view: %{layout: :list | :tree, filter:, collapsed: MapSet,
                filter?: boolean,          # is there a field to filter with
                commit?: boolean,          # is the box to commit from always there
                sort: :path | :name | :status | :most_changed,
                show_unmodified?: boolean, # every file, see TreeStore
                opened: MapSet,            # folders of it with no change in them
                checklist?: boolean,       # are files ticked as reviewed at all
                hide_reviewed?: boolean},
        changes: [VCS.Change],           # every one; filtering is the pane's job
        totals: %{files:, added:, removed:},
        load: :idle | :loading | {:error, VCS.Error},
        selected: path | nil,
        area: :staged | :unstaged | nil, # which of its two entries is selected
        touched: MapSet of VCS.Change keys, # changed since they were last selected
        reviews: %{VCS.Change key => :reviewed | :changed},  # ticked; and changed since
        review_news: nil                 # what there is to say about a tick, or a commit
            | %{id: integer, ok?: boolean, message: String.t()},
        staging: nil                     # one list of changes
            | %{index: term},            # two, see below; differs once it has moved
        asking: nil | :stage | :unstage | :discard | :commit,  # waits for answer_trust/1
        writing: nil | the same | :undo_discard,
        outcome: nil                     # of the last write
            | %{id: integer, action:, ok?: boolean, kind: nil | VCS.Error kind,
                message: String.t(), detail: String.t()},
        undo: nil | %{label: String.t()},   # there is a discard to undo
        blame: %{pane: nil | :main | :base,   # whose lines it is shown beside
                 ignore_whitespace?: boolean, follow_moves?: boolean},
        back: nil | %{commit: VCS.Blame.Commit.t(),   # it is on show; see open_commit/3
                      to: %{base:, target:}},
        amend: nil | :loading | %{short: String.t(), message: String.t()},
        refs: nil                        # for a picker; see load_refs/0
            | :loading
            | {:ok, %{refs: [VCS.Ref], behind: %{name => commits},
                      default: name | nil}}     # the base when none is chosen
            | {:error, VCS.Error},
        refused: nil                     # a typed revision; see choose/2
            | %{side: :base | :target, revspec:, message:}
      }

  While `load` is `:loading`, `changes` and `comparison.left` are still the
  previous answer, for the pane to fade. Not when the target has just become
  the working copy: `changes` is then empty until the answer comes, for rows are
  opened as files, and those of two revisions may not be on disk.

  Uncommitted is the last commit against the working copy, in two steps: what is
  staged and what is not. Branches is any two revisions, or one and the working
  copy; choosing a side goes there, and each of the two is as it was left when it
  is shown again. HEAD against the working copy is Uncommitted however it is asked
  for: there are not two of it.

  When two histories share nothing, "since branching" has no meaning. The mode
  in the snapshot is then `:direct` and the note says why, so the comparison on
  screen is always the one named. The user's own choice is remembered and comes
  back with a base that allows it.
  """
  use GenServer

  alias Quillex.Diff.Options
  alias Quillex.RadixCache.{Sources, ViewStore}
  alias Quillex.Buffer
  alias Quillex.Buffer.{BufferManager, PathIdentity}
  alias Quillex.Files.{ExternalFileSync, TextFile}
  alias Quillex.VCS
  alias Quillex.VCS.{Change, Error, Reviews, Trust}

  @poll_ms 2_000

  @no_totals %{files: 0, added: 0, removed: 0}

  @no_comparison %{
    base: nil,
    target: :working_copy,
    mode: :since_branching,
    left: nil,
    right: nil,
    note: nil
  }

  @branches %{base: nil, target: :working_copy, mode: :since_branching}

  # As remember/1 has them: what compare_as/2 compares.
  @nothing_chosen %{select: {nil, nil}, blame: nil, over: nil, back: nil}
  @as_uncommitted Map.merge(@nothing_chosen, %{
                    showing: :uncommitted,
                    base: "HEAD",
                    target: :working_copy,
                    mode: :direct
                  })

  @uncommitted %{@no_comparison | base: "HEAD", mode: :direct}

  @initial %{
    active?: false,
    repo: nil,
    availability: :unknown,
    capabilities: MapSet.new(),
    status: nil,
    showing: :uncommitted,
    over: nil,
    branches: @branches,
    comparison: @uncommitted,
    options: %{
      algorithm: :patience,
      whitespace: :all,
      ignore_blank_lines: false,
      intraline: true,
      collapse_unchanged: false,
      # A character beside the number of each line that is different.
      change_marks: false,
      renames: true,
      include_untracked: true
    },
    view: %{
      layout: :tree,
      filter?: false,
      filter: "",
      commit?: false,
      sort: :path,
      collapsed: MapSet.new(),
      show_unmodified?: false,
      opened: MapSet.new(),
      checklist?: false,
      hide_reviewed?: false
    },
    changes: [],
    totals: @no_totals,
    load: :idle,
    selected: nil,
    area: nil,
    touched: MapSet.new(),
    reviews: %{},
    review_news: nil,
    staging: nil,
    asking: nil,
    writing: nil,
    outcome: nil,
    undo: nil,
    amend: nil,
    blame: %{pane: nil, ignore_whitespace?: false, follow_moves?: false},
    back: nil,
    refs: nil,
    refused: nil
  }

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  # ── Selectors ──

  @doc "The retained snapshot (instant ETS read)."
  def get_state, do: Scenic.PubSub.get(Sources.vcs())

  @doc "The snapshot before anything has happened."
  def initial, do: @initial

  # Setting => where it is kept in the snapshot.
  @saved %{
    vcs_algorithm: [:options, :algorithm],
    vcs_whitespace: [:options, :whitespace],
    vcs_ignore_blank_lines: [:options, :ignore_blank_lines],
    vcs_intraline: [:options, :intraline],
    vcs_collapse_unchanged: [:options, :collapse_unchanged],
    vcs_change_marks: [:options, :change_marks],
    vcs_include_untracked: [:options, :include_untracked],
    vcs_show_files_as: [:view, :layout],
    vcs_filter_files: [:view, :filter?],
    vcs_show_commit: [:view, :commit?],
    vcs_sort: [:view, :sort],
    vcs_show_unmodified: [:view, :show_unmodified?],
    vcs_review_checklist: [:view, :checklist?],
    vcs_showing: [:showing]
  }

  @doc """
  A snapshot's part of "Save Settings as Default": how the user likes to
  compare, and which branches, with the repository those are of: anywhere else
  they would be names of nothing.
  """
  def saved_settings(snapshot) do
    settings = Map.new(@saved, fn {setting, where} -> {setting, get_in(snapshot, where)} end)

    if snapshot.repo != nil and snapshot.branches != @branches,
      do: Map.put(settings, :vcs_branches, Map.put(snapshot.branches, :root, snapshot.repo.root)),
      else: settings
  end

  defp with_settings(snapshot, settings) do
    for {setting, where} <- @saved, is_map_key(settings, setting), reduce: snapshot do
      snapshot -> put_in(snapshot, where, settings[setting])
    end
  end

  @doc "The snapshot's options as the diff engine takes them."
  @spec diff_options(map()) :: Options.t()
  def diff_options(%{algorithm: _, whitespace: _, ignore_blank_lines: _, intraline: _} = options),
    do:
      struct!(
        Options,
        Map.take(options, [:algorithm, :whitespace, :ignore_blank_lines, :intraline])
      )

  # ── Actions (casts — never block the GUI) ──

  @doc "Turn the mode on for the project folder the file navigator shows."
  def enter, do: enter(ViewStore.get_state().file_nav_path)

  @doc "Turn the mode on for `folder`. A different folder starts a new comparison."
  def enter(folder) when is_binary(folder), do: GenServer.cast(__MODULE__, {:enter, folder})

  @doc "Turn the mode off: stop whatever is running, and the poll."
  def leave, do: GenServer.cast(__MODULE__, :leave)

  @doc "Show what is not committed yet, or the comparison of branches as it was left."
  def show(which) when which in [:uncommitted, :branches],
    do: GenServer.cast(__MODULE__, {:show, which})

  @doc "Compare against `revspec`; nil goes back to the repository's default."
  def set_base(revspec) when is_binary(revspec) or is_nil(revspec),
    do: GenServer.cast(__MODULE__, {:compare, %{base: revspec}})

  @doc "What is compared with the base: `:working_copy`, or a revspec."
  def set_target(target) when is_binary(target) or target == :working_copy,
    do: GenServer.cast(__MODULE__, {:compare, %{target: target}})

  @doc """
  As `set_base/1` (`:base`) or `set_target/1` (`:target`), for a name somebody
  typed: it is looked up first. One that names nothing changes nothing, and is
  in `refused` with the reason.
  """
  def choose(side, revspec) when side in [:base, :target] and is_binary(revspec),
    do: GenServer.cast(__MODULE__, {:choose, side, revspec})

  @doc "Whoever was choosing has stopped: no lookup may change anything now."
  def stop_choosing, do: GenServer.cast(__MODULE__, :stop_choosing)

  @doc "The base for the target and the target for the base. Not with the working copy."
  def swap_sides, do: GenServer.cast(__MODULE__, :swap_sides)

  @doc "Compare with the point the branch left the base, or with the base itself."
  def set_mode(mode) when mode in [:since_branching, :direct],
    do: GenServer.cast(__MODULE__, {:compare, %{mode: mode}})

  @doc """
  Set one of the snapshot's `options`. All but `:intraline`, `:collapse_unchanged`
  and `:change_marks`, which are how a file is drawn, compare again.
  """
  def set_option(option, value) do
    if not valid_option?(option, value),
      do: raise(ArgumentError, "not an option: #{inspect(option)}, #{inspect(value)}")

    GenServer.cast(__MODULE__, {:set_option, option, value})
  end

  defp valid_option?(:algorithm, value), do: value in Options.algorithms()
  defp valid_option?(:whitespace, value), do: value in Options.whitespace_choices()

  defp valid_option?(option, value)
       when option in [
              :ignore_blank_lines,
              :intraline,
              :collapse_unchanged,
              :change_marks,
              :renames,
              :include_untracked
            ],
       do: is_boolean(value)

  defp valid_option?(_option, _value), do: false

  @view_fields [
    :layout,
    :filter?,
    :filter,
    :commit?,
    :sort,
    :collapsed,
    :show_unmodified?,
    :opened,
    :checklist?,
    :hide_reviewed?
  ]

  @doc """
  Set one of the snapshot's `view` fields: how the list is drawn. What was typed in
  the filter field goes with the field.
  """
  def set_view(field, value) when field in @view_fields,
    do: GenServer.cast(__MODULE__, {:set_view, field, value})

  @doc """
  Have these folders of the list open, by their paths in the repository with a `/`
  after them, as another tree of the same files has them. One with a change in it is
  open too, and so is each part of the list.
  """
  def open_as(folders) when is_list(folders) do
    # The same folder has another id where the list is in two parts.
    ids = Enum.flat_map(folders, &[&1, {:unstaged, &1}])
    GenServer.cast(__MODULE__, {:open_as, MapSet.new(ids)})
  end

  @doc """
  Tick a file as reviewed as it is now, or take the tick away. Not a write to the
  repository: see `Quillex.VCS.Reviews`.
  """
  def review(%Change{} = change, reviewed?) when is_boolean(reviewed?),
    do: GenServer.cast(__MODULE__, {:review, change, reviewed?})

  @doc "Set one of the snapshot's `blame` fields. `Quillex.RadixCache.BlameStore` does the rest."
  def set_blame(:pane, pane) when pane in [nil, :main, :base],
    do: GenServer.cast(__MODULE__, {:set_blame, :pane, pane})

  def set_blame(option, on?)
      when option in [:ignore_whitespace?, :follow_moves?] and is_boolean(on?),
      do: GenServer.cast(__MODULE__, {:set_blame, option, on?})

  @doc """
  Compare a commit with the one before it, and show `path` of it. `blame` is the
  pane to show blame beside then. What was compared before is what `back/0` goes
  back to, a commit at a time.
  """
  def open_commit(%VCS.Blame.Commit{} = commit, path, blame)
      when is_binary(path) and blame in [nil, :main, :base],
      do: GenServer.cast(__MODULE__, {:open_commit, commit, path, blame})

  @doc "Compare again what was compared before the commit on show was opened."
  def back, do: GenServer.cast(__MODULE__, :back)

  @doc """
  What a bisect is at: compare these two directly, and show the first file of it.
  With nil that is over, and what the user compared before the first of them is
  compared again, unless they have chosen something else since.
  """
  def follow_step(%{base: base, target: target} = step)
      when is_binary(base) and is_binary(target),
      do: GenServer.cast(__MODULE__, {:follow_step, step})

  def follow_step(nil), do: GenServer.cast(__MODULE__, {:follow_step, nil})

  @doc """
  Show a file's comparison, by its path in the repository. nil shows none.
  Where what is staged is listed apart, `area` says which of the two.
  """
  def select(path, area \\ nil)
      when (is_binary(path) or is_nil(path)) and area in [nil, :staged, :unstaged],
      do: GenServer.cast(__MODULE__, {:select, path, area})

  @doc """
  Show no comparison any more, if `path`'s is the one that is shown. Whoever
  lets go of a file may be behind someone who has just chosen another.
  """
  def deselect(path) when is_binary(path), do: GenServer.cast(__MODULE__, {:deselect, path})

  @doc """
  Read the names there are to compare with into `refs`, with how many commits
  behind HEAD each branch it contains is. Read again every time: they move.
  """
  def load_refs, do: GenServer.cast(__MODULE__, :load_refs)

  @doc "Compare again now. Does nothing while the mode is off."
  def refresh, do: GenServer.cast(__MODULE__, :refresh)

  @doc """
  As `refresh/0`, for when a file may have changed and nobody asked: nothing is
  published unless the answer is another one, so the list does not flicker.
  """
  def look_again, do: GenServer.cast(__MODULE__, :look_again)

  # ── Writing: one at a time, in the order they were asked for ──

  @doc "Stage whole files, or part of one: see `t:Quillex.VCS.what/0`."
  def stage(what), do: write({:stage, what})

  @doc "Take whole files, or part of one, out of what is staged."
  def unstage(what), do: write({:unstage, what})

  @doc "Throw away what is not staged. Whoever calls this has asked the user."
  def discard(what), do: write({:discard, what})

  @doc """
  Is all of it saved, so that it can be staged or discarded? Looked at again when
  it is; this is for not asking the user about what would then be refused.
  """
  def check_saved(what, kind) when kind in [:stage, :discard],
    do: check_saved(get_state().repo, what, kind)

  @doc "Put back what the last discard threw away, if nothing was done there since."
  def undo_discard, do: write({:undo_discard, :last})

  @doc "Commit what is staged, or, after `set_amend/1`, commit it with the last commit's."
  def commit(message) when is_binary(message), do: write({:commit, message})

  defp write(action), do: GenServer.cast(__MODULE__, {:write, action})

  @doc """
  The answer to `asking`, may Quillex write to this repository: with true what
  was asked for is done and it is never asked again, with false it is dropped.
  """
  def answer_trust(allowed?) when is_boolean(allowed?),
    do: GenServer.cast(__MODULE__, {:answer_trust, allowed?})

  @doc "Is the next commit to take the place of the last? Its message is read into `amend`."
  def set_amend(amend?) when is_boolean(amend?),
    do: GenServer.cast(__MODULE__, {:set_amend, amend?})

  @doc """
  Keep a commit message while it is written, for when the box it is in comes
  back. Not in the snapshot: nobody is told of every key.
  """
  def put_draft(text) when is_binary(text), do: GenServer.cast(__MODULE__, {:put_draft, text})
  def draft, do: GenServer.call(__MODULE__, :draft)

  @doc "Synchronous heartbeat: returns once every earlier cast has been processed."
  def sync, do: GenServer.call(__MODULE__, :sync)

  @doc "Block until nothing is being compared or read (tests)."
  def await_idle(timeout \\ 5_000), do: GenServer.call(__MODULE__, :await_idle, timeout)

  # ── GenServer ──

  @impl true
  def init(:ok) do
    Scenic.PubSub.register(Sources.vcs())
    settings = Quillex.SettingsFile.load()
    saved_branches = settings[:vcs_branches]
    {view, kept} = @initial |> with_settings(settings) |> begin(nil, saved_branches)
    Scenic.PubSub.publish(Sources.vcs(), view)

    {:ok,
     %{
       view: view,
       folder: nil,
       # The mode asked for, which a missing common ancestor can override.
       mode: view.comparison.mode,
       # Uncommitted and Branches as they were left, the one on show excepted.
       kept: kept,
       # The branches that were compared in the repository at `root`, or nil.
       saved_branches: saved_branches,
       task: nil,
       refs_task: nil,
       # The name being looked up: {side, revspec, task}.
       choice: nil,
       # The write that is being made, {action, task}, and those after it.
       writing: nil,
       queue: [],
       # What waits for answer_trust/1.
       asked_for: nil,
       # The files as they were before the last discard, for undo_discard/0.
       discards: [],
       amend_task: nil,
       draft: "",
       # The commit being looked up: {commit, path, blame, task}; and what was
       # compared before each one that was opened, the latest first.
       opening: nil,
       before: [],
       # What was compared before a bisect's first step, while one is shown.
       before_steps: nil,
       # {path, area} to select once the list it is in is here, or :first.
       select_then: nil,
       # What the running task was asked, and what the list on show answers.
       request: nil,
       answered: nil,
       fingerprint: nil,
       poll: nil,
       waiters: []
     }}
  end

  @impl true
  def handle_call(:sync, _from, state), do: {:reply, :ok, state}

  def handle_call(:draft, _from, state), do: {:reply, state.draft, state}

  def handle_call(
        :await_idle,
        _from,
        %{
          task: nil,
          refs_task: nil,
          choice: nil,
          writing: nil,
          amend_task: nil,
          opening: nil
        } = state
      ),
      do: {:reply, :ok, state}

  def handle_call(:await_idle, from, state),
    do: {:noreply, %{state | waiters: [from | state.waiters]}}

  @impl true
  def handle_cast({:enter, folder}, state) do
    state = if folder == state.folder, do: state, else: start_over(state, folder)

    {:noreply, state |> put_view(%{active?: true}) |> schedule_poll() |> run()}
  end

  # What is being written, and what waits behind it, is done all the same.
  def handle_cast(:leave, state) do
    state =
      state
      |> cancel_task()
      |> cancel_refs()
      |> cancel_choice()
      |> cancel_amend()
      |> cancel_opening()
      |> cancel_poll()
      |> Map.put(:asked_for, nil)
      |> to_the_first()
      |> Map.put(:select_then, nil)

    {:noreply,
     state
     |> put_view(%{
       active?: false,
       load: :idle,
       selected: nil,
       area: nil,
       touched: MapSet.new(),
       asking: nil,
       amend: nil,
       blame: %{state.view.blame | pane: nil},
       refs: nil,
       refused: nil
     })
     |> publish()
     |> notify_waiters()}
  end

  def handle_cast({:show, which}, state) do
    state = state |> cancel_opening() |> to_the_first()

    if state.view.showing == which,
      do: {:noreply, run_or_publish(state)},
      else: {:noreply, state |> keep() |> compare_as(state.kept[which]) |> run_or_publish()}
  end

  # Whoever chooses what to compare is not on the way back from a commit any more,
  # nor at a commit of a bisect: it stays when that ends.
  def handle_cast({:compare, chosen}, %{view: %{over: over}} = state) when over != nil,
    do: handle_cast({:compare, chosen}, state |> to_the_first() |> Map.put(:select_then, nil))

  def handle_cast({:compare, chosen}, %{view: view} = state) do
    branches = Map.merge(view.branches, chosen)

    cond do
      not is_map_key(chosen, :mode) and uncommitted?(branches) ->
        handle_cast({:show, :uncommitted}, tell_uncommitted(state))

      view.showing == :uncommitted ->
        state = keep(state)
        as = Map.merge(state.kept.branches, branches)
        {:noreply, state |> compare_as(as) |> run_or_publish()}

      true ->
        {:noreply, state |> compare_branches(branches) |> run_or_publish()}
    end
  end

  # Nothing to look it up in.
  def handle_cast({:choose, _side, _revspec}, %{view: %{repo: nil}} = state),
    do: {:noreply, state}

  def handle_cast({:choose, side, revspec}, %{view: %{repo: repo}} = state) do
    state = cancel_choice(state)

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        repo.impl.resolve(repo, revspec)
      end)

    {:noreply, %{state | choice: {side, revspec, task}} |> put_view(%{refused: nil}) |> publish()}
  end

  def handle_cast(:stop_choosing, %{choice: nil, view: %{refused: nil}} = state),
    do: {:noreply, state}

  def handle_cast(:stop_choosing, state),
    do:
      {:noreply,
       state |> cancel_choice() |> put_view(%{refused: nil}) |> publish() |> notify_waiters()}

  def handle_cast(
        :swap_sides,
        %{view: %{showing: :branches, over: nil, comparison: %{base: base, target: target}}} =
          state
      )
      when is_binary(base) and is_binary(target),
      do: handle_cast({:compare, %{base: target, target: base}}, state)

  # The working copy is no base for anything.
  def handle_cast(:swap_sides, state), do: {:noreply, state}

  def handle_cast({:set_option, option, value}, state) do
    unchanged? = Map.fetch!(state.view.options, option) == value
    state = put_view(state, %{options: Map.put(state.view.options, option, value)})

    cond do
      unchanged? -> {:noreply, state}
      # Drawn differently, compared the same.
      option in [:intraline, :collapse_unchanged, :change_marks] -> {:noreply, publish(state)}
      true -> {:noreply, run_or_publish(state)}
    end
  end

  # Ticks are read only while there are any to show.
  def handle_cast({:set_view, :checklist?, on?}, state) do
    view = %{state.view.view | checklist?: on?}
    {:noreply, state |> put_view(%{view: view, reviews: %{}}) |> run_or_publish()}
  end

  def handle_cast({:set_view, :filter?, false}, state) do
    view = %{state.view.view | filter?: false, filter: ""}
    {:noreply, state |> put_view(%{view: view}) |> publish()}
  end

  def handle_cast({:open_as, folders}, state) do
    view = %{state.view.view | opened: folders, collapsed: MapSet.new()}
    {:noreply, state |> put_view(%{view: view}) |> publish()}
  end

  def handle_cast({:set_view, field, value}, state),
    do: {:noreply, state |> put_view(%{view: %{state.view.view | field => value}}) |> publish()}

  def handle_cast({:review, _change, _reviewed?}, %{view: %{repo: nil}} = state),
    do: {:noreply, state}

  # Done here and now: it is one file read, and one small one written. A list on
  # its way was made with the ticks there were, so it is made again.
  def handle_cast({:review, change, reviewed?}, %{view: %{repo: repo} = view} = state) do
    disk? = on_disk?(view.comparison, change)

    with true <- Reviews.tickable?(change),
         :ok <- if(reviewed? and disk?, do: check_seen(repo, change), else: :ok),
         :ok <- Reviews.mark(repo.root, change, reviewed?, disk?) do
      reviews =
        if reviewed?,
          do: Map.put(view.reviews, Change.key(change), :reviewed),
          else: Map.delete(view.reviews, Change.key(change))

      state = put_view(state, %{reviews: reviews})
      {:noreply, publish(if(state.task, do: start_task(state), else: state))}
    else
      false -> {:noreply, state}
      {:error, error} -> {:noreply, state |> put_review_news(false, error.message) |> publish()}
    end
  end

  def handle_cast({:set_blame, _field, _value}, %{view: %{active?: false}} = state),
    do: {:noreply, state}

  def handle_cast({:set_blame, field, value}, state),
    do: {:noreply, state |> put_view(%{blame: %{state.view.blame | field => value}}) |> publish()}

  def handle_cast({:open_commit, commit, path, blame}, %{view: %{active?: true}} = state) do
    state = cancel_opening(state)
    repo = state.view.repo

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        repo.impl.resolve(repo, commit.id <> "^")
      end)

    {:noreply, %{state | opening: {commit, path, blame, task}}}
  end

  def handle_cast({:open_commit, _commit, _path, _blame}, state), do: {:noreply, state}

  def handle_cast(:back, %{before: []} = state), do: {:noreply, state}

  def handle_cast(:back, %{before: [last | before]} = state) do
    state = cancel_opening(state)
    {:noreply, %{state | before: before} |> compare_as(last) |> run()}
  end

  def handle_cast({:follow_step, nil}, %{before_steps: nil} = state), do: {:noreply, state}

  def handle_cast({:follow_step, nil}, state),
    do:
      {:noreply,
       state
       |> cancel_opening()
       |> to_the_first()
       |> Map.put(:select_then, nil)
       |> run_or_publish()}

  def handle_cast({:follow_step, _step}, %{view: %{active?: false}} = state),
    do: {:noreply, state}

  def handle_cast({:follow_step, step}, state) do
    state = state |> cancel_opening() |> remember()
    before_steps = state.before_steps || List.last(state.before)

    as = %{
      base: step.base,
      target: step.target,
      mode: :direct,
      select: :first,
      blame: state.view.blame.pane,
      showing: state.view.showing,
      over: :step,
      back: nil
    }

    {:noreply, %{state | before: [], before_steps: before_steps} |> compare_as(as) |> run()}
  end

  def handle_cast({:select, path, area}, state) do
    state = %{state | select_then: nil}
    area = if state.view.staging != nil and path != nil, do: area || :unstaged
    touched = MapSet.delete(state.view.touched, {area, path})
    view = %{selected: path, area: area, touched: touched}
    {:noreply, state |> put_view(view) |> publish()}
  end

  def handle_cast({:deselect, path}, %{view: %{selected: path}} = state),
    do: {:noreply, state |> put_view(%{selected: nil, area: nil}) |> publish()}

  def handle_cast({:deselect, _path}, state), do: {:noreply, state}

  def handle_cast(:load_refs, %{view: %{active?: true, repo: %VCS.Repo{} = repo}} = state) do
    head = state.view.status && state.view.status.head
    state = cancel_refs(state)

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn -> read_refs(repo, head) end)

    {:noreply, %{state | refs_task: task} |> put_view(%{refs: :loading}) |> publish()}
  end

  # Nothing to read them from.
  def handle_cast(:load_refs, state), do: {:noreply, state}

  # Nothing to write to, or a system that has no index.
  def handle_cast({:write, _action}, %{view: %{repo: nil}} = state), do: {:noreply, state}

  def handle_cast({:write, {kind, _} = action}, %{view: %{repo: repo}} = state) do
    true = MapSet.member?(state.view.capabilities, :staging)

    if Trust.trusted?(repo.root),
      do: {:noreply, enqueue(state, action)},
      else: {:noreply, %{state | asked_for: action} |> put_view(%{asking: kind}) |> publish()}
  end

  def handle_cast({:answer_trust, _allowed?}, %{asked_for: nil} = state), do: {:noreply, state}

  def handle_cast({:answer_trust, allowed?}, %{asked_for: action, view: %{repo: repo}} = state) do
    state = put_view(%{state | asked_for: nil}, %{asking: nil})

    if allowed? do
      :ok = Trust.trust(repo.root)
      {:noreply, enqueue(state, action)}
    else
      {:noreply, publish(state)}
    end
  end

  def handle_cast({:put_draft, text}, state), do: {:noreply, %{state | draft: text}}

  def handle_cast({:set_amend, false}, state),
    do: {:noreply, state |> cancel_amend() |> put_view(%{amend: nil}) |> publish()}

  def handle_cast({:set_amend, true}, %{view: %{status: %{head: %{} = head}}} = state) do
    repo = state.view.repo
    state = cancel_amend(state)

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        with {:ok, message} <- repo.impl.last_message(repo),
             do: {:ok, %{short: head.short, message: String.trim_trailing(message)}}
      end)

    {:noreply, %{state | amend_task: task} |> put_view(%{amend: :loading}) |> publish()}
  end

  # There is no commit yet.
  def handle_cast({:set_amend, true}, state), do: {:noreply, state}

  def handle_cast(:refresh, %{view: %{active?: false}} = state), do: {:noreply, state}
  def handle_cast(:refresh, state), do: {:noreply, run(state)}

  def handle_cast(:look_again, %{view: %{active?: false}} = state), do: {:noreply, state}
  # Whoever is waiting for the running comparison is still waiting for this one.
  def handle_cast(:look_again, %{view: %{load: :loading}} = state), do: {:noreply, run(state)}
  def handle_cast(:look_again, state), do: {:noreply, start_task(state)}

  @impl true
  def handle_info({:poll, ref}, %{poll: ref} = state) do
    state = schedule_poll(state)
    {:noreply, if(moved?(state), do: run(state), else: state)}
  end

  def handle_info({:poll, _stale}, state), do: {:noreply, state}

  # The comparison finished. Only the current one is published: a superseded
  # task's answer belongs to a question nobody is asking any more.
  def handle_info({ref, result}, %{task: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])

    before = state.view
    state = put_answer(%{state | task: nil}, result)
    state = if state.view == before, do: state, else: publish(state)
    {:noreply, notify_waiters(state)}
  end

  def handle_info({ref, result}, %{refs_task: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])

    {:noreply,
     %{state | refs_task: nil} |> put_view(%{refs: result}) |> publish() |> notify_waiters()}
  end

  def handle_info({ref, result}, %{choice: {side, revspec, %Task{ref: ref}}} = state) do
    Process.demonitor(ref, [:flush])
    state = %{state | choice: nil}

    case result do
      {:ok, _revision} -> handle_cast({:compare, %{side => revspec}}, state)
      {:error, %Error{} = error} -> {:noreply, refuse(state, side, revspec, error)}
    end
  end

  def handle_info({ref, result}, %{writing: {action, %Task{ref: ref}}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, written(state, action, result)}
  end

  def handle_info({ref, result}, %{amend_task: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    state = %{state | amend_task: nil}

    state =
      case result do
        {:ok, last} -> put_view(state, %{amend: last})
        {:error, error} -> state |> put_view(%{amend: nil}) |> put_outcome(:commit, error)
      end

    {:noreply, state |> publish() |> notify_waiters()}
  end

  def handle_info({ref, result}, %{opening: {commit, path, blame, %Task{ref: ref}}} = state) do
    Process.demonitor(ref, [:flush])
    state = %{state | opening: nil}

    case result do
      {:ok, _parent} ->
        state = remember(state)
        to = Map.take(hd(state.before), [:base, :target, :showing, :over])
        as = commit |> of_commit(path, blame, to) |> Map.put(:showing, state.view.showing)
        {:noreply, state |> compare_as(as) |> run()}

      {:error, %Error{kind: :bad_revision}} ->
        {:noreply, tell(state, nothing_before(state.view.status, commit))}

      {:error, %Error{message: message}} ->
        {:noreply, tell(state, message)}
    end
  end

  def handle_info({ref, _late_result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task: %Task{ref: ref}} = state) do
    state = put_error(%{state | task: nil}, crash(reason))
    {:noreply, state |> publish() |> notify_waiters()}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{refs_task: %Task{ref: ref}} = state) do
    state = put_view(%{state | refs_task: nil}, %{refs: {:error, crash(reason)}})
    {:noreply, state |> publish() |> notify_waiters()}
  end

  def handle_info(
        {:DOWN, ref, :process, _pid, reason},
        %{choice: {side, revspec, %Task{ref: ref}}} = state
      ),
      do: {:noreply, refuse(%{state | choice: nil}, side, revspec, crash(reason))}

  def handle_info(
        {:DOWN, ref, :process, _pid, reason},
        %{writing: {action, %Task{ref: ref}}} = state
      ),
      do: {:noreply, written(state, action, {:error, crash(reason)})}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{amend_task: %Task{ref: ref}} = state) do
    state = %{state | amend_task: nil} |> put_view(%{amend: nil})
    {:noreply, state |> put_outcome(:commit, crash(reason)) |> publish() |> notify_waiters()}
  end

  def handle_info(
        {:DOWN, ref, :process, _pid, reason},
        %{opening: {_commit, _path, _blame, %Task{ref: ref}}} = state
      ),
      do: {:noreply, tell(%{state | opening: nil}, crash(reason).message)}

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}

  # ── A commit, and the way back from it ──

  defp of_commit(commit, path, blame, to) do
    %{
      base: commit.short <> "^",
      target: commit.short,
      mode: :direct,
      select: {path, nil},
      blame: blame,
      over: :commit,
      back: %{commit: commit, to: to}
    }
  end

  # What is compared now, for compare_as/2 to compare again.
  defp remember(state), do: %{state | before: [now(state) | state.before]}

  defp now(%{view: view} = state) do
    %{
      showing: view.showing,
      base: view.comparison.base,
      target: view.comparison.target,
      mode: state.mode,
      select: {view.selected, view.area},
      blame: view.blame.pane,
      over: view.over,
      back: view.back
    }
  end

  # ── Uncommitted and Branches ──

  # Whichever is on show is left as it is now, for show/1 to come back to. A base
  # that was found and not chosen is found again.
  defp keep(%{view: view} = state) do
    as = Map.merge(now(state), if(view.showing == :branches, do: view.branches, else: %{}))
    %{state | kept: Map.put(state.kept, view.showing, as)}
  end

  # The snapshot to begin with in a folder, and what is kept of the other view.
  defp begin(view, folder, saved) do
    branches =
      if saved != nil and within?(folder, saved.root),
        do: Map.delete(saved, :root),
        else: @branches

    kept = %{
      uncommitted: @as_uncommitted,
      branches: @nothing_chosen |> Map.merge(branches) |> Map.put(:showing, :branches)
    }

    as = kept[view.showing]
    comparison = %{@no_comparison | base: as.base, target: as.target, mode: as.mode}
    {%{view | branches: branches, comparison: comparison}, kept}
  end

  defp within?(nil, _root), do: false
  defp within?(folder, root), do: String.starts_with?(folder <> "/", root <> "/")

  # The last commit, by a name that always means it. That of the branch one is on
  # may be the first half of another question, whose other side comes next: there
  # the list leads to Uncommitted, and nothing is switched.
  defp uncommitted?(%{target: :working_copy, base: base}), do: base in ["HEAD", "@"]
  defp uncommitted?(_sides), do: false

  defp tell_uncommitted(%{view: %{showing: :branches, active?: true}} = state),
    do: put_review_news(state, true, "What is new since the last commit is under Uncommitted")

  defp tell_uncommitted(state), do: state

  defp compare_branches(state, branches) do
    before = state.view.comparison
    comparison = Map.merge(before, branches)

    # One that was found is that one still.
    comparison =
      if branches.base == nil and state.view.branches.base == nil,
        do: %{comparison | base: before.base},
        else: comparison

    changes =
      if comparison.target == :working_copy and before.target != :working_copy,
        do: %{changes: [], totals: @no_totals},
        else: %{}

    %{state | mode: branches.mode}
    |> put_view(Map.merge(changes, %{comparison: comparison, branches: branches}))
  end

  # The file is chosen once the list is there: of the comparison that is still on
  # show it would be another thing, and maybe nothing. Rows of a working copy are
  # opened as files, so none are left of the commit's.
  defp compare_as(state, as) do
    comparison = %{state.view.comparison | base: as.base, target: as.target, mode: as.mode}

    {comparison, changes} =
      if as.target == :working_copy,
        do:
          {%{comparison | left: nil, right: nil, note: nil}, %{changes: [], totals: @no_totals}},
        else: {comparison, %{}}

    %{state | mode: as.mode, select_then: as.select}
    |> put_view(changes)
    |> put_view(%{
      showing: as.showing,
      over: as.over,
      branches: branches_of(as, state.view.branches),
      comparison: comparison,
      blame: %{state.view.blame | pane: as.blame},
      back: as.back
    })
  end

  defp branches_of(%{showing: :branches, over: nil} = as, _branches),
    do: Map.take(as, [:base, :target, :mode])

  defp branches_of(_as, branches), do: branches

  # Left while a commit is on show, it is what the user had chosen that is
  # compared the next time.
  defp to_the_first(%{before_steps: %{} = first} = state),
    do: to_the_first(%{state | before_steps: nil, before: [first]})

  defp to_the_first(%{before: []} = state), do: state

  defp to_the_first(%{before: before} = state) do
    compare_as(%{state | before: []}, List.last(before))
  end

  defp nothing_before(%{shallow?: true}, commit),
    do: "What was before #{commit.short} is not in this shallow clone"

  defp nothing_before(_status, commit),
    do: "#{commit.short} is the first commit: there is nothing before it"

  defp tell(state, message),
    do: state |> put_review_news(false, message) |> publish() |> notify_waiters()

  # ── Writing ──

  defp enqueue(state, action),
    do: %{state | queue: state.queue ++ [{state.view.repo, action}]} |> write_next() |> publish()

  defp write_next(%{writing: nil, queue: [{repo, {kind, _} = action} | queue]} = state) do
    # Decided when its turn comes: what came before may have changed it.
    given = %{discards: state.discards, amend?: state.view.amend != nil}

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        perform(repo, action, given)
      end)

    put_view(%{state | writing: {{repo, action}, task}, queue: queue}, %{writing: kind})
  end

  # One is being made, or there are none.
  defp write_next(%{writing: nil} = state), do: put_view(state, %{writing: nil})
  defp write_next(state), do: state

  # Runs in the task. What is on disk and in the index is about to be changed
  # from what is on disk, and unsaved text is not there.
  defp perform(repo, {kind, what}, _given) when kind in [:stage, :discard] do
    with :ok <- check_saved(repo, what, kind),
         {:ok, done} <- answer(apply(repo.impl, kind, [repo, what])) do
      if kind == :discard, do: follow_files(repo, done)
      {:ok, done}
    end
  end

  defp perform(repo, {:unstage, what}, _given), do: answer(repo.impl.unstage(repo, what))

  # Asked for twice before the first had been done.
  defp perform(_repo, {:undo_discard, :last}, %{discards: []}),
    do: refused("There is no discard to undo")

  defp perform(repo, {:undo_discard, :last}, %{discards: discards}) do
    with {:ok, _} <- answer(repo.impl.undo_discard(repo, discards)) do
      ExternalFileSync.poll_now()
      {:ok, nil}
    end
  end

  defp perform(repo, {:commit, message}, %{amend?: amend?}),
    do: repo.impl.commit(repo, message, amend: amend?)

  defp answer(:ok), do: {:ok, nil}
  defp answer(found_or_failed), do: found_or_failed

  defp check_saved(repo, what, kind) do
    case Enum.find(paths(what), &open_in(repo, &1, fn ref -> ref.dirty? end)) do
      nil -> :ok
      path -> unsaved(path, if(kind == :stage, do: "staging", else: "discarding"))
    end
  end

  defp unsaved(path, before),
    do: refused("Save #{name(path)} before #{before} (the change shown includes unsaved text)")

  defp refused(message),
    do: {:error, %Error{kind: :refused, message: message, detail: message}}

  # What is ticked is the file on disk. If the editor has it open and shows
  # something else, that is not what was read: somebody wrote to it just now.
  defp check_seen(repo, change) do
    case open_in(repo, change.path, fn _any -> true end) do
      nil -> :ok
      %{dirty?: true} -> unsaved(change.path, "ticking it")
      ref -> check_shown(ref, Path.join(repo.root, change.path))
    end
  end

  defp check_shown(ref, path) do
    with {:ok, content} <- TextFile.read(path),
         {:ok, %{lines: shown}} <- Buffer.fetch(ref),
         {lines, _ending} when lines != shown <- TextFile.split(content) do
      ExternalFileSync.poll_now()
      refused("#{name(path)} has just changed; look at it again")
    else
      # The same; or gone from the disk or the editor, and then nothing is shown.
      _same_or_gone -> :ok
    end
  end

  defp on_disk?(comparison, change),
    do: comparison.target == :working_copy and change.area != :staged

  defp open_in(repo, path, which) do
    Enum.find(Buffer.list(), fn ref ->
      is_binary(ref.path) and which.(ref) and
        PathIdentity.same_file?(ref.path, Path.join(repo.root, path))
    end)
  end

  # Every open document of a file that was put back is that file again, and one
  # of a file that is gone has nothing left to be a document of. Its text is
  # safe, and undoing the discard brings back the file.
  defp follow_files(repo, discards) do
    for %{left: :absent, path: path} <- discards,
        ref = open_in(repo, path, fn _any -> true end),
        do: BufferManager.close_tab(ref)

    ExternalFileSync.poll_now()
  end

  defp paths({:files, changes}), do: Enum.map(changes, & &1.path)
  defp paths({:part, part}), do: [part.change.path]

  defp written(state, {repo, action}, result) do
    # Another project may have been opened since.
    here? = state.view.repo == repo
    state = %{state | writing: nil}
    state = if here?, do: put_written(state, action, result), else: state
    state = write_next(state)

    # Looked at again in any case: what was refused was out of date, perhaps.
    # What is listed otherwise now is the user's own doing, and no news.
    if here? and state.view.active?,
      do: run(%{state | answered: nil}),
      else: state |> publish() |> notify_waiters()
  end

  defp put_written(state, {kind, _}, {:error, %Error{} = error}),
    do: put_outcome(state, kind, error)

  defp put_written(state, {:discard, what}, {:ok, discards}) do
    gone? = Enum.any?(discards, &(&1.path == state.view.selected and &1.left == :absent))
    state = if gone?, do: put_view(state, %{selected: nil, area: nil}), else: state

    %{state | discards: discards}
    |> put_view(%{undo: %{label: names(what)}})
    |> put_outcome(:discard, "Discarded #{described(what)}")
  end

  defp put_written(state, {:undo_discard, :last}, {:ok, nil}) do
    message = "Put back #{state.view.undo.label}"

    %{state | discards: []}
    |> put_view(%{undo: nil})
    |> put_outcome(:undo_discard, message)
  end

  defp put_written(state, {:commit, _message}, {:ok, revision}) do
    replaced = if state.view.amend, do: " (was #{state.view.amend.short})", else: ""
    message = "Committed #{revision.short} #{revision.subject}#{replaced}"

    %{state | draft: ""}
    |> put_view(%{amend: nil})
    |> put_outcome(:commit, message)
  end

  defp put_written(state, {kind, what}, {:ok, nil}) when kind in [:stage, :unstage] do
    done = if kind == :stage, do: "Staged", else: "Unstaged"
    put_outcome(state, kind, "#{done} #{described(what)}")
  end

  defp put_outcome(state, action, %Error{} = error) do
    message = in_words(error)
    detail = if error.detail == "", do: message, else: error.detail
    outcome = %{ok?: false, kind: error.kind, message: message, detail: detail}
    put_view(state, %{outcome: Map.merge(outcome, %{id: next_id(), action: action})})
  end

  defp put_outcome(state, action, message) do
    outcome = %{id: next_id(), action: action, ok?: true, kind: nil, message: message, detail: ""}
    put_view(state, %{outcome: outcome})
  end

  defp next_id, do: System.unique_integer([:positive, :monotonic])

  defp in_words(%Error{kind: :locked}),
    do: "Another git command is running in this repository. Try again."

  defp in_words(%Error{kind: :stale_patch, message: message}), do: message <> ". Refreshed."
  defp in_words(%Error{kind: :commit_failed, message: message}), do: "Not committed: #{message}"
  defp in_words(%Error{message: message}), do: message

  defp described({:files, _} = what), do: names(what)
  defp described({:part, _} = what), do: "part of #{names(what)}"

  defp names({:files, [change]}), do: name(change.path)
  defp names({:files, changes}), do: "#{length(changes)} files"
  defp names({:part, part}), do: name(part.change.path)

  defp name(path), do: path |> Path.basename() |> String.replace_invalid()

  defp refuse(state, side, revspec, error) do
    state
    |> put_view(%{refused: %{side: side, revspec: revspec, message: error.message}})
    |> publish()
    |> notify_waiters()
  end

  defp crash(reason) do
    detail = Exception.format_exit(reason)
    [message | _] = String.split(detail, "\n", parts: 2)
    %Error{kind: :failed, message: message, detail: detail}
  end

  # Runs in the task. Before the first commit HEAD contains nothing.
  defp read_refs(repo, head) do
    with {:ok, refs} <- repo.impl.refs(repo),
         {:ok, behind} <- if(head, do: repo.impl.ancestors(repo), else: {:ok, %{}}),
         {:ok, default} <- base(%{base: nil, repo: repo}),
         do: {:ok, %{refs: refs, behind: behind, default: default}}
  end

  # ── Running a comparison ──

  defp run_or_publish(%{view: %{active?: true}} = state), do: run(state)
  defp run_or_publish(state), do: publish(state)

  defp run(state), do: state |> start_task() |> put_view(%{load: :loading}) |> publish()

  defp start_task(state) do
    state = cancel_task(state)

    request = %{
      folder: state.folder,
      repo: state.view.repo,
      base: state.view.comparison.base,
      target: state.view.comparison.target,
      mode: state.mode,
      options: state.view.options,
      checklist?: state.view.view.checklist?
    }

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn -> compare(request) end)

    %{state | task: task, request: request}
  end

  # Everything below here to `put_answer` runs in the task.

  defp compare(%{repo: nil} = request) do
    case VCS.detect(request.folder) do
      {:ok, repo} -> compare(%{request | repo: repo})
      :none -> :no_repository
      {:error, error} -> {:unavailable, error}
    end
  end

  defp compare(%{repo: repo} = request) do
    # Taken first: whatever moves while the rest is read shows at the next poll.
    fingerprint = repo.impl.fingerprint(repo)

    with {:ok, status} <- repo.impl.status(repo),
         {:ok, base} <- base(request),
         {:ok, comparison} <- sides(request, base, status),
         staging? = staging?(repo, comparison),
         {:ok, changes} <- changes(request, comparison, staging?),
         {:ok, comparison} <- moved_on(repo, comparison, changes),
         {:ok, reviews} <- reviews(request, comparison, changes) do
      {:ok,
       %{
         repo: repo,
         availability: :ok,
         capabilities: repo.impl.capabilities(repo),
         status: status,
         comparison: comparison,
         staging: if(staging?, do: %{index: fingerprint}),
         changes: changes,
         totals: totals(changes),
         reviews: reviews
       }, fingerprint}
    else
      {:error, error} -> {:error, repo, error}
    end
  end

  # Nobody asked, so nothing is read; what was ticked is still in its file.
  defp reviews(%{checklist?: false}, _comparison, _changes), do: {:ok, %{}}

  defp reviews(%{repo: repo}, comparison, changes) do
    with {:ok, reviews} <- Reviews.load(repo.root),
         do: {:ok, Reviews.states(repo.root, reviews, changes, &on_disk?(comparison, &1))}
  end

  defp base(%{base: nil, repo: repo}) do
    case repo.impl.default_base(repo) do
      :none -> {:ok, nil}
      found_or_failed -> found_or_failed
    end
  end

  defp base(%{base: chosen}), do: {:ok, chosen}

  # No base to compare with is something to ask the user, not an error.
  defp sides(request, nil, _status),
    do: {:ok, %{@no_comparison | target: request.target, mode: request.mode}}

  # Before the first commit there is none to compare with.
  defp sides(request, "HEAD", %{head: nil}),
    do: {:ok, %{@no_comparison | base: "HEAD", target: request.target, mode: request.mode}}

  defp sides(%{repo: repo} = request, base, status) do
    comparison = %{@no_comparison | base: base, target: request.target, mode: request.mode}

    case repo.impl.resolve(repo, base) do
      {:ok, revision} ->
        with {:ok, right} <- right(repo, request.target),
             do: left(repo, comparison, revision, right, status)

      {:error, %Error{kind: :bad_revision}} ->
        {:ok, %{comparison | note: {:base_gone, %{base: base}}}}

      {:error, _error} = error ->
        error
    end
  end

  defp right(_repo, :working_copy), do: {:ok, nil}
  defp right(repo, revspec), do: repo.impl.resolve(repo, revspec)

  defp left(_repo, %{mode: :direct} = comparison, base, right, _status),
    do: {:ok, %{comparison | left: base, right: right}}

  defp left(repo, %{mode: :since_branching} = comparison, base, right, status) do
    case fork_point(repo, base, right || status.head) do
      {:ok, fork} ->
        {:ok, %{comparison | left: fork, right: right}}

      :none ->
        reason = if status.shallow?, do: :shallow, else: :no_common_ancestor
        note = {reason, %{base: comparison.base, target: comparison.target}}
        {:ok, %{comparison | left: base, right: right, mode: :direct, note: note}}

      {:error, _error} = error ->
        error
    end
  end

  # Before the first commit there is no history to have branched from.
  defp fork_point(_repo, _base, nil), do: :none
  defp fork_point(repo, base, tip), do: repo.impl.fork_point(repo, base.id, tip.id)

  defp to(%{right: nil}), do: :working_copy
  defp to(%{right: right}), do: {:rev, right.id}

  # Against the last commit, and nothing else, what the working copy has is in
  # two steps: what is staged for the next one, and what is not. By that name:
  # a branch may have the same commit, and is still another thing to ask about.
  defp staging?(repo, comparison) do
    comparison.base == "HEAD" and comparison.target == :working_copy and
      comparison.left != nil and MapSet.member?(repo.impl.capabilities(repo), :staging)
  end

  defp changes(_request, %{left: nil}, _staging?), do: {:ok, []}

  defp changes(request, comparison, false),
    do: changes_between(request, {:rev, comparison.left.id}, to(comparison))

  defp changes(request, comparison, true) do
    with {:ok, staged} <- changes_between(request, {:rev, comparison.left.id}, :index),
         {:ok, unstaged} <- changes_between(request, :index, :working_copy),
         do: {:ok, in_area(staged, :staged) ++ in_area(unstaged, :unstaged)}
  end

  defp in_area(changes, area), do: Enum.map(changes, &%{&1 | area: area})

  defp changes_between(%{repo: repo, options: options}, from, to) do
    repo.impl.changes(repo, from, to,
      diff: diff_options(options),
      renames: options.renames,
      include_untracked: options.include_untracked
    )
  end

  # The base can have moved so far on since the branch left it that what it has
  # had for long is listed as this branch's doing (its work was squashed into the
  # base, say, or the base's history was written again). Then that is said.
  @far 200

  defp moved_on(repo, %{mode: :since_branching, left: left, note: nil} = comparison, changes)
       when left != nil do
    with {:ok, commits} when commits > 0 <-
           repo.impl.commits_since(repo, left.id, comparison.base),
         {:ok, files} <- repo.impl.count_files(repo, {:rev, comparison.base}, to(comparison)) do
      listed = Enum.count(changes, &(&1.status != :untracked))

      if commits > @far or files * 10 < listed do
        note = {:base_moved, %{base: comparison.base, commits: commits, files: files}}
        {:ok, %{comparison | note: note}}
      else
        {:ok, comparison}
      end
    else
      {:ok, 0} -> {:ok, comparison}
      {:error, _error} = error -> error
    end
  end

  defp moved_on(_repo, comparison, _changes), do: {:ok, comparison}

  # Files whose lines were not counted add nothing.
  defp totals(changes) do
    counted = Enum.reject(changes, &is_nil(&1.added))

    %{
      files: changes |> Enum.uniq_by(& &1.path) |> length(),
      added: Enum.sum_by(counted, & &1.added),
      removed: Enum.sum_by(counted, & &1.removed)
    }
  end

  # ── Taking the answer ──

  defp put_answer(%{select_then: :first} = state, {:ok, found, _fingerprint} = answer) do
    first =
      case found.changes do
        [change | _] -> {change.path, nil}
        # A merge can have done nothing itself.
        [] -> {nil, nil}
      end

    put_answer(%{state | select_then: first}, answer)
  end

  defp put_answer(%{select_then: {path, area}} = state, {:ok, _found, _fingerprint} = answer) do
    %{state | select_then: nil}
    |> put_view(%{selected: path, area: area})
    |> put_answer(answer)
  end

  defp put_answer(state, {:ok, found, fingerprint}) do
    # How a file is drawn is no part of the question.
    options =
      Map.drop(state.request.options, [:intraline, :collapse_unchanged, :change_marks])

    answered = {found.comparison.left, found.comparison.right, options}

    # Only the same question asked again can say that a file has changed.
    touched =
      if answered == state.answered,
        do: MapSet.union(state.view.touched, touched(state.view, found.changes)),
        else: MapSet.new()

    %{state | fingerprint: fingerprint, answered: answered}
    |> tell_changed(found.reviews)
    |> put_view(Map.merge(found, %{load: :idle, touched: touched, area: area(state.view, found)}))
  end

  defp put_answer(state, :no_repository),
    do: state |> forget_repo() |> put_view(%{availability: :no_repository, load: :idle})

  defp put_answer(state, {:unavailable, error}) do
    state
    |> forget_repo()
    |> put_view(%{availability: {:unavailable, error}, load: {:error, error}})
  end

  defp put_answer(state, {:error, repo, error}),
    do: state |> put_view(%{repo: repo, availability: :ok}) |> put_error(error)

  # A tick that has gone by itself is told of; the files are in the list.
  defp tell_changed(state, reviews) do
    gone =
      for {{_area, path} = key, :changed} <- reviews,
          state.view.reviews[key] == :reviewed,
          uniq: true,
          do: path

    case gone do
      [] ->
        state

      [path] ->
        put_review_news(state, true, "#{name(path)} changed since you reviewed it")

      paths ->
        put_review_news(state, true, "#{length(paths)} files changed since you reviewed them")
    end
  end

  # Apart from `outcome`, which the commit box may still be showing.
  defp put_review_news(state, ok?, message),
    do: put_view(state, %{review_news: %{id: next_id(), ok?: ok?, message: message}})

  # What was staged and no longer is has been committed or unstaged, perhaps
  # elsewhere. Then it is the file itself that is on show. The other way about
  # nothing is taken from under the user, who may be typing in it.
  defp area(_view, %{staging: nil}), do: nil
  defp area(%{selected: nil}, _found), do: nil

  defp area(%{selected: path, area: :staged}, %{changes: changes}),
    do: if(Enum.any?(changes, &(Change.key(&1) == {:staged, path})), do: :staged, else: :unstaged)

  defp area(_view, _found), do: :unstaged

  # The list is cleared, not kept: it would be read as the answer.
  defp put_error(state, error) do
    %{state | answered: nil}
    |> put_view(%{
      load: {:error, error},
      changes: [],
      reviews: %{},
      staging: nil,
      totals: @no_totals,
      comparison: %{state.view.comparison | left: nil, right: nil, note: nil}
    })
  end

  # What the user has chosen to compare stays chosen.
  defp forget_repo(state) do
    nothing =
      Map.take(@initial, [:repo, :capabilities, :status, :staging, :changes, :reviews, :totals])

    comparison = %{state.view.comparison | left: nil, right: nil, note: nil}

    %{state | answered: nil, fingerprint: nil}
    |> put_view(nothing)
    |> put_view(%{comparison: comparison})
  end

  defp touched(%{changes: before} = view, changes) do
    before = Map.new(before, &{Change.key(&1), &1})

    for change <- changes,
        key = Change.key(change),
        key != {view.area, view.selected},
        before[key] != change,
        into: MapSet.new(),
        do: key
  end

  # ── Internals ──

  # Options and the list's layout are the user's, not the repository's.
  defp start_over(state, folder) do
    state =
      state
      |> cancel_task()
      |> cancel_refs()
      |> cancel_choice()
      |> cancel_amend()
      |> cancel_opening()

    # What is on show for now goes with the folder, not what was chosen.
    of_the_user = Map.take(state.view, [:options, :view, :showing])
    {view, kept} = @initial |> Map.merge(of_the_user) |> begin(folder, state.saved_branches)

    %{
      state
      | folder: folder,
        kept: kept,
        mode: view.comparison.mode,
        answered: nil,
        fingerprint: nil,
        asked_for: nil,
        discards: [],
        draft: "",
        before: [],
        before_steps: nil,
        select_then: nil
    }
    |> put_view(view)
  end

  defp moved?(%{task: nil, fingerprint: fingerprint, view: %{repo: %VCS.Repo{} = repo}})
       when fingerprint != nil,
       do: repo.impl.fingerprint(repo) != fingerprint

  # Nothing to compare with yet, or an answer is already on its way.
  defp moved?(_state), do: false

  defp schedule_poll(state) do
    ref = make_ref()

    Process.send_after(
      self(),
      {:poll, ref},
      Application.get_env(:quillex, :vcs_poll_ms, @poll_ms)
    )

    %{state | poll: ref}
  end

  defp cancel_poll(state), do: %{state | poll: nil}

  defp cancel_task(%{task: nil} = state), do: state

  # Git.Exec sees its caller go and stops the process it was waiting for.
  defp cancel_task(%{task: task} = state) do
    Task.shutdown(task, :brutal_kill)
    %{state | task: nil}
  end

  defp cancel_refs(%{refs_task: nil} = state), do: state

  defp cancel_refs(%{refs_task: task} = state) do
    Task.shutdown(task, :brutal_kill)
    %{state | refs_task: nil}
  end

  defp cancel_choice(%{choice: nil} = state), do: state

  defp cancel_choice(%{choice: {_side, _revspec, task}} = state) do
    Task.shutdown(task, :brutal_kill)
    %{state | choice: nil}
  end

  defp cancel_amend(%{amend_task: nil} = state), do: state

  defp cancel_amend(%{amend_task: task} = state) do
    Task.shutdown(task, :brutal_kill)
    %{state | amend_task: nil}
  end

  defp cancel_opening(%{opening: nil} = state), do: state

  defp cancel_opening(%{opening: {_commit, _path, _blame, task}} = state) do
    Task.shutdown(task, :brutal_kill)
    %{state | opening: nil}
  end

  defp notify_waiters(
         %{
           task: nil,
           refs_task: nil,
           choice: nil,
           writing: nil,
           amend_task: nil,
           opening: nil
         } = state
       ) do
    waiters = state.waiters
    Enum.each(waiters, &GenServer.reply(&1, :ok))
    %{state | waiters: []}
  end

  defp notify_waiters(state), do: state

  defp put_view(state, fields), do: %{state | view: Map.merge(state.view, fields)}

  # The single commit point.
  defp publish(state) do
    Scenic.PubSub.publish(Sources.vcs(), state.view)
    state
  end
end
