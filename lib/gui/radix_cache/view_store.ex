defmodule Quillex.RadixCache.ViewStore do
  @moduledoc """
  The UI-chrome RadixCache store: editor settings, layout flags, dialogs and
  the transient status message. Publishes its full state map on the retained
  `:radix_view` Scenic.PubSub source; every reducer funnels through one
  `publish/1` commit point.

  RootScene subscribes and re-renders from snapshots. Action functions are
  casts — they never block the GUI process.

  ## Transient status bar

  Features can show a short notification in the colored strip at the bottom
  of the editor through the store action:

      ViewStore.show_status("Reloaded notes.ex from disk", :info)

  The supported severities are `:info`, `:warning`, and `:error`; the root
  renderizer maps them to the strip's background color. A notification is
  replaced by the next one and clears itself after eight seconds. Call this
  action directly from application processes. RootScene has a private wrapper
  only for scene event handlers that must also return a Scenic callback tuple.

  Low-level, successful editor operations use `show_action_feedback/1` instead.
  Those messages share the same strip and lifetime, but respect the optional
  **View → Action Feedback** toggle. Errors and ordinary status notifications
  always remain visible regardless of that preference.
  """
  use GenServer

  alias Quillex.RadixCache.Sources

  @status_clear_ms 8_000
  @file_nav_width_range 160..800
  @diff_split_range 100..900

  @initial %{
    # Editor settings (View menu toggles)
    show_line_numbers: true,
    show_matching_brace: true,
    highlight_current_line: false,
    highlight_current_column: false,
    word_wrap: false,
    # Does Enter carry the current line's indentation down to the new line?
    # On by default — it is what the editor has always done, and what you want
    # in code. Off is what you want when typing prose or a list.
    auto_indent: true,
    tab_width: 4,
    text_size: 24,
    fold_level: 1,
    show_menu_shortcuts: true,
    # How project-search results are shown: :tree groups matches under their
    # file, :list gives one row per match. Which is better depends on whether
    # you are looking for a file or for an occurrence, so it is a preference
    # rather than a mode — and one worth keeping between sessions.
    search_results_view: :tree,
    # Which key means "command": :ctrl everywhere, :meta (⌘) on a Mac. Set
    # from the platform at boot and overridable, because muscle memory belongs
    # to the person and not to the operating system — see Quillex.Shortcuts.
    primary_modifier: :ctrl,
    # Structural syntax highlighting (weight/slant/underline by token class)
    syntax_highlighting: true,
    # The colour scheme for editor AND chrome alike — see Quillex.GUI.Palette.
    # One palette drives both: a light buffer inside a dark sidebar reads as
    # broken, not as a theme.
    theme: :alchemical_dark,
    chrome_zoom: 100,
    # File navigator sidebar
    show_file_nav: false,
    file_nav_path: nil,
    file_nav_width: 250,
    # Of a comparison's two sides, how much is the left one's, in thousandths:
    # a share, so the sides keep it when the window or the sidebar changes.
    diff_split: 500,
    file_nav_revision: 0,
    # What the sidebar slot holds: the file navigator (if `show_file_nav` says
    # it is on), the project search, or version control's changed files. The
    # last two open the slot by themselves, over the navigator.
    side_mode: :files,
    # `side_mode == :search`, kept for its many readers. Set by put_side/2 only.
    show_project_search: false,
    # Search bar (flags owned here from Phase 6b)
    show_search_bar: false,
    show_replace: false,
    # The find bar's Match Case and Regex. They outlive the bar, as in
    # Sublime, but not a restart: they are not in the settings file.
    search_opts: [case_sensitive: false, regex: false],
    # Optional low-level confirmations such as copy, paste and undo.
    show_action_feedback: true,
    # Modal dialogs (owned here from Phase 6b)
    show_file_picker: false,
    show_unsaved_prompt: false,
    pending_close_buf_ref: nil,
    # Transient status notification (auto-cleared by a timer in this store)
    status_message: nil,
    status_severity: :info
  }

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  # ── Selectors ──

  @doc "The retained view-state snapshot (instant ETS read)."
  def get_state, do: Scenic.PubSub.get(Sources.view())

  # ── Actions (casts — never block the GUI) ──

  def toggle_line_numbers, do: GenServer.cast(__MODULE__, :toggle_line_numbers)
  def toggle_matching_brace, do: GenServer.cast(__MODULE__, :toggle_matching_brace)

  def toggle_current_line_highlight,
    do: GenServer.cast(__MODULE__, :toggle_current_line_highlight)

  def toggle_current_column_highlight,
    do: GenServer.cast(__MODULE__, :toggle_current_column_highlight)

  def toggle_word_wrap, do: GenServer.cast(__MODULE__, :toggle_word_wrap)
  def toggle_auto_indent, do: GenServer.cast(__MODULE__, :toggle_auto_indent)

  @doc "Set auto-indent outright, rather than flipping it."
  def set_auto_indent(on?) when is_boolean(on?),
    do: GenServer.cast(__MODULE__, {:set_auto_indent, on?})

  def set_search_results_view(view) when view in [:tree, :list],
    do: GenServer.cast(__MODULE__, {:set_search_results_view, view})

  def set_primary_modifier(modifier) when modifier in [:ctrl, :meta],
    do: GenServer.cast(__MODULE__, {:set_primary_modifier, modifier})

  # Set rather than flip. A caller that wants a guide OFF has to read the
  # current value first to know whether to toggle, and then it is racing every
  # other thing that can change it.
  def set_current_line_highlight(on?) when is_boolean(on?),
    do: GenServer.cast(__MODULE__, {:set_current_line_highlight, on?})

  def set_current_column_highlight(on?) when is_boolean(on?),
    do: GenServer.cast(__MODULE__, {:set_current_column_highlight, on?})

  def toggle_file_nav, do: GenServer.cast(__MODULE__, :toggle_file_nav)
  def toggle_action_feedback, do: GenServer.cast(__MODULE__, :toggle_action_feedback)
  def toggle_menu_shortcuts, do: GenServer.cast(__MODULE__, :toggle_menu_shortcuts)
  def toggle_syntax_highlighting, do: GenServer.cast(__MODULE__, :toggle_syntax_highlighting)

  @doc "Show the file-navigator sidebar. Idempotent, unlike `toggle_file_nav/0`."
  def open_file_nav, do: GenServer.cast(__MODULE__, :open_file_nav)

  @doc "Close the file navigator. The counterpart to open_file_nav/0 — toggling is not the same thing when you need a known state."
  def close_file_nav, do: GenServer.cast(__MODULE__, :close_file_nav)

  @doc """
  Close the file navigator and say so, in ONE published snapshot.

  Closing it and raising the status message separately publishes twice a few
  milliseconds apart, and both are layout changes — the sidebar going away,
  then the status strip appearing. That is two full chrome rebuilds in a row,
  and the second can delete a component the first has only just started. One
  commit, one rebuild.
  """
  def close_file_nav(status) when is_binary(status),
    do: GenServer.cast(__MODULE__, {:close_file_nav, status})

  @doc "Show the project-search results pane in the sidebar slot. Idempotent."
  def open_project_search, do: GenServer.cast(__MODULE__, :open_project_search)

  @doc "Hide the project-search pane; the file navigator (if on) shows again."
  def close_project_search, do: GenServer.cast(__MODULE__, :close_project_search)

  @doc "Show version control's changed files, remembering what the sidebar held."
  def open_changes, do: GenServer.cast(__MODULE__, :open_changes)

  @doc "Give the sidebar back what it held before `open_changes/0`, and its width."
  def close_changes, do: GenServer.cast(__MODULE__, :close_changes)

  @doc "Match Case and Regex, as the find bar's toggles set them."
  def set_search_opts([case_sensitive: case_sensitive, regex: regex] = opts)
      when is_boolean(case_sensitive) and is_boolean(regex),
      do: GenServer.cast(__MODULE__, {:set_search_opts, opts})

  @doc "Both find options off, as at startup."
  def reset_search_opts, do: set_search_opts(@initial.search_opts)

  @doc "Set the remembered file-navigator width in pixels."
  def set_file_nav_width(width) when is_integer(width) and width in @file_nav_width_range do
    GenServer.cast(__MODULE__, {:set_file_nav_width, width})
  end

  @doc "The left side's share of a comparison, in thousandths."
  def set_diff_split(share) when is_integer(share) and share in @diff_split_range do
    GenServer.cast(__MODULE__, {:set_diff_split, share})
  end

  def diff_split_range, do: @diff_split_range

  @doc "Notify subscribers that the filesystem tree beneath the navigator root changed."
  def refresh_file_nav, do: GenServer.cast(__MODULE__, :refresh_file_nav)

  @doc "Set the root directory displayed by the file navigator."
  def set_file_nav_path(path) when is_binary(path) do
    GenServer.cast(__MODULE__, {:set_file_nav_path, Path.expand(path)})
  end

  def set_tab_width(n) when is_integer(n) and n in 2..12 do
    GenServer.cast(__MODULE__, {:set_tab_width, n})
  end

  # 72pt is presentation size: a demo on a projector, or a screen across the
  # room, and it still leaves a dozen lines in a normal window.
  @text_size_range 12..72
  def text_size_range, do: @text_size_range

  def set_text_size(n) when is_integer(n) and n in @text_size_range do
    GenServer.cast(__MODULE__, {:set_text_size, n})
  end

  def set_fold_level(n) when is_integer(n) and n in 1..5 do
    GenServer.cast(__MODULE__, {:set_fold_level, n})
  end

  @doc "Choose the colour scheme. See `Quillex.GUI.Palette.themes/0`."
  def set_theme(id) when is_atom(id) do
    true = Quillex.GUI.Palette.known?(id)
    GenServer.cast(__MODULE__, {:set_theme, id})
  end

  # 400% is for a talk on a projector, where 200% was still small print.
  @chrome_zoom_range 50..400
  def chrome_zoom_range, do: @chrome_zoom_range

  def set_chrome_zoom(n) when is_integer(n) and n in @chrome_zoom_range,
    do: GenServer.cast(__MODULE__, {:set_chrome_zoom, n})

  @doc "Show a transient status-bar message; the store clears it after eight seconds."
  def show_status(message, severity)
      when is_binary(message) and severity in [:info, :warning, :error] do
    GenServer.cast(__MODULE__, {:show_status, message, severity})
  end

  @doc """
  A status about one buffer (its uuid), which `clear_status_about/1` takes down
  as soon as it stops being true: "changed on disk" or "deleted from disk" once
  a save has made the disk hold the buffer's text (QA B-232).
  """
  def show_status(message, severity, about)
      when is_binary(message) and severity in [:info, :warning, :error] do
    GenServer.cast(__MODULE__, {:show_status, message, severity, about})
  end

  @doc "Clear the status if the one showing is still the one shown `about` that buffer."
  def clear_status_about(about), do: GenServer.cast(__MODULE__, {:clear_status_about, about})

  @doc "Show low-level editor feedback when the View preference is enabled."
  def show_action_feedback(message) when is_binary(message) do
    GenServer.cast(__MODULE__, {:show_action_feedback, message})
  end

  @doc """
  Synchronous heartbeat: returns after all casts queued before this call have
  been processed. Lets tests observe a burst of casts deterministically.
  """
  def sync, do: GenServer.call(__MODULE__, :sync)

  # ── GenServer ──

  def init(:ok) do
    Scenic.PubSub.register(Sources.view())

    # Saved defaults, if the person ever chose to save any (View → Save
    # Settings as Default). Merged over the built-in defaults, so a settings
    # file that names only two keys changes only those two.
    view =
      %{
        @initial
        | file_nav_path: File.cwd!(),
          primary_modifier: Quillex.Shortcuts.default_primary_modifier()
      }
      |> Map.merge(Map.take(Quillex.SettingsFile.load(), Map.keys(@initial)))

    # Whatever the setting turned out to be — platform default or saved
    # choice — the widgets have to be told before they see a keystroke.
    Quillex.Shortcuts.apply(view.primary_modifier)

    Scenic.PubSub.publish(Sources.view(), view)
    # status_ref stamps the current status message so a stale clear-timer
    # cannot erase a newer message — bookkeeping, deliberately NOT published.
    # status_about is {status_ref, buffer uuid} for a status about one buffer:
    # any newer status re-stamps status_ref, so a stale pair never matches.
    # side_before is what the changes list took the slot from, while it is open.
    {:ok, %{view: view, status_ref: nil, status_about: nil, side_before: nil}}
  end

  def handle_call(:sync, _from, state), do: {:reply, :ok, state}

  def handle_cast(:toggle_line_numbers, state) do
    {:noreply,
     publish(state, %{state.view | show_line_numbers: not state.view.show_line_numbers})}
  end

  def handle_cast(:toggle_matching_brace, state) do
    {:noreply,
     publish(state, %{state.view | show_matching_brace: not state.view.show_matching_brace})}
  end

  def handle_cast(:toggle_auto_indent, state) do
    {:noreply, publish(state, %{state.view | auto_indent: not state.view.auto_indent})}
  end

  def handle_cast({:set_auto_indent, on?}, state) do
    {:noreply, publish(state, %{state.view | auto_indent: on?})}
  end

  def handle_cast({:set_search_results_view, view}, state) do
    {:noreply, publish(state, %{state.view | search_results_view: view})}
  end

  def handle_cast({:set_primary_modifier, modifier}, state) do
    # The widget library reads its own copy — it cannot depend on this
    # application — so the two are set together and never separately.
    Quillex.Shortcuts.apply(modifier)
    {:noreply, publish(state, %{state.view | primary_modifier: modifier})}
  end

  def handle_cast({:set_current_line_highlight, on?}, state) do
    {:noreply, publish(state, %{state.view | highlight_current_line: on?})}
  end

  def handle_cast({:set_current_column_highlight, on?}, state) do
    {:noreply, publish(state, %{state.view | highlight_current_column: on?})}
  end

  def handle_cast(:toggle_current_line_highlight, state) do
    {:noreply,
     publish(state, %{state.view | highlight_current_line: not state.view.highlight_current_line})}
  end

  def handle_cast(:toggle_current_column_highlight, state) do
    {:noreply,
     publish(state, %{
       state.view
       | highlight_current_column: not state.view.highlight_current_column
     })}
  end

  def handle_cast(:toggle_word_wrap, state) do
    {:noreply, publish(state, %{state.view | word_wrap: not state.view.word_wrap})}
  end

  def handle_cast(:toggle_file_nav, state) do
    {:noreply, publish(state, %{state.view | show_file_nav: not state.view.show_file_nav})}
  end

  def handle_cast(:toggle_action_feedback, state) do
    {:noreply,
     publish(state, %{state.view | show_action_feedback: not state.view.show_action_feedback})}
  end

  def handle_cast(:toggle_menu_shortcuts, state) do
    {:noreply,
     publish(state, %{state.view | show_menu_shortcuts: not state.view.show_menu_shortcuts})}
  end

  def handle_cast(:toggle_syntax_highlighting, state) do
    {:noreply,
     publish(state, %{state.view | syntax_highlighting: not state.view.syntax_highlighting})}
  end

  def handle_cast(:close_file_nav, state) do
    {:noreply, publish(state, %{state.view | show_file_nav: false})}
  end

  def handle_cast({:close_file_nav, status}, state) do
    ref = make_ref()
    Process.send_after(self(), {:clear_status, ref}, @status_clear_ms)

    state =
      publish(state, %{
        state.view
        | show_file_nav: false,
          status_message: status,
          status_severity: :info
      })

    {:noreply, %{state | status_ref: ref}}
  end

  def handle_cast(:open_file_nav, state) do
    {:noreply, publish(state, %{state.view | show_file_nav: true})}
  end

  # Results rows are wider than file names: give the pane room the first time,
  # but never shrink a width the user chose.
  @rows_min_width 360

  def handle_cast(:open_project_search, state) do
    width = max(state.view.file_nav_width, @rows_min_width)
    {:noreply, publish(state, %{put_side(state.view, :search) | file_nav_width: width})}
  end

  # A search opened over the changes list gives way to it again. Closed there,
  # it is closed: leaving version control does not bring it back.
  def handle_cast(:close_project_search, %{view: %{side_mode: :search}} = state) do
    case state.side_before do
      nil ->
        {:noreply, publish(state, put_side(state.view, :files))}

      before ->
        state = %{state | side_before: %{before | side_mode: :files}}
        {:noreply, publish(state, put_side(state.view, :changes))}
    end
  end

  def handle_cast(:close_project_search, state), do: {:noreply, state}

  def handle_cast(:open_changes, %{side_before: nil} = state) do
    width = max(state.view.file_nav_width, @rows_min_width)

    before = %{
      side_mode: state.view.side_mode,
      width: state.view.file_nav_width,
      widened_to: width
    }

    {:noreply,
     publish(
       %{state | side_before: before},
       %{put_side(state.view, :changes) | file_nav_width: width}
     )}
  end

  def handle_cast(:open_changes, state),
    do: {:noreply, publish(state, put_side(state.view, :changes))}

  def handle_cast(:close_changes, %{side_before: nil} = state), do: {:noreply, state}

  # A width the user chose meanwhile is kept.
  def handle_cast(:close_changes, %{side_before: before, view: view} = state) do
    width =
      if view.file_nav_width == before.widened_to, do: before.width, else: view.file_nav_width

    {:noreply,
     publish(
       %{state | side_before: nil},
       %{put_side(view, before.side_mode) | file_nav_width: width}
     )}
  end

  def handle_cast({:set_search_opts, opts}, state) do
    {:noreply, publish(state, %{state.view | search_opts: opts})}
  end

  def handle_cast({:set_file_nav_width, width}, state) do
    {:noreply, publish(state, %{state.view | file_nav_width: width})}
  end

  def handle_cast({:set_diff_split, share}, state) do
    {:noreply, publish(state, %{state.view | diff_split: share})}
  end

  def handle_cast(:refresh_file_nav, state) do
    {:noreply,
     publish(state, %{state.view | file_nav_revision: state.view.file_nav_revision + 1})}
  end

  def handle_cast({:set_file_nav_path, path}, state) do
    new_view = %{
      state.view
      | file_nav_path: path,
        file_nav_revision: state.view.file_nav_revision + 1
    }

    {:noreply, publish(state, new_view)}
  end

  def handle_cast({:set_tab_width, n}, state) do
    {:noreply, publish(state, %{state.view | tab_width: n})}
  end

  def handle_cast({:set_text_size, n}, state) do
    {:noreply, publish(state, %{state.view | text_size: n})}
  end

  def handle_cast({:set_fold_level, n}, state) do
    {:noreply, publish(state, %{state.view | fold_level: n})}
  end

  def handle_cast({:set_theme, id}, state) do
    {:noreply, publish(state, %{state.view | theme: id})}
  end

  def handle_cast({:set_chrome_zoom, n}, state) do
    {:noreply, publish(state, %{state.view | chrome_zoom: n})}
  end

  def handle_cast({:show_status, message, severity}, state) do
    show_status_now(state, message, severity)
  end

  def handle_cast({:show_status, message, severity, about}, state) do
    {:noreply, state} = show_status_now(state, message, severity)
    {:noreply, %{state | status_about: {state.status_ref, about}}}
  end

  def handle_cast(
        {:clear_status_about, about},
        %{status_ref: ref, status_about: {ref, about}} = state
      ) do
    state = publish(state, %{state.view | status_message: nil})
    {:noreply, %{state | status_ref: nil, status_about: nil}}
  end

  def handle_cast({:clear_status_about, _about}, state), do: {:noreply, state}

  def handle_cast(
        {:show_action_feedback, _message},
        %{view: %{show_action_feedback: false}} = state
      ),
      do: {:noreply, state}

  def handle_cast({:show_action_feedback, message}, state) do
    show_status_now(state, message, :info)
  end

  defp show_status_now(state, message, severity) do
    ref = make_ref()
    Process.send_after(self(), {:clear_status, ref}, @status_clear_ms)

    state = publish(state, %{state.view | status_message: message, status_severity: severity})
    {:noreply, %{state | status_ref: ref}}
  end

  def handle_info({:clear_status, ref}, %{status_ref: ref} = state) do
    state = publish(state, %{state.view | status_message: nil})
    {:noreply, %{state | status_ref: nil}}
  end

  # A newer show_status re-stamped status_ref — this timer is stale, ignore it
  def handle_info({:clear_status, _stale_ref}, state), do: {:noreply, state}

  # ── Internals ──

  defp put_side(view, mode),
    do: %{view | side_mode: mode, show_project_search: mode == :search}

  # The single commit point: every mutation publishes the full view map.
  defp publish(state, new_view) do
    Scenic.PubSub.publish(Sources.view(), new_view)
    %{state | view: new_view}
  end
end
