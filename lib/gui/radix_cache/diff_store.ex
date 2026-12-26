defmodule Quillex.RadixCache.DiffStore do
  @moduledoc """
  The diff RadixCache store: one file on show, the base version of it, and how
  the two differ, kept live while it is edited.

  Follows `Quillex.RadixCache.VcsStore` for which file and which comparison,
  and, only while a file is selected, the main pane for the text being typed.
  Nothing on the typing path waits for it: it is one more subscriber.

  Publishes five retained sources. `:radix_diff` is the snapshot below, and
  `:radix_diff_shown` its path, state, sides and sizes alone: that one is not
  published again while the user types, so a layout can follow it.
  `:radix_decor_main` and `:radix_decor_base` are each a
  `Quillex.Diff.Decorations.payload/1`, or nil when no diff is on show.
  `:radix_diff_overview` is `Quillex.Diff.Alignment.overview/1`, or nil, and is
  published only when it is another one.

  ## Snapshot

      %{
        path: path | nil,              # in the repository, raw bytes
        area: nil | :staged | :unstaged,  # which of its two comparisons
        state: :none                   # nothing selected, or nothing to compare with
             | :loading                # the base is being read, or first compared
             | :waiting                # the main pane shows some other document
             | :ready                  # both sides are up, and decorated
             | {:unshowable, reason}
             | {:error, VCS.Error},
        left: nil | %{
          label: "a4465ae · main",
          mode: :since_branching | :direct | nil,  # nil: with area
          revision: VCS.Revision | nil,
          path: path,                  # the old name, for a rename
          absent?: boolean,            # not in that revision; shown as empty
          line_ending: :lf | :crlf,
          final_newline?: boolean,
          buffer_uuid: uuid | nil      # what PaneStore.Base is showing
        },
        target: nil | :working_copy | :index | "a4465ae · feature",  # on the right
        right: nil | %{editable?: boolean, revision: VCS.Revision | nil,
                       buffer_uuid: uuid | nil, line_ending:, final_newline?:},
        sizes: nil | {bytes | nil, bytes | nil},  # of a binary file; nil: not there
        hunks: [Diff.Hunk],
        change_starts: [{left_line, right_line}],
        change_count: n,
        areas: [:staged | :unstaged | :partly],  # of each change, where area is :unstaged
        generation: n                  # which text this is a diff of: goes up
                                       # with every edit, option and reload
      }

  ## What is staged

  The `:unstaged` entry of a file is shown as all that was done to it since the
  last commit: that is on the left, and the working copy on the right. The index
  is read as well, and `Quillex.Diff.Staged` tells from the three what of it is
  staged. The `:staged` entry is what a commit would take: the last commit against
  the index. A file with conflicts has no text in the index, and its changes are
  told apart by nothing.

  An unshowable `reason` is one of:

    * `:binary` - or not UTF-8, which the editor does not open either
    * `:too_large` - either side
    * `:submodule`, `:symlink`
    * `:absent` - deleted in the target. The base is still loaded,
      decorated and in `left.buffer_uuid`, so it can be shown by itself
    * `:path_not_text` - a file name the editor cannot open

  When only the base revision moves under a file already on show, the state
  stays `:ready` with the old diff until the new one is there, so the layout
  does not blink.

  ## The base document

  A read-only `Quillex.Buffer.Process` with no path, never registered with
  `BufferManager`: a cursor, selection, search and copy, but no tab and no
  save. This store starts and stops it, and tells `PaneStore.Base` to show it.

  ## Unchanged lines

  With the option `:collapse_unchanged` on, `Quillex.Diff.Collapse` hides them in
  what the two panes are given, and in nothing else here. What the user has opened
  (`show_lines/3`), and the lines around the caret, stay open until the file, its
  base or the option changes: a run must not shut under a caret that has only
  just left it.

  ## Folded blocks

  A side by itself cannot fold: it would be out of level with the other. A block that
  is folded on either (`fold/2`) is so on both, `Quillex.Diff.Folds`, with the
  changes in it, whatever `:collapse_unchanged` is. Folds last as long as what was
  opened, and follow the edits. The caret is brought out of one that is made, and one
  that it comes to is opened.

  ## The target document

  When the target is a revision, not the working copy, there is no document for
  the editor to show, so this store opens one: a read-only buffer in a tab of
  its own, which every command that acts on the open document can act on. There
  is one tab for the whole comparison. Another file takes it over, and with the
  comparison it goes, and the tab before it is in front again.
  """
  use GenServer

  alias Quillex.Buffer.{BufferManager, PathIdentity}
  alias Quillex.BufferSupervisor
  alias Quillex.Diff
  alias Quillex.Diff.{Alignment, Collapse, Decorations, Folds, Hunk, Pick, Revert, Staged}
  alias Quillex.Files.TextFile
  alias Quillex.RadixCache.{PaneStore, Sources, VcsStore}
  alias Quillex.Structs.BufState
  alias Quillex.VCS.{Change, Error, Part, Revision}

  @debounce_ms 60
  @max_bytes 2_000_000
  @max_lines 50_000

  @shown [:path, :area, :state, :target, :left, :right, :sizes]

  @initial %{
    path: nil,
    area: nil,
    state: :none,
    target: nil,
    left: nil,
    right: nil,
    sizes: nil,
    hunks: [],
    change_starts: [],
    change_count: 0,
    areas: [],
    generation: 0
  }

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @doc "The retained snapshot (instant ETS read)."
  def get_state, do: Scenic.PubSub.get(Sources.diff())

  @doc "Where the changes of the file on show are, or nil: `Quillex.Diff.Alignment.overview/1`."
  def overview, do: Scenic.PubSub.get(source(:overview))

  @doc "The source that is published on, for whoever would follow it."
  def source(:overview), do: Sources.overview()

  @doc """
  Bring the tab of `path` at the target revision to the front, and open it again
  if it was closed. Does nothing for a file that is not the one compared, or
  when the target is the working copy.
  """
  def show_target(path) when is_binary(path), do: GenServer.cast(__MODULE__, {:show_target, path})

  @doc """
  Show lines that are collapsed: the whole `:run` that `line` of a side is in, or
  those `:around` it. Nothing happens if that line is not hidden, which may be
  because the text has changed since whoever asks saw it.
  """
  def show_lines(side, line, how)
      when side in [:left, :right] and is_integer(line) and how in [:run, :around],
      do: GenServer.cast(__MODULE__, {:show_lines, side, line, how})

  @doc """
  Fold or unfold on both sides, as a side was asked to in the words of
  `ScenicWidgets.TextField`: `{:toggle_fold, line}`, `{:fold_to_level, 1..5}` or
  `:unfold_all`. Of text edited a moment ago it is done when that has been compared.
  """
  def fold(side, action) when side in [:left, :right],
    do: GenServer.cast(__MODULE__, {:fold, side, action})

  @doc """
  The buffer action that puts the base's text back for the change that `line` of
  the working copy is in (`Quillex.Diff.Revert`). Or why there is none:

    * `:no_change` - the line is in no change
    * `:not_in_base` - the whole file is new: there is no text to put back
    * `:comparing` - the text was edited a moment ago, and is being compared
  """
  def reversal(line) when is_integer(line), do: GenServer.call(__MODULE__, {:reversal, line})

  @doc """
  Part of what was done to the file on show, for `VcsStore.stage/1` and the
  others, and how many lines are added or removed by it. `action` is `:stage`,
  `:unstage` or `:discard`, and `pick` as `Quillex.Diff.Staged.pick/4` has it.

  Or `:no_change`; `{:only, :staged | :unstaged}` when it is all of the kind the
  action is not for; `:comparing` as for `reversal/1`.
  """
  def part(pick, action) when action in [:stage, :unstage, :discard],
    do: GenServer.call(__MODULE__, {:part, pick, action})

  @doc "Block until nothing is loading, comparing or waiting to (tests)."
  def await_idle(timeout \\ 5_000), do: GenServer.call(__MODULE__, :await_idle, timeout)

  # ── GenServer ──

  @impl true
  def init(:ok) do
    for source <- [
          Sources.diff(),
          Sources.diff_shown(),
          Sources.decorations(:main),
          Sources.decorations(:base),
          Sources.overview()
        ],
        do: Scenic.PubSub.register(source)

    Scenic.PubSub.publish(Sources.diff_shown(), Map.take(@initial, @shown))
    Scenic.PubSub.publish(Sources.diff(), @initial)
    Scenic.PubSub.publish(Sources.decorations(:main), nil)
    Scenic.PubSub.publish(Sources.decorations(:base), nil)
    Scenic.PubSub.publish(Sources.overview(), nil)
    Scenic.PubSub.subscribe(Sources.vcs())

    {:ok,
     %{
       view: @initial,
       # What VcsStore asks for: see wanted/1. nil when that is nothing.
       wanted: nil,
       options: nil,
       # The base document, once read: %{uuid:, lines:, absent?:, line_ending:};
       # with it `index`, see read_index/1, and `read`, another for each reading.
       base: nil,
       # The target document while the target is a revision, once read:
       # %{ref:, path:, name:, text:}; and the tab that was in front before it.
       target: nil,
       back_to: nil,
       # The main pane's document while it is the wanted file, else nil.
       live: nil,
       # Its caret's line, on every movement and drawn by nobody here.
       caret: nil,
       # The comparison on show, before anything in it is collapsed; whether
       # anything is to be, and the runs of the base's lines that are not.
       aligned: nil,
       # Of it, by change: Quillex.Diff.Staged.Section. nil where there are none.
       sections: nil,
       # What is staged, as last worked out: `{{read, options}, hunks}`.
       staged: nil,
       collapse?: false,
       opened: [],
       # The folded blocks, Quillex.Diff.Folds; `{uuid, lines}` of the right side
       # they were last true of; and what was asked of a text not yet compared.
       folds: MapSet.new(),
       fold_text: nil,
       fold_later: [],
       # {uuid, source, wanted path} => is it the wanted file; see showing?/2.
       identity: nil,
       loading: nil,
       comparing: nil,
       debounce: nil,
       waiters: []
     }}
  end

  # A crash must not leave a base document running with nobody to stop it.
  @impl true
  def terminate(_reason, state) do
    close_target(state)
    if state.base, do: BufferSupervisor.stop_buffer(state.base.uuid)
  end

  @impl true
  def handle_call({:reversal, line}, _from, state),
    do: {:reply, if(current?(state), do: reversal(state, line), else: :comparing), state}

  def handle_call({:part, pick, action}, _from, state),
    do: {:reply, if(current?(state), do: part(state, pick, action), else: :comparing), state}

  def handle_call(:await_idle, from, state),
    do: {:noreply, notify_waiters(%{state | waiters: [from | state.waiters]})}

  @impl true
  def handle_cast({:show_target, path}, %{wanted: %{path: path}, target: %{} = target} = state) do
    if tab_open?(target.ref) do
      BufferManager.activate_buffer(target.ref)
      {:noreply, state}
    else
      {:noreply, load(%{state | target: nil}, state.wanted)}
    end
  end

  # The one asked for is on its way, or it is no revision.
  def handle_cast({:show_target, _path}, state), do: {:noreply, state}

  def handle_cast({:show_lines, side, line, how}, %{aligned: %{}, live: %{}} = state) do
    case show(state, side, line, how) do
      ^state -> {:noreply, state}
      state -> {:noreply, redraw_if_current(state)}
    end
  end

  def handle_cast({:show_lines, _side, _line, _how}, state), do: {:noreply, state}

  def handle_cast({:fold, _side, _action}, %{wanted: nil} = state), do: {:noreply, state}

  def handle_cast({:fold, side, action}, state) do
    if current?(state),
      do: {:noreply, state |> fold(side, action) |> redraw()},
      else: {:noreply, %{state | fold_later: state.fold_later ++ [{side, action}]}}
  end

  # The comparison, the selection or an option changed; or nothing we follow did.
  @impl true
  def handle_info({{Scenic.PubSub, :data}, {:radix_vcs, vcs, _ts}}, state) do
    wanted = settled(wanted(vcs), vcs, state.wanted)
    options = VcsStore.diff_options(vcs.options)
    asked_before = {state.wanted, state.options}
    state = collapse(%{state | options: options}, vcs.options.collapse_unchanged)

    cond do
      # Something failed, and VcsStore has just looked again: so do we.
      wanted != nil and vcs.load == :idle and match?({:error, _}, state.view.state) ->
        {:noreply, load(state, wanted)}

      {wanted, options} == asked_before ->
        {:noreply, state}

      wanted == nil ->
        {:noreply, clear(state)}

      wanted == state.wanted ->
        {:noreply, state |> next_generation() |> compare()}

      true ->
        {:noreply, load(state, wanted)}
    end
  end

  # The main pane's document, on every keystroke and cursor movement.
  def handle_info(
        {{Scenic.PubSub, :data}, {:radix_pane_main, _buf, _ts}},
        %{wanted: nil} = state
      ),
      do: {:noreply, state}

  def handle_info({{Scenic.PubSub, :data}, {:radix_pane_main, buf, _ts}}, state) do
    {showing?, state} = showing?(state, buf)
    state = %{state | caret: if(showing?, do: buf.cursor.line)}
    live = if showing?, do: %{uuid: buf.uuid, lines: buf.data, line_ending: buf.line_ending}

    cond do
      live == state.live ->
        {:noreply, state}

      # Another document came or went: there is no flicker to avoid by waiting.
      live == nil or state.live == nil or live.uuid != state.live.uuid ->
        {:noreply, state |> live_now(live) |> next_generation() |> compare()}

      true ->
        {:noreply, state |> live_now(live) |> next_generation() |> debounce()}
    end
  end

  def handle_info({{Scenic.PubSub, :registered}, _}, state), do: {:noreply, state}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, state), do: {:noreply, state}

  def handle_info({:compare, ref}, %{debounce: ref} = state),
    do: {:noreply, compare(%{state | debounce: nil})}

  def handle_info({:compare, _stale}, state), do: {:noreply, state}

  def handle_info({ref, result}, %{loading: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, loaded(%{state | loading: nil}, result)}
  end

  # Only a comparison of the text as it is now is published. An edit since then
  # has moved the generation on, and has a comparison of its own coming.
  def handle_info({ref, {generation, result}}, %{comparing: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    state = %{state | comparing: nil}

    if generation == state.view.generation,
      do: {:noreply, compared(state, result)},
      else: {:noreply, notify_waiters(state)}
  end

  def handle_info({ref, _late_result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{loading: %Task{ref: ref}} = state),
    do: {:noreply, failed(%{state | loading: nil}, crash(reason))}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{comparing: %Task{ref: ref}} = state),
    do: {:noreply, failed(%{state | comparing: nil}, crash(reason))}

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}

  # ── What is asked for ──

  # Everything that decides the content of the two sides, and nothing else: a
  # refresh that changes none of it must not reload the file.
  defp wanted(%{active?: true, selected: path, comparison: %{left: left}} = vcs)
       when is_binary(path) and left != nil do
    # A file that is not in the list does not differ (any more). It is still
    # there to compare: an edit may have just put it back as it was.
    unlisted = %Change{path: path, status: :modified, area: vcs.area}
    listed = Enum.find(vcs.changes, &(Change.key(&1) == {vcs.area, path}))
    change = listed || unlisted
    staged = staged_entry(vcs, change)

    vcs
    |> sides(change)
    |> Map.merge(%{
      repo: vcs.repo,
      path: path,
      old_path: change.old_path || (staged && staged.old_path) || path,
      area: vcs.area,
      change: change,
      # The file's other entry, when this is the one that is not staged.
      staged: staged,
      # The index is no revision: another text in it is another thing to load.
      index: index(vcs, listed),
      deleted?: change.status == :deleted,
      unshowable: unshowable(change)
    })
  end

  defp wanted(_vcs), do: nil

  # What is on the left and on the right, and what they are called. `revision`
  # and `right` are a VCS.Revision, `:index`, or nil for the working copy.
  defp sides(%{comparison: comparison, area: nil}, _change) do
    %{
      revision: comparison.left,
      right: comparison.right,
      base: comparison.base,
      target: comparison.target,
      mode: comparison.mode
    }
  end

  defp sides(%{comparison: %{left: head}, area: :staged}, _change),
    do: %{revision: head, right: :index, base: "HEAD", target: :index, mode: nil}

  defp sides(%{comparison: %{left: head}, area: :unstaged}, _change),
    do: %{revision: head, right: nil, base: "HEAD", target: :working_copy, mode: nil}

  defp staged_entry(%{area: :unstaged, changes: changes}, %{path: path}),
    do: Enum.find(changes, &(Change.key(&1) == {:staged, path}))

  defp staged_entry(_vcs, _change), do: nil

  # The index has both sides of a conflict, and no text of its own.
  defp told_apart?(%{area: area, change: change}),
    do: area == :unstaged and change.status != :unmerged

  defp index(%{staging: nil}, _listed), do: nil
  defp index(%{staging: %{index: index}}, nil), do: index
  defp index(_vcs, %{area: :staged, new_id: id}), do: id
  defp index(_vcs, %{area: :unstaged, old_id: id}), do: id

  defp side(:index), do: :index
  defp side(%Revision{id: id}), do: {:rev, id}

  # While VcsStore is still comparing, its snapshot names the new base beside
  # the old one's revision. The file on show waits for the two to agree.
  defp settled(%{path: path}, %{load: :loading}, %{path: path} = before), do: before
  defp settled(wanted, _vcs, _before), do: wanted

  defp unshowable(change) do
    cond do
      Change.submodule?(change) -> :submodule
      Change.symlink?(change) -> :symlink
      change.binary? -> :binary
      not String.valid?(change.path) -> :path_not_text
      true -> nil
    end
  end

  # Is this the wanted file? Asked on every keystroke and answered by reading
  # links on disk, so the answer is kept until either file is another one.
  defp showing?(%{wanted: %{right: right}} = state, buf) when right != nil,
    do:
      {match?(
         %{ref: %{uuid: uuid}, path: path} when uuid == buf.uuid and path == state.wanted.path,
         state.target
       ), state}

  defp showing?(%{wanted: wanted} = state, buf) do
    question = {buf.uuid, buf.source, wanted.repo.root, wanted.path}

    case state.identity do
      {^question, answer} ->
        {answer, state}

      _another ->
        answer = same_file?(buf.source, wanted)
        {answer, %{state | identity: {question, answer}}}
    end
  end

  defp same_file?(%{filepath: path}, wanted) when is_binary(path),
    do: PathIdentity.same_file?(path, Path.join(wanted.repo.root, wanted.path))

  defp same_file?(_unsaved, _wanted), do: false

  # ── The base document ──

  defp load(state, %{unshowable: reason} = wanted) when reason not in [nil, :binary] do
    state = state |> reset() |> close_target() |> next_generation()

    %{state | wanted: wanted}
    |> publish(%{
      path: wanted.path,
      area: wanted.area,
      state: {:unshowable, reason},
      target: target(wanted),
      left: left(wanted)
    })
    |> notify_waiters()
  end

  defp load(state, wanted) do
    same_file? = state.wanted != nil and state.wanted.path == wanted.path
    # The same file against another revision keeps what is on show till then.
    state = if same_file? and state.base, do: stop_tasks(state), else: reset(state)
    # The file itself is in the editor again; whoever chose that opens it.
    state = if wanted.right == nil, do: close_target(state), else: state
    if state.wanted == nil, do: Scenic.PubSub.subscribe(PaneStore.source())

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        with {:ok, _absent?, _text} = base <- read_base(wanted),
             {:ok, index} <- read_index(wanted),
             {:ok, target} <- read_target(wanted),
             do: {base, index, target}
      end)

    state = next_generation(%{state | wanted: wanted, loading: task})

    if state.base,
      do: publish(state, %{}),
      else:
        publish(state, %{
          path: wanted.path,
          area: wanted.area,
          state: :loading,
          target: target(wanted),
          left: left(wanted)
        })
  end

  # Runs in the task.
  defp read_base(%{unshowable: :binary} = wanted), do: binary(wanted)

  defp read_base(%{repo: repo, revision: revision, old_path: path} = wanted) do
    case repo.impl.read_file(repo, side(revision), path) do
      {:ok, content} ->
        case TextFile.validate(content) do
          :ok -> {:ok, false, TextFile.split(content)} |> refuse_too_large()
          {:error, :binary_file} -> binary(wanted)
        end

      # A new file: everything in it is an addition to nothing.
      {:error, :absent} ->
        if untracked_binary?(wanted), do: binary(wanted), else: {:ok, true, {[""], :lf}}

      {:error, %Error{} = error} ->
        {:error, error}
    end
  end

  # What is staged, as `%{text: lines}` or nil for a file that is not in the
  # index; `:not_told` where nobody asks.
  defp read_index(wanted) do
    if told_apart?(wanted) do
      with {:ok, text} <- read_target(%{wanted | right: :index, deleted?: false}),
           do: {:ok, %{text: text && elem(text, 0)}}
    else
      {:ok, :not_told}
    end
  end

  # The other side, when it is a revision too: `{lines, line_ending}`; nil when
  # it is the working copy's, which the editor has, or the file is not there.
  defp read_target(%{right: nil}), do: {:ok, nil}
  defp read_target(%{deleted?: true}), do: {:ok, nil}

  defp read_target(%{repo: repo, right: right, path: path} = wanted) do
    case repo.impl.read_file(repo, side(right), path) do
      {:ok, content} ->
        case TextFile.validate(content) do
          :ok -> {:ok, false, TextFile.split(content)} |> refuse_too_large() |> text()
          {:error, :binary_file} -> binary(wanted)
        end

      {:error, :absent} ->
        {:ok, nil}

      {:error, %Error{} = error} ->
        {:error, error}
    end
  end

  defp text({:ok, false, text}), do: {:ok, text}
  defp text({:unshowable, _reason} = refused), do: refused

  # Nothing in the list says so of a file that git has not been given. The
  # editor will not open it, so nobody else is going to find out.
  defp untracked_binary?(%{right: right}) when right != nil, do: false

  defp untracked_binary?(wanted) do
    path = Path.join(wanted.repo.root, wanted.path)

    case File.stat(path) do
      {:ok, %{size: size}} when size <= @max_bytes ->
        TextFile.validate(File.read!(path)) == {:error, :binary_file}

      _too_large_or_gone ->
        false
    end
  end

  # What there is to say about it is how large it is, and was.
  defp binary(%{repo: repo, revision: revision} = wanted) do
    with {:ok, before} <-
           present(repo.impl.file_size(repo, side(revision), wanted.old_path)),
         {:ok, now} <- present(size_now(wanted)),
         do: {:unshowable, :binary, {before, now}}
  end

  defp present({:error, :absent}), do: {:ok, nil}
  defp present(found_or_failed), do: found_or_failed

  defp size_now(%{right: nil} = wanted),
    do: size_on_disk(Path.join(wanted.repo.root, wanted.path))

  defp size_now(%{repo: repo, right: right, path: path}),
    do: repo.impl.file_size(repo, side(right), path)

  defp size_on_disk(path) do
    case File.lstat(path) do
      {:ok, %{size: size}} ->
        {:ok, size}

      {:error, :enoent} ->
        {:error, :absent}

      {:error, reason} ->
        {:error, %Error{kind: :failed, message: "#{:file.format_error(reason)}"}}
    end
  end

  defp refuse_too_large({:ok, _absent?, {lines, _line_ending}} = read),
    do: if(too_large?(lines), do: {:unshowable, :too_large}, else: read)

  defp loaded(state, {{:ok, absent?, {lines, line_ending}}, index, target}) do
    # Not in the list, and not in the target either: gone all the same.
    gone? = state.wanted.deleted? or (state.wanted.right != nil and target == nil)
    state = put_in(state.wanted.deleted?, gone?)
    %{wanted: wanted} = state
    base = %{lines: lines, absent?: absent?, line_ending: line_ending}
    base = Map.merge(base, %{index: index, read: make_ref()})

    state =
      if state.base && state.base.lines == lines do
        # The same text under another revision: its cursor and scroll stay.
        %{state | base: Map.merge(state.base, base)}
      else
        # What was opened is counted in the lines of the one before.
        replace_base(
          %{state | opened: [], folds: MapSet.new()},
          Map.put(base, :uuid, start_base(wanted, lines, line_ending))
        )
      end

    if target, do: loaded_target(state, target), else: state |> close_target() |> compare()
  end

  defp loaded(state, {:unshowable, reason}), do: unshowable_now(state, reason)

  defp loaded(state, {:unshowable, reason, sizes}),
    do: without_panes(state, {:unshowable, reason}, sizes)

  defp loaded(state, {:error, %Error{} = error}), do: failed(state, error)

  defp loaded_target(%{wanted: %{path: path, right: right}} = state, text) do
    name = "#{Path.basename(path)} (#{short(right)})"

    if match?(%{path: ^path, name: ^name, text: ^text}, state.target),
      do: compare(state),
      # The editor has not said yet that it shows the new one, and will: the
      # comparison is made then. Until it does the file is still loading.
      else: state |> open_target(%{path: path, name: name, text: text}) |> notify_waiters()
  end

  defp open_target(state, %{path: path, name: name, text: {lines, line_ending}} = target) do
    before = state.target
    back_to = if before, do: state.back_to, else: active_tab()

    {:ok, ref} =
      BufferManager.new_buffer(%{
        name: name,
        data: lines,
        line_ending: line_ending,
        source: %{revision_of: path},
        read_only?: true
      })

    # The new one is in front before the old one goes.
    if before, do: BufferManager.close_tab(before.ref)
    %{state | target: Map.put(target, :ref, ref), back_to: back_to, live: nil}
  end

  defp close_target(%{target: nil} = state), do: state

  defp close_target(%{target: %{ref: ref}, back_to: back_to} = state) do
    if active_tab() == ref.uuid and back_to != nil and tab_open?(%{uuid: back_to}),
      do: BufferManager.activate_buffer(%{uuid: back_to})

    BufferManager.close_tab(ref)
    live = if state.live && state.live.uuid != ref.uuid, do: state.live
    %{state | target: nil, back_to: nil, live: live}
  end

  defp tab_open?(%{uuid: uuid}), do: Enum.any?(tabs().buffers, &(&1.uuid == uuid))

  defp active_tab do
    case tabs() do
      %{active_buf: %{uuid: uuid}} -> uuid
      %{active_buf: nil} -> nil
    end
  end

  defp tabs, do: Scenic.PubSub.get!(Sources.buffers())

  defp start_base(wanted, lines, line_ending) do
    {:ok, ref} =
      BufferSupervisor.do_start_buffer(
        BufState.new(%{
          name: "#{Path.basename(wanted.old_path)} (#{short(wanted.revision)})",
          data: lines,
          line_ending: line_ending,
          source: %{revision_of: wanted.old_path},
          read_only?: true
        })
      )

    ref.uuid
  end

  # The pane moves to the new document before the old one goes.
  defp replace_base(state, base) do
    PaneStore.show(PaneStore.Base, base && base.uuid)
    if state.base, do: BufferSupervisor.stop_buffer(state.base.uuid)
    %{state | base: base}
  end

  # ── The comparison ──

  defp debounce(state) do
    ref = make_ref()
    Process.send_after(self(), {:compare, ref}, @debounce_ms)
    %{state | debounce: ref}
  end

  # The base is still on its way, and will come back here when it arrives.
  defp compare(%{loading: %Task{}} = state), do: state
  defp compare(%{base: nil} = state), do: notify_waiters(state)

  defp compare(%{live: nil} = state) do
    # The base stays up: the file may be opened, or its tab returned to.
    {shown, base} =
      if state.wanted.deleted?,
        do: {{:unshowable, :absent}, payload(Diff.all_removed(state.base.lines), state.base)},
        else: {:waiting, nil}

    %{state | aligned: nil, sections: nil}
    |> stop_comparing()
    |> decorate(base, nil)
    # Of the same file it may be the other of its two entries that is shown now.
    |> publish(
      Map.merge(no_changes(), %{
        path: state.wanted.path,
        area: state.wanted.area,
        target: target(state.wanted),
        state: shown,
        left: left(state),
        right: nil
      })
    )
    |> notify_waiters()
  end

  defp compare(state) do
    state = stop_comparing(state)
    %{base: base, live: live, options: options, view: %{generation: generation}} = state
    known = state.staged

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        {generation, diff(base, live.lines, options, known)}
      end)

    %{state | comparing: task}
  end

  # Runs in the task.
  defp diff(%{absent?: absent?, lines: left} = base, right, options, known) do
    cond do
      too_large?(left) or too_large?(right) -> {:unshowable, :too_large}
      base.index != :not_told -> told_apart(base, right, options, known)
      # Compared with an empty document, a blank line would match its only one.
      absent? -> {:ok, Diff.all_added(right)}
      true -> Diff.compute(left, right, options)
    end
  end

  # What is staged stays as it is while the file is edited, so it is worked out
  # once.
  defp told_apart(%{index: %{text: index}} = base, right, options, known) do
    head = if base.absent?, do: nil, else: base.lines
    of = {base.read, options}

    with {:ok, staged} <- known_or(known, of, fn -> Staged.staged(head, index, options) end),
         {:ok, unstaged} <- Staged.since(head, index, right, options) do
      {aligned, sections} =
        staged |> Staged.sections(unstaged) |> Staged.align(head, right, options)

      {:ok, aligned, sections, {of, staged}}
    end
  end

  defp known_or({of, staged}, of, _find), do: {:ok, staged}
  defp known_or(_of_another, _of, find), do: find.()

  defp too_large?(lines),
    do: length(lines) > @max_lines or IO.iodata_length(lines) > @max_bytes

  defp compared(state, {:ok, aligned}), do: compared(%{state | sections: nil}, aligned)

  defp compared(state, {:ok, aligned, sections, staged}),
    do: compared(%{state | sections: sections, staged: staged}, aligned)

  defp compared(state, {:unshowable, reason}), do: unshowable_now(state, reason)
  defp compared(state, {:error, %Error{} = error}), do: failed(state, error)

  defp compared(state, %Alignment{} = aligned) do
    state = %{state | aligned: aligned}

    state.fold_later
    |> Enum.reduce(%{state | fold_later: []}, fn {side, action}, acc ->
      fold(acc, side, action)
    end)
    |> redraw()
    |> publish(%{
      path: state.wanted.path,
      area: state.wanted.area,
      state: :ready,
      target: target(state.wanted),
      left: left(state),
      right: %{
        editable?: state.wanted.right == nil,
        revision: revision(state.wanted.right),
        buffer_uuid: state.live.uuid,
        line_ending: state.live.line_ending,
        final_newline?: final_newline?(state.live.lines)
      },
      hunks: with_lines(aligned.hunks),
      change_starts: aligned.change_starts,
      change_count: length(aligned.change_starts),
      areas: Enum.map(state.sections || [], & &1.area)
    })
    |> notify_waiters()
  end

  # Where staged text is gone from the file there is nothing on either side.
  defp with_lines(hunks), do: Enum.reject(hunks, &(&1.old_count == 0 and &1.new_count == 0))

  # What the two panes are given of the comparison there is.
  defp redraw(%{aligned: aligned} = state) do
    # The caret is never among the lines that are hidden, and where it has been
    # stays open.
    state = show(state, :right, state.caret, :around)
    opened = if state.collapse?, do: state.opened, else: :everything
    drawn = Collapse.apply(aligned, opened, Folds.runs(aligned, state.folds, texts(state)))

    decorate(
      state,
      payload(drawn.left, state.base),
      payload(drawn.right, state.live),
      drawn |> Alignment.overview() |> with_buttons(state) |> without_hidden(drawn.hidden_changes)
    )
  end

  # Nothing is done with a change that cannot be seen.
  defp without_hidden(%{marks: marks} = overview, hidden) do
    marks =
      for {mark, at} <- Enum.with_index(marks),
          do: if(MapSet.member?(hidden, at), do: %{mark | actions: []}, else: mark)

    %{overview | marks: marks}
  end

  # What can be done with a change goes with it, by its kind. Of what a commit
  # would take all is staged.
  defp with_buttons(%{marks: marks} = overview, %{sections: nil} = state) do
    actions = if state.wanted.area == :staged, do: [:unstage], else: []
    %{overview | marks: Enum.map(marks, &Map.put(&1, :actions, actions))}
  end

  defp with_buttons(%{marks: marks} = overview, %{sections: sections}) do
    marks =
      Enum.zip_with(marks, sections, fn mark, section ->
        staged? = section.area == :staged or Staged.gone?(section)

        Map.merge(mark, %{
          key: {:section, Staged.key(section)},
          kind: if(staged?, do: :staged, else: mark.kind),
          narrow?: staged?,
          actions: actions(section.area)
        })
      end)

    %{overview | marks: marks}
  end

  defp actions(:unstaged), do: [:stage, :discard]
  defp actions(:staged), do: [:unstage]
  defp actions(:partly), do: [:stage, :unstage]

  # A line that is hidden is shown, whatever hides it.
  defp show(%{aligned: aligned, opened: opened} = state, side, line, how) do
    case Folds.open(aligned, state.folds, texts(state), side, line, how) do
      {:ok, folds} ->
        %{state | folds: folds}

      :shown ->
        opened =
          with true <- state.collapse?,
               {:ok, lines} <- Collapse.open(aligned, opened, side, line, how) do
            [lines | opened]
          else
            _not_hidden -> opened
          end

        %{state | opened: opened}
    end
  end

  defp texts(%{base: base, live: live}), do: {base.lines, live.lines}

  defp fold(%{aligned: aligned} = state, side, action) do
    folds =
      case action do
        {:toggle_fold, line} -> Folds.toggle(aligned, state.folds, texts(state), side, line)
        {:fold_to_level, level} -> Folds.to_level(aligned, texts(state), level)
        :unfold_all -> MapSet.new()
      end

    runs = Folds.runs(aligned, folds, texts(state))
    base = Scenic.PubSub.get!(Sources.pane(:base))
    lead_out(state, runs, :left, base.cursor.line, PaneStore.Base)

    case lead_out(state, runs, :right, state.caret, PaneStore) do
      # What it says of itself is on its way, and would be too late: the fold that it
      # is in is opened.
      {line, _col} -> %{state | folds: folds, caret: line}
      nil -> %{state | folds: folds}
    end
  end

  defp lead_out(state, runs, side, line, pane) do
    way_out = Folds.way_out(state.aligned, runs, texts(state), side, line)
    if way_out, do: GenServer.cast(pane, {:action, [{:set_cursor, way_out}]})
    way_out
  end

  # The folds go with the text on the right.
  defp live_now(state, nil), do: %{state | live: nil}

  defp live_now(state, %{uuid: uuid, lines: lines} = live) do
    folds =
      case state.fold_text do
        {^uuid, before} -> Folds.shift(state.folds, before, lines)
        _another -> Folds.of_left(state.folds)
      end

    %{state | live: live, folds: folds, fold_text: {uuid, lines}}
  end

  defp collapse(%{collapse?: same} = state, same), do: state

  defp collapse(state, collapse?),
    do: redraw_if_current(%{state | collapse?: collapse?, opened: []})

  # The comparison may be of the text before the last key. Then there is another
  # on its way, and that one is drawn as is wanted now.
  defp redraw_if_current(state), do: if(current?(state), do: redraw(state), else: state)

  defp current?(%{aligned: %{}, live: %{}, loading: nil, comparing: nil, debounce: nil}), do: true
  defp current?(_state), do: false

  defp reversal(%{base: %{absent?: true}}, _line), do: :not_in_base

  defp reversal(%{base: base, live: live, aligned: aligned}, line),
    do: Revert.action(with_lines(aligned.hunks), base.lines, live.lines, line)

  # The two steps are between other texts than the two on show.
  defp part(%{sections: [_ | _]} = state, pick, action) do
    %{base: base, live: live} = state
    area = if action == :unstage, do: :staged, else: :unstaged
    head = if base.absent?, do: nil, else: base.lines

    # The index may have been read just after the list was.
    {change, left, right} =
      if area == :staged,
        do: {state.wanted.staged, head, base.index.text},
        else: {state.wanted.change, base.index.text, live.lines}

    case Staged.pick(state.sections, area, pick, {length(base.lines), length(live.lines)}) do
      :none ->
        :no_change

      {:only, _area} = only ->
        only

      {:ok, _hunks} when change == nil ->
        :comparing

      {:ok, hunks} ->
        {:ok, %Part{change: change, hunks: hunks, left: left, right: right}, size(hunks)}
    end
  end

  defp part(%{wanted: wanted, base: base, live: live} = state, pick, _action) do
    case picked(state, pick) do
      [] ->
        :no_change

      hunks ->
        part = %Part{
          change: wanted.change,
          hunks: hunks,
          left: if(base.absent?, do: nil, else: base.lines),
          right: live.lines
        }

        {:ok, part, size(hunks)}
    end
  end

  defp size(hunks),
    do: Enum.sum_by(hunks, fn %Hunk{} = hunk -> hunk.old_count + hunk.new_count end)

  defp picked(%{aligned: %{hunks: hunks}}, :all), do: hunks

  defp picked(%{aligned: %{hunks: hunks}} = state, {:line, side, line}),
    do: List.wrap(Pick.at(hunks, side, line, length(lines(state, side))))

  defp picked(%{aligned: %{hunks: hunks}}, {:lines, side, first, last}),
    do: Pick.within(hunks, side, first, last)

  defp lines(%{base: base}, :left), do: base.lines
  defp lines(%{live: live}, :right), do: live.lines

  defp target(%{right: nil}), do: :working_copy
  defp target(%{right: :index}), do: :index
  defp target(%{right: right, target: target}), do: "#{right.short} · #{target}"

  defp short(:index), do: "staged"
  defp short(%Revision{short: short}), do: short

  defp revision(%Revision{} = revision), do: revision
  defp revision(_index_or_working_copy), do: nil

  defp label(%{revision: revision, base: base}), do: "#{revision.short} · #{base}"

  defp payload(decorations, %{uuid: uuid}), do: Decorations.payload(decorations, uuid)

  defp final_newline?(lines), do: List.last(lines) == ""

  # ── What is on show ──

  defp left(%{wanted: wanted, base: base}) do
    %{
      left(wanted)
      | absent?: base.absent?,
        line_ending: base.line_ending,
        final_newline?: final_newline?(base.lines),
        buffer_uuid: base.uuid
    }
  end

  defp left(%{revision: revision} = wanted) do
    %{
      label: label(wanted),
      mode: wanted.mode,
      revision: revision(revision),
      path: wanted.old_path,
      absent?: false,
      line_ending: :lf,
      final_newline?: true,
      buffer_uuid: nil
    }
  end

  defp unshowable_now(state, reason), do: without_panes(state, {:unshowable, reason})
  defp failed(state, error), do: without_panes(state, {:error, error})

  # The file is still the wanted one, so its text is still followed.
  defp without_panes(state, shown, sizes \\ nil) do
    %{state | aligned: nil, sections: nil}
    |> stop_tasks()
    |> decorate(nil, nil)
    |> replace_base(nil)
    |> close_target()
    |> publish(
      Map.merge(no_changes(), %{
        path: state.wanted.path,
        area: state.wanted.area,
        state: shown,
        target: target(state.wanted),
        left: left(state.wanted),
        right: nil,
        sizes: sizes
      })
    )
    |> notify_waiters()
  end

  defp clear(state),
    do: state |> reset() |> close_target() |> publish(%{}) |> notify_waiters()

  # Back to nothing on show. Not published: what comes next may be another file,
  # and a layout must not close and open again between the two.
  defp reset(state) do
    if state.wanted, do: Scenic.PubSub.unsubscribe(PaneStore.source())
    state = state |> stop_tasks() |> decorate(nil, nil)
    state = if state.base, do: replace_base(state, nil), else: state

    view = %{@initial | generation: state.view.generation}

    %{
      state
      | wanted: nil,
        live: nil,
        caret: nil,
        aligned: nil,
        sections: nil,
        staged: nil,
        opened: [],
        folds: MapSet.new(),
        fold_text: nil,
        fold_later: [],
        identity: nil,
        view: view
    }
  end

  defp no_changes, do: Map.take(@initial, [:hunks, :change_starts, :change_count, :areas])

  # ── Internals ──

  defp crash(reason) do
    detail = Exception.format_exit(reason)
    [message | _] = String.split(detail, "\n", parts: 2)
    %Error{kind: :failed, message: message, detail: detail}
  end

  defp next_generation(state),
    do: %{state | view: %{state.view | generation: state.view.generation + 1}}

  defp stop_tasks(state), do: %{stop_comparing(state) | loading: stop(state.loading)}

  defp stop_comparing(state),
    do: %{state | comparing: stop(state.comparing), debounce: nil}

  defp stop(nil), do: nil

  defp stop(%Task{} = task) do
    Task.shutdown(task, :brutal_kill)
    nil
  end

  defp notify_waiters(%{loading: nil, comparing: nil, debounce: nil, waiters: waiters} = state) do
    Enum.each(waiters, &GenServer.reply(&1, :ok))
    %{state | waiters: []}
  end

  defp notify_waiters(state), do: state

  # Always both, one straight after the other.
  # Only what is compared side by side has an overview.
  defp decorate(state, base, main, overview \\ nil) do
    Scenic.PubSub.publish(Sources.decorations(:base), base)
    Scenic.PubSub.publish(Sources.decorations(:main), main)

    if overview != Scenic.PubSub.get(Sources.overview()),
      do: Scenic.PubSub.publish(Sources.overview(), overview)

    state
  end

  # The single commit point of the snapshot.
  defp publish(state, fields) do
    view = Map.merge(state.view, fields)
    shown = Map.take(view, @shown)

    # First, so that whoever follows it can read the whole snapshot.
    Scenic.PubSub.publish(Sources.diff(), view)

    if shown != Scenic.PubSub.get(Sources.diff_shown()),
      do: Scenic.PubSub.publish(Sources.diff_shown(), shown)

    %{state | view: view}
  end
end
