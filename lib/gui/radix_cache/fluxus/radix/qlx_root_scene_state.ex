defmodule Quillex.RootScene.State do
  @moduledoc """
  RootScene's working state — a local view assembled from the RadixCache
  stores plus scene-owned transient interaction state.

  Ownership:
  - `buffers` / `active_buf` mirror the `:radix_buffers` store (BufferManager)
  - editor settings, file-nav flags and the status message mirror the
    `:radix_view` store (ViewStore) — see @view_keys in the scene
  - `vcs` mirrors the `:radix_vcs` store (VcsStore)
  - search-bar and dialog flags are scene-owned transient interaction state:
    single-consumer chrome whose choreography (child blur/focus sequencing,
    word-under-cursor prefill) lives in the scene process by design
  - file-navigator resize hover/drag flags and its live width preview are
    scene-owned gesture state; only the resulting width and visibility are
    committed to `ViewStore` when the gesture ends
  - `frame` and `cursor_pos` are per-scene input/layout state
  """
  use StructAccess

  defstruct frame: nil,
            buffers: [],
            active_buf: nil,
            # Editor settings (synced with View menu toggles)
            show_line_numbers: true,
            show_matching_brace: true,
            highlight_current_line: false,
            highlight_current_column: false,
            highlight_matching_words: true,
            word_wrap: false,
            auto_indent: true,
            tab_width: 4,
            text_size: 24,
            fold_level: 1,
            show_action_feedback: true,
            show_menu_shortcuts: true,
            syntax_highlighting: true,
            # The colour scheme, mirrored from ViewStore. One palette drives
            # the editor and every piece of chrome — see Quillex.GUI.Palette.
            theme: :alchemical_dark,
            # Which key means "command" — :ctrl, or :meta (⌘) on a Mac.
            # Mirrored from ViewStore; the menus print it beside every row.
            primary_modifier: :ctrl,
            chrome_zoom: 100,
            # File navigator sidebar
            show_file_nav: false,
            file_nav_path: nil,
            file_nav_width: 250,
            file_nav_revision: 0,
            file_nav_resize_hovered: false,
            file_nav_resizing: false,
            file_nav_resize_hide?: false,
            # The partition of a comparison: the left side's share, in
            # thousandths, and the drag that changes it. ViewStore has the
            # share once the pill is let go.
            diff_split: 500,
            split_hovered: false,
            split_resizing: false,
            # {x, when, how many} of the last clicks on its pill; nil after a drag.
            split_pressed: nil,
            # What the sidebar slot holds: :files | :search | :changes. With
            # :files it is open only if show_file_nav; the others open it.
            side_mode: :files,
            # The navigator's expansion, selection and scroll while another
            # pane has its slot, as {root, snapshot}. Its process is gone then.
            file_nav_memory: nil,
            # Version control: VcsStore's snapshot. The mode is on when
            # `vcs.active?`, whatever the sidebar shows.
            vcs: Quillex.RadixCache.VcsStore.initial(),
            # The files there are, when all are listed: TreeStore's snapshot.
            tree: Quillex.RadixCache.TreeStore.initial(),
            # The search for a bad commit: BisectStore's snapshot.
            bisect: Quillex.RadixCache.BisectStore.initial(),
            # The navigator's tree, as `file_nav_memory`, until the list of changes
            # has taken over what was open and how far it was scrolled. Then
            # `carried_top`, %{path:, below:}, is the row that was at the top,
            # until that is listed.
            carried_tree: nil,
            carried_top: nil,
            # Entering the mode gives the keyboard to the list, which is there
            # only once ViewStore has answered.
            changes_take_keyboard?: false,
            # How the editor area shows the file being compared:
            #   :off       - the editor, as ever
            #   :both      - base and working copy side by side
            #   :base_only - the file is gone from the working copy
            #   {:message, sentence} - it cannot be shown as text
            # Under the last two the document is covered, and must not type.
            # See Quillex.GUI.Comparison. `diff` is what that is made from:
            # DiffStore's snapshot, less what changes with each keystroke.
            compare: :off,
            diff: %{
              path: nil,
              area: nil,
              target: nil,
              state: :none,
              left: nil,
              right: nil,
              sizes: nil
            },
            # A file on its way to being shown, and where to go in it:
            # %{path:, at: :first | :last} (its first change, or its last).
            landing: nil,
            # The change that was chosen and could not be opened: %{path:, reason:}.
            unopened: nil,
            # The "Compare against" dialog while it is open: what
            # Quillex.GUI.BasePickerModel.new/0 gives, and who had the keyboard
            # (`back_to`). `base_asked` is the lack of a base it has opened
            # for by itself: once is enough. The questions before a bisect, and
            # before a command of the user's answers in it, are asked in it too.
            vcs_picker: nil,
            base_asked: nil,
            # The question that is up about writing to the repository, and who had
            # the keyboard: %{about: :trust | :bisect_trust | {:discard, what} |
            # {:bisect_run, command, prepare}, back_to:} or nil.
            vcs_prompt: nil,
            # Asked to go to the commit box, which the comparison on its way has.
            commit_due?: false,
            # The box is there for this once: it is not one of the settings.
            commit_once?: false,
            # Project search: layout flag mirrors ViewStore; the snapshot
            # (query, scope, results) mirrors ProjectSearchStore.
            show_project_search: false,
            project_search: nil,
            # What the pane's query field is seeded with when it opens — the
            # word under the cursor, or whatever the last search was. The pane
            # owns the field from then on; this is only the seed.
            project_search_query: "",
            # Which of the pane's fields the keyboard lands in when it opens:
            # Ctrl+Shift+F means the query, Ctrl+Shift+H the replacement.
            project_search_focus_field: :query,
            # Is the panel under the gear of the sidebar's pane open?
            side_settings_open?: false,
            # The reusable preview tab. Walking thirty results must leave one
            # tab open, not thirty, so a result opens into this slot and the
            # next result replaces it. Double-clicking the tab, or editing the
            # file, promotes it to an ordinary tab and clears this.
            preview_buf_uuid: nil,
            # Which pane owns the keyboard: :buffer, :side_pane, or :base_pane,
            # the left side of a comparison.
            #
            # Focus used to be derived twice, in two places that disagreed. The
            # renderizer recreated the buffer pane with `focused: not
            # show_search_bar`, so any re-render while the project search pane
            # was open handed the keyboard BACK to the buffer without taking it
            # off the pane — and both then consumed every keystroke. The
            # symptom was text appearing in the document and the search field
            # at the same time.
            #
            # So it is recorded once, here, and the renderizer reads it rather
            # than guessing. Clicks reach a component, not this scene (see the
            # note on :focus_taken in the scene), so the components report the
            # click and this scene decides who holds the keyboard.
            keyboard_owner: :buffer,
            # The document was to have it, and is out of sight (see `compare`).
            keyboard_due?: false,
            # Modal dialogs
            show_file_picker: false,
            show_unsaved_prompt: false,
            show_about: false,
            show_shortcuts: false,
            pending_close_buf_ref: nil,
            quit_dirty_buffers: [],
            pending_nav_delete: [],
            show_nav_delete_prompt: false,
            # Save As onto another existing file asks first (B-021): the
            # chosen path waits here while "Replace it?" is up.
            pending_save_replace: nil,
            show_save_replace_prompt: false,
            # Save on the Unsaved Changes prompt of an untitled buffer goes
            # through Save As: the buffer's uuid waits here so that buffer
            # closes once the write lands. Any other way out clears it.
            close_after_save_as: nil,
            # The buffer the Save As picker was opened for: Save writes THIS
            # one, even if another became active behind the dialog (QA B-209).
            save_as_buf: nil,
            # Tab context menu (right-click on a tab): nil while closed, or
            # %{uuid: tab_uuid, pos: {x, y}} while the popup is up. Scene-owned
            # transient interaction state, like the other dialog flags.
            tab_context_menu: nil,
            # Buffers queued by a tab-context bulk close while its single
            # "Unsaved Changes" prompt is up. The whole batch waits on one
            # answer: discard closes them all, cancel closes none.
            pending_tab_context_close: [],
            show_project_replace_prompt: false,
            pending_project_replacement: nil,
            # "Save Settings as Default" explains itself before it writes
            # anything — it is the one action here that outlives the session.
            show_save_settings_prompt: false,
            # Go to Line (Ctrl+G). The digits are collected by RootScene itself
            # rather than by a text-input component: the prompt accepts only
            # digits, so a full editable field would be more machinery than the
            # interaction deserves.
            show_goto_line: false,
            # The pointer is on the close of this prompt, or of the one below.
            prompt_close_lit?: false,
            goto_line_input: "",
            # Ctrl+A selected the whole number: the next digit replaces it (QA B-334).
            goto_line_all_selected: false,
            # Where typing lands in the number, a grapheme index (QA B-348).
            goto_line_caret: 0,
            # Search Filename (Mod+P). Same scene-owned popup contract as Go
            # to Line: RootScene collects the keystrokes and draws the prompt
            # itself. The file listing is taken once, when the popup opens —
            # a keystroke filters the list, it never re-walks the tree.
            show_file_finder: false,
            file_finder_input: "",
            # Ctrl+A selected the whole query, as goto_line_all_selected.
            file_finder_all_selected: false,
            # Where typing lands in the query, as goto_line_caret.
            file_finder_caret: 0,
            file_finder_root: nil,
            file_finder_index: [],
            file_finder_results: [],
            file_finder_selected: 0,
            # Search bar
            show_search_bar: false,
            search_query: "",
            # Find options for the in-buffer search: ViewStore's, mirrored
            # here so a re-run (F3, or a fresh query) uses the same ones the
            # person can see are lit.
            search_opts: [case_sensitive: false, regex: false],
            search_current_match: 0,
            search_total_matches: 0,
            # Replace mode (Ctrl+H)
            show_replace: false,
            # What the find bar's own fields hold that the bar alone would
            # lose: the bar is re-created over a moved buffer pane (side pane
            # opened, chrome zoomed), and comes back with these.
            search_replace_query: "",
            search_focused_field: :search,
            # Cursor position tracking for scroll routing
            cursor_pos: {0, 0},
            # Transient status notification, mirrored from ViewStore (:radix_view).
            # The show/clear lifecycle — including the stale-timer guard — lives in
            # Quillex.RadixCache.ViewStore.
            # string or nil
            status_message: nil,
            # :info | :warning | :error
            status_severity: :info

  def new(%{frame: %Widgex.Frame{} = frame, buffers: buffers}) when is_list(buffers) do
    %__MODULE__{
      frame: frame,
      buffers: buffers,
      active_buf: hd(buffers),
      file_nav_path: File.cwd!()
    }
  end

  # this is a convenience function so we can pass in a %Scenic.Scene{}
  def active_buf(%{assigns: %{state: state}}) do
    active_buf(state)
  end

  def active_buf(%__MODULE__{} = state) do
    # # we count buffers starting at one, need to offset this cause Elixir uses zero for Enums
    # Enum.at(state.buffers, state.active_buf - 1)
    state.active_buf
  end
end
