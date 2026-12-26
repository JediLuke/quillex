defmodule Quillex.RootScene do
  use Scenic.Scene
  alias Quillex.RootScene

  alias Quillex.GUI.{
    BasePickerModel,
    BisectCommandModel,
    ChangesPaneModel,
    Comparison,
    QueryEdit,
    Staging
  }

  alias Quillex.VCS.Change

  alias Quillex.RadixCache.{
    BisectStore,
    BlameStore,
    DiffStore,
    PaneStore,
    Sources,
    VcsStore,
    ViewStore
  }

  require Logger

  # Layout constants — must stay in sync with qlx_root_scene_renderizer.ex
  @top_bar_height 35
  # Taken from the component rather than guessed at. The bar owns its own
  # height, and a copy of it here drifts the moment the bar is restyled —
  # leaving the editor's frame carved for a bar of the wrong size.

  # The widest dropdown the IconMenu draws (its default dropdown_max_width).
  @dropdown_max_width 420

  @double_click_ms 400
  @drag_slop 3
  @file_nav_collapse_threshold 110
  @file_nav_min_width 160
  @file_nav_max_width 800

  # The pseudo-path of the search pane's "Files matching by name" group —
  # matched in :open_match events, where its rows carry an index rather
  # than a line number. See Quillex.GUI.SearchPaneModel.filename_matches_path/0.
  @filename_matches_path Quillex.GUI.SearchPaneModel.filename_matches_path()

  # How many rows the Search Filename popup shows at once. More is a
  # narrower query away, and the popup should never cover the document.
  @file_finder_max_rows 8

  # The keys that move the caret in Go to Line's number and the file
  # finder's query, and which way (QA B-348).
  @query_move_dirs %{key_left: :left, key_right: :right, key_home: :home, key_end: :end}
  @query_moves Map.keys(@query_move_dirs)

  # Tab context menu (right-click on a tab): the popup's row geometry, shared
  # by the renderer and the click hit-test below.
  @tab_ctx_menu_width 220
  @tab_ctx_row_height 28
  @tab_ctx_pad 6
  @tab_ctx_items [
    {:close_others, "Close Other Tabs"},
    {:close_right, "Close Tabs to the Right"},
    {:close_all, "Close All Tabs"}
  ]

  # the way input works is that we route input to the active buffer
  # component, which then converts it to actions, which are then then
  # propagated back up - so basically input is handled at the "lowest level"
  # in the tree that we can route it to (i.e. before it needs to cause
  # some other higher-level state to re-compute), and these components
  # have the responsibility of converting the input to actions. The
  # Quillex.GUI.Components.Buffer component simply casts these up to it's
  # parent, which is this RootScene, which then processes the actions

  # `Comparison.covered?/1`, for a function head.
  defguardp is_covering(compare) when compare not in [:off, :both]

  # Alt and Mod, in either order, and nothing else.
  defguardp is_staging_chord(mods)
            when (hd(mods) == :alt and hd(tl(mods)) in [:ctrl, :meta, :super]) or
                   (hd(tl(mods)) == :alt and hd(mods) in [:ctrl, :meta, :super])

  def init(%Scenic.Scene{} = scene, _args, _opts) do
    # if there aren't any buffers, initialize a new (empty) buffer on startup
    # checking with BufferManager on startup is cruicial for recovering from GUI crashes
    # cause we initialize with the correct state again
    buffers =
      case Quillex.Buffer.BufferManager.list_buffers() do
        [] ->
          # Quillex uses simple :edit mode (notepad-style)
          mode = Application.get_env(:quillex, :default_buffer_mode, :edit)
          Logger.info("Creating initial buffer with mode: #{inspect(mode)}")
          {:ok, buf_ref} = Quillex.Buffer.BufferManager.new_buffer(%{mode: mode})
          [buf_ref]

        buffers ->
          buffers
      end

    state =
      Quillex.RootScene.State.new(%{
        frame: Widgex.Frame.new(scene.viewport),
        buffers: buffers
      })

    # need to pass in scene so we can cast to children, even though we would never do that during init
    # On init, old_state is nil (no previous state)
    graph = Quillex.RootScene.Renderizer.render(Scenic.Graph.build(), scene, nil, state)

    scene =
      scene
      |> assign(state: state)
      |> assign(resize_scheduler: Quillex.GUI.ResizeScheduler.new())
      |> assign(graph: graph)
      |> push_graph(graph)

    Process.register(self(), __MODULE__)

    # Subscribe to the stores AFTER the first push: the retained snapshots
    # arrive as normal updates instead of racing init
    Scenic.PubSub.subscribe(Quillex.RadixCache.Sources.buffers())
    Scenic.PubSub.subscribe(Quillex.RadixCache.Sources.view())
    Scenic.PubSub.subscribe(Quillex.RadixCache.Sources.project_search())
    Scenic.PubSub.subscribe(Quillex.RadixCache.Sources.vcs())
    Scenic.PubSub.subscribe(Sources.diff_shown())
    Scenic.PubSub.subscribe(Sources.bisect())
    Scenic.PubSub.subscribe(Sources.tree())

    # Request input types for the root scene:
    # - :viewport  — resize/reshape events
    # - :cursor_pos — cursor tracking for scroll routing and close-on-outside-click
    # - :cursor_scroll — routing scroll events to the right child component
    # - :cursor_button — close-on-outside-click for menus and the search bar
    # - :key  — keyboard shortcuts (Ctrl+N, Ctrl+O, Ctrl+W, Ctrl+D)
    #           fired at root scene level so shortcuts work regardless of which
    #           child has focus.
    #
    # NOTE: Ctrl+H (Find & Replace) and Ctrl+F (Find) are intentionally NOT
    # handled here. They reach the root scene via the TextField → cast_parent
    # → handle_event path. Adding them to handle_input causes double-firing
    # (both handle_input AND handle_event fire for the same keystroke) which
    # crashes the root scene. The handle_event path alone is sufficient.
    #
    # TextField (child component) also independently requests :cursor_button for
    # cursor positioning and :key for text editing. Both can coexist: they are
    # separate GenServer processes and each receives its own copy of the event.
    # The root scene handlers guard on specific Ctrl+key combos, so regular
    # keystrokes fall through to the catch-all with no side effects.
    request_input(scene, [:viewport, :cursor_pos, :cursor_scroll, :cursor_button, :key])

    {:ok, scene}
  end

  # Every keystroke Scenic delivers arrives here first, and the command key is
  # rewritten to :ctrl before anything looks at it. On a Mac that key is
  # Command, which Scenic reports as :meta; on Linux it is Control and this is
  # the identity. Doing it once, here, is why the forty clauses below can each
  # say [:ctrl] and be right on both platforms.
  def handle_input({:key, {key, action, mods}}, context, scene),
    do: route_input({:key, {key, action, Quillex.Shortcuts.normalize(mods)}}, context, scene)

  def handle_input(input, context, scene), do: route_input(input, context, scene)

  # NOTE: "Verify File" (run_verification) has no keyboard shortcut.
  # The original Ctrl+V+F design used string-format patterns that Scenic 0.12
  # never delivers (Scenic uses atom keys like :key_f, not strings like "f").
  # Additionally, "v" is not a GLFW modifier key, so the chord cannot be
  # expressed as a simultaneous modifier combination. Access via File menu only.

  # "Compare against" is a component with the keyboard to itself; here are only
  # a click beside it, and the way out of the mode it belongs to.
  defp route_input(
         {:cursor_button, {_button, 1, _mods, _coords}},
         :base_picker_backdrop,
         %{assigns: %{state: %{vcs_picker: %{}}}} = scene
       ),
       do: {:noreply, close_picker(scene)}

  defp route_input(
         {:key, {:key_g, 1, [:ctrl, :shift]}},
         _context,
         %{assigns: %{state: %{vcs_picker: %{}}}} = scene
       ) do
    VcsStore.leave()
    {:noreply, scene}
  end

  defp route_input({kind, _}, _context, %{assigns: %{state: %{vcs_picker: %{}}}} = scene)
       when kind in [:key, :codepoint, :cursor_button, :cursor_scroll],
       do: {:noreply, scene}

  # Go to Line prompt owns the keyboard entirely while it is open. These clauses
  # come FIRST so a digit does not also trip a document shortcut underneath.
  # Ctrl+V pastes a line number into it, as Sublime's Goto Line does (QA B-158).
  defp route_input(
         {:key, {:key_v, 1, [:ctrl]}},
         _context,
         %{assigns: %{state: %{show_goto_line: true}}} = scene
       ) do
    with text when is_binary(text) <- Quillex.Buffer.ClipboardAdapter.paste_result(),
         digits = String.trim(text),
         true <- digits =~ ~r/\A[0-9]+\z/ do
      state = scene.assigns.state

      {:noreply, update_goto_line(scene, QueryEdit.insert(goto_line_field(state), digits))}
    else
      {:error, reason} -> clipboard_failed(scene, :paste, reason)
      false -> clipboard_failed(scene, :paste, "the clipboard does not hold a line number")
    end
  end

  # Ctrl+A selects the whole number, drawn selected; the next digit, paste
  # or Backspace replaces it, as in a text field (QA B-334).
  defp route_input(
         {:key, {:key_a, action, [:ctrl]}},
         _context,
         %{assigns: %{state: %{show_goto_line: true}}} = scene
       )
       when action in [1, 2] do
    state = scene.assigns.state

    new_state = %{
      state
      | goto_line_all_selected: true,
        goto_line_caret: String.length(state.goto_line_input)
    }

    graph = goto_line_graph(scene.assigns.graph, new_state)
    {:noreply, scene |> assign(state: new_state) |> assign(graph: graph) |> push_graph(graph)}
  end

  # Key repeat (action 2) counts as a press, as in the file finder below:
  # a held Backspace clears the number, a held digit repeats (QA B-221).
  defp route_input(
         {:key, {key, action, mods}},
         _context,
         %{assigns: %{state: %{show_goto_line: true}}} = scene
       )
       when action in [1, 2] do
    state = scene.assigns.state

    case key do
      :key_enter ->
        commit_goto_line(scene)

      :key_kpenter ->
        commit_goto_line(scene)

      # Scenic reports Escape as :key_esc; :key_escape is accepted too so the
      # prompt does not depend on which spelling a driver happens to send.
      k when k in [:key_esc, :key_escape] ->
        {:noreply, hide_goto_line(scene)}

      :key_backspace ->
        {:noreply, update_goto_line(scene, QueryEdit.backspace(goto_line_field(state), mods))}

      :key_delete ->
        {:noreply, update_goto_line(scene, QueryEdit.delete(goto_line_field(state), mods))}

      k when k in @query_moves and mods in [[], [:ctrl]] ->
        dir = Map.fetch!(@query_move_dirs, k)
        {:noreply, update_goto_line(scene, QueryEdit.move(goto_line_field(state), dir, mods))}

      _ ->
        case goto_line_digit(key) do
          nil ->
            {:noreply, scene}

          d ->
            {:noreply, update_goto_line(scene, QueryEdit.insert(goto_line_field(state), d))}
        end
    end
  end

  # Swallow key-release and codepoint events too, so nothing leaks to the
  # document while the prompt is up.
  defp route_input(
         {:key, {_key, 0, _mods}},
         _context,
         %{assigns: %{state: %{show_goto_line: true}}} = scene
       ),
       do: {:noreply, scene}

  defp route_input(
         {:codepoint, _},
         _context,
         %{assigns: %{state: %{show_goto_line: true}}} = scene
       ),
       do: {:noreply, scene}

  defp route_input(
         {:cursor_button, {:btn_left, 1, _mods, coords}},
         _context,
         %{assigns: %{state: %{show_goto_line: true}}} = scene
       ) do
    case goto_line_hit(scene.assigns.state, coords) do
      :first -> jump_to_line(scene, 1)
      :last -> jump_to_line(scene, length(active_buffer_lines(scene.assigns.state)))
      :go -> commit_goto_line(scene)
      :close -> {:noreply, hide_goto_line(scene)}
      :outside -> {:noreply, hide_goto_line(scene)}
      nil -> {:noreply, scene}
    end
  end

  # Search Filename popup — the same owns-the-keyboard-entirely contract as
  # Go to Line above, and for the same reason: a character typed into the
  # query must never also land in the document. Text arrives as codepoints;
  # keys handle everything a codepoint cannot say. Ctrl+V pastes the first
  # line of the clipboard into the query (QA B-158).
  defp route_input(
         {:key, {:key_v, action, [:ctrl]}},
         _context,
         %{assigns: %{state: %{show_file_finder: true}}} = scene
       )
       when action in [1, 2] do
    case Quillex.Buffer.ClipboardAdapter.paste_result() do
      {:error, reason} ->
        clipboard_failed(scene, :paste, reason)

      text ->
        [line | _] = String.split(text, ["\r\n", "\n", "\r"])
        state = scene.assigns.state
        {:noreply, update_file_finder(scene, QueryEdit.insert(file_finder_field(state), line))}
    end
  end

  # Ctrl+A selects the whole query, as in Go to Line above (QA B-334).
  defp route_input(
         {:key, {:key_a, action, [:ctrl]}},
         _context,
         %{assigns: %{state: %{show_file_finder: true}}} = scene
       )
       when action in [1, 2] do
    state = scene.assigns.state

    new_state = %{
      state
      | file_finder_all_selected: true,
        file_finder_caret: String.length(state.file_finder_input)
    }

    graph = file_finder_graph(scene.assigns.graph, new_state)
    {:noreply, scene |> assign(state: new_state) |> assign(graph: graph) |> push_graph(graph)}
  end

  defp route_input(
         {:key, {key, action, mods}},
         _context,
         %{assigns: %{state: %{show_file_finder: true}}} = scene
       )
       when action in [1, 2] do
    state = scene.assigns.state

    case key do
      :key_enter ->
        open_file_finder_result(scene, state.file_finder_selected)

      :key_kpenter ->
        open_file_finder_result(scene, state.file_finder_selected)

      k when k in [:key_esc, :key_escape] ->
        {:noreply, hide_file_finder(scene)}

      :key_backspace ->
        {:noreply, update_file_finder(scene, QueryEdit.backspace(file_finder_field(state), mods))}

      :key_delete ->
        {:noreply, update_file_finder(scene, QueryEdit.delete(file_finder_field(state), mods))}

      k when k in @query_moves and mods in [[], [:ctrl]] ->
        dir = Map.fetch!(@query_move_dirs, k)
        {_text, caret} = QueryEdit.move(file_finder_field(state), dir, mods)
        {:noreply, move_file_finder_caret(scene, caret)}

      :key_up ->
        {:noreply, move_file_finder_selection(scene, -1)}

      :key_down ->
        {:noreply, move_file_finder_selection(scene, 1)}

      _ ->
        {:noreply, scene}
    end
  end

  defp route_input(
         {:key, {_key, 0, _mods}},
         _context,
         %{assigns: %{state: %{show_file_finder: true}}} = scene
       ),
       do: {:noreply, scene}

  defp route_input(
         {:codepoint, {char, _mods}},
         _context,
         %{assigns: %{state: %{show_file_finder: true}}} = scene
       )
       when is_binary(char) do
    state = scene.assigns.state
    {:noreply, update_file_finder(scene, QueryEdit.insert(file_finder_field(state), char))}
  end

  defp route_input(
         {:cursor_button, {:btn_left, 1, _mods, coords}},
         _context,
         %{assigns: %{state: %{show_file_finder: true}}} = scene
       ) do
    case file_finder_hit(scene.assigns.state, coords) do
      {:result, idx} -> open_file_finder_result(scene, idx)
      :close -> {:noreply, hide_file_finder(scene)}
      :outside -> {:noreply, hide_file_finder(scene)}
      nil -> {:noreply, scene}
    end
  end

  # ── Tab context menu ──────────────────────────────────────────────────────
  #
  # Right-clicking a tab pops up bulk-close actions relative to THAT tab
  # (Close Other Tabs / Close Tabs to the Right / Close All Tabs). The scene
  # owns the popup the same way it owns the Go-to-Line prompt above; these
  # clauses are pattern-gated on the menu being open, so they sit in front of
  # the general key/click handling without changing it.

  # Scenic reports Escape as :key_esc. Nothing in this codebase ever sees
  # :key_escape, so matching it here would only make a test that sent the
  # wrong atom pass while the real key did nothing.
  defp route_input(
         {:key, {:key_esc, 1, _mods}},
         _context,
         %{assigns: %{state: %{tab_context_menu: %{}}}} = scene
       ) do
    {:noreply, hide_tab_context_menu(scene)}
  end

  # Swallow every other keystroke while the menu is up, the way Go to Line
  # does: a document shortcut firing underneath an open menu is never what
  # the user meant.
  defp route_input(
         {:key, _},
         _context,
         %{assigns: %{state: %{tab_context_menu: %{}}}} = scene
       ),
       do: {:noreply, scene}

  defp route_input(
         {:cursor_button, {:btn_left, 1, _mods, point}},
         _context,
         %{assigns: %{state: %{tab_context_menu: %{}}}} = scene
       ) do
    case tab_context_menu_hit(scene.assigns.state, point) do
      :outside -> {:noreply, hide_tab_context_menu(scene)}
      nil -> {:noreply, scene}
      action -> run_tab_context_action(scene, action)
    end
  end

  # A second right-click moves the menu to the newly clicked tab, or closes
  # it when the click lands anywhere else.
  defp route_input(
         {:cursor_button, {:btn_right, 1, _mods, point}},
         _context,
         %{assigns: %{state: %{tab_context_menu: %{}}}} = scene
       ) do
    scene = hide_tab_context_menu(scene)
    maybe_open_tab_context_menu(scene, point)
  end

  # Handle Ctrl+N keyboard shortcut for New Buffer
  # Creates a new empty buffer, equivalent to File → New Buffer. The new
  # document takes the keyboard: from the find bar or a side pane the next
  # keys went on into their field and the new tab stayed empty (QA B-339).
  # A modal over it (the Save As box) keeps them: the name typed next is the
  # file's, not the new document's (QA B-340, spex 176).
  defp route_input({:key, {:key_n, 1, [:ctrl]}}, _context, scene) do
    {:noreply, scene} = handle_cast({:action, :new_buffer}, scene)

    if keyboard_overlay_open?(%{scene.assigns.state | show_search_bar: false}),
      do: {:noreply, scene},
      else: {:noreply, grant_keyboard(scene, :buffer)}
  end

  # Handle Ctrl+O keyboard shortcut for Open File
  # Opens the file picker modal in open mode, equivalent to File → Open.
  defp route_input({:key, {:key_o, 1, [:ctrl]}}, _context, scene) do
    show_file_picker(scene)
  end

  # Handle Ctrl+P keyboard shortcut for Search Filename
  # Opens the find-file-by-name popup, equivalent to Edit → Search Filename.
  defp route_input({:key, {:key_p, 1, [:ctrl]}}, _context, scene) do
    show_file_finder(scene)
  end

  # Handle Ctrl+W keyboard shortcut for Close Buffer
  # If the active buffer has unsaved changes, shows a Save/Discard/Cancel dialog.
  # If the buffer is clean (or there is no active buffer), closes immediately.
  defp route_input({:key, {:key_w, 1, [:ctrl]}}, _context, scene) do
    try_close_active_buffer(scene)
  end

  # Ctrl+F / Ctrl+H / Ctrl+G / Ctrl+S belong to the document: the focused
  # TextField raises them as events, so the root must not act on them too.
  # While the tree holds the keyboard no TextField hears them, so they act on
  # the active document from here, as the menu does (QA B-093).
  defp route_input(
         {:key, {key, 1, [:ctrl]}},
         _context,
         %{assigns: %{state: %{keyboard_owner: owner}}} = scene
       )
       when owner in [:side_pane, :commit_box, :bisect_pane] and
              key in [:key_f, :key_h, :key_g, :key_s] do
    case key do
      :key_f -> show_search_bar(scene)
      :key_h -> show_search_bar(scene, replace_mode: true)
      :key_g -> show_goto_line(scene)
      :key_s -> do_save(scene)
    end
  end

  # Ctrl+Shift+F / Ctrl+Shift+H — find / replace across the project. Plain
  # Ctrl+F/H are NOT handled here (see the note above): they come up from
  # the focused TextField or the search bar as events. The shifted chords
  # never do, so this is their only entry point.
  #
  # Both open the same pane. The pane carries a replacement field at all times,
  # so there is nothing for the shifted-H variant to reveal — it exists because
  # people's fingers know it, and it lands on the replacement field.
  defp route_input({:key, {key, 1, mods}}, _context, scene)
       when key in [:key_f, :key_h] and is_list(mods) do
    if :shift in mods and Enum.any?(mods, &(&1 in [:ctrl, :meta, :super])) do
      open_project_search(scene, focus: if(key == :key_h, do: :replace, else: :query))
    else
      {:noreply, scene}
    end
  end

  # Of the commit a bisect is at. Letters while its panel has the keyboard, for
  # there is nothing to type in it; and from anywhere with Mod and Alt.
  @bisect_letters %{key_g: :good, key_b: :bad, key_s: :skip, key_u: :undo}
  @bisect_keys %{key_g: :good, key_x: :bad, key_j: :skip, key_z: :undo}

  defp route_input(
         {:key, {key, 1, []}},
         _context,
         %{assigns: %{state: %{keyboard_owner: :bisect_pane}}} = scene
       )
       when is_map_key(@bisect_letters, key),
       do: {:noreply, answer_bisect(scene, Map.fetch!(@bisect_letters, key))}

  defp route_input(
         {:key, {key, 1, [_, _] = mods}},
         _context,
         %{assigns: %{state: %{bisect: %{phase: :going}}}} = scene
       )
       when is_map_key(@bisect_keys, key) and is_staging_chord(mods),
       do: {:noreply, unless_overlaid(scene, &answer_bisect(&1, Map.fetch!(@bisect_keys, key)))}

  # Mod+Shift+G — into Version Control, and out again. The one shortcut of its
  # that is live outside the mode.
  defp route_input({:key, {:key_g, 1, mods}}, _context, scene) when is_list(mods) do
    if :shift in mods and Enum.any?(mods, &(&1 in [:ctrl, :meta, :super])),
      do: toggle_version_control(scene),
      else: {:noreply, scene}
  end

  defp route_input(
         {:key, {:key_f5, 1, []}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       ) do
    VcsStore.refresh()
    {:noreply, scene}
  end

  # F6 — to the other side of the comparison.
  defp route_input(
         {:key, {:key_f6, 1, []}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       ),
       do: {:noreply, unless_overlaid(scene, &other_side/1)}

  # Mod+Alt+B, O and P — blame, a line's commit, and what was there before it.
  defp route_input(
         {:key, {key, 1, [_, _] = mods}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       )
       when key in [:key_b, :key_o, :key_p] and is_staging_chord(mods) do
    do_it =
      case key do
        :key_b -> &toggle_blame/1
        :key_o -> &open_line_commit/1
        :key_p -> &blame_before/1
      end

    {:noreply, unless_overlaid(scene, do_it)}
  end

  # Mod+Alt+R — the base's text back for the change the caret is in.
  defp route_input(
         {:key, {:key_r, 1, mods}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       ) do
    if :alt in mods and :shift not in mods and Enum.any?(mods, &(&1 in [:ctrl, :meta, :super])),
      do: {:noreply, unless_overlaid(scene, &revert_change/1)},
      else: {:noreply, scene}
  end

  # Mod+Alt+S, U and K — stage, unstage or discard the change the caret is in, or
  # the lines that are selected. With the keyboard in the list they are the
  # list's own, for the row its cursor is on.
  @staging_keys %{key_s: :stage, key_u: :unstage, key_k: :discard}

  defp route_input(
         {:key, {key, 1, [_, _] = mods}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       )
       when is_map_key(@staging_keys, key) and is_staging_chord(mods) do
    if scene.assigns.state.keyboard_owner == :side_pane,
      do: {:noreply, scene},
      else: {:noreply, unless_overlaid(scene, &staging(&1, Map.fetch!(@staging_keys, key)))}
  end

  # Mod+Alt+V — tick the file on show as reviewed. In the list, the list's own.
  defp route_input(
         {:key, {:key_v, 1, [_, _] = mods}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       )
       when is_staging_chord(mods) do
    if scene.assigns.state.keyboard_owner == :side_pane,
      do: {:noreply, scene},
      else: {:noreply, unless_overlaid(scene, &tick_shown/1)}
  end

  # Mod+Alt+N — to the next file that is not.
  defp route_input(
         {:key, {:key_n, 1, [_, _] = mods}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       )
       when is_staging_chord(mods),
       do: {:noreply, unless_overlaid(scene, &go_to_unreviewed/1)}

  # Mod+Alt+C — to the next commit.
  defp route_input(
         {:key, {:key_c, 1, [_, _] = mods}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       )
       when is_staging_chord(mods),
       do: {:noreply, unless_overlaid(scene, &go_to_commit/1)}

  # Alt with an arrow or a page key — to another change, or changed file. Held,
  # it goes on through the changes; a file at a time is enough for the files.
  @change_steps %{key_down: :next, key_up: :previous}
  @file_steps %{key_pagedown: :next, key_pageup: :previous}

  defp route_input(
         {:key, {key, action, [:alt]}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       )
       when is_map_key(@change_steps, key) and action in [1, 2],
       do: {:noreply, unless_overlaid(scene, &step_change(&1, Map.fetch!(@change_steps, key)))}

  defp route_input(
         {:key, {key, 1, [:alt]}},
         _context,
         %{assigns: %{state: %{vcs: %{active?: true}}}} = scene
       )
       when is_map_key(@file_steps, key),
       do:
         {:noreply, unless_overlaid(scene, &step_file(&1, Map.fetch!(@file_steps, key), :first))}

  # What is searched is the working copy, also from the base (its pane leaves
  # these keys alone).
  defp route_input(
         {:key, {:key_f3, 1, mods}},
         _context,
         %{assigns: %{state: %{keyboard_owner: :base_pane}}} = scene
       )
       when mods in [[], [:shift]],
       do: {:noreply, to_working(scene, if(mods == [], do: :find_next, else: :find_prev))}

  # Save As. The TextField binds only a bare Ctrl+S (it comes up as
  # :save_requested), so the shifted chord, which the File menu advertises,
  # has no other entry point.
  defp route_input({:key, {:key_s, 1, mods}}, _context, scene) when is_list(mods) do
    if :shift in mods and Enum.any?(mods, &(&1 in [:ctrl, :meta, :super])) do
      show_file_picker_save(scene)
    else
      {:noreply, scene}
    end
  end

  defp route_input({:key, {key, 1, mods}}, _context, scene)
       when key in [:key_equal, :key_kp_add, :"key_="] do
    if Enum.any?(mods, &(&1 in [:ctrl, :meta, :super])), do: adjust_chrome_zoom(10)
    {:noreply, scene}
  end

  defp route_input({:key, {key, 1, mods}}, _context, scene)
       when key in [:key_minus, :key_kp_subtract, :"key_-"] do
    if Enum.any?(mods, &(&1 in [:ctrl, :meta, :super])), do: adjust_chrome_zoom(-10)
    {:noreply, scene}
  end

  defp route_input({:key, {:key_0, 1, mods}}, _context, scene) do
    if Enum.any?(mods, &(&1 in [:ctrl, :meta, :super])),
      do: Quillex.RadixCache.ViewStore.set_chrome_zoom(100)

    {:noreply, scene}
  end

  # Handle Ctrl+D keyboard shortcut for Delete Line.
  # Deletes the entire line under the cursor and moves the cursor to column 1
  # on the same line number (or the new last line if the bottom line was deleted).
  # When only one line remains the buffer is cleared to a single empty line.
  # Supports undo via Ctrl+Z. A held Ctrl+D keeps deleting lines (QA B-224).
  defp route_input({:key, {:key_d, action, [:ctrl]}}, _context, scene) when action in [1, 2] do
    dispatch_to_active_buffer(scene, :delete_line)
  end

  # Folding commands are view-only TextField actions. They are handled at the
  # root so the command registry and Help dialog describe real shortcuts even
  # when focus has just moved between editor children.
  defp route_input({:key, {:key_leftbrace, 1, mods}}, _context, scene)
       when mods in [[:ctrl, :alt], [:alt, :ctrl]] do
    unless keyboard_overlay_open?(scene.assigns.state), do: toggle_fold(scene)
    {:noreply, scene}
  end

  defp route_input({:key, {:key_rightbrace, 1, mods}}, _context, scene)
       when mods in [[:ctrl, :alt], [:alt, :ctrl]] do
    unless keyboard_overlay_open?(scene.assigns.state), do: put_fold(scene, :unfold_all)

    {:noreply, scene}
  end

  # Handle Ctrl+Home — move cursor to the very start of the document (line 1, col 1).
  # Mirrors GEdit behaviour: jumps to the beginning of the file regardless of current
  # position, clearing any active selection.
  defp route_input({:key, {:key_home, 1, [:ctrl]}}, _context, scene) do
    dispatch_to_active_buffer(scene, {:move_cursor, :doc_start})
  end

  # Handle Ctrl+End — move cursor to the end of the last line in the document.
  # Mirrors GEdit behaviour: jumps to the end of the file regardless of current
  # position, clearing any active selection.
  defp route_input({:key, {:key_end, 1, [:ctrl]}}, _context, scene) do
    dispatch_to_active_buffer(scene, {:move_cursor, :doc_end})
  end

  # Ctrl+Shift+Home / Ctrl+Shift+End — the same jumps, selecting on the way.
  # Every other movement key extends the selection when Shift is held, and
  # these are movement keys.
  defp route_input({:key, {:key_home, 1, mods}}, _context, scene)
       when is_list(mods) do
    if :ctrl in mods and :shift in mods do
      dispatch_to_active_buffer(scene, {:select_to, :doc_start})
    else
      {:noreply, scene}
    end
  end

  defp route_input({:key, {:key_end, 1, mods}}, _context, scene)
       when is_list(mods) do
    if :ctrl in mods and :shift in mods do
      dispatch_to_active_buffer(scene, {:select_to, :doc_end})
    else
      {:noreply, scene}
    end
  end

  # Page Up / Page Down are not routed here: they belong to the TextField,
  # which alone knows how many rows a page is once word wrap or a fold is in
  # effect (QA B-204). It sends the store the same moves Up/Down do, so the
  # find bar, the tree and dialogs keep them out of the document the same way.

  # Escape with nothing else to put away clears the selection.
  #
  # Escape is the most overloaded key in the editor and this is deliberately
  # its LAST meaning — see escape_clears_selection?/1 for the order and for
  # who takes it first. Closing a menu must not also throw away the text the
  # menu was opened to act on.
  #
  # `:key_esc` is the only spelling here. That is what the driver emits, and a
  # clause matching `:key_escape` could only ever fire from a test harness
  # sending the wrong atom — which would make a passing test prove nothing.
  #
  # With nothing selected and nothing open this is a harmless no-op: the buffer
  # clears an already-empty selection, and the cursor never moves. That is the
  # right answer for a key people press to mean "never mind".
  defp route_input({:key, {:key_esc, 1, _mods}}, _context, scene) do
    if escape_clears_selection?(scene.assigns.state) do
      dispatch_to_active_buffer(scene, :clear_selection)
    else
      {:noreply, scene}
    end
  end

  # NOTE: Ctrl+Left/Right (word navigation) are handled in the TextField's
  # input_to_buffer_action/2 directly, NOT here. Adding them here caused
  # double-firing: both root scene AND TextField processed each keypress,
  # resulting in two actions sent to the buffer (e.g. :next_word then
  # :move_cursor :right 1), landing the cursor at the wrong position.
  # The TextField sends {:move_cursor, :prev_word} / {:move_cursor, :next_word}
  # to the buffer controller in store_backed mode, which is the single
  # correct code path.

  defp route_input({:viewport, {input, _coords}}, _context, scene)
       when input in [:enter, :exit] do
    # don't do anything when the mouse enters/leaves the viewport
    {:noreply, scene}
  end

  defp route_input(
         {:viewport, {:reshape, {_new_vp_width, _new_vp_height} = new_vp_size}},
         _context,
         scene
       ) do
    current = scene.assigns.state.frame.size.box

    if current == new_vp_size do
      {:noreply, scene}
    else
      {scheduler, action} =
        Quillex.GUI.ResizeScheduler.enqueue(scene.assigns.resize_scheduler, new_vp_size)

      if action == :schedule, do: Process.send_after(self(), :apply_pending_viewport_resize, 16)
      {:noreply, assign(scene, resize_scheduler: scheduler)}
    end
  end

  # Go to Line and Search Files by Name are drawn by this scene, and so is their
  # close with the pointer on it.
  defp route_input({moved, _}, close, scene)
       when moved in [:cursor_enter, :cursor_leave] and
              close in [:goto_line_close, :file_finder_close],
       do: {:noreply, light_close(scene, moved == :cursor_enter)}

  # File navigator resize drag. The root scene owns this short-lived gesture;
  # ViewStore remains authoritative for the committed width and visibility.
  defp route_input({:cursor_pos, {x, _y} = coords}, _context, scene)
       when scene.assigns.state.file_nav_resizing do
    state = scene.assigns.state

    max_width =
      min(@file_nav_max_width, max(@file_nav_min_width, trunc(state.frame.size.width - 240)))

    hide? = x < @file_nav_collapse_threshold

    width = x |> round() |> max(@file_nav_min_width) |> min(max_width)

    new_state = %{
      state
      | cursor_pos: coords,
        file_nav_width: width,
        file_nav_resize_hide?: hide?
    }

    # Keep the gesture scene-owned so ViewStore receives one durable commit on
    # release, while incrementally reframing the existing children for live
    # feedback. Renderizer's width path preserves both component PIDs; it only
    # updates their frames/transforms and the divider graph.
    new_graph =
      Quillex.RootScene.Renderizer.render(
        scene.assigns.graph,
        scene,
        state,
        new_state
      )

    new_scene =
      scene
      |> assign(state: new_state, graph: new_graph)
      |> push_graph(new_graph)

    {:noreply, new_scene}
  end

  # The partition of a comparison, dragged in the same way: the sides follow
  # while it is held, and ViewStore is told once, when it is let go. What is
  # compared can change under a drag, and then there may be nothing to move.
  defp route_input({:cursor_pos, {x, _y} = coords}, _context, scene)
       when scene.assigns.state.split_resizing do
    state = %{scene.assigns.state | cursor_pos: coords}

    if Quillex.RootScene.Renderizer.editor_layout(state).base_pane == nil or
         still_pressing?(state, x) do
      {:noreply, assign(scene, state: state)}
    else
      # Once it was moved, the press was no half of a double click.
      share = Quillex.RootScene.Renderizer.split_at(state, x)
      {:noreply, redraw(scene, %{state | diff_split: share, split_pressed: nil})}
    end
  end

  defp route_input({:cursor_pos, coords}, :split_handle, scene) do
    {:noreply, redraw(scene, %{scene.assigns.state | cursor_pos: coords, split_hovered: true})}
  end

  defp route_input({:cursor_leave, _}, :split_handle, scene)
       when not scene.assigns.state.split_resizing do
    {:noreply, redraw(scene, %{scene.assigns.state | split_hovered: false})}
  end

  # This scene hears of a press on the pill twice, by request and by the pill:
  # one of them counts, and all that a press leads to waits for the release.
  # Nor does one count that comes before the backdrop of a dialog is drawn.
  defp route_input({:cursor_button, {:btn_left, 1, _mods, {x, _y}}}, :split_handle, scene) do
    state = scene.assigns.state

    if state.split_resizing or Quillex.RootScene.Renderizer.modal_open?(state),
      do: {:noreply, scene},
      else: {:noreply, take_split(scene, x, System.monotonic_time(:millisecond))}
  end

  # A double click puts the partition in the middle.
  defp route_input({:cursor_button, {:btn_left, 0, _mods, _coords}}, _context, scene)
       when scene.assigns.state.split_resizing do
    :ok = release_input(scene, [:cursor_pos, :cursor_button])
    state = scene.assigns.state
    share = if match?({_x, _at, 2}, state.split_pressed), do: 500, else: state.diff_split
    ViewStore.set_diff_split(share)
    state = %{state | diff_split: share, split_resizing: false, split_hovered: false}
    scene = redraw(scene, state)

    # The find bar is over the right side, and moved with it.
    if state.show_search_bar, do: refresh_search_overlay_rect(scene, state)
    {:noreply, scene}
  end

  # RootScene requests cursor input itself, so use explicit bounds rather than
  # relying on Scenic to choose the pill as the positional-input context. That
  # remains reliable even when the adjacent child component overlaps its edge.
  defp route_input({:cursor_pos, coords}, _context, scene) do
    maybe_clear_icon_menu_hover(scene, scene.assigns.state.cursor_pos, coords)
    maybe_clear_file_nav_hover(scene, coords)
    update_file_nav_resize_hover(scene, coords, file_nav_resize_handle_hit?(scene, coords))
  end

  # The pill's own leave. The clause above never sees the pointer once it is
  # over a child (Scenic drops the root's requested cursor_pos there), so the
  # pill stayed lit with the pointer in the document or the tree (QA B-231).
  defp route_input({:cursor_leave, _}, :file_nav_resize_handle, scene)
       when not scene.assigns.state.file_nav_resizing do
    update_file_nav_resize_hover(scene, scene.assigns.state.cursor_pos, false)
  end

  defp route_input(
         {:cursor_button, {:btn_left, 0, _mods, _coords}},
         _context,
         %{assigns: %{state: %{file_nav_resizing: true}}} = scene
       ) do
    :ok = release_input(scene, [:cursor_pos, :cursor_button])
    state = scene.assigns.state

    scene =
      if state.file_nav_resize_hide? and state.side_mode == :changes do
        # The list is the mode: shutting it leaves the mode.
        VcsStore.leave()
        scene
      else
        close_or_resize_file_nav(scene, state)
      end

    new_state = %{
      state
      | file_nav_resizing: false,
        file_nav_resize_hovered: false,
        file_nav_resize_hide?: false
    }

    graph = Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, state, new_state)

    new_scene =
      scene
      |> assign(state: new_state, graph: graph)
      |> push_graph(graph)

    {:noreply, put_changes(new_scene)}
  end

  # Scroll is not routed from here. Both scrollable children — the buffer pane
  # (TextField) and the file navigator (SideNav) — request :cursor_scroll
  # themselves and bounds-check the pointer against their own frame, which is
  # the one mechanism that works for positional input a component does not
  # declare on a primitive. This scene used to forward wheel events to
  # :file_nav via put_child, which is why the sidebar never scrolled.

  # Close-on-outside-click: intercept left-button presses to dismiss open menus
  # and overlays when the user clicks outside them.
  #
  # Two behaviours implemented here:
  #
  #   1. **Icon menu dropdown** — When a dropdown is open and the user clicks in
  #      the editor area (y > top bar, x safely outside the dropdown x-range),
  #      we send {:close_menu} to the IconMenu child.  We only fire this when the
  #      click is to the LEFT of the full dropdown extent (icon_menu_width +
  #      dropdown_width from the right edge) to avoid a race condition between
  #      this handler and the IconMenu's own click handler.
  #
  #   2. **Search bar** — When the search bar is visible and the user clicks in
  #      the buffer area below it (y > top_bar + search_bar height), we close the
  #      search bar and return focus to the buffer pane.
  #
  # The FilePicker already handles close-on-outside-click internally (it renders
  # a full-screen overlay and cancels when the overlay is clicked).
  defp route_input({:cursor_button, {:btn_left, 1, _mods, {click_x, click_y}}}, _context, scene) do
    if file_nav_resize_handle_hit?(scene, {click_x, click_y}) do
      start_file_nav_resize(scene)
    else
      handle_regular_left_press(scene, click_x, click_y)
    end
  end

  # Mouse clicks on child components (TextField, IconMenu, FilePicker, etc.) are
  # handled by those components via Scenic's hit-testing and their own
  # request_input registrations.  This catch-all handles any remaining events.
  defp route_input(_input, _context, scene) do
    {:noreply, scene}
  end

  # Closed AND announced in one commit. Done as two casts, this published two
  # snapshots a few milliseconds apart, and each one is a layout change: the
  # sidebar going away, then the status strip appearing. Two full chrome
  # rebuilds in the same breath, with the second delete landing while the first
  # replacement was still initialising — which is how an IconMenu ended up
  # killed mid-init.
  defp close_or_resize_file_nav(scene, state) do
    if state.file_nav_resize_hide?,
      do: ViewStore.close_file_nav("File navigator hidden"),
      else: ViewStore.set_file_nav_width(state.file_nav_width)

    scene
  end

  # Go to Line's number and the file finder's query as QueryEdit edits them:
  # the text, the caret, and whether Ctrl+A selected it all (QA B-334, B-348).
  defp goto_line_field(state),
    do: {state.goto_line_input, state.goto_line_caret, state.goto_line_all_selected}

  defp file_finder_field(state),
    do: {state.file_finder_input, state.file_finder_caret, state.file_finder_all_selected}

  def handle_info(:apply_pending_viewport_resize, scene) do
    {size, scheduler} = Quillex.GUI.ResizeScheduler.take(scene.assigns.resize_scheduler)
    scene = assign(scene, resize_scheduler: scheduler)

    case size do
      nil ->
        {:noreply, scene}

      size ->
        Quillex.PerfMonitor.measure(:viewport_resize, fn -> resize_viewport(scene, size) end)
    end
  end

  # Buffer-list store snapshots (:radix_buffers) — the single path by which
  # the open-buffers list, active buffer, and dirty flags reach the scene.
  def handle_info(
        {{Scenic.PubSub, :data}, {:radix_buffers, %{buffers: buffers, active_buf: active}, _ts}},
        scene
      ) do
    new_state = %{
      scene.assigns.state
      | buffers: buffers,
        active_buf: active,
        preview_buf_uuid: surviving_preview(scene.assigns.state.preview_buf_uuid, buffers)
    }

    new_scene = scene |> render_snapshot(new_state) |> close_orphaned_tab_menu()

    if new_state.show_file_nav do
      Scenic.Scene.put_child(new_scene, :file_nav, {:set_active, active && active.path})
    end

    new_scene =
      if active_path(new_state) != active_path(scene.assigns.state),
        do:
          new_scene
          |> forget_landing_elsewhere()
          |> select_active_change()
          |> uncover()
          |> mark_open_file(),
        else: new_scene

    new_scene = recompare(new_scene)

    # An open find bar searches the document under it: after a tab switch or
    # a close it kept the old buffer's count, and typed more into a search
    # of a buffer that had none (QA B-357). The matches are only marked: a
    # fresh search moves the caret to one, and a tab switch is not a search
    # (QA B-358).
    if active_uuid(new_state) != active_uuid(scene.assigns.state) and new_state.show_search_bar and
         new_state.search_query != "" do
      Scenic.Scene.put_child(
        new_scene,
        :buffer_pane,
        {:action, {:mark_search, new_state.search_query, new_state.search_opts}}
      )

      # The bar's query moves with it: the buffer left behind drops it. Closing
      # the bar clears only the buffer under it, and the one left kept its
      # highlights, and its F3, with no bar open (QA B-359).
      unmark_left_buffer(scene.assigns.state.active_buf)
    end

    {:noreply, new_scene}
  end

  # View-chrome store snapshots (:radix_view) — editor settings, file nav and
  # status message reach the scene here. Settings/layout changes route through
  # the update_editor_settings flow (cursor + scroll preservation, menu
  # checkmarks); everything else is a plain re-render.
  def handle_info({{Scenic.PubSub, :data}, {:radix_view, view, _ts}}, scene) do
    old_state = scene.assigns.state

    # What the slot loses to another pane, it gets back with this.
    old_state = %{old_state | file_nav_memory: remember_file_nav(scene, old_state, view)}
    scene = assign(scene, state: old_state)

    # The side pane can close without being clicked: View ▸ File Navigator,
    # dragging its edge shut. If it held the keyboard, the keyboard goes back
    # to the document; left with the vanished pane, every key went nowhere
    # (QA B-046). The re-render reads keyboard_owner; the pane is told too, in
    # case it survives the re-render rather than being recreated.
    new_state =
      case merge_view(old_state, view) do
        %{keyboard_owner: owner} = merged
        when owner in [:side_pane, :commit_box, :bisect_pane] ->
          if side_pane_open?(old_state) and not side_pane_open?(merged),
            do: %{merged | keyboard_owner: :buffer},
            else: merged

        merged ->
          merged
      end

    entering? = new_state.changes_take_keyboard? and new_state.side_mode == :changes

    if new_state.keyboard_owner != old_state.keyboard_owner,
      do: Scenic.Scene.put_child(scene, :buffer_pane, :focus)

    new_state =
      if entering?,
        do: %{new_state | keyboard_owner: :side_pane, changes_take_keyboard?: false},
        else: new_state

    result =
      if editor_layout_changed?(old_state, new_state) do
        update_editor_settings(scene, new_state)
      else
        {:noreply, render_snapshot(scene, new_state)}
      end

    # The pane drops the clicks that land on the find bar by its rectangle. A
    # chrome zoom or a side pane moves the bar, and with the old rectangle a
    # click on the bar's moved edge went to the document (QA B-150).
    if new_state.show_search_bar and
         Quillex.RootScene.Renderizer.search_bar_overlay_rect(new_state) !=
           Quillex.RootScene.Renderizer.search_bar_overlay_rect(old_state),
       do: refresh_search_overlay_rect(scene, new_state)

    # Match Case or Regex changed: the same query means something different
    # now, so an open bar's search runs again.
    if new_state.search_opts != old_state.search_opts and new_state.show_search_bar and
         new_state.search_query != "" do
      Scenic.Scene.put_child(
        scene,
        :buffer_pane,
        {:action, {:search, new_state.search_query, new_state.search_opts}}
      )
    end

    {:noreply, drawn} = result
    drawn = drawn |> forget_file_nav() |> put_changes()
    drawn = if entering?, do: grant_keyboard(drawn, :side_pane), else: drawn
    drawn = drawn |> put_picker() |> settle_commit_box()

    case {:noreply, drawn} do
      {:noreply, new_scene} when old_state.file_nav_revision != new_state.file_nav_revision ->
        if new_state.show_file_nav do
          tree = Quillex.Utils.FileTree.build(new_state.file_nav_path || File.cwd!())
          Scenic.Scene.put_child(new_scene, :file_nav, {:update_tree, tree})
        end

        # The pane's model keeps its last scope walk while the root and the
        # ticks are unchanged, so a change on disk has to drop it (QA B-278).
        new_scene =
          if new_state.show_project_search do
            model =
              Quillex.RadixCache.ProjectSearchStore.get_state()
              |> Quillex.GUI.SearchPaneModel.build(nil)

            Scenic.Scene.put_child(new_scene, :project_search_pane, {:update_model, model})
            assign(new_scene, search_pane_model: model)
          else
            # Closed, the pane reopens from this cached model: its walk is
            # stale now, so the next open walks again (QA B-296).
            assign(new_scene, search_pane_model: nil)
          end

        {:noreply, new_scene}

      other ->
        other
    end
  end

  # Project-search store snapshots (:radix_project_search) — scope, options and
  # results. The pane gets a fresh model, nothing else moves.
  def handle_info({{Scenic.PubSub, :data}, {:radix_project_search, snapshot, _ts}}, scene) do
    new_state = %{scene.assigns.state | project_search: snapshot}
    scene = assign(scene, state: new_state)

    if new_state.show_project_search do
      # The previous model goes back in so its scope tree can be reused: it is
      # a walk of the whole project, and results land many times per search
      # while the shape of the project does not change at all.
      model =
        Quillex.GUI.SearchPaneModel.build(snapshot, scene.assigns[:search_pane_model])

      Scenic.Scene.put_child(scene, :project_search_pane, {:update_model, model})
      {:noreply, assign(scene, search_pane_model: model)}
    else
      {:noreply, scene}
    end
  end

  # Version control's snapshots (:radix_vcs): what is compared, and the files
  # that differ. The mode coming on or going off is seen here, whoever asked
  # for it, and the sidebar follows; ViewStore remembers what it held.
  def handle_info({{Scenic.PubSub, :data}, {:radix_vcs, vcs, _ts}}, scene) do
    old_state = scene.assigns.state
    # Drawn, for the pane is told which keys are not its own; and only when
    # that changes, or every refresh would draw everything.
    target_changed? = vcs.comparison.target != old_state.vcs.comparison.target

    # Nor is there always a box to commit from.
    box_changed? =
      Quillex.RootScene.Renderizer.commit_box?(%{old_state | vcs: vcs}) !=
        Quillex.RootScene.Renderizer.commit_box?(old_state)

    # Blame has the line numbers with it.
    blame_changed? = vcs.blame.pane != old_state.vcs.blame.pane

    marks_changed? = vcs.options.change_marks != old_state.vcs.options.change_marks

    scene =
      if vcs.active? != old_state.vcs.active? or target_changed? or box_changed? or
           blame_changed? or marks_changed?,
         do: render_snapshot(scene, %{old_state | vcs: vcs}),
         else: assign(scene, state: %{old_state | vcs: vcs})

    replace_menus(scene, old_state)

    case {old_state.vcs.active?, vcs.active?} do
      {false, true} ->
        {:noreply, enter_version_control(scene)}

      {true, false} ->
        {:noreply, leave_version_control(scene)}

      _unchanged ->
        scene = if old_state.vcs.changes == [], do: open_working_file(scene), else: scene

        {:noreply,
         scene
         |> carry_tree()
         |> select_if_new(old_state)
         |> put_changes()
         |> follow_filter_field(old_state)
         |> put_bisect()
         |> land_on_step(old_state)
         |> put_picker()
         |> settle_commit_box()
         |> tell_outcome(old_state)
         |> tell_review_news(old_state)
         |> put_trust_prompt()}
    end
  end

  # The files there are (:radix_tree), for the list to have them all.
  def handle_info({{Scenic.PubSub, :data}, {:radix_tree, tree, _ts}}, scene),
    do: {:noreply, put_changes(assign(scene, state: %{scene.assigns.state | tree: tree}))}

  # The search for a bad commit (:radix_bisect). Its panel comes with the first
  # snapshot that has one, and takes the keyboard when the user has begun it or
  # taken it up again.
  def handle_info({{Scenic.PubSub, :data}, {:radix_bisect, bisect, _ts}}, scene) do
    alias Quillex.RootScene.Renderizer
    old_state = scene.assigns.state
    scene = scene |> assign(state: %{old_state | bisect: bisect}) |> put_bisect_picker()
    begun? = bisect.phase == :going and old_state.bisect.phase != :going
    there? = Renderizer.bisect_pane?(scene.assigns.state)

    scene =
      if there? != Renderizer.bisect_pane?(old_state) or begun?,
        do: show_bisect(scene, old_state.bisect, there? and begun?),
        else: put_bisect(scene)

    replace_menus(scene, old_state)

    if bisect.news != nil and bisect.news != old_state.bisect.news,
      do: ViewStore.show_status(bisect.news.message, if(bisect.news.ok?, do: :info, else: :error))

    {:noreply, put_bisect_trust(scene)}
  end

  # Which file is compared, and what there is of it to show
  # (:radix_diff_shown). Not sent while the user types: the panes and their
  # headers follow that by themselves.
  def handle_info({{Scenic.PubSub, :data}, {:radix_diff_shown, shown, _ts}}, scene) do
    alias Quillex.RootScene.Renderizer
    old_state = scene.assigns.state
    state = %{old_state | diff: shown}

    # Of the same two sides it may be another pair now, the index and the file or
    # HEAD and the index: the pane is told whether it can be typed in, and the menu
    # what can be done. Never drawn with a layout that is not this diff's.
    other_pair? =
      Renderizer.working_copy?(state) != Renderizer.working_copy?(old_state) or
        state.diff.area != old_state.diff.area

    scene =
      if other_pair? and compare_layout(state) == state.compare do
        scene = render_snapshot(scene, state)
        replace_menus(scene, old_state)
        scene
      else
        scene |> assign(state: state) |> recompare()
      end

    # Another document on either side comes at its own place. The working
    # copy's is the one the user knows; the base goes to it.
    if shown.state == :ready, do: Scenic.Scene.put_child(scene, :buffer_pane, :report_scroll)
    {:noreply, scene |> land() |> close_changes_once_off()}
  end

  # The pane's document (:radix_pane_main), followed only while Go to Line is
  # open: a file reloaded from disk under the box changes its "1 to N" (QA
  # B-212). The box holds the keyboard, so no typing arrives here. A snapshot
  # already in flight when the box closed finds it closed.
  def handle_info({{Scenic.PubSub, :data}, {:radix_pane_main, _doc, _ts}}, scene) do
    case scene.assigns.state do
      %{show_goto_line: true} = state ->
        graph = goto_line_graph(scene.assigns.graph, state)
        {:noreply, scene |> assign(graph: graph) |> push_graph(graph)}

      %{show_goto_line: false} ->
        {:noreply, scene}
    end
  end

  # Scenic.PubSub lifecycle notifications — deliberately specific clauses, a
  # catch-all on {{Scenic.PubSub, _}, _} would swallow :data updates.
  def handle_info({{Scenic.PubSub, :registered}, _}, scene), do: {:noreply, scene}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, scene), do: {:noreply, scene}

  # The list is every buffer holding content that is not on disk — unsaved
  # edits, and files deleted underneath us (clean, but the only copy left).
  def handle_info({:quit_requested, unsaved_buffers}, scene) do
    # A dialog message breaks lines on \n: a newline in a name is drawn as ␊ (QA B-343)
    names =
      Enum.map_join(
        unsaved_buffers,
        "\n",
        &"• #{ScenicWidgets.DisplayText.visible(&1.name || "untitled")}#{deleted_note(&1)}"
      )

    state = %{
      scene.assigns.state
      | show_unsaved_prompt: true,
        quit_dirty_buffers: unsaved_buffers
    }

    graph =
      ScenicWidgets.ConfirmDialog.add_to_graph(
        scene.assigns.graph,
        %{
          frame: state.frame,
          theme: dialog_theme(state),
          title: "Unsaved Changes",
          message: "The following buffers have content that is not on disk:\n\n#{names}",
          buttons: [{:discard, "Quit Without Saving"}, {:cancel, "Cancel"}],
          default: :cancel
        },
        id: :quit_prompt
      )

    new_scene = scene |> assign(state: state) |> assign(graph: graph) |> push_graph(graph)
    blur_editors(new_scene)
    new_scene = clear_hover_under_modal(new_scene)
    {:noreply, new_scene}
  end

  defp resize_viewport(scene, new_vp_size) do
    old_state = scene.assigns.state
    current_size = old_state.frame.size.box

    if current_size == new_vp_size do
      {:noreply, scene}
    else
      Logger.debug("#{__MODULE__} reshape: #{inspect(current_size)} -> #{inspect(new_vp_size)}")
      new_state = %{old_state | frame: Widgex.Frame.new(pin: {0, 0}, size: new_vp_size)}

      graph =
        Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, new_state)

      new_scene = scene |> assign(state: new_state, graph: graph) |> push_graph(graph)

      # The pane drops the clicks that land on the find bar by its rectangle,
      # and a resize moves the bar: with the old one, clicks on the moved bar
      # went to the document (QA B-152, B-150's sibling).
      if new_state.show_search_bar, do: refresh_search_overlay_rect(new_scene, new_state)

      {:noreply, new_scene}
    end
  end

  defp maybe_clear_file_nav_hover(scene, {x, y}) do
    state = scene.assigns.state
    top = round(@top_bar_height * state.chrome_zoom / 100)

    if side_pane_open?(state) and state.side_mode != :search and
         (x < 0 or x > state.file_nav_width or y < top) do
      Scenic.Scene.put_child(scene, side_pane_id(state), :clear_hover)
    end

    :ok
  end

  defp start_file_nav_resize(scene) do
    :ok = capture_input(scene, [:cursor_pos, :cursor_button])

    old_state = scene.assigns.state

    state = %{
      old_state
      | file_nav_resizing: true,
        file_nav_resize_hovered: true,
        file_nav_resize_hide?: false
    }

    graph = Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, state)

    new_scene =
      scene
      |> assign(state: state, graph: graph)
      |> push_graph(graph)

    {:noreply, new_scene}
  end

  defp handle_regular_left_press(scene, click_x, click_y) do
    state = scene.assigns.state
    frame_width = state.frame.size.width

    # --- Icon menu dropdown ---
    # Clicks that are (a) below the top bar AND (b) to the left of the leftmost
    # possible dropdown position are guaranteed to be outside every dropdown.
    # Sending {:close_menu} when the menu is already closed is a harmless no-op.
    dropdown_safe_threshold_x =
      frame_width - Quillex.RootScene.Renderizer.icon_strip_width(state) - @dropdown_max_width

    if click_y > @top_bar_height and click_x < dropdown_safe_threshold_x do
      Scenic.Scene.put_child(scene, :icon_menu, {:close_menu})
      # This click is provably outside every dropdown, so no overlay owns
      # the pointer — clear the flag as well, so a lost :dropdown_closed
      # event cannot leave the editor permanently ignoring clicks.
      gate_editors(scene, false)
    end

    # --- Focus routing between the file nav and the buffer pane ---
    # SideNav and TextField both gate keyboard input on a focus flag; a click
    # decides which of them holds it. Skipped while a dialog is open so a
    # stray click can't pull keyboard focus out from under the dialog.
    scene =
      if click_y > @top_bar_height and not state.show_unsaved_prompt and
           not state.show_nav_delete_prompt and not state.show_save_replace_prompt and
           not state.show_about and
           not state.show_shortcuts and not state.show_project_replace_prompt do
        grant_keyboard(scene, pane_at(state, click_x))
      else
        scene
      end

    # --- Search bar ---
    # A click does NOT close the find bar. Clicking into the document while a
    # search is up means "let me edit for a moment", not "throw the search
    # away" — the query, the match count and the place in the results are all
    # still wanted, and retyping them because a hand slipped is the annoying
    # part of every editor that does close it. Escape closes it, and so does
    # the bar's own X.
    {:noreply, scene}
  end

  defp pane_at(state, x) do
    base = Quillex.RootScene.Renderizer.editor_layout(state).base_pane

    cond do
      side_pane_open?(state) and x < state.file_nav_width -> :side_pane
      base != nil and x < base.pin.x + base.size.width -> :base_pane
      true -> :buffer
    end
  end

  defp adjust_chrome_zoom(delta) do
    current = Quillex.RadixCache.ViewStore.get_state().chrome_zoom
    range = Quillex.RadixCache.ViewStore.chrome_zoom_range()

    Quillex.RadixCache.ViewStore.set_chrome_zoom(
      min(range.last, max(range.first, current + delta))
    )
  end

  defp update_file_nav_resize_hover(scene, coords, hovered?) do
    old_state = scene.assigns.state
    new_state = %{old_state | cursor_pos: coords, file_nav_resize_hovered: hovered?}

    if old_state.file_nav_resize_hovered == hovered? do
      {:noreply, assign(scene, state: new_state)}
    else
      new_graph =
        Quillex.RootScene.Renderizer.render(
          scene.assigns.graph,
          scene,
          old_state,
          new_state
        )

      new_scene =
        scene
        |> assign(state: new_state, graph: new_graph)
        |> push_graph(new_graph)

      {:noreply, new_scene}
    end
  end

  defp take_split(scene, x, now) do
    :ok = capture_input(scene, [:cursor_pos, :cursor_button])
    state = scene.assigns.state

    clicks =
      case state.split_pressed do
        {_x, before, 1} when now - before <= @double_click_ms -> 2
        _none_or_long_ago -> 1
      end

    redraw(scene, %{
      state
      | split_resizing: true,
        split_hovered: true,
        split_pressed: {x, now, clicks}
    })
  end

  # A hand moves the pointer a little as it clicks: that is not a drag yet.
  defp still_pressing?(%{split_pressed: nil}, _x), do: false
  defp still_pressing?(%{split_pressed: {from, _at, _clicks}}, x), do: abs(x - from) <= @drag_slop

  defp redraw(scene, new_state) do
    %{graph: graph, state: old_state} = scene.assigns
    graph = Quillex.RootScene.Renderizer.render(graph, scene, old_state, new_state)
    scene |> assign(state: new_state, graph: graph) |> push_graph(graph)
  end

  defp file_nav_resize_handle_hit?(scene, {x, y}) do
    state = scene.assigns.state

    side_pane_open?(state) and not state.side_settings_open? and
      abs(x - state.file_nav_width) <= 16 and
      abs(y - Quillex.RootScene.Renderizer.file_nav_pill_height(state)) <= 14
  end

  # IconMenu only receives positional motion while Scenic considers one of its
  # primitives the target. Relay the one transition it otherwise cannot see:
  # leaving its parent-owned frame for a sibling component.
  defp maybe_clear_icon_menu_hover(scene, previous_coords, coords) do
    if icon_menu_point?(scene, previous_coords) and not icon_menu_point?(scene, coords) do
      Scenic.Scene.put_child(scene, :icon_menu, :clear_hover)
    end

    :ok
  end

  # A modal opened from the keyboard moves no pointer, so the transition above
  # never fires and a hover or tooltip lit on the bar, a tree row's hover
  # band, or a hovered tab stays drawn under the backdrop (QA B-225, B-226,
  # B-251). Every show function for a backdrop modal calls this.
  defp clear_hover_under_modal(scene) do
    :ok = Scenic.Scene.put_child(scene, :icon_menu, :clear_hover)
    :ok = Scenic.Scene.put_child(scene, :tab_bar, :clear_hover)
    :ok = Scenic.Scene.put_child(scene, :file_nav, :clear_hover)
    :ok = Scenic.Scene.put_child(scene, :changes_pane, :clear_hover)
    :ok = Scenic.Scene.put_child(scene, :bisect_pane, :clear_hover)
    idle_resize_pill_under_modal(scene)
  end

  # The resize pills are root primitives, not children, and a modal
  # is added to the graph without the renderizer: a pointer resting on the
  # pill when a modal opened from the keyboard left it lit under the
  # backdrop (QA B-252). Nor is it hovered under the backdrop: the next
  # pointer move onto it after the modal closes lights it again.
  defp idle_resize_pill_under_modal(
         %{assigns: %{state: %{file_nav_resize_hovered: false, split_hovered: false}}} = scene
       ),
       do: scene

  defp idle_resize_pill_under_modal(scene) do
    state = %{scene.assigns.state | file_nav_resize_hovered: false, split_hovered: false}
    graph = Quillex.RootScene.Renderizer.idle_pills(scene.assigns.graph, state)
    scene |> assign(state: state, graph: graph) |> push_graph(graph)
  end

  defp icon_menu_point?(_scene, nil), do: false

  defp icon_menu_point?(scene, {x, y}) do
    state = scene.assigns.state
    width = state.frame.size.width
    strip = Quillex.RootScene.Renderizer.icon_strip_width(state)
    x >= width - strip and x <= width and y >= 0 and y <= @top_bar_height
  end

  # Dispatch a single buffer action to the currently active buffer.
  # Calls the Buffer.Process synchronously, then pushes the resulting state
  # to the BufferPane (TextField) for an immediate UI update.  Also updates
  # the dirty indicator in the tab bar.  When no buffer is active (e.g. during
  # startup) the call is silently ignored and the scene is returned unchanged.
  # The very last position in the active document.
  defp dispatch_to_active_buffer(scene, action) do
    state = scene.assigns.state

    cond do
      # These shortcuts edit/move within the DOCUMENT, so they fire only
      # while the document holds the keyboard. Firing them while the user
      # types in the find bar, the project search pane or the tree, or
      # answers a dialog, mutates the file behind their back (Ctrl+D would
      # delete a line of the document mid-search; QA B-056). The find bar
      # merely being on screen is no reason to drop them: with the document
      # clicked, they belong to the document (QA B-055).
      state.keyboard_owner not in [:buffer, :base_pane] or
        state.show_goto_line or state.show_file_finder or
        state.show_unsaved_prompt or
        state.show_nav_delete_prompt or state.show_save_replace_prompt or
        state.show_project_replace_prompt or
        Map.get(state, :show_about, false) or Map.get(state, :show_shortcuts, false) or
          state.show_file_picker ->
        {:noreply, scene}

      is_nil(state.active_buf) ->
        {:noreply, scene}

      # In the base there is a caret to move, and nothing to change.
      state.keyboard_owner == :base_pane and action == :delete_line ->
        {:noreply, refuse_edit(scene)}

      # Through the document's own pane, not straight to the buffer. Typed
      # characters reach the buffer by that route, and on a big file they
      # can queue there for seconds; a direct call overtook them, so text
      # typed just before Ctrl+Home landed at the top of the file (QA
      # B-059). The pane forwards in the order it received things.
      true ->
        pane = if state.keyboard_owner == :base_pane, do: :base_pane, else: :buffer_pane
        Scenic.Scene.put_child(scene, pane, {:action, action})
        {:noreply, scene}
    end
  end

  @doc """
  Does Escape mean "clear the selection" right now?

  Only when nothing else on screen has a better claim to it. Every other thing
  Escape does is done by the component that owns the thing being dismissed,
  off the same broadcast keystroke, and none of them can tell this scene "I
  took it" in time to be asked — so the question is put the other way round.
  The order, from the strongest claim down:

    1. a top-bar dropdown, and the dialogs and pickers that capture the
       keyboard. Those never reach here at all: capturing `:key` takes the
       keystroke away from every other listener, which is why this predicate
       says nothing about the IconMenu
    2. the Go To Line prompt, which captures the keyboard the same way and,
       belt and braces, matches in `route_input/3` clauses above these
    3. a dialog, the file picker or the find bar — `keyboard_overlay_open?/1`.
       The find bar does NOT capture, so this gate is the only thing keeping
       Escape-to-close-the-bar from also wiping the selection
    4. the project search pane. It does not capture either, and it takes
       Escape whether or not it holds the keyboard, so the pane merely being
       open is enough to defer to it
    5. the side pane, whenever it is the pane holding the keyboard
    6. the document's selection — this, the bottom of the chain

  With nothing selected and nothing open, Escape is a harmless no-op.
  """
  def escape_clears_selection?(%Quillex.RootScene.State{} = state) do
    state.keyboard_owner in [:buffer, :base_pane] and
      not state.show_project_search and
      not keyboard_overlay_open?(state)
  end

  defp keyboard_overlay_open?(state) do
    state.show_goto_line or state.show_file_finder or
      state.show_search_bar or state.show_unsaved_prompt or state.show_file_picker or
      state.show_nav_delete_prompt or state.show_save_settings_prompt or
      state.show_save_replace_prompt or state.show_project_replace_prompt or
      Map.get(state, :show_about, false) or Map.get(state, :show_shortcuts, false) or
      state.vcs_picker != nil or state.vcs_prompt != nil
  end

  defp do_dispatch_to_active_buffer(scene, action) do
    case scene.assigns.state.active_buf do
      nil ->
        {:noreply, scene}

      buf_ref ->
        # Synchronous so keyboard-shortcut ordering is deterministic; the
        # TextField updates via the buffer's publish -> PaneStore republish
        # (no direct state push needed).
        {:ok, new_buf} = Quillex.Buffer.BufferManager.call_buffer(buf_ref, {:action, action})

        # Reflect any dirty change in the tab bar.
        scene = maybe_update_dirty_state(scene, new_buf)

        {:noreply, scene}
    end
  end

  # Get the cursor position from the active buffer (Buffer.Process is source of truth)
  # Folding is done in the text that is in use.
  defp put_fold(scene, action),
    do: Scenic.Scene.put_child(scene, fold_pane(scene.assigns.state), {:action, action})

  defp toggle_fold(scene) do
    {line, _col} =
      case fold_pane(scene.assigns.state) do
        :base_pane ->
          %{cursor: %{line: line, col: col}} = Scenic.PubSub.get!(PaneStore.source(:base))
          {line, col}

        :buffer_pane ->
          get_buffer_cursor(scene) || {1, 1}
      end

    put_fold(scene, {:toggle_fold, line})
  end

  defp fold_pane(%{compare: :base_only}), do: :base_pane
  defp fold_pane(%{compare: :both, keyboard_owner: :base_pane}), do: :base_pane
  defp fold_pane(_state), do: :buffer_pane

  defp get_buffer_cursor(scene) do
    with buf_ref when not is_nil(buf_ref) <- scene.assigns.state.active_buf,
         {:ok, buf_state} <- Quillex.Buffer.Process.fetch_buf(buf_ref),
         %{line: line, col: col} <- buf_state.cursor do
      {line, col}
    else
      _ -> nil
    end
  end

  def handle_call(:get_active_buffer, _from, scene) do
    {:reply, {:ok, scene.assigns.state.active_buf}, scene}
  end

  def handle_call(:get_state, _from, scene) do
    {:reply, {:ok, scene.assigns.state}, scene}
  end

  # Editor-settings toggles are ViewStore dispatches; the scene re-renders
  # (via the update_editor_settings flow) when the :radix_view snapshot lands
  def handle_call({:action, [toggle]}, _from, scene)
      when toggle in [:toggle_line_numbers, :toggle_word_wrap, :toggle_file_nav] do
    dispatch_toggle(toggle)
    {:reply, :ok, scene}
  end

  # NOTE: file opening goes through Quillex.API.FileAPI.open/1 (see open_file/2
  # below and Quillex.TestHelpers.FileOpener) — there is deliberately no
  # {:open_file, path} action clause here.
  def handle_call({:action, actions}, _from, scene) when is_list(actions) do
    case apply_scene_actions(scene, actions) do
      {:ok, new_scene} -> {:reply, :ok, new_scene}
      {:error, reason} -> {:reply, {:error, reason}, scene}
    end
  end

  def handle_call({:action, a}, _from, scene) do
    # wrap singular actions in a list and push through the multi-action pipeline anyway
    handle_call({:action, [a]}, nil, scene)
  end

  # The single reduce → render → push path shared by the call and cast
  # {:action, actions} entry points.
  #
  # On {:error, _} the scene is left untouched rather than crashed. This can
  # mask a race: e.g. an {:activate_buffer, ref} action arriving before the
  # BufferManager's :new_buffer_opened broadcast has added the buffer to scene
  # state. See the retry/acknowledgement ideas in the git history if this
  # needs to become robust.
  defp apply_scene_actions(scene, actions) do
    case process_actions(scene, actions) do
      {:ok, {new_state, new_graph}} ->
        new_scene =
          scene
          |> assign(state: new_state)
          |> assign(graph: new_graph)
          |> push_graph(new_graph)

        {:ok, new_scene}

      {:error, reason} ->
        Logger.warning("Couldn't compute action #{inspect(actions)}. #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp process_actions(scene, actions) do
    # wormhole will wrap this function in an ok/error tuple even if it crashes
    Wormhole.capture(fn ->
      old_state = scene.assigns.state

      new_state = Enum.reduce(actions, old_state, &RootScene.Reducer.process(&2, &1))

      # Reuse existing graph to preserve component PIDs and avoid race conditions
      # during rapid buffer switches. Pass old_state to enable smart component updates
      # (only recreate when truly necessary, like switching buffers).
      new_graph =
        Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, new_state)

      {new_state, new_graph}
    end)
  end

  # Editor-settings toggles are ViewStore dispatches; the scene re-renders
  # (via the update_editor_settings flow) when the :radix_view snapshot lands
  def handle_cast({:action, [toggle]}, scene)
      when toggle in [:toggle_line_numbers, :toggle_word_wrap, :toggle_file_nav] do
    dispatch_toggle(toggle)
    {:noreply, scene}
  end

  def handle_cast({:action, :toggle_version_control}, scene), do: toggle_version_control(scene)

  def handle_cast({:action, :vcs_pick_base}, scene), do: {:noreply, open_picker(scene, :base)}

  def handle_cast({:action, :vcs_pick_target}, scene),
    do: {:noreply, open_picker(scene, :target)}

  # Buffer-list actions are store dispatches: BufferManager owns that state,
  # and the scene re-renders when the :radix_buffers snapshot arrives.
  def handle_cast({:action, {:activate_buffer, x}}, scene) do
    Quillex.Buffer.BufferManager.activate_buffer(x)
    {:noreply, scene}
  end

  # The fresh buffer a last close leaves behind is named before the old ones
  # go, so the automatic name would skip a closing `untitled` (QA B-090).
  @clean_slate_name "untitled"

  def handle_cast({:action, {:close_buffer, %Quillex.Buffer.Ref{} = buf_ref}}, scene) do
    # BufferManager always keeps one buffer, so the last tab closes the way
    # Close All Tabs does: onto a fresh empty buffer, opened first (QA B-091).
    if closing_last_buffer?(scene.assigns.state.buffers, buf_ref) do
      {:ok, _fresh} = Quillex.Buffer.new(%{name: @clean_slate_name})
    end

    scene = close_save_as_for(scene, buf_ref)
    Quillex.Buffer.BufferManager.close_buffer(buf_ref)
    {:noreply, scene}
  end

  def handle_cast({:action, :run_verification}, scene) do
    # Access active buffer directly from scene state to avoid a GenServer.call deadlock.
    # FileAPI.verify_file_integrity() goes through Buffer.active_buf() which calls
    # GenServer.call(Quillex.RootScene, :get_active_buffer) — a self-call that deadlocks
    # because run_verification is always invoked from within the RootScene GenServer.
    # Instead, read buf_ref from scene assigns and call Buffer.Process.fetch_buf/1 directly
    # (which calls the separate Buffer.Process GenServer, not RootScene — no deadlock).
    case scene.assigns.state.active_buf do
      nil ->
        Logger.info("[run_verification] No active buffer")
        {:noreply, scene}

      buf_ref ->
        # Wrap fetch_buf in try/catch: call_buffer/2 raises (rather than returning
        # {:error, ...}) when the buffer process is not found in the Registry.
        # This can happen if the buffer crashes between the active_buf check and
        # this call, or in test environments where no Registry is running.
        buf_result =
          try do
            Quillex.Buffer.Process.fetch_buf(buf_ref)
          rescue
            e -> {:error, Exception.message(e)}
          catch
            :exit, reason -> {:error, "buffer process exited: #{inspect(reason)}"}
          end

        case buf_result do
          {:ok, %Quillex.Structs.BufState{source: %{filepath: file_path}, data: buf_data}}
          when is_binary(file_path) ->
            # Delegate comparison to the canonical implementation in FileAPI so
            # the file-reading + line-splitting logic lives in exactly one place.
            case Quillex.API.FileAPI.check_file_status(buf_data, file_path) do
              {:ok, :unchanged} ->
                Logger.info("[run_verification] File is unchanged on disk")
                show_status(scene, "File is unchanged on disk", :info)

              {:ok, :modified} ->
                Logger.warning(
                  "[run_verification] File has been modified on disk since last save"
                )

                show_status(
                  scene,
                  "File has been modified on disk since last save",
                  :warning,
                  buf_ref
                )

              {:ok, :deleted} ->
                Logger.warning("[run_verification] File has been deleted from disk")
                show_status(scene, "File has been deleted from disk", :warning, buf_ref)

              {:error, reason} ->
                Logger.warning("[run_verification] Failed to read file: #{reason}")
                show_status(scene, "Failed to read file: #{reason}", :warning, buf_ref)
            end

          {:ok, %Quillex.Structs.BufState{}} ->
            Logger.info("[run_verification] Buffer has no associated file path")
            show_status(scene, "Buffer has no associated file path", :info)

          {:error, reason} ->
            Logger.debug(
              "[run_verification] Skipped (failed to fetch buffer state): #{inspect(reason)}"
            )

            {:noreply, scene}
        end
    end
  end

  def handle_cast({:action, :reload_from_disk}, scene) do
    # Reload the active buffer's content from its associated file on disk.
    #
    # Uses the same deadlock-safe pattern as run_verification: read buf_ref
    # directly from scene assigns rather than calling Buffer.active_buf(), which
    # routes through RootScene GenServer and would cause a self-call deadlock.
    case scene.assigns.state.active_buf do
      nil ->
        Logger.info("[reload_from_disk] No active buffer")
        {:noreply, scene}

      buf_ref ->
        buf_result =
          try do
            Quillex.Buffer.Process.fetch_buf(buf_ref)
          rescue
            e -> {:error, Exception.message(e)}
          catch
            :exit, reason -> {:error, "buffer process exited: #{inspect(reason)}"}
          end

        case buf_result do
          {:ok, %Quillex.Structs.BufState{source: %{filepath: file_path}, dirty?: dirty?}}
          when is_binary(file_path) ->
            case Quillex.Files.TextFile.read(file_path) do
              {:ok, content} ->
                {new_lines, ending} = Quillex.Files.TextFile.split(content)
                # One atomic list, so the buffer process broadcasts one
                # :buf_state_changes event. The revert is one undo step.
                Quillex.Buffer.BufferManager.call_buffer(
                  buf_ref,
                  {:action,
                   [
                     {:revert_to_disk, new_lines},
                     {:set_line_ending, ending},
                     {:set_cursor, {1, 1}}
                   ]}
                )

                Logger.info(
                  "[reload_from_disk] Reloaded #{length(new_lines)} lines from #{file_path}"
                )

                status =
                  if dirty?,
                    do:
                      "Reloaded #{Path.basename(file_path)} from disk; Ctrl+Z restores your edits",
                    else: "File reloaded from disk"

                show_status(scene, status, :info)

              {:error, :enoent} ->
                Logger.warning("[reload_from_disk] File has been deleted from disk")

                show_status(
                  scene,
                  "Cannot reload: file has been deleted from disk",
                  :warning,
                  buf_ref
                )

              {:error, :binary_file} ->
                Logger.warning("[reload_from_disk] Not UTF-8 text: #{file_path}")

                show_status(
                  scene,
                  "Cannot reload #{Path.basename(file_path)}: file is not UTF-8 text",
                  :warning,
                  buf_ref
                )

              {:error, reason} ->
                Logger.warning("[reload_from_disk] Failed to read file: #{reason}")

                show_status(
                  scene,
                  "Cannot reload #{Path.basename(file_path)}: " <>
                    Quillex.Files.TextFile.describe_error(reason),
                  :warning,
                  buf_ref
                )
            end

          {:ok, %Quillex.Structs.BufState{}} ->
            Logger.info("[reload_from_disk] Buffer has no associated file path")
            show_status(scene, "Buffer has no associated file path", :info)

          {:error, reason} ->
            Logger.debug(
              "[reload_from_disk] Skipped (failed to fetch buffer state): #{inspect(reason)}"
            )

            {:noreply, scene}
        end
    end
  end

  def handle_cast({:action, actions}, scene) when is_list(actions) do
    case apply_scene_actions(scene, actions) do
      {:ok, new_scene} -> {:noreply, new_scene}
      {:error, _reason} -> {:noreply, scene}
    end
  end

  def handle_cast({:action, a}, scene) do
    # wrap singular actions in a list and push through the multi-action pipeline anyway
    handle_cast({:action, [a]}, scene)
  end

  # Handle file picker events
  def handle_cast({:file_picker, :file_selected, path}, scene) do
    hide_file_picker(scene, path)
  end

  # Save As onto a different file that already exists asks first (B-021);
  # the buffer's own file is just a save. A file open in another tab, or a
  # name that is not a regular file (a folder, a FIFO), is refused without
  # asking (B-239, B-240): Replace could not happen anyway.
  def handle_cast({:file_picker, :file_saved, path}, scene) do
    state = scene.assigns.state

    if File.regular?(path) and path != save_as_buffer_path(state) and
         not save_as_target_open_elsewhere?(state, path),
       do: ask_to_replace(scene, path),
       else: hide_file_picker_and_save(scene, path)
  end

  def handle_cast({:file_picker, :cancelled}, scene) do
    hide_file_picker(scene)
  end

  def handle_cast({:file_picker, :filename_focused}, scene) do
    blur_editors(scene)
    {:noreply, scene}
  end

  # ===========================================================================
  # SearchBar events (via cast_parent)
  # ===========================================================================

  def handle_cast({:search_bar_focus_taken, _id}, scene) do
    {:noreply, grant_keyboard(scene, :search_bar)}
  end

  # Kept, not acted on: a bar re-created over a moved pane is seeded with
  # them, so the replacement being typed and the field typing it survive.
  def handle_cast({:search_replace_changed, _id, text}, scene) do
    {:noreply, assign(scene, state: %{scene.assigns.state | search_replace_query: text})}
  end

  def handle_cast({:search_field_focused, _id, field}, scene) when field in [:search, :replace] do
    {:noreply, assign(scene, state: %{scene.assigns.state | search_focused_field: field})}
  end

  def handle_cast({:search_query_changed, _id, query}, scene) do
    Logger.debug("[search] query changed: #{inspect(query)}")

    new_state = %{scene.assigns.state | search_query: query}

    # Perform the search if query is not empty
    if String.length(query) > 0 do
      perform_search(scene, query, new_state)
    else
      # Clear search results
      new_state = %{new_state | search_current_match: 0, search_total_matches: 0}
      Scenic.Scene.put_child(scene, :buffer_pane, {:action, :clear_search})
      new_scene = scene |> assign(state: new_state)
      {:noreply, new_scene}
    end
  end

  # Match Case or Use Regular Expression was toggled in the find bar. The
  # options live in ViewStore; the search runs again when its snapshot lands.
  def handle_cast({:search_options_changed, _id, opts}, scene) do
    Quillex.RadixCache.ViewStore.set_search_opts(opts)
    {:noreply, scene}
  end

  def handle_cast({:search_next, _id}, scene) do
    Scenic.Scene.put_child(scene, :buffer_pane, {:action, :find_next})
    {:noreply, scene}
  end

  def handle_cast({:search_prev, _id}, scene) do
    Scenic.Scene.put_child(scene, :buffer_pane, {:action, :find_prev})
    {:noreply, scene}
  end

  # Undo and redo asked for from the find bar. They act on the DOCUMENT: the
  # bar's own fields hold a query, not work worth keeping, and the thing you
  # want back after a replace is the text.
  def handle_cast({:undo_requested, _id}, scene),
    do: do_dispatch_to_active_buffer(scene, :undo)

  def handle_cast({:redo_requested, _id}, scene),
    do: do_dispatch_to_active_buffer(scene, :redo)

  # Ctrl+S and Ctrl+G asked for from the find bar (QA B-155).
  def handle_cast({:save_requested, _id}, scene), do: do_save(scene)

  def handle_cast({:goto_line_requested, _id}, scene), do: show_goto_line(scene)

  # A copy, cut or paste the find bar's fields refused (QA B-074).
  def handle_cast({:clipboard_error, _id, operation, reason}, scene),
    do: clipboard_failed(scene, operation, reason)

  # Esc under Save As is the dialog's. The bar reads Esc itself even when it
  # does not hold the keyboard (so Esc closes it after a click in the
  # document), and the Save As name box does not capture the keyboard, so the
  # one Esc that cancelled the dialog also closed the bar (QA B-216).
  def handle_cast({:search_close, _id}, %{assigns: %{state: %{show_file_picker: true}}} = scene),
    do: {:noreply, scene}

  def handle_cast({:search_close, _id}, scene) do
    hide_search_bar(scene)
  end

  # Ctrl+H pressed inside the (focused) search bar: grow it into replace mode.
  def handle_cast({:replace_mode_requested, _id}, scene) do
    show_search_bar(scene, replace_mode: true)
  end

  # The bar's disclosure caret. Unlike Ctrl+H, which only ever opens the
  # replacement row, this closes it again — a caret that cannot put back what
  # it revealed is a button that does nothing every second time it is pressed.
  def handle_cast({:replace_mode_toggled, _id}, scene) do
    if scene.assigns.state.show_replace do
      hide_replace_row(scene)
    else
      show_search_bar(scene, replace_mode: true)
    end
  end

  def handle_cast({:replace_requested, _id, replacement}, scene) do
    Scenic.Scene.put_child(scene, :buffer_pane, {:action, {:replace, replacement}})
    {:noreply, scene}
  end

  # The popup is the BUFFER's find and replace, always. Project-wide replace
  # lives in the pane, which has its own fields — two boxes, two jobs.
  def handle_cast({:replace_all_requested, _id, replacement}, scene) do
    Scenic.Scene.put_child(scene, :buffer_pane, {:action, {:replace_all, replacement}})
    {:noreply, scene}
  end

  # Closing the buffer an open Save As was for (Ctrl+W behind the dialog, then
  # Discard) closes the dialog too: its Save could only fail on a buffer that
  # is gone (QA B-213).
  defp close_save_as_for(
         %{assigns: %{state: %{show_file_picker: true, save_as_buf: %{uuid: uuid}}}} = scene,
         %{uuid: uuid}
       ) do
    {:noreply, scene} = hide_file_picker(scene)
    scene
  end

  defp close_save_as_for(scene, _buf_ref), do: scene

  # A clean untitled buffer is already the empty slate: closing it stays a
  # no-op rather than swapping it for another one.
  defp closing_last_buffer?([%{uuid: uuid} = only], %{uuid: uuid}),
    do: not (is_nil(only.path) and not only.dirty?)

  defp closing_last_buffer?(_buffers, _buf_ref), do: false

  defp dispatch_toggle(:toggle_line_numbers),
    do: Quillex.RadixCache.ViewStore.toggle_line_numbers()

  defp dispatch_toggle(:toggle_word_wrap), do: Quillex.RadixCache.ViewStore.toggle_word_wrap()
  defp dispatch_toggle(:toggle_file_nav), do: Quillex.RadixCache.ViewStore.toggle_file_nav()

  defp unmark_left_buffer(nil), do: :ok

  defp unmark_left_buffer(left) do
    case Quillex.Buffer.dispatch(left, [:clear_search]) do
      {:ok, _snapshot} -> :ok
      # Closed already: Ctrl+W, or the project result that took its preview
      # slot (closed in the root before this snapshot arrives).
      {:error, :not_found} -> :ok
    end
  end

  defp active_uuid(%{active_buf: %{uuid: uuid}}), do: uuid
  defp active_uuid(%{active_buf: nil}), do: nil

  # The single render path for store snapshots: diff-render against the
  # previous state, preserving component PIDs where the Renderizer allows.
  defp render_snapshot(scene, new_state) do
    new_graph =
      Quillex.RootScene.Renderizer.render(
        scene.assigns.graph,
        scene,
        scene.assigns.state,
        new_state
      )

    scene
    |> assign(state: new_state)
    |> assign(graph: new_graph)
    |> push_graph(new_graph)
  end

  # Keys the scene consumes from :radix_view snapshots. Search-bar and dialog
  # flags stay scene-owned until Phase 6b — merging them here would clobber
  # the scene's in-flight dialog state.
  @view_keys [
    :show_line_numbers,
    :show_matching_brace,
    :highlight_current_line,
    :highlight_current_column,
    :highlight_matching_words,
    :word_wrap,
    :auto_indent,
    :tab_width,
    :text_size,
    :fold_level,
    :show_action_feedback,
    :show_menu_shortcuts,
    :chrome_zoom,
    :show_file_nav,
    :file_nav_path,
    :file_nav_width,
    :diff_split,
    :file_nav_revision,
    :side_mode,
    :show_project_search,
    :syntax_highlighting,
    :theme,
    :primary_modifier,
    :status_message,
    :status_severity,
    :search_opts
  ]

  # The share a partition has while it is held is not the store's yet, and
  # anything else that is published would put it back.
  defp merge_view(%{split_resizing: true} = state, view),
    do: struct(state, Map.take(view, @view_keys -- [:diff_split]))

  defp merge_view(state, view), do: struct(state, Map.take(view, @view_keys))

  defp editor_layout_changed?(old_state, new_state) do
    Enum.any?(
      [
        :show_line_numbers,
        :show_matching_brace,
        :highlight_current_line,
        :highlight_current_column,
        :highlight_matching_words,
        :word_wrap,
        :auto_indent,
        :tab_width,
        :text_size,
        :chrome_zoom,
        :show_file_nav,
        :side_mode,
        :syntax_highlighting,
        :theme,
        # Changing the command key re-letters the shortcut beside every menu
        # row, so the menus have to be rebuilt — which is what this triggers.
        :primary_modifier,
        :show_action_feedback
      ],
      fn key -> Map.get(old_state, key) != Map.get(new_state, key) end
    )
  end

  # Handle events from child components (IconMenu, TabBar, etc.)
  def handle_event({:menu_value_changed, "text_size", value}, _from, scene) do
    Quillex.RadixCache.ViewStore.set_text_size(round(value))
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "fold_level", value}, _from, scene) do
    level = round(value)
    Quillex.RadixCache.ViewStore.set_fold_level(level)
    put_fold(scene, {:fold_to_level, level})
    {:noreply, scene}
  end

  def handle_event({:fold_level_changed, _id, level}, _from, scene) when level in 1..5 do
    Quillex.RadixCache.ViewStore.set_fold_level(level)
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "theme", value}, _from, scene) do
    Quillex.RadixCache.ViewStore.set_theme(value)
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "primary_modifier", value}, _from, scene) do
    Quillex.RadixCache.ViewStore.set_primary_modifier(value)
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "tab_width", value}, _from, scene) do
    Quillex.RadixCache.ViewStore.set_tab_width(round(value))
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "menu_shortcuts", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_menu_shortcuts()
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "file_nav", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_file_nav()
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "line_numbers", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_line_numbers()
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "matching_brace", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_matching_brace()
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "matching_words", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_matching_words()
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "current_line_highlight", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_current_line_highlight()
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "current_column_highlight", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_current_column_highlight()
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "chrome_zoom", value}, _from, scene) do
    Quillex.RadixCache.ViewStore.set_chrome_zoom(round(value))
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "word_wrap", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_word_wrap()
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "action_feedback", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_action_feedback()
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "syntax_highlighting", _checked?}, _from, scene) do
    Quillex.RadixCache.ViewStore.toggle_syntax_highlighting()
    {:noreply, scene}
  end

  # ── Version Control ▸ … Each acts at once, and the menu stays open. ──

  def handle_event({:menu_value_changed, "vcs_compare", _on?}, _from, scene),
    do: toggle_version_control(scene)

  def handle_event({:menu_value_changed, "vcs_blame", _on?}, _from, scene),
    do: {:noreply, toggle_blame(scene)}

  def handle_event({:menu_value_changed, "vcs_blame_whitespace", on?}, _from, scene) do
    VcsStore.set_blame(:ignore_whitespace?, on?)
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "vcs_blame_moves", on?}, _from, scene) do
    VcsStore.set_blame(:follow_moves?, on?)
    {:noreply, scene}
  end

  def handle_event({:menu_value_changed, "vcs_reviewed", _on?}, _from, scene),
    do: {:noreply, tick_shown(scene)}

  @vcs_options %{
    "vcs_algorithm" => :algorithm,
    "vcs_whitespace" => :whitespace,
    "vcs_ignore_blank_lines" => :ignore_blank_lines,
    "vcs_intraline" => :intraline,
    "vcs_collapse_unchanged" => :collapse_unchanged,
    "vcs_change_marks" => :change_marks
  }

  def handle_event({:menu_value_changed, row, value}, _from, scene)
      when is_map_key(@vcs_options, row) do
    VcsStore.set_option(@vcs_options[row], value)
    {:noreply, scene}
  end

  def handle_event({:menu_item_clicked, item_id}, _from, scene) do
    Logger.debug("Menu item clicked: #{inspect(item_id)}")

    # Choosing an item always dismisses the dropdown, so clear the pane's
    # "an overlay owns the pointer" flag here too. Relying solely on the
    # separate :dropdown_closed event makes a single lost message latch the
    # flag on — and while it is on, EVERY click on the editor is ignored.
    gate_editors(scene, false)

    case item_id do
      "new" ->
        # Create a new buffer; it takes the keyboard, as Ctrl+N's does (QA B-339).
        {:noreply, scene} = handle_cast({:action, :new_buffer}, scene)
        {:noreply, grant_keyboard(scene, :buffer)}

      "open" ->
        # Show the file picker modal
        show_file_picker(scene)

      "save" ->
        do_save(scene)

      "save_as" ->
        # Show file picker in save mode
        show_file_picker_save(scene)

      "verify" ->
        # Run file verification
        handle_cast({:action, :run_verification}, scene)

      "reload" ->
        # Reload buffer content from disk
        handle_cast({:action, :reload_from_disk}, scene)

      "close" ->
        # Close the active buffer — show unsaved-changes dialog if buffer is dirty.
        try_close_active_buffer(scene)

      "undo" ->
        # Undo - send undo action to the buffer pane
        {:noreply, to_working(scene, :undo)}

      "redo" ->
        # Redo - send redo action to the buffer pane
        {:noreply, to_working(scene, :redo)}

      "cut" ->
        {:noreply, to_editable(scene, {:cut, :selection})}

      "copy" ->
        {:noreply, to_focused_side(scene, {:copy, :selection})}

      "paste" ->
        {:noreply, to_editable(scene, {:paste, :at_cursor})}

      "select_all" ->
        {:noreply, to_focused_side(scene, :select_all)}

      "delete_line" ->
        {:noreply, to_editable(scene, :delete_line)}

      "find" ->
        # Find - show search bar
        show_search_bar(scene)

      "find_replace" ->
        # Find & Replace - show search bar with replace row
        show_search_bar(scene, replace_mode: true)

      "find_next" ->
        # Find next match
        {:noreply, to_working(scene, :find_next)}

      "goto_line" ->
        show_goto_line(scene)

      "search_filename" ->
        show_file_finder(scene)

      "find_in_project" ->
        open_project_search(scene, focus: :query)

      "replace_in_project" ->
        open_project_search(scene, focus: :replace)

      "vcs_refresh" ->
        VcsStore.refresh()
        {:noreply, scene}

      "vcs_next_change" ->
        {:noreply, step_change(scene, :next)}

      "vcs_previous_change" ->
        {:noreply, step_change(scene, :previous)}

      "vcs_next_file" ->
        {:noreply, step_file(scene, :next, :first)}

      "vcs_previous_file" ->
        {:noreply, step_file(scene, :previous, :first)}

      "vcs_next_unreviewed" ->
        {:noreply, go_to_unreviewed(scene)}

      "vcs_open_commit" ->
        {:noreply, open_line_commit(scene)}

      "vcs_blame_before" ->
        {:noreply, blame_before(scene)}

      "vcs_back" ->
        VcsStore.back()
        {:noreply, scene}

      "vcs_bisect" ->
        {:noreply, open_bisect(scene)}

      "vcs_bisect_good" ->
        {:noreply, answer_bisect(scene, :good)}

      "vcs_bisect_bad" ->
        {:noreply, answer_bisect(scene, :bad)}

      "vcs_bisect_skip" ->
        {:noreply, answer_bisect(scene, :skip)}

      "vcs_bisect_undo" ->
        {:noreply, answer_bisect(scene, :undo)}

      "vcs_revert_change" ->
        {:noreply, revert_change(scene)}

      "vcs_stage" ->
        {:noreply, staging(scene, :stage)}

      "vcs_unstage" ->
        {:noreply, staging(scene, :unstage)}

      "vcs_discard" ->
        {:noreply, staging(scene, :discard)}

      "vcs_undo_discard" ->
        VcsStore.undo_discard()
        {:noreply, scene}

      "vcs_commit" ->
        {:noreply, go_to_commit(scene)}

      "vcs_other_side" ->
        {:noreply, other_side(scene)}

      "file_nav" ->
        Quillex.RadixCache.ViewStore.toggle_file_nav()
        {:noreply, scene}

      "line_numbers" ->
        Quillex.RadixCache.ViewStore.toggle_line_numbers()
        {:noreply, scene}

      "auto_indent" ->
        Quillex.RadixCache.ViewStore.toggle_auto_indent()
        {:noreply, scene}

      "word_wrap" ->
        Quillex.RadixCache.ViewStore.toggle_word_wrap()
        {:noreply, scene}

      "action_feedback" ->
        Quillex.RadixCache.ViewStore.toggle_action_feedback()
        {:noreply, scene}

      # Theme radio rows. One palette drives the editor and every piece of
      # chrome, so this is the only place a colour scheme is chosen.
      "theme_" <> theme ->
        Quillex.RadixCache.ViewStore.set_theme(String.to_existing_atom(theme))
        {:noreply, scene}

      # Which key means "command". Both halves of the answer — what is printed
      # in the menus and what is matched when a key is pressed — follow from
      # this one setting, so there is nothing else to change.
      "primary_modifier_" <> modifier ->
        Quillex.RadixCache.ViewStore.set_primary_modifier(String.to_existing_atom(modifier))
        {:noreply, scene}

      "syntax_highlighting" ->
        Quillex.RadixCache.ViewStore.toggle_syntax_highlighting()
        {:noreply, scene}

      "toggle_fold" ->
        toggle_fold(scene)
        {:noreply, scene}

      "unfold_all" ->
        put_fold(scene, :unfold_all)
        {:noreply, scene}

      "fold_level_" <> level when level in ["1", "2", "3", "4", "5"] ->
        put_fold(scene, {:fold_to_level, String.to_integer(level)})
        {:noreply, scene}

      "save_default_settings" ->
        show_save_settings_dialog(scene)

      # No settings dialog, no schema, no persistence layer: the list of
      # things a search skips is a text file, and this application opens text
      # files. Editing it and saving is the whole workflow, and the next
      # search reads it back.
      "edit_search_excludes" ->
        # Asking for the patterns writes the file with its defaults if it is
        # not there yet, so there is always something to open and read.
        _ = Quillex.Search.Excludes.patterns()
        open_file(scene, Quillex.Search.Excludes.path())

      "about" ->
        show_about_dialog(scene)

      "shortcuts" ->
        show_shortcuts_dialog(scene)

      _other ->
        Logger.warning("Unknown menu item: #{inspect(item_id)}")
        {:noreply, scene}
    end
  end

  # The document under a deleted or a binary file is asked for again. It is the
  # active one already, so nothing else is going to say so.
  def handle_event(
        {:tab_selected, uuid},
        _from,
        %{assigns: %{state: %{compare: compare, active_buf: %{uuid: uuid}}}} = scene
      )
      when is_covering(compare),
      do: {:noreply, scene |> select_active_change() |> uncover()}

  # Handle tab selection from TabBar
  def handle_event({:tab_selected, tab_id}, _from, scene) do
    Logger.debug("Tab selected: #{inspect(tab_id)}")

    # Find the buffer with this UUID and activate it
    buf_ref = Enum.find(scene.assigns.state.buffers, fn buf -> buf.uuid == tab_id end)

    if buf_ref do
      # With store_backed mode, Buffer.Process is source of truth - no sync needed
      handle_cast({:action, {:activate_buffer, buf_ref}}, scene)
    else
      Logger.warning("Could not find buffer for tab: #{inspect(tab_id)}")
      {:noreply, scene}
    end
  end

  # Double-clicking a preview tab keeps it: the gesture every editor uses to
  # say "I am staying here", and the counterpart to the next search result
  # otherwise replacing it.
  def handle_event({:tab_double_clicked, tab_id}, _from, scene) do
    {:noreply, promote_preview(scene, tab_id)}
  end

  # Right-click on a tab with no menu open: the tab context menu. (With one
  # open, the root has captured the button; see route_input/3.) A tab that has
  # already closed gets none: Ctrl+W, then a right-click on the same tab before
  # the strip redrew, crashed building its rows (QA B-319).
  def handle_event({:tab_right_clicked, tab_uuid, point}, _from, scene) do
    if keyboard_overlay_open?(scene.assigns.state) or
         not tab_open?(scene.assigns.state, tab_uuid) do
      {:noreply, scene}
    else
      open_tab_context_menu(scene, tab_uuid, point)
    end
  end

  def handle_event({:tabs_reordered, tab_ids}, _from, scene) do
    Quillex.Buffer.BufferManager.reorder_buffers(tab_ids)
    {:noreply, scene}
  end

  # Handle tab close from TabBar
  def handle_event({:tab_closed, tab_id}, _from, scene) do
    Logger.debug("Tab close requested: #{inspect(tab_id)}")

    # Find the buffer with this UUID and close it
    buf_ref = Enum.find(scene.assigns.state.buffers, fn buf -> buf.uuid == tab_id end)

    if buf_ref do
      # With store_backed mode, Buffer.Process is source of truth — show
      # unsaved-changes dialog if dirty, otherwise close immediately.
      try_close_buffer(scene, buf_ref)
    else
      Logger.warning("Could not find buffer for tab close: #{inspect(tab_id)}")
      {:noreply, scene}
    end
  end

  # Save file (Ctrl+S from TextField)
  def handle_event({:save_requested, _id, _text}, _from, scene) do
    # With store_backed mode, Buffer.Process already has current content - no sync needed
    do_save(scene)
  end

  # Find/Search (Ctrl+F from TextField)
  def handle_event({:find_requested, _id}, _from, scene) do
    show_search_bar(scene)
  end

  # Find & Replace (Ctrl+H from TextField)
  def handle_event({:replace_mode_requested, _id}, _from, scene) do
    show_search_bar(scene, replace_mode: true)
  end

  # Go to Line (Ctrl+G from TextField)
  def handle_event({:goto_line_requested, _id}, _from, scene), do: show_goto_line(scene)

  def handle_event({:cursor_position_clicked, _id}, _from, scene), do: show_goto_line(scene)

  # NOTE: SearchBar communicates via cast_parent/2, so search/replace UI events
  # arrive as handle_cast — see the "Search bar" handle_cast clauses above.
  # TextField communicates via send_parent_event, handled below.

  # Search complete (from TextField after parallel search)
  def handle_event({:search_complete, _id, query, match_count}, _from, scene) do
    Logger.debug("[search] #{match_count} matches for #{inspect(query)}")

    # Update state with match count
    new_state = %{
      scene.assigns.state
      | search_total_matches: match_count,
        search_current_match: if(match_count > 0, do: 1, else: 0)
    }

    # Update the search bar's match count display
    Scenic.Scene.put_child(
      scene,
      :search_bar,
      {:set_matches, new_state.search_current_match, match_count}
    )

    new_scene = scene |> assign(state: new_state)
    {:noreply, new_scene}
  end

  # Search navigation (from TextField on Ctrl+G)
  def handle_event({:search_navigated, _id, current_idx, total}, _from, scene) do
    Logger.debug("[search] navigated to match #{current_idx + 1} of #{total}")

    # Update state and search bar
    new_state = %{scene.assigns.state | search_current_match: current_idx + 1}
    Scenic.Scene.put_child(scene, :search_bar, {:set_matches, current_idx + 1, total})

    new_scene = scene |> assign(state: new_state)
    {:noreply, new_scene}
  end

  # ── SearchPane events ─────────────────────────────────────────────────────
  #
  # The pane owns its fields and its presentation; the scene owns what a search
  # means. Every action it can take is one of these.

  # A pane reporting that a click just gave it the keyboard. Clicks are
  # positional: they arrive at whichever component was under the pointer and
  # never at this scene, so this event is the only way it learns that focus
  # moved. Its job is to take the keyboard off everyone else.
  def handle_event({:focus_taken, :buffer_pane}, _from, scene) do
    {:noreply, grant_keyboard(scene, :buffer)}
  end

  def handle_event({:focus_taken, :base_pane}, _from, scene) do
    {:noreply, grant_keyboard(scene, :base_pane)}
  end

  def handle_event({:focus_taken, pane}, _from, scene)
      when pane in [:project_search_pane, :file_nav, :changes_pane] do
    {:noreply, grant_keyboard(scene, :side_pane)}
  end

  def handle_event({:focus_taken, :commit_box}, _from, scene),
    do: {:noreply, grant_keyboard(scene, :commit_box)}

  def handle_event({:focus_taken, :bisect_pane}, _from, scene),
    do: {:noreply, grant_keyboard(scene, :bisect_pane)}

  def handle_event({:focus_taken, _other}, _from, scene), do: {:noreply, scene}

  # ── The two sides of a comparison ──

  # Passed on, and nothing else: no state, no drawing. This is the one message
  # a scroll costs this scene.
  def handle_event({:scrolled, :buffer_pane, offsets}, _from, scene) do
    Scenic.Scene.put_child(scene, :base_pane, {:scroll_to, offsets})
    {:noreply, scene}
  end

  def handle_event({:scrolled, :base_pane, offsets}, _from, scene) do
    Scenic.Scene.put_child(scene, :buffer_pane, {:scroll_to, offsets})
    {:noreply, scene}
  end

  # A word selected on one side is lit on the other too.
  def handle_event({:occurrence, :buffer_pane, wanted}, _from, scene) do
    Scenic.Scene.put_child(scene, :base_pane, {:show_occurrence, wanted})
    {:noreply, scene}
  end

  def handle_event({:occurrence, :base_pane, wanted}, _from, scene) do
    Scenic.Scene.put_child(scene, :buffer_pane, {:show_occurrence, wanted})
    {:noreply, scene}
  end

  # The strip beside the scrollbar was clicked: to the change nearest to there.
  def handle_event({:overview_clicked, :overview, line}, _from, scene) do
    Scenic.Scene.put_child(scene, :buffer_pane, {:go_to, {line, 1}})
    {:noreply, grant_keyboard(scene, :buffer)}
  end

  # A button over a change: about that one. Of what a commit would take that is the
  # one at a line of the right side.
  def handle_event({:row_button, :buffer_pane, action, {:section, _} = change}, _from, scene),
    do: {:noreply, act_on(scene, action, change)}

  def handle_event({:row_button, :buffer_pane, action, line}, _from, scene),
    do: {:noreply, act_on(scene, action, {:line, :right, line})}

  def handle_event({:commit_box, :escape}, _from, scene),
    do: {:noreply, scene |> grant_keyboard(:side_pane) |> put_commit_away()}

  # A tab like any other, but for being read only.
  def handle_event({:commit_box, :output, text}, _from, scene) do
    {:ok, _ref} =
      Quillex.Buffer.BufferManager.new_buffer(%{
        name: "Commit output",
        data: String.split(text, "\n"),
        read_only?: true
      })

    {:noreply, scene}
  end

  # Who changed this line: the commit, then.
  def handle_event({:annotation_clicked, pane, line}, _from, scene) do
    pane = if pane == :base_pane, do: :base, else: :main
    {:noreply, open_commit_of(scene, pane, line, nil)}
  end

  # Lines hidden as unchanged: clicked, or come upon by a caret.
  def handle_event({:collapsed_clicked, pane, line}, _from, scene) do
    DiffStore.show_lines(side(pane), line, :run)
    {:noreply, scene}
  end

  def handle_event({:hidden_line_reached, pane, line}, _from, scene) do
    DiffStore.show_lines(side(pane), line, :around)
    {:noreply, scene}
  end

  # Side by side: a block is folded on both sides or on neither.
  def handle_event({:fold_requested, pane, action}, _from, scene) do
    DiffStore.fold(side(pane), action)
    {:noreply, scene}
  end

  # Only another revision's text is read-only on the right.
  def handle_event({:read_only_edit_attempt, :buffer_pane, action}, _from, scene) do
    case action do
      :save -> do_save(scene)
      _typing -> {:noreply, refuse_edit(scene, :target)}
    end
  end

  # What the base refuses and the working copy can do is done there; the rest
  # is typing, and is told where it went.
  def handle_event({:read_only_edit_attempt, :base_pane, action}, _from, scene) do
    case action do
      :save -> do_save(scene)
      {:replace_mode_requested, _id} -> show_search_bar(scene, replace_mode: true)
      history when history in [:undo, :redo] -> {:noreply, to_working(scene, history)}
      _typing -> {:noreply, refuse_edit(scene)}
    end
  end

  # ── "Compare against": the only pane of rows there is to hear while open ──

  def handle_event(event, _from, %{assigns: %{state: %{vcs_picker: %{} = picker}}} = scene)
      when elem(event, 0) == :row_pane do
    case event do
      {:row_pane, act, id} when act in [:activate, :preview] ->
        {:noreply, choose(scene, picker, id)}

      {:row_pane, :toggle, section} ->
        {:noreply, change_picker(scene, BasePickerModel.toggle(picker, section))}

      {:row_pane, :filter_changed, text} ->
        BisectStore.stop_choosing()
        {:noreply, change_picker(scene, %{picker | filter: text})}

      {:row_pane, :header, :bad} ->
        BisectStore.stop_choosing()
        {:noreply, ask_next(scene, BasePickerModel.new(:bad))}

      {:row_pane, :clipboard_error, operation, reason} ->
        clipboard_failed(scene, operation, reason)

      {:row_pane, leave} when leave in [:close, :escape] ->
        {:noreply, close_picker(scene)}
    end
  end

  # ── The panel of a bisect ──

  def handle_event({:bisect_pane, :header, action}, _from, scene)
      when action in [:good, :bad, :skip, :undo],
      do: {:noreply, answer_bisect(scene, action)}

  def handle_event({:bisect_pane, :header, action}, _from, scene) do
    case action do
      :resume -> BisectStore.resume()
      :stop -> BisectStore.stop()
      :cancel_run -> BisectStore.cancel_run()
      :output -> BisectStore.show_output()
      _another -> :ok
    end

    case action do
      :run -> {:noreply, ask_command(scene)}
      :copy_id -> copy_of_bisect(scene, :id)
      :copy_folder -> copy_of_bisect(scene, :folder)
      _another -> {:noreply, scene}
    end
  end

  # What a commit of the list changed. The one in question is a row like any other,
  # and the way back.
  def handle_event({:bisect_pane, open, id}, _from, scene) when open in [:activate, :preview] do
    case Quillex.VCS.Bisect.commit(scene.assigns.state.bisect.session, id) do
      # Gone between the click and here.
      nil ->
        :ok

      %{revision: %{short: short}} ->
        VcsStore.follow_step(%{base: short <> "^", target: short})
    end

    {:noreply, scene}
  end

  def handle_event({:bisect_pane, :escape}, _from, scene),
    do: {:noreply, grant_keyboard(scene, :side_pane)}

  def handle_event({:bisect_pane, :close}, _from, scene) do
    BisectStore.close_panel()
    {:noreply, scene}
  end

  def handle_event({:confirm_dialog_response, :bisect_trust_prompt, action}, _from, scene) do
    BisectStore.answer_trust(action == :discard)
    {:noreply, close_prompt(scene)}
  end

  def handle_event({:confirm_dialog_response, :bisect_run_prompt, action}, _from, scene) do
    %{vcs_prompt: %{about: {:bisect_run, command, prepare}}} = scene.assigns.state
    if action == :discard, do: BisectStore.run(command, prepare)
    {:noreply, close_prompt(scene)}
  end

  # ── The list of changed files ──

  # Enter or a click: the file, and the keyboard with it. Space: the file, and
  # the list keeps the keyboard, for going through many.
  def handle_event({:row_pane, :activate, id}, _from, scene),
    do: {:noreply, open_change(scene, id, :buffer)}

  def handle_event({:row_pane, :preview, id}, _from, scene),
    do: {:noreply, open_change(scene, id, :side_pane)}

  # A row's own button, or its key.
  def handle_event({:row_pane, :action, id, action}, _from, scene) do
    case ChangesPaneModel.changes_of(scene.assigns.state.vcs, id) do
      # Refreshed away between the click and here.
      [] -> {:noreply, scene}
      changes -> {:noreply, act(scene, action, {:files, changes}, nil)}
    end
  end

  def handle_event({:row_pane, :check, id, reviewed?}, _from, scene) do
    case ChangesPaneModel.find(scene.assigns.state.vcs, id) do
      # Refreshed away between the click and here.
      nil -> :ok
      change -> VcsStore.review(change, reviewed?)
    end

    {:noreply, scene}
  end

  def handle_event({:row_pane, :header, :show_reviewed}, _from, scene) do
    VcsStore.set_view(:hide_reviewed?, false)
    {:noreply, scene}
  end

  def handle_event({:row_pane, :header, :undo_discard}, _from, scene) do
    VcsStore.undo_discard()
    {:noreply, scene}
  end

  def handle_event({:confirm_dialog_response, :vcs_trust_prompt, action}, _from, scene) do
    VcsStore.answer_trust(action == :discard)
    {:noreply, close_prompt(scene)}
  end

  def handle_event({:confirm_dialog_response, :vcs_discard_prompt, action}, _from, scene) do
    %{vcs_prompt: %{about: {:discard, what}}} = scene.assigns.state
    if action == :discard, do: VcsStore.discard(what)
    {:noreply, close_prompt(scene)}
  end

  def handle_event({:row_pane, :toggle, folder}, _from, scene) do
    {field, folders} = ChangesPaneModel.toggle(VcsStore.get_state(), folder)
    VcsStore.set_view(field, folders)
    {:noreply, scene}
  end

  # ── Behind its gear ──

  @list_settings %{
    show_unmodified: :show_unmodified?,
    filter: :filter?,
    commit: :commit?,
    layout: :layout,
    sort: :sort,
    checklist: :checklist?,
    hide_reviewed: :hide_reviewed?
  }

  def handle_event({:row_pane, :setting, id, value}, _from, scene)
      when is_map_key(@list_settings, id) do
    VcsStore.set_view(@list_settings[id], value)
    {:noreply, scene}
  end

  def handle_event({:row_pane, :setting, :include_untracked, on?}, _from, scene) do
    VcsStore.set_option(:include_untracked, on?)
    {:noreply, scene}
  end

  def handle_event({:row_pane, :setting, :everything, on?}, _from, scene) do
    VcsStore.set_mode(if(on?, do: :direct, else: :since_branching))
    {:noreply, scene}
  end

  def handle_event({:row_pane, :filter_changed, text}, _from, scene) do
    VcsStore.set_view(:filter, text)
    {:noreply, scene}
  end

  def handle_event({:row_pane, :header, :back}, _from, scene) do
    VcsStore.back()
    {:noreply, scene}
  end

  def handle_event({:row_pane, :header, :base}, _from, scene),
    do: handle_cast({:action, :vcs_pick_base}, scene)

  def handle_event({:row_pane, :header, :target}, _from, scene),
    do: handle_cast({:action, :vcs_pick_target}, scene)

  def handle_event({:row_pane, :header, show}, _from, scene)
      when show in [:show_uncommitted, :show_branches] do
    VcsStore.show(if(show == :show_uncommitted, do: :uncommitted, else: :branches))
    {:noreply, scene}
  end

  def handle_event({:row_pane, :setting, :swap, :activate}, _from, scene) do
    VcsStore.swap_sides()
    {:noreply, scene}
  end

  def handle_event({:row_pane, :header, :clear_filter}, _from, scene) do
    VcsStore.set_view(:filter, "")
    Scenic.Scene.put_child(scene, :changes_pane, {:set_filter, ""})
    {:noreply, scene}
  end

  def handle_event({:row_pane, :header, :error_details}, _from, scene) do
    with {:error, error} <- scene.assigns.state.vcs.load do
      {:ok, _ref} =
        Quillex.Buffer.new(%{
          name: "git output",
          data: String.split(error.detail, "\n"),
          read_only?: true
        })
    end

    {:noreply, scene}
  end

  def handle_event({:row_pane, leave}, _from, scene) when leave in [:close, :escape] do
    VcsStore.leave()
    {:noreply, scene}
  end

  def handle_event({:row_pane, :clipboard_error, operation, reason}, _from, scene),
    do: clipboard_failed(scene, operation, reason)

  def handle_event({:search_pane, :close}, _from, scene) do
    Quillex.RadixCache.ViewStore.close_project_search()
    scene = assign(scene, state: %{scene.assigns.state | side_settings_open?: false})
    {:noreply, grant_keyboard(scene, :buffer)}
  end

  # A copy, cut or paste the pane's fields refused (QA B-074).
  def handle_event({:search_pane, :clipboard_error, operation, reason}, _from, scene),
    do: clipboard_failed(scene, operation, reason)

  def handle_event({:search_pane, :query_changed, query}, _from, scene) do
    Quillex.RadixCache.ProjectSearchStore.set_query(query)
    {:noreply, assign(scene, state: %{scene.assigns.state | project_search_query: query})}
  end

  def handle_event({:search_pane, :set_results_view, which}, _from, scene) do
    Quillex.RadixCache.ViewStore.set_search_results_view(which)

    # And show it now. The pane's model is built from the SEARCH snapshot, and
    # this setting lives in the view store — without pushing a fresh model the
    # slider would not move until the next search happened to publish one.
    if scene.assigns.state.show_project_search do
      model =
        scene.assigns.state
        |> Quillex.RootScene.Renderizer.project_search_snapshot()
        |> Quillex.GUI.SearchPaneModel.build()
        |> Map.put(:results_view, which)

      Scenic.Scene.put_child(scene, :project_search_pane, {:update_model, model})
    end

    {:noreply, scene}
  end

  def handle_event({:search_pane, :clear}, _from, scene) do
    Quillex.RadixCache.ProjectSearchStore.set_query("")
    Scenic.Scene.put_child(scene, :project_search_pane, {:set_query, ""})
    {:noreply, scene}
  end

  # The exclude list is a file, and this is a text editor: opening it IS the
  # settings UI. Reached from the pane rather than a menu, beside the switch
  # that says whether it is being honoured.
  # The item says EDIT, so the keyboard goes with it: left in the pane, the
  # first pattern typed went into the search query instead (QA B-273).
  # An unreadable list is the file system's answer, not a bug here: said in the
  # status bar, as File ▸ Open says it. Matched as {:ok, _}, it took the root
  # scene down (QA B-277).
  def handle_event({:search_pane, :edit_excludes}, _from, scene) do
    _ = Quillex.Search.Excludes.patterns()

    case Quillex.API.FileAPI.open(Quillex.Search.Excludes.path()) do
      {:ok, _} ->
        {:noreply, grant_keyboard(scene, :buffer)}

      {:error, reason} ->
        Quillex.RadixCache.ViewStore.show_status(to_string(reason), :warning)
        {:noreply, scene}
    end
  end

  # "Replace" in a project search means the first match still standing. There
  # is no cursor here — the results are a list, not a position — so pressing
  # it repeatedly walks down them, which is the reviewable way to do a
  # replace you are not sure about.
  def handle_event({:search_pane, :replace_one, replacement}, _from, scene) do
    search = Quillex.RadixCache.ProjectSearchStore.get_state()

    case search.active_match do
      {path, line, col} ->
        Quillex.RadixCache.ProjectSearchStore.replace_match(
          path,
          line,
          col,
          replacement
        )

      _ ->
        :ok
    end

    {:noreply, scene}
  end

  def handle_event({:search_pane, :toggle_option, option}, _from, scene) do
    Quillex.RadixCache.ProjectSearchStore.toggle_option(option)
    {:noreply, scene}
  end

  def handle_event({pane, :settings_open, open?}, _from, scene)
      when pane in [:search_pane, :row_pane] do
    old_state = scene.assigns.state
    new_state = %{old_state | side_settings_open?: open?}
    graph = Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, new_state)
    {:noreply, scene |> assign(state: new_state, graph: graph) |> push_graph(graph)}
  end

  # The settings of a search, and of the list of changes, hang out of the pane over the document, which takes clicks
  # itself: a click on "list" or an option's label also moved the caret there
  # and took the keyboard (QA B-275). Gated the way the menubar's dropdowns are.
  def handle_event({pane, :settings_rect, nil}, _from, scene)
      when pane in [:search_pane, :row_pane] do
    overlay = pane_overlay(scene.assigns.state)
    gate_editors(scene, overlay)
    {:noreply, scene}
  end

  def handle_event({pane, :settings_rect, rect}, _from, scene)
      when pane in [:search_pane, :row_pane] do
    {root_x, root_y} = scene.assigns.state.frame.pin.point
    pane_x = root_x + scene.assigns.state.file_nav_width
    pane_y = root_y + scaled(@top_bar_height, scene.assigns.state)

    gate_editors(scene, %{rect | x: rect.x - pane_x, y: rect.y - pane_y})

    {:noreply, scene}
  end

  def handle_event({:search_pane, :toggle_scope, dir}, _from, scene) do
    Quillex.RadixCache.ProjectSearchStore.toggle_scope(dir)
    {:noreply, scene}
  end

  # A row of the "Files matching by name" group. Its path is the group's
  # pseudo-path and its line is an index into the snapshot's filename
  # matches — the real path is looked up there, and the file opens at the
  # top: the match was the NAME, so there is no line to jump to.
  def handle_event({:search_pane, :open_match, @filename_matches_path, idx, _col}, _from, scene) do
    %{filename_matches: rows} = Quillex.RadixCache.ProjectSearchStore.get_state()
    %{path: real_path} = Enum.at(rows, idx - 1)
    open_preview_at(scene, real_path, {1, 1})
  end

  def handle_event({:search_pane, :open_match, path, line, col}, _from, scene) do
    _ = Quillex.RadixCache.ProjectSearchStore.select_match(path, line, col)
    open_preview_at(scene, path, {line, col})
  end

  def handle_event({:search_pane, :previous_match}, _from, scene),
    do: open_selected_preview(scene, Quillex.RadixCache.ProjectSearchStore.select_previous())

  def handle_event({:search_pane, :next_match}, _from, scene),
    do: open_selected_preview(scene, Quillex.RadixCache.ProjectSearchStore.select_next())

  def handle_event({:search_pane, :dismiss_match, path, line, col}, _from, scene) do
    _ = Quillex.RadixCache.ProjectSearchStore.select_match(path, line, col)
    Quillex.RadixCache.ProjectSearchStore.toggle_skip_match(path, line, col)
    {:noreply, scene}
  end

  def handle_event({:search_pane, :dismiss_file, path}, _from, scene) do
    Quillex.RadixCache.ProjectSearchStore.toggle_scope(path)
    {:noreply, scene}
  end

  def handle_event({:search_pane, :replace_match, path, line, col, replacement}, _from, scene) do
    Quillex.RadixCache.ProjectSearchStore.replace_match(path, line, col, replacement)
    {:noreply, scene}
  end

  def handle_event({:search_pane, :replace_file, path, replacement}, _from, scene) do
    Quillex.RadixCache.ProjectSearchStore.replace_file(path, replacement)
    {:noreply, scene}
  end

  def handle_event({:search_pane, :replace_all, replacement}, _from, scene) do
    show_project_replace_dialog(scene, replacement)
  end

  # Handle file navigation from SideNav (file explorer sidebar)
  def handle_event({:sidebar, :navigate, item_id}, _from, scene) when is_binary(item_id) do
    # item_id is the file path
    cond do
      File.regular?(item_id) ->
        Logger.info("File nav: opening file #{item_id}")
        # Opening a file moves the user's attention to the editor: hand keyboard
        # focus back so they can type immediately (and the nav stops eating keys).
        open_file(grant_keyboard(scene, :buffer), item_id)

      # The tree expands a clicked folder itself.
      File.dir?(item_id) ->
        explain_unreadable_folder(item_id)
        {:noreply, scene}

      # A FIFO, a dangling link, a link loop: a click did nothing at all,
      # where File > Open says why (QA B-108).
      true ->
        Quillex.RadixCache.ViewStore.show_status(cannot_open_from_nav(item_id), :error)
        {:noreply, scene}
    end
  end

  # Handle expand/collapse events from SideNav (informational only)
  # A paste the tree's rename box refused (QA B-074).
  def handle_event({:sidebar, :clipboard_error, operation, reason}, _from, scene),
    do: clipboard_failed(scene, operation, reason)

  def handle_event({:sidebar, :expand, item_id}, _from, scene) do
    explain_unreadable_folder(item_id)
    {:noreply, scene}
  end

  def handle_event({:sidebar, :collapse, _item_id}, _from, scene), do: {:noreply, scene}
  def handle_event({:sidebar, :hover, _item_id}, _from, scene), do: {:noreply, scene}

  def handle_event({:sidebar, :move_requested, paths, target}, _from, scene) do
    case Quillex.Files.NavigatorOps.move(paths, target) do
      {:ok, moves} ->
        Quillex.RadixCache.ViewStore.show_status(
          "Moved #{length(moves)} #{entry_word(length(moves))} to #{Path.basename(target)}",
          :info
        )

      {:error, reason} ->
        Quillex.RadixCache.ViewStore.show_status(
          "Move failed: #{format_nav_error(reason)}",
          :error
        )
    end

    {:noreply, scene}
  end

  def handle_event({:sidebar, :rename_requested, path, new_name}, _from, scene) do
    case Quillex.Files.NavigatorOps.rename(path, new_name) do
      {:ok, {_old_path, new_path}} ->
        Quillex.RadixCache.ViewStore.show_status(
          "Renamed to #{Path.basename(new_path)}",
          :info
        )

      {:error, reason} ->
        Quillex.RadixCache.ViewStore.show_status(
          "Rename failed: #{format_nav_error(reason)}",
          :error
        )
    end

    {:noreply, scene}
  end

  def handle_event({:sidebar, :delete_requested, []}, _from, scene), do: {:noreply, scene}

  def handle_event({:sidebar, :delete_requested, paths}, _from, scene) do
    state = scene.assigns.state
    count = length(paths)

    graph =
      scene.assigns.graph
      |> ScenicWidgets.ConfirmDialog.add_to_graph(
        %{
          frame: state.frame,
          theme: dialog_theme(state),
          title: "Delete #{count} #{entry_word(count)}?",
          message: "This permanently deletes #{delete_targets(paths)}.",
          buttons: [{:discard, "Delete"}, {:cancel, "Cancel"}],
          default: :cancel
        },
        id: :nav_delete_prompt
      )

    new_state = %{state | pending_nav_delete: paths, show_nav_delete_prompt: true}

    new_scene =
      scene
      |> assign(state: new_state, graph: graph)
      |> push_graph(graph)

    # The editor hears every click (it requests :cursor_button globally), so
    # it must be told the prompt is on top, or clicking a button also places
    # the caret under it. Closing goes through grant_keyboard(:buffer), which
    # lifts the gate again.
    blur_editors(new_scene)
    gate_editors(new_scene, true)
    new_scene = clear_hover_under_modal(new_scene)
    {:noreply, new_scene}
  end

  def handle_event({:confirm_dialog_response, :save_settings_prompt, action}, _from, scene) do
    state = scene.assigns.state
    graph = Scenic.Graph.delete(scene.assigns.graph, :save_settings_prompt)
    new_state = %{state | show_save_settings_prompt: false}

    # The config folder is outside the program: a write it refuses is a
    # message, as a refused buffer save is, not a crash (QA B-329).
    if action == :discard do
      settings =
        Map.merge(
          Quillex.RadixCache.ViewStore.get_state(),
          VcsStore.saved_settings(VcsStore.get_state())
        )

      case Quillex.SettingsFile.save(settings) do
        {:ok, path} ->
          Quillex.RadixCache.ViewStore.show_status(
            "Saved these settings as default (#{path})",
            :info
          )

        {:error, reason} ->
          Quillex.RadixCache.ViewStore.show_status(
            "Settings not saved: #{Quillex.Files.TextFile.describe_error(reason)}",
            :error
          )
      end
    end

    new_scene =
      scene
      |> assign(state: new_state, graph: graph)
      |> push_graph(graph)

    {:noreply, grant_keyboard(new_scene, :buffer)}
  end

  def handle_event({:confirm_dialog_response, :project_replace_prompt, action}, _from, scene) do
    state = scene.assigns.state
    graph = Scenic.Graph.delete(scene.assigns.graph, :project_replace_prompt)

    if action == :discard and is_binary(state.pending_project_replacement) do
      Quillex.RadixCache.ProjectSearchStore.replace_all(state.pending_project_replacement)
    end

    new_state = %{
      state
      | show_project_replace_prompt: false,
        pending_project_replacement: nil
    }

    new_scene =
      scene
      |> assign(state: new_state, graph: graph)
      |> push_graph(graph)
      |> grant_keyboard(:side_pane)

    # Handing the keyboard to the pane only blurs the editor: lift the gate,
    # or the next click in the document is dropped.
    gate_editors(new_scene, false)
    {:noreply, new_scene}
  end

  # --- About dialog ---
  # Any response (OK button, Enter, Escape) just dismisses.
  def handle_event({:popup_modal_response, :about_dialog, _action}, _from, scene) do
    state = scene.assigns.state
    graph = Scenic.Graph.delete(scene.assigns.graph, :about_dialog)

    new_scene =
      scene
      |> assign(state: %{state | show_about: false})
      |> assign(graph: graph)
      |> push_graph(graph)

    # The tree may have held the keyboard when Help was clicked (QA B-094).
    {:noreply, grant_keyboard(new_scene, help_dialog_return_owner(state))}
  end

  def handle_event({:popup_modal_response, :shortcuts_dialog, _action}, _from, scene) do
    state = scene.assigns.state
    graph = Scenic.Graph.delete(scene.assigns.graph, :shortcuts_dialog)

    new_scene =
      scene
      |> assign(state: %{state | show_shortcuts: false})
      |> assign(graph: graph)
      |> push_graph(graph)

    {:noreply, grant_keyboard(new_scene, help_dialog_return_owner(state))}
  end

  def handle_event({:confirm_dialog_response, :nav_delete_prompt, :discard}, _from, scene) do
    paths = scene.assigns.state.pending_nav_delete

    case Quillex.Files.NavigatorOps.delete(paths) do
      {:ok, deleted} ->
        Quillex.RadixCache.ViewStore.show_status(
          "Deleted #{length(deleted)} #{entry_word(length(deleted))}",
          :info
        )

      {:error, {:delete_failed, path, posix}} when is_atom(posix) ->
        Quillex.RadixCache.ViewStore.show_status(
          "Delete failed: could not delete #{delete_blocker_name(path, paths)}: " <>
            "#{:file.format_error(posix)}",
          :error
        )

      {:error, reason} ->
        Quillex.RadixCache.ViewStore.show_status(
          "Delete failed: #{format_nav_error(reason)}",
          :error
        )
    end

    {:noreply, hide_nav_delete_prompt(scene)}
  end

  def handle_event({:confirm_dialog_response, :nav_delete_prompt, :cancel}, _from, scene) do
    {:noreply, hide_nav_delete_prompt(scene)}
  end

  def handle_event({:confirm_dialog_response, :save_replace_prompt, :discard}, _from, scene) do
    path = scene.assigns.state.pending_save_replace
    scene = hide_save_replace_prompt(scene)
    gate_editors(scene, false)
    put_search_bar_overlay(scene, false)
    save_buffer_as(scene, path)
  end

  # Cancel (or Esc) goes back to the picker, in the same folder, with the
  # typed name kept, so the user can pick another.
  def handle_event({:confirm_dialog_response, :save_replace_prompt, :cancel}, _from, scene) do
    path = scene.assigns.state.pending_save_replace
    scene = hide_save_replace_prompt(scene)
    show_file_picker_save(scene, scene.assigns.state.save_as_buf, path)
  end

  def handle_event({:confirm_dialog_response, :quit_prompt, :discard}, _from, scene) do
    new_scene = hide_quit_prompt(scene)
    Quillex.Lifecycle.Coordinator.discard_and_quit()
    {:noreply, new_scene}
  end

  def handle_event({:confirm_dialog_response, :quit_prompt, :cancel}, _from, scene) do
    new_scene = hide_quit_prompt(scene)
    Quillex.Lifecycle.Coordinator.cancel()
    {:noreply, new_scene}
  end

  # --- Tab context menu batch close ---
  # The prompt asks about the head of the queue. Discard closes it and the
  # batch carries on; Save closes it once the write lands and carries on (an
  # untitled one goes through Save As first, and save_buffer_as/2 resumes the
  # batch); Cancel, or a save that fails, stops the batch with the rest open.
  # These clauses must sit above the generic {:confirm_dialog_response, _id, _}
  # handlers, which belong to the single-buffer unsaved prompt.
  def handle_event({:confirm_dialog_response, :tab_context_close_prompt, :discard}, _from, scene) do
    [target | rest] = scene.assigns.state.pending_tab_context_close
    close_tab_context_target(target)
    advance_tab_context_close(hide_tab_context_close_prompt(scene, rest))
  end

  def handle_event({:confirm_dialog_response, :tab_context_close_prompt, :save}, _from, scene) do
    [target | rest] = scene.assigns.state.pending_tab_context_close
    target = refresh_buf_ref(target)

    case Quillex.Buffer.save(target) do
      {:ok, _buf} ->
        saved(target)
        close_tab_context_target(target)
        advance_tab_context_close(hide_tab_context_close_prompt(scene, rest))

      {:error, :no_path} ->
        new_scene = hide_tab_context_close_prompt(scene, rest)
        Quillex.Buffer.BufferManager.activate_buffer(target)
        state = %{new_scene.assigns.state | close_after_save_as: target.uuid}
        show_file_picker_save(assign(new_scene, state: state), target)

      {:error, reason} ->
        new_scene = hide_tab_context_close_prompt(scene, [])
        show_status(new_scene, save_failed(reason), :error)
    end
  end

  def handle_event({:confirm_dialog_response, :tab_context_close_prompt, :cancel}, _from, scene) do
    {:noreply, hide_tab_context_close_prompt(scene, [])}
  end

  # Save writes the buffer being closed (a tab's × leaves it inactive, so it
  # is not necessarily active_buf) and closes it only once the write landed.
  # An untitled buffer is activated and handed to the Save As picker instead,
  # and closes once that write lands (as Sublime does, Q-001); a cancelled
  # picker or a failed write leaves it open with its edits.
  def handle_event({:confirm_dialog_response, _id, :save}, _from, scene) do
    %Quillex.Buffer.Ref{} = buf_ref = scene.assigns.state.pending_close_buf_ref
    new_scene = hide_unsaved_prompt(scene)

    case Quillex.Buffer.save(buf_ref) do
      {:ok, _buf} ->
        saved(buf_ref)
        handle_cast({:action, {:close_buffer, buf_ref}}, new_scene)

      {:error, :no_path} ->
        Quillex.Buffer.BufferManager.activate_buffer(buf_ref)
        state = %{new_scene.assigns.state | close_after_save_as: buf_ref.uuid}
        show_file_picker_save(assign(new_scene, state: state), buf_ref)

      {:error, reason} ->
        show_status(new_scene, save_failed(reason), :error)
    end
  end

  def handle_event({:confirm_dialog_response, _id, :discard}, _from, scene) do
    buf_ref = scene.assigns.state.pending_close_buf_ref
    # Before the prompt hides: it would hand the keyboard to a dying picker.
    new_scene = scene |> close_save_as_for(buf_ref) |> hide_unsaved_prompt()
    handle_cast({:action, {:close_buffer, buf_ref}}, new_scene)
  end

  def handle_event({:confirm_dialog_response, _id, :cancel}, _from, scene) do
    new_scene = hide_unsaved_prompt(scene)
    {:noreply, new_scene}
  end

  # --- Overlay ownership of the pointer ---
  # An IconMenu dropdown renders above the buffer pane, but the pane also
  # receives those clicks (it requests :cursor_button non-positionally).
  # Telling it explicitly beats making it guess from geometry — the old
  # guess also swallowed legitimate clicks on short and blank lines.
  # Uses the cheap flag-only message: this fires on every menu open/close
  # (including hover-switching between menus), and a full re-render per
  # transition is slow enough on a large document to stall the pane.
  # IconMenu also reports the dropdown's bounds, but in ITS coordinate space;
  # the pane compares against its own. Until that conversion exists, send the
  # boolean — a rect in the wrong space matches nothing, and the menu clicks
  # it should suppress end up moving the document cursor.
  def handle_event({:dropdown_opened, _menu_id, bounds}, _from, scene) when is_map(bounds) do
    gate_editors(scene, dropdown_bounds_in_pane(scene.assigns.state, bounds))

    put_search_bar_overlay(scene, true)
    {:noreply, scene}
  end

  def handle_event({:dropdown_opened, _menu_id}, _from, scene) do
    gate_editors(scene, true)
    put_search_bar_overlay(scene, true)
    {:noreply, scene}
  end

  def handle_event({:dropdown_closed}, _from, scene) do
    # A menu item can open a modal before IconMenu reports that its dropdown
    # closed. In that ordering the modal, not the vanished menu, still owns all
    # pointer input. A menu item opens the find bar the same way, and a menu
    # dropped over an open bar took its rectangle: the bar's clicks go back to
    # the bar, or the first click on its Aa also clicked the document (QA B-360).
    state = scene.assigns.state
    gate_editors(scene, pane_overlay(state))
    put_search_bar_overlay(scene, state.show_file_picker)
    {:noreply, scene}
  end

  # Catch-all for unhandled events
  def handle_event(event, _from, scene) do
    Logger.debug("Unhandled event: #{inspect(event)}")
    {:noreply, scene}
  end

  # A confirm dialog is modal, but it takes the keyboard only once it has
  # started: a shortcut queued behind the Ctrl+W that raised it still arrives.
  # Ctrl+F drew the find bar over the Unsaved Changes prompt, holding the
  # keys, and Ctrl+Shift+F hid the prompt while it still waited for an answer
  # (QA B-323). Every overlay below opens only when no dialog is up.
  defguardp is_confirm_dialog_up(state)
            when state.show_unsaved_prompt or state.show_nav_delete_prompt or
                   state.show_save_replace_prompt or state.show_project_replace_prompt or
                   state.show_save_settings_prompt

  # ── Go to Line ────────────────────────────────────────────────────────────
  #
  # The prompt takes digits only, so RootScene collects them itself instead of
  # hosting an editable text field. It captures keyboard and pointer input
  # while open; the editor remains visually unchanged underneath it.

  defp show_goto_line(%{assigns: %{state: state}} = scene) when is_confirm_dialog_up(state),
    do: {:noreply, scene}

  defp show_goto_line(%{assigns: %{state: %{show_goto_line: true}}} = scene),
    do: {:noreply, scene}

  defp show_goto_line(%{assigns: %{state: %{compare: compare}}} = scene)
       when is_covering(compare),
       do: {:noreply, say_covered(scene)}

  defp show_goto_line(scene) do
    state = scene.assigns.state

    new_state = %{
      state
      | show_goto_line: true,
        prompt_close_lit?: false,
        goto_line_input: "",
        goto_line_caret: 0,
        goto_line_all_selected: false,
        keyboard_owner: :goto_line
    }

    # Capturing at RootScene does not revoke a child's non-positional input
    # request. The editor must be explicitly blurred and independently gated,
    # otherwise both RootScene and TextField consume every digit.
    blur_editors(scene)
    gate_editors(scene, true)
    scene = clear_hover_under_modal(scene)

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: goto_line_graph(scene.assigns.graph, new_state))
      |> then(&(&1 |> push_graph(&1.assigns.graph)))

    :ok = capture_input(new_scene, [:key, :codepoint, :cursor_button])
    # Redraws the box's line count when the document changes under it.
    Scenic.PubSub.subscribe(Quillex.RadixCache.PaneStore.source())
    {:noreply, new_scene}
  end

  defp goto_line_graph(graph, state) do
    typed = state.goto_line_input
    total = length(active_buffer_lines(state))
    {x, y, width, height} = goto_line_bounds(state)
    palette = Quillex.GUI.Palette.get(state.theme)
    {visible, before} = field_window(typed, state.goto_line_caret, width - 46)
    field_text = if typed == "", do: "Line number", else: visible

    graph
    |> Scenic.Graph.delete(:goto_line_prompt)
    |> Scenic.Primitives.group(
      fn g ->
        g
        |> Scenic.Primitives.rrect({width, height, 5},
          fill: palette.pane_bg,
          stroke: {1, palette.pane_border}
        )
        |> Scenic.Primitives.text("Go to Line",
          translate: {14, 24},
          fill: palette.pane_fg,
          font_size: 15
        )
        |> goto_line_button(
          :goto_line_close,
          "×",
          {width - 34, 8},
          {24, 24},
          palette,
          close_style(state)
        )
        |> Scenic.Primitives.text("Choose a line from 1 to #{total}",
          translate: {14, 43},
          fill: palette.pane_dim,
          font_size: 11
        )
        |> Scenic.Primitives.rrect({width - 28, 30, 3},
          translate: {14, 51},
          fill: palette.field_bg,
          stroke: {1, palette.field_border}
        )
        |> field_selection(state.goto_line_all_selected, visible, {23, 72}, palette)
        |> Scenic.Primitives.text(field_text,
          translate: {23, 72},
          fill: if(typed == "", do: palette.pane_dim, else: palette.pane_fg),
          font_size: 14
        )
        |> field_caret(
          :goto_line_caret,
          state.goto_line_all_selected,
          visible,
          before,
          {23, 72},
          palette
        )
        |> goto_line_button(:goto_line_first, "First", {14, 89}, {70, 28}, palette)
        |> goto_line_button(:goto_line_last, "End of file", {92, 89}, {100, 28}, palette)
        |> goto_line_button(:goto_line_go, "Go", {width - 72, 89}, {58, 28}, palette, :primary)
      end,
      id: :goto_line_prompt,
      translate: {x, y}
    )
  end

  # The band behind a query Ctrl+A selected in Go to Line or the file finder
  # (QA B-334): as wide as the drawn text (14 px Roboto), in the editor's
  # selection colour.
  defp field_selection(graph, false = _all_selected, _typed, _baseline, _palette), do: graph
  defp field_selection(graph, true, "", _baseline, _palette), do: graph

  defp field_selection(graph, true, typed, {x, y}, palette) do
    {:ok, {Scenic.Assets.Static.Font, metrics}} = Scenic.Assets.Static.meta(:roboto)
    width = FontMetrics.width(typed, 14, metrics)

    Scenic.Primitives.rect(graph, {width + 4, 20},
      translate: {x - 2, y - 15},
      fill: palette.selection
    )
  end

  # The part of a query its field shows (between the field's 9 px insets):
  # the END, as a text field scrolled to its caret shows it, since a long
  # paste drawn whole ran past the popup over the editor (QA B-335); with the
  # caret left of that, the START, so Home then a letter shows the letter;
  # with the caret in neither, half a field each side of it (QA B-348).
  # Returns the drawn text and how many of its graphemes come before the caret.
  defp field_window(typed, caret, max_width) do
    graphemes = String.graphemes(typed)
    tail = graphemes |> Enum.reverse() |> fit_graphemes(max_width) |> Enum.reverse()
    start = length(graphemes) - length(tail)
    head = fit_graphemes(graphemes, max_width)

    cond do
      caret >= start ->
        {Enum.join(tail), caret - start}

      caret <= length(head) ->
        {Enum.join(head), caret}

      true ->
        {before, rest} = Enum.split(graphemes, caret)
        left = before |> Enum.reverse() |> fit_graphemes(max_width / 2) |> Enum.reverse()
        right = fit_graphemes(rest, max_width - grapheme_width(left))
        {Enum.join(left ++ right), length(left)}
    end
  end

  defp grapheme_width(graphemes) do
    {:ok, {Scenic.Assets.Static.Font, metrics}} = Scenic.Assets.Static.meta(:roboto)
    graphemes |> Enum.map(&FontMetrics.width(&1, 14, metrics)) |> Enum.sum()
  end

  # The leading graphemes that fit max_width at 14 px Roboto, in order.
  defp fit_graphemes(graphemes, max_width) do
    {:ok, {Scenic.Assets.Static.Font, metrics}} = Scenic.Assets.Static.meta(:roboto)

    graphemes
    |> Enum.reduce_while({[], 0}, fn grapheme, {kept, used} ->
      used = used + FontMetrics.width(grapheme, 14, metrics)
      if used > max_width, do: {:halt, {kept, used}}, else: {:cont, {[grapheme | kept], used}}
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  # The caret: a thin bar before the grapheme typing goes in front of. None
  # while Ctrl+A's band says the next key replaces the lot (QA B-334).
  defp field_caret(graph, _id, true = _all_selected, _visible, _before, _baseline, _palette),
    do: graph

  defp field_caret(graph, id, false, visible, before, {x, y}, palette) do
    {:ok, {Scenic.Assets.Static.Font, metrics}} = Scenic.Assets.Static.meta(:roboto)
    prefix = visible |> String.graphemes() |> Enum.take(before) |> Enum.join()

    Scenic.Primitives.rect(graph, {1.5, 18},
      id: id,
      translate: {x + FontMetrics.width(prefix, 14, metrics), y - 14},
      fill: palette.pane_fg
    )
  end

  # A leave can arrive after the prompt was shut.
  defp light_close(scene, lit?) do
    state = %{scene.assigns.state | prompt_close_lit?: lit?}

    graph =
      cond do
        state.show_goto_line -> goto_line_graph(scene.assigns.graph, state)
        state.show_file_finder -> file_finder_graph(scene.assigns.graph, state)
        true -> scene.assigns.graph
      end

    scene |> assign(state: state, graph: graph) |> push_graph(graph)
  end

  defp close_style(%{prompt_close_lit?: lit?}), do: if(lit?, do: :primary, else: :normal)

  defp goto_line_button(graph, id, label, {x, y}, {w, h}, palette, style \\ :normal) do
    fill = if style == :primary, do: palette.accent, else: palette.pane_hover_bg
    text = if style == :primary, do: palette.accent_fg, else: palette.pane_fg

    graph
    |> Scenic.Primitives.rrect({w, h, 3},
      id: id,
      translate: {x, y},
      fill: fill,
      stroke: {1, palette.pane_border},
      input: [:cursor_button, :cursor_enter]
    )
    |> Scenic.Primitives.text(label,
      translate: {x + w / 2, y + h - 8},
      text_align: :center,
      fill: text,
      font_size: 12
    )
  end

  defp goto_line_bounds(state) do
    width = min(430, max(340, state.frame.size.width * 0.42))
    {(state.frame.size.width - width) / 2, @top_bar_height + 10, width, 128}
  end

  defp goto_line_hit(state, {px, py}) do
    {x, y, width, height} = goto_line_bounds(state)

    cond do
      px < x or px > x + width or py < y or py > y + height -> :outside
      inside_rect?({px, py}, {x + width - 34, y + 8, 24, 24}) -> :close
      inside_rect?({px, py}, {x + 14, y + 89, 70, 28}) -> :first
      inside_rect?({px, py}, {x + 92, y + 89, 100, 28}) -> :last
      inside_rect?({px, py}, {x + width - 72, y + 89, 58, 28}) -> :go
      true -> nil
    end
  end

  defp inside_rect?({px, py}, {x, y, w, h}),
    do: px >= x and px <= x + w and py >= y and py <= y + h

  defp hide_goto_line(scene) do
    :ok = release_input(scene, [:key, :codepoint, :cursor_button])
    :ok = Scenic.PubSub.unsubscribe(Quillex.RadixCache.PaneStore.source())

    state = %{
      scene.assigns.state
      | show_goto_line: false,
        goto_line_input: "",
        goto_line_caret: 0,
        goto_line_all_selected: false,
        keyboard_owner: :buffer
    }

    graph = Scenic.Graph.delete(scene.assigns.graph, :goto_line_prompt)

    new_scene = scene |> assign(state: state) |> assign(graph: graph) |> push_graph(graph)

    # The tree or the find bar may have held the keyboard before the popup;
    # refocusing only the document left both owning it (QA B-092).
    grant_keyboard(new_scene, :buffer)
  end

  defp active_buffer_lines(%{active_buf: nil}), do: []

  defp active_buffer_lines(%{active_buf: buf_ref}) do
    case Quillex.Buffer.fetch(buf_ref) do
      {:ok, %{lines: lines}} -> lines
      _ -> []
    end
  end

  defp update_goto_line(scene, {typed, caret}) do
    new_state = %{
      scene.assigns.state
      | goto_line_input: typed,
        goto_line_caret: caret,
        goto_line_all_selected: false
    }

    graph = goto_line_graph(scene.assigns.graph, new_state)
    scene |> assign(state: new_state) |> assign(graph: graph) |> push_graph(graph)
  end

  # Number-row and keypad digits both, since a line number is exactly what a
  # numeric keypad is for.
  defp goto_line_digit(key) do
    case Atom.to_string(key) do
      "key_" <> <<d>> when d in ?0..?9 -> <<d>>
      "key_kp" <> <<d>> when d in ?0..?9 -> <<d>>
      _ -> nil
    end
  end

  defp commit_goto_line(scene) do
    state = scene.assigns.state
    lines = active_buffer_lines(state)
    scene = hide_goto_line(scene)

    case Integer.parse(state.goto_line_input) do
      {n, ""} when n >= 1 and lines != [] ->
        # Clamp rather than refuse. 999999 is what people type when they mean
        # "the end", and an editor that answers that with an error is being
        # pedantic at the user's expense.
        line = min(n, length(lines))
        Scenic.Scene.put_child(scene, :buffer_pane, {:action, {:set_cursor, {line, 1}}})
        Quillex.RadixCache.ViewStore.show_status("Line #{line}", :info)
        {:noreply, scene}

      _ ->
        {:noreply, scene}
    end
  end

  defp jump_to_line(scene, line) when line >= 1 do
    scene = hide_goto_line(scene)
    Scenic.Scene.put_child(scene, :buffer_pane, {:action, {:set_cursor, {line, 1}}})
    Quillex.RadixCache.ViewStore.show_status("Line #{line}", :info)
    {:noreply, scene}
  end

  defp jump_to_line(scene, _line), do: {:noreply, hide_goto_line(scene)}

  # ── Search Filename ───────────────────────────────────────────────────────
  #
  # A quick-open: type part of a file's name, get the matching files, Enter
  # opens the first (or the arrow-selected) one into the preview slot — the
  # same slot a project search result opens into. The popup follows the Go to
  # Line contract exactly: scene-owned, keyboard captured while open, the
  # editor blurred and gated underneath it.
  #
  # The project tree is listed ONCE, when the popup opens — under the same
  # excludes and ignore files a project search honours — and every keystroke
  # filters that listing in memory. See Quillex.Search.Filename.

  defp show_file_finder(%{assigns: %{state: state}} = scene) when is_confirm_dialog_up(state),
    do: {:noreply, scene}

  defp show_file_finder(%{assigns: %{state: %{show_file_finder: true}}} = scene),
    do: {:noreply, scene}

  defp show_file_finder(scene) do
    state = scene.assigns.state
    root = state.file_nav_path || File.cwd!()

    # Take the keyboard BEFORE the walk: on a big project the listing takes
    # hundreds of ms, and keys typed after Ctrl+P went into the document
    # (QA B-171). Captured keys wait in this scene's mailbox for the finder.
    # Same as Go to Line: capturing at RootScene does not revoke the editor's
    # own input request, so it must be blurred and independently gated or
    # both processes consume every keystroke.
    blur_editors(scene)
    gate_editors(scene, true)
    scene = clear_hover_under_modal(scene)
    :ok = capture_input(scene, [:key, :codepoint, :cursor_button])

    index =
      root
      |> Quillex.Search.Filename.list_files(file_finder_opts(root))
      |> Quillex.Search.Filename.index(root)

    new_state = %{
      state
      | show_file_finder: true,
        prompt_close_lit?: false,
        file_finder_input: "",
        file_finder_caret: 0,
        file_finder_all_selected: false,
        file_finder_root: root,
        file_finder_index: index,
        file_finder_results: [],
        file_finder_selected: 0,
        keyboard_owner: :file_finder
    }

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: file_finder_graph(scene.assigns.graph, new_state))
      |> then(&(&1 |> push_graph(&1.assigns.graph)))

    {:noreply, new_scene}
  end

  # The popup lists what a project search would search: the same excludes
  # file and the same ignore files. There is no scope tree here — the popup
  # is a launcher, not an investigation.
  defp file_finder_opts(root) do
    ignore = Quillex.Search.IgnoreFile.rules(root)

    [
      exclude_globs: Quillex.Search.Excludes.patterns() ++ ignore.ignore,
      unignore_globs: ignore.unignore
    ]
  end

  defp hide_file_finder(scene) do
    :ok = release_input(scene, [:key, :codepoint, :cursor_button])

    state = %{
      scene.assigns.state
      | show_file_finder: false,
        file_finder_input: "",
        file_finder_caret: 0,
        file_finder_all_selected: false,
        file_finder_root: nil,
        file_finder_index: [],
        file_finder_results: [],
        file_finder_selected: 0,
        keyboard_owner: :buffer
    }

    graph = Scenic.Graph.delete(scene.assigns.graph, :file_finder_prompt)

    new_scene = scene |> assign(state: state) |> assign(graph: graph) |> push_graph(graph)

    # The tree or the find bar may have held the keyboard before the popup;
    # refocusing only the document left both owning it (QA B-092). Over an
    # open Save As the keyboard goes back to its name box (QA B-214).
    keyboard_after_prompt(new_scene)
  end

  defp update_file_finder(scene, {typed, caret}) do
    state = scene.assigns.state
    results = Quillex.Search.Filename.match(state.file_finder_index, typed)

    new_state = %{
      state
      | file_finder_input: typed,
        file_finder_caret: caret,
        file_finder_all_selected: false,
        file_finder_results: results,
        file_finder_selected: 0
    }

    graph = file_finder_graph(scene.assigns.graph, new_state)
    scene |> assign(state: new_state) |> assign(graph: graph) |> push_graph(graph)
  end

  # A caret move leaves the query, its results and the highlighted row alone.
  defp move_file_finder_caret(scene, caret) do
    new_state = %{
      scene.assigns.state
      | file_finder_caret: caret,
        file_finder_all_selected: false
    }

    graph = file_finder_graph(scene.assigns.graph, new_state)
    scene |> assign(state: new_state) |> assign(graph: graph) |> push_graph(graph)
  end

  defp move_file_finder_selection(scene, delta) do
    state = scene.assigns.state
    shown = min(length(state.file_finder_results), @file_finder_max_rows)

    if shown == 0 do
      scene
    else
      selected = state.file_finder_selected |> Kernel.+(delta) |> max(0) |> min(shown - 1)
      new_state = %{state | file_finder_selected: selected}
      graph = file_finder_graph(scene.assigns.graph, new_state)
      scene |> assign(state: new_state) |> assign(graph: graph) |> push_graph(graph)
    end
  end

  defp open_file_finder_result(scene, idx) do
    case Enum.at(scene.assigns.state.file_finder_results, idx) do
      # Enter with nothing matched: the popup stays, the query is still wrong.
      nil ->
        {:noreply, scene}

      %{path: path} ->
        scene = hide_file_finder(scene)
        open_file_finder_preview(scene, path)
    end
  end

  # The preview SLOT, without the search: open_preview_at/3 hands the opened
  # buffer the project search's query so a clicked result arrives marked —
  # but the popup's query was a FILE name, and the project query underneath
  # it may be empty, which is not a searchable thing. Same slot bookkeeping,
  # no search dispatch.
  defp open_file_finder_preview(scene, path) do
    old_state = scene.assigns.state

    case Quillex.API.FileAPI.open(path) do
      {:ok, %{buffer_ref: buf_ref}} ->
        {:noreply, assign(scene, state: take_preview_slot(old_state, buf_ref))}

      {:error, reason} ->
        Quillex.RadixCache.ViewStore.show_status(to_string(reason), :warning)
        {:noreply, scene}
    end
  end

  # Layout: title row, the query field, then the result rows. Everything the
  # hit-test needs to know is derived from the same numbers, in
  # file_finder_hit/2 below — keep them together.
  @file_finder_field_y 51
  @file_finder_rows_y 95
  @file_finder_row_h 24

  defp file_finder_graph(graph, state) do
    typed = state.file_finder_input
    results = state.file_finder_results
    shown = Enum.take(results, @file_finder_max_rows)
    {x, y, width, height} = file_finder_bounds(state)
    palette = Quillex.GUI.Palette.get(state.theme)
    {visible, before} = field_window(typed, state.file_finder_caret, width - 46)
    field_text = if typed == "", do: "File name", else: visible

    graph
    |> Scenic.Graph.delete(:file_finder_prompt)
    |> Scenic.Primitives.group(
      fn g ->
        g
        |> Scenic.Primitives.rrect({width, height, 5},
          fill: palette.pane_bg,
          stroke: {1, palette.pane_border}
        )
        |> Scenic.Primitives.text("Search files by name",
          translate: {14, 24},
          fill: palette.pane_fg,
          font_size: 15
        )
        |> goto_line_button(
          :file_finder_close,
          "×",
          {width - 34, 8},
          {24, 24},
          palette,
          close_style(state)
        )
        |> Scenic.Primitives.text(file_finder_summary(state),
          translate: {14, 43},
          fill: palette.pane_dim,
          font_size: 11
        )
        |> Scenic.Primitives.rrect({width - 28, 30, 3},
          translate: {14, @file_finder_field_y},
          fill: palette.field_bg,
          stroke: {1, palette.field_border}
        )
        |> field_selection(
          state.file_finder_all_selected,
          visible,
          {23, @file_finder_field_y + 21},
          palette
        )
        |> Scenic.Primitives.text(field_text,
          translate: {23, @file_finder_field_y + 21},
          fill: if(typed == "", do: palette.pane_dim, else: palette.pane_fg),
          font_size: 14
        )
        |> field_caret(
          :file_finder_caret,
          state.file_finder_all_selected,
          visible,
          before,
          {23, @file_finder_field_y + 21},
          palette
        )
        |> file_finder_rows(shown, state, width, palette)
      end,
      id: :file_finder_prompt,
      translate: {x, y}
    )
  end

  # Nothing matched, or nothing typed yet: the summary line above already says
  # which it is, so the row area stays empty and the popup keeps its smallest
  # size rather than saying the same thing twice.
  defp file_finder_rows(graph, [], _state, _width, _palette), do: graph

  defp file_finder_rows(graph, shown, state, width, palette) do
    shown
    |> Enum.with_index()
    |> Enum.reduce(graph, fn {row, i}, g ->
      row_y = @file_finder_rows_y + i * @file_finder_row_h
      selected? = i == state.file_finder_selected

      # Every row gets its rect, not just the selected one: unselected it is
      # the pane's own colour and so invisible, and it is what gives the row a
      # findable, clickable box — for a person's mouse and for a spex alike.
      g
      |> Scenic.Primitives.rrect({width - 28, @file_finder_row_h, 3},
        id: :"file_finder_row_#{i}",
        translate: {14, row_y},
        fill: if(selected?, do: palette.pane_hover_bg, else: palette.pane_bg)
      )
      |> Scenic.Primitives.text(file_finder_row_label(row.label),
        translate: {23, row_y + 16},
        fill: if(selected?, do: palette.pane_fg, else: palette.pane_dim),
        font_size: 12
      )
    end)
  end

  defp file_finder_summary(%{file_finder_input: "", file_finder_index: index}),
    do: "Type to search #{length(index)} files under this project"

  defp file_finder_summary(%{file_finder_results: results}) do
    total = length(results)
    shown = min(total, @file_finder_max_rows)

    case total do
      # The draft said "Enter opens the first match" here, which is exactly
      # what it does not do when nothing matched.
      0 -> "No files match"
      ^shown -> "#{total} matching #{if total == 1, do: "file", else: "files"}"
      _ -> "First #{shown} of #{total} matching files"
    end
  end

  # A path longer than the row keeps its TAIL: the basename is the part the
  # person typed, so it is the part that must stay readable. A newline or tab
  # in a name is drawn as its picture, on one line (QA B-338).
  defp file_finder_row_label(label) do
    label = ScenicWidgets.DisplayText.visible(label)
    max_chars = 68

    if String.length(label) <= max_chars,
      do: label,
      else: "…" <> String.slice(label, -(max_chars - 1), max_chars - 1)
  end

  defp file_finder_bounds(state) do
    rows = min(length(state.file_finder_results), @file_finder_max_rows)
    width = min(560, max(400, state.frame.size.width * 0.5))
    height = @file_finder_rows_y + rows * @file_finder_row_h + if(rows > 0, do: 8, else: 0)
    {(state.frame.size.width - width) / 2, @top_bar_height + 10, width, height}
  end

  defp file_finder_hit(state, {px, py}) do
    {x, y, width, height} = file_finder_bounds(state)
    shown = min(length(state.file_finder_results), @file_finder_max_rows)

    row =
      Enum.find(0..(shown - 1)//1, fn i ->
        inside_rect?(
          {px, py},
          {x + 14, y + @file_finder_rows_y + i * @file_finder_row_h, width - 28,
           @file_finder_row_h}
        )
      end)

    cond do
      px < x or px > x + width or py < y or py > y + height -> :outside
      inside_rect?({px, py}, {x + width - 34, y + 8, 24, 24}) -> :close
      row != nil -> {:result, row}
      true -> nil
    end
  end

  # ── Tab context menu (right-click on a tab) ───────────────────────────────
  #
  # The popup itself is scene-owned primitives, exactly like the Go-to-Line
  # prompt: RootScene draws it, hit-tests clicks against its known geometry,
  # and tears it down on Escape / outside click / a chosen action.

  defp maybe_open_tab_context_menu(scene, point) do
    case tab_bar_hit(scene, point) do
      {:tab, tab_uuid} -> open_tab_context_menu(scene, tab_uuid, point)
      :none -> {:noreply, scene}
    end
  end

  # Which tab sits under the pointer? The TabBar's own state is the single
  # authority on tab geometry (dynamic per-tab widths, scroll offset), so ask
  # it rather than duplicating the strip layout here — duplication would
  # drift the moment the theme, zoom or scroll position changes. Reading a
  # child's state via :sys.get_state has precedent in the renderizer
  # (preserved_icon_menu_state/1); the empty-child case covers startup and
  # recreation churn, when there is simply no strip to right-click.
  defp tab_bar_hit(scene, {x, y}) do
    case Scenic.Scene.child(scene, :tab_bar) do
      {:ok, [pid | _]} when is_pid(pid) ->
        tab_state = :sys.get_state(pid).assigns.state
        {bar_x, bar_y} = tab_state.frame.pin.point
        local = {x - bar_x, y - bar_y}

        if ScenicWidgets.TabBar.State.point_inside?(tab_state, local) do
          case ScenicWidgets.TabBar.State.hit_test(tab_state, local) do
            # Right-clicking a tab's close button still targets that tab.
            {:close, tab_uuid} -> {:tab, tab_uuid}
            {:tab, tab_uuid} -> {:tab, tab_uuid}
            :none -> :none
          end
        else
          :none
        end

      _ ->
        :none
    end
  end

  defp open_tab_context_menu(scene, tab_uuid, {x, y}) do
    state = scene.assigns.state
    {w, h} = tab_context_menu_size()

    pos = {
      min(x, state.frame.size.width - w - 4),
      min(y, state.frame.size.height - h - 4)
    }

    new_state = %{state | tab_context_menu: %{uuid: tab_uuid, pos: pos}}
    graph = tab_context_menu_graph(scene.assigns.graph, new_state)

    # Same choreography as Go to Line: blur + gate the editor so the click
    # that dismisses the menu cannot also land in the document, and capture
    # pointer AND keyboard so both reach this scene from anywhere.
    # (Requested :cursor_button is dropped for the root scene, whose
    # transform the ViewPort cannot resolve, but CAPTURED delivery works,
    # which is also what the Go-to-Line prompt relies on.)
    #
    # Capturing :key/:codepoint is what makes "the menu owns the keyboard"
    # actually true. Blur alone is not enough: the buffer pane is recreated
    # from state.keyboard_owner on a geometry change, and a status message
    # arriving under an open menu is exactly such a change — the incoming
    # TextField would come up focused and eat the next keystroke. A capture
    # is not re-derived from state, so it survives that.
    blur_editors(scene)
    gate_editors(scene, true)

    new_scene = scene |> assign(state: new_state, graph: graph) |> push_graph(graph)
    :ok = capture_input(new_scene, [:key, :codepoint, :cursor_button])
    {:noreply, new_scene}
  end

  defp hide_tab_context_menu(scene) do
    :ok = release_input(scene, [:key, :codepoint, :cursor_button])
    new_state = %{scene.assigns.state | tab_context_menu: nil}
    graph = Scenic.Graph.delete(scene.assigns.graph, :tab_context_menu)
    new_scene = scene |> assign(state: new_state, graph: graph) |> push_graph(graph)
    gate_editors(new_scene, false)
    grant_keyboard(new_scene, new_state.keyboard_owner)
  end

  # A menu whose tab closed after it opened (its right-click reached the scene
  # before the close did) goes with the tab: its rows would act for a tab that
  # is not there (QA B-319).
  defp close_orphaned_tab_menu(%{assigns: %{state: %{tab_context_menu: %{uuid: uuid}}}} = scene) do
    if tab_open?(scene.assigns.state, uuid), do: scene, else: hide_tab_context_menu(scene)
  end

  defp close_orphaned_tab_menu(scene), do: scene

  defp tab_open?(state, uuid), do: Enum.any?(state.buffers, &(&1.uuid == uuid))

  @doc false
  # The popup's outer size. Public so a unit test can hit-test against the
  # same numbers the renderer draws with, rather than re-stating them.
  def tab_context_menu_size do
    {@tab_ctx_menu_width, length(@tab_ctx_items) * @tab_ctx_row_height + 2 * @tab_ctx_pad}
  end

  defp tab_context_menu_graph(graph, state) do
    %{uuid: uuid, pos: {x, y}} = state.tab_context_menu
    palette = Quillex.GUI.Palette.get(state.theme)
    {w, h} = tab_context_menu_size()

    graph
    |> Scenic.Graph.delete(:tab_context_menu)
    |> Scenic.Primitives.group(
      fn g ->
        g =
          Scenic.Primitives.rrect(g, {w, h, 4},
            fill: palette.pane_bg,
            stroke: {1, palette.pane_border}
          )

        @tab_ctx_items
        |> Enum.with_index()
        |> Enum.reduce(g, fn {{action, label}, i}, g ->
          enabled? = tab_context_targets(state.buffers, uuid, action) != []
          row_y = @tab_ctx_pad + i * @tab_ctx_row_height

          Scenic.Primitives.text(g, label,
            id: {:tab_ctx_item, action},
            translate: {14, row_y + 19},
            fill: if(enabled?, do: palette.pane_fg, else: palette.pane_dim),
            font_size: 13
          )
        end)
      end,
      id: :tab_context_menu,
      translate: {x, y}
    )
  end

  @doc false
  # Which row (if any) a click landed on: an item atom, nil for the padding
  # strips, :outside for a click that dismisses the menu. Pure — it reads only
  # state.tab_context_menu.pos — so it is public for unit tests, the same way
  # decide_close/2 is.
  def tab_context_menu_hit(state, {px, py}) do
    %{pos: {x, y}} = state.tab_context_menu
    {w, h} = tab_context_menu_size()

    cond do
      px < x or px > x + w or py < y or py > y + h ->
        :outside

      py < y + @tab_ctx_pad or py >= y + h - @tab_ctx_pad ->
        nil

      true ->
        idx = trunc((py - y - @tab_ctx_pad) / @tab_ctx_row_height)
        {action, _label} = Enum.at(@tab_ctx_items, idx)
        action
    end
  end

  # Run a bulk-close action chosen from the tab context menu. The batch walks
  # its targets in tab order and asks about each unsaved one in turn, as
  # Sublime does (Q-001): a clean target closes at once; one that is dirty —
  # or whose file was deleted on disk while the buffer stayed clean, leaving
  # the buffer the only remaining copy — gets the single-file question first.
  # Cancel stops the batch there: what already closed stays closed, and the
  # rest stay open.
  defp run_tab_context_action(scene, action) do
    %{uuid: clicked_uuid} = scene.assigns.state.tab_context_menu
    scene = hide_tab_context_menu(scene)
    state = scene.assigns.state
    targets = tab_context_targets(state.buffers, clicked_uuid, action)
    advance_tab_context_close(assign(scene, state: %{state | pending_tab_context_close: targets}))
  end

  # Work through the queued batch until it is empty or a target needs an
  # answer. Each target is fresh-read as it comes up: the authoritative
  # dirty?/external_change flags live in its Buffer.Process (see
  # try_close_buffer/2), and an earlier answer may have changed them.
  defp advance_tab_context_close(scene) do
    case scene.assigns.state.pending_tab_context_close do
      [] ->
        {:noreply, scene}

      [target | rest] ->
        target = refresh_buf_ref(target)

        if Quillex.Buffer.unsaved?(target) do
          show_tab_context_close_prompt(scene, target)
        else
          close_tab_context_target(target)
          advance_tab_context_close(set_tab_context_queue(scene, rest))
        end
    end
  end

  defp set_tab_context_queue(scene, queue),
    do: assign(scene, state: %{scene.assigns.state | pending_tab_context_close: queue})

  # Close one target of a batch. Closing the last open buffer ("Close All
  # Tabs" reaching its final tab) opens a fresh empty buffer FIRST:
  # BufferManager refuses to close the last buffer (the editor always shows
  # one), so "close all" means "give me a clean slate", not "silently leave
  # one behind". The live list, not the scene's copy: the batch's earlier
  # closes have not reached scene state yet.
  defp close_tab_context_target(target) do
    if tab_context_needs_fresh_buffer?(Quillex.Buffer.list(), [target]) do
      {:ok, _fresh} = Quillex.Buffer.new(%{name: @clean_slate_name})
    end

    # Same call as the single-buffer close path (handle_cast {:close_buffer,…}):
    # BufferManager owns the "which buffer is active now" decision, and
    # declining a close is its business, not a reason to take the GUI down.
    Quillex.Buffer.BufferManager.close_buffer(target)
    :ok
  end

  # The batch's question about one target: the single-file prompt's wording
  # and buttons, under its own id so the answer resumes the batch. Cancel is
  # the default, Q-002's safe default for a batch prompt (Q-035 asks whether
  # it should be Save, as for one file). The same "Unsaved Changes" title,
  # which existing spex cleanup helpers key on. Reuses the show_unsaved_prompt
  # flag so the overlay gating on shortcuts and focus routing applies
  # unchanged.
  defp show_tab_context_close_prompt(scene, target) do
    new_state = %{scene.assigns.state | show_unsaved_prompt: true}

    graph =
      scene.assigns.graph
      |> ScenicWidgets.ConfirmDialog.add_to_graph(
        %{
          frame: new_state.frame,
          theme: dialog_theme(new_state),
          title: "Unsaved Changes",
          message: unsaved_prompt_message(target, target.name || "untitled"),
          buttons: [{:save, "Save"}, {:discard, "Discard"}, {:cancel, "Cancel"}],
          default: :cancel
        },
        id: :tab_context_close_prompt
      )

    new_scene = scene |> assign(state: new_state, graph: graph) |> push_graph(graph)
    blur_editors(new_scene)
    # A button click must not also land in the document under it (QA B-097).
    gate_editors(new_scene, true)
    new_scene = clear_hover_under_modal(new_scene)
    {:noreply, new_scene}
  end

  # Takes the prompt down and leaves the queue as the caller says: the rest of
  # the batch to carry on with, or [] to stop it.
  defp hide_tab_context_close_prompt(scene, queue) do
    state = %{scene.assigns.state | show_unsaved_prompt: false, pending_tab_context_close: queue}
    graph = Scenic.Graph.delete(scene.assigns.graph, :tab_context_close_prompt)
    new_scene = scene |> assign(state: state) |> assign(graph: graph) |> push_graph(graph)
    grant_keyboard(new_scene, :buffer)
  end

  @doc false
  # Pure selection logic for the tab context menu: which buffers each action
  # closes, given the tab order and the tab that was right-clicked. Public so
  # unit tests can pin it directly (same pattern as decide_close/2). The
  # clicked tab must be present for :close_right — the menu can only have
  # been opened from a live tab.
  def tab_context_targets(buffers, clicked_uuid, :close_others),
    do: Enum.reject(buffers, &(&1.uuid == clicked_uuid))

  def tab_context_targets(buffers, clicked_uuid, :close_right) do
    idx = Enum.find_index(buffers, &(&1.uuid == clicked_uuid))
    Enum.drop(buffers, idx + 1)
  end

  def tab_context_targets(buffers, _clicked_uuid, :close_all), do: buffers

  @doc false
  # Does this batch empty the editor? BufferManager declines to close the last
  # buffer — the editor always shows one — so a batch that takes every tab has
  # to be handed a fresh one first, or "Close All Tabs" quietly leaves the last
  # tab sitting there. Public so unit tests can pin it directly.
  def tab_context_needs_fresh_buffer?(buffers, targets),
    do: length(targets) == length(buffers)

  @doc false
  # Which of the targets need confirming before they are thrown away. This is
  # deliberately the SAME test decide_close/2 applies to a single close —
  # Quillex.Buffer.unsaved?/1: dirty, or its file deleted on disk — so a bulk
  # close and a Ctrl+W never disagree about what counts as unsaved.
  # Public so unit tests can pin it directly.
  def tab_context_unsaved(targets),
    do: Enum.filter(targets, &Quillex.Buffer.unsaved?/1)

  defp dialog_theme(state) do
    state.theme
    |> Quillex.GUI.Palette.get()
    |> Quillex.GUI.Palette.dialog_theme()
  end

  # A folder the user may not read (mode 000) is drawn with no children, just
  # like an empty one: opening it says why, as a click on a FIFO does (QA B-233).
  defp explain_unreadable_folder(path) do
    case File.ls(path) do
      {:ok, _entries} ->
        :ok

      {:error, reason} ->
        Quillex.RadixCache.ViewStore.show_status(
          "Cannot open #{Path.basename(path)}: #{Quillex.Files.TextFile.describe_error(reason)}",
          :error
        )
    end
  end

  defp cannot_open_from_nav(path) do
    why =
      case {File.lstat(path), File.stat(path)} do
        {{:ok, %File.Stat{type: :symlink}}, {:error, :enoent}} ->
          "the file it links to does not exist"

        {{:ok, %File.Stat{type: :symlink}}, {:error, :eloop}} ->
          "its links go round in a loop"

        {_lstat, {:ok, _stat}} ->
          "not a regular file"

        {_lstat, {:error, reason}} ->
          List.to_string(:file.format_error(reason))
      end

    "Cannot open #{Path.basename(path)}: #{why}"
  end

  # ===========================================================================
  # Unsaved-changes dialog responses
  # ===========================================================================
  #
  # The ConfirmDialog component sends {:confirm_dialog_response, id, action}
  # to its parent (this scene) when the user clicks a button or presses a
  # keyboard shortcut (s = save, d = discard, Escape = cancel).
  #
  # :save   — write the buffer to disk, then close it.
  #           NOTE: for buffers that have no filepath yet (new, unsaved files),
  #           do_save/1 will open the file-picker in save mode. In that case the
  #           close is deferred — the user must close again after choosing a path.
  #           This is a known v1 limitation; a seamless "save-then-close" for new
  #           files requires chained state machines and is left for a later cycle.
  # :discard — close without saving (changes are lost).
  # :cancel  — leave the buffer open with its unsaved changes intact.

  # --- Project Replace All ---
  defp show_project_replace_dialog(scene, replacement) do
    state = scene.assigns.state
    search = state.project_search || %{}
    skipped = Map.get(search, :dismissed, MapSet.new())

    eligible =
      search
      |> Map.get(:files, [])
      |> Enum.map(fn {path, matches} ->
        {path,
         Enum.reject(matches, fn match ->
           MapSet.member?(skipped, {match.path, match.line, match.col})
         end)}
      end)
      |> Enum.reject(fn {_path, matches} -> matches == [] end)

    match_count = Enum.sum(Enum.map(eligible, fn {_path, matches} -> length(matches) end))
    file_count = length(eligible)

    graph =
      scene.assigns.graph
      |> ScenicWidgets.ConfirmDialog.add_to_graph(
        %{
          frame: state.frame,
          theme: dialog_theme(state),
          title:
            "Replace #{match_count} #{project_plural(match_count, "occurrence")} across " <>
              "#{file_count} #{project_plural(file_count, "file")}?",
          message: project_replace_message(search.query, replacement),
          buttons: [{:discard, "Replace All"}, {:cancel, "Cancel"}],
          default: :cancel
        },
        id: :project_replace_prompt
      )

    new_state = %{
      state
      | show_project_replace_prompt: true,
        pending_project_replacement: replacement
    }

    new_scene =
      scene
      |> assign(state: new_state, graph: graph)
      |> push_graph(graph)

    blur_editors(new_scene)
    # The editor hears every click: gated, it ignores the one on the dialog.
    gate_editors(new_scene, true)
    Scenic.Scene.put_child(new_scene, :project_search_pane, :blur)
    new_scene = clear_hover_under_modal(new_scene)
    {:noreply, new_scene}
  end

  defp project_plural(1, word), do: word
  defp project_plural(_count, word), do: word <> "s"

  # Replace All writes files it cannot undo, so the prompt says what goes in.
  # An empty replacement deletes every match and must not read like any other
  # (QA B-270). The message wraps on spaces only: long values are cut.
  defp project_replace_message(query, "") do
    "Every match of #{prompt_quote(query)} is deleted: the replacement is empty. " <>
      "Skipped occurrences are left unchanged."
  end

  defp project_replace_message(query, replacement) do
    "#{prompt_quote(query)} becomes #{prompt_quote(replacement)}. " <>
      "Skipped occurrences are left unchanged."
  end

  defp prompt_quote(text) do
    if String.length(text) > 40,
      do: "\"" <> String.slice(text, 0, 39) <> "…\"",
      else: "\"" <> text <> "\""
  end

  # --- Save Settings as Default ---
  #
  # Every other editor writes your preferences back the moment you change one,
  # which is fine until you widen the tabs to read somebody else's file and
  # find the wide tabs waiting for you tomorrow. Here, changing a setting
  # changes this session; making it permanent is this, and it says so first.
  defp show_save_settings_dialog(scene) do
    state = scene.assigns.state

    graph =
      scene.assigns.graph
      |> ScenicWidgets.ConfirmDialog.add_to_graph(
        %{
          frame: state.frame,
          theme: dialog_theme(state),
          title: "Save these settings as the default?",
          message:
            "Every new session will start with the settings you have now — " <>
              "theme, tab width, text size, the View menu toggles.\n\n" <>
              "Written to #{Quillex.SettingsFile.path()}.\n\n" <>
              "Nothing is saved until you do this, so changing a setting only " <>
              "ever affects the session you are in.",
          buttons: [{:discard, "Save as Default"}, {:cancel, "Cancel"}],
          default: :cancel
        },
        id: :save_settings_prompt
      )

    new_state = %{state | show_save_settings_prompt: true}

    new_scene =
      scene
      |> assign(state: new_state, graph: graph)
      |> push_graph(graph)

    blur_editors(new_scene)
    new_scene = clear_hover_under_modal(new_scene)
    {:noreply, new_scene}
  end

  # A Help dialog leaves keyboard_owner alone, so it still says who was typing
  # when Help was clicked. The find bar gets the keyboard back (QA B-129); a
  # focused tree hands it to the document (QA B-094).
  defp help_dialog_return_owner(%{keyboard_owner: :search_bar, show_search_bar: true}),
    do: :search_bar

  defp help_dialog_return_owner(_state), do: :buffer

  # Which clicks the editor pane leaves alone once a menu or the project
  # pane's settings close: all of them under the file picker, the find bar's
  # while the bar holds the keyboard, none otherwise.
  defp pane_overlay(state) do
    cond do
      state.show_file_picker ->
        true

      state.keyboard_owner == :search_bar ->
        Quillex.RootScene.Renderizer.search_bar_overlay_rect(state)

      true ->
        false
    end
  end

  # The View menu drops down over the find bar: while it is open, a click on
  # one of its rows must not also reach the bar's fields (QA B-123).
  defp put_search_bar_overlay(scene, open?) do
    if scene.assigns.state.show_search_bar,
      do: Scenic.Scene.put_child(scene, :search_bar, {:set_overlay_open, open?})
  end

  # IconMenu reports dropdown bounds in its own local coordinate space, while
  # TextField receives pointer coordinates in the pane's local space. Preserve
  # the precise rectangle instead of reducing it to `true`: the latter makes
  # the first click outside a persistent toggle menu look like a menu click and
  # silently drops it.
  defp dropdown_bounds_in_pane(state, bounds) do
    {root_x, root_y} = state.frame.pin.point
    strip = Quillex.RootScene.Renderizer.icon_strip_width(state)
    icon_x = root_x + state.frame.size.width - strip
    pane_x = root_x + if(side_pane_open?(state), do: state.file_nav_width, else: 0)

    # Find/Replace floats over the pane and does not move it.
    pane_y = root_y + scaled(@top_bar_height, state)

    %{
      x: icon_x + bounds.x - pane_x,
      y: root_y + bounds.y - pane_y,
      width: bounds.width,
      height: bounds.height
    }
  end

  defp scaled(value, state), do: max(1, round(value * state.chrome_zoom / 100))

  # ===========================================================================
  # About dialog (Help → About)
  # ===========================================================================
  # The quote is the full text of the first commit in this repository
  # (2021-05-05) — the closest thing Quillex has to a design document.
  defp show_about_dialog(%{assigns: %{state: %{show_about: true}}} = scene) do
    {:noreply, scene}
  end

  defp show_about_dialog(scene) do
    state = scene.assigns.state
    vsn = Application.spec(:quillex, :vsn) |> to_string()

    graph =
      scene.assigns.graph
      |> ScenicWidgets.PopupModal.add_to_graph(
        %{
          frame: state.frame,
          title: "Quillex",
          body: [
            "v#{vsn} — a text editor written in Elixir, rendered by Scenic",
            "",
            "\"Simplicity is the highest goal, achievable when you have",
            "overcome all difficulties. After one has played a vast quantity",
            "of notes and more notes, it is simplicity that emerges as the",
            "crowning reward of art.\"",
            "— Frédéric Chopin (commit #1, 2021-05-05)",
            "",
            "github.com/JediLuke/quillex"
          ]
        },
        id: :about_dialog
      )

    new_scene =
      scene
      |> assign(state: %{state | show_about: true})
      |> assign(graph: graph)
      |> push_graph(graph)

    # Blur the editor so Enter/Escape talk to the modal, not the buffer.
    blur_editors(new_scene)
    new_scene = clear_hover_under_modal(new_scene)
    {:noreply, new_scene}
  end

  defp show_shortcuts_dialog(%{assigns: %{state: %{show_shortcuts: true}}} = scene),
    do: {:noreply, scene}

  defp show_shortcuts_dialog(scene) do
    state = scene.assigns.state

    graph =
      ScenicWidgets.PopupModal.add_to_graph(
        scene.assigns.graph,
        %{
          frame: state.frame,
          title: "Keyboard Shortcuts",
          body: Quillex.Commands.shortcut_lines(),
          # The reference lines up its two columns with padding, which only
          # lines up in a monospaced face.
          body_font: :ibm_plex_mono
        },
        id: :shortcuts_dialog
      )

    new_scene =
      scene
      |> assign(state: %{state | show_shortcuts: true})
      |> assign(graph: graph)
      |> push_graph(graph)

    blur_editors(new_scene)
    new_scene = clear_hover_under_modal(new_scene)
    {:noreply, new_scene}
  end

  # ===========================================================================
  # Private Helpers - Dirty State
  # ===========================================================================

  # Update the Ref dirty? flag in state when a buffer's dirty state changes.
  # This triggers tab bar re-render to show/hide the " *" indicator.
  defp maybe_update_dirty_state(scene, %Quillex.Buffer.Snapshot{ref: ref}),
    do: maybe_update_dirty_ref(scene, ref)

  defp maybe_update_dirty_state(scene, %Quillex.Structs.BufState{} = new_buf) do
    maybe_update_dirty_ref(scene, Quillex.Buffer.Ref.generate(new_buf))
  end

  defp maybe_update_dirty_ref(scene, %Quillex.Buffer.Ref{} = new_buf_ref) do
    state = scene.assigns.state

    # Find the matching Ref in the state's buffers list
    old_buf_ref = Enum.find(state.buffers, &(&1.uuid == new_buf_ref.uuid))

    if old_buf_ref && old_buf_ref.dirty? != new_buf_ref.dirty? do
      # Dirty state changed - update the Ref and re-render tab bar
      updated_buffers =
        Enum.map(state.buffers, fn b ->
          if b.uuid == new_buf_ref.uuid, do: new_buf_ref, else: b
        end)

      new_active =
        if state.active_buf && state.active_buf.uuid == new_buf_ref.uuid do
          new_buf_ref
        else
          state.active_buf
        end

      old_state = state
      new_state = %{state | buffers: updated_buffers, active_buf: new_active}

      new_graph =
        Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, new_state)

      scene
      |> assign(state: new_state)
      |> assign(graph: new_graph)
      |> push_graph(new_graph)
    else
      scene
    end
  end

  # ===========================================================================
  # Private Helpers - Status Notification
  # ===========================================================================

  # Display a transient notification message at the bottom of the viewport.
  # `severity` is :info | :warning | :error — controls background colour.
  # The message auto-clears after eight seconds via ViewStore's timer.
  #
  # Multiple rapid calls replace the previous message safely: each call stamps
  # the state with a fresh ref, and only the matching timer can clear it.
  # Stale timers (from earlier messages) see a different ref and are no-ops.
  # Status messages are ViewStore state: the store stamps, times out, and
  # clears them; the scene renders whatever the :radix_view snapshot carries.
  defp show_status(scene, message, severity) when is_binary(message) do
    Quillex.RadixCache.ViewStore.show_status(message, severity)
    {:noreply, scene}
  end

  # A status about one buffer's file ("deleted from disk"): a save of that
  # buffer makes it untrue, and `saved/1` takes it down (QA B-232).
  defp show_status(scene, message, severity, %{uuid: uuid}) when is_binary(message) do
    Quillex.RadixCache.ViewStore.show_status(message, severity, uuid)
    {:noreply, scene}
  end

  # The disk now holds this buffer's text: a status saying otherwise goes.
  defp saved(%{uuid: uuid}), do: Quillex.RadixCache.ViewStore.clear_status_about(uuid)

  # ===========================================================================
  # Private Helpers - Save
  # ===========================================================================

  defp do_save(scene) do
    case scene.assigns.state.active_buf do
      nil ->
        Logger.warning("No active buffer to save")
        {:noreply, scene}

      buf_ref ->
        case Quillex.Buffer.save(buf_ref) do
          {:ok, new_buf} ->
            saved(buf_ref)
            VcsStore.look_again()
            {:noreply, maybe_update_dirty_state(scene, new_buf)}

          {:error, :no_path} ->
            show_file_picker_save(scene)

          # Closed by a Ctrl+W whose :radix_buffers snapshot has not reached
          # this scene yet: nothing left to save (QA B-320, as B-317).
          {:error, :not_found} ->
            {:noreply, scene}

          {:error, reason} ->
            show_status(scene, save_failed(reason), :error)
        end
    end
  end

  # The document's words for it (Buffer.Process): "Paste failed: the
  # clipboard does not hold UTF-8 text".
  defp clipboard_failed(scene, operation, reason) do
    label = operation |> Atom.to_string() |> String.capitalize()
    Quillex.RadixCache.ViewStore.show_status("#{label} failed: #{reason}", :error)
    {:noreply, scene}
  end

  # A save error in a user's words, not an Erlang atom: "Save failed:
  # permission denied", not "Save failed: :eacces" (QA B-008).
  defp save_failed(:path_already_open), do: "Save failed: that file is open in another tab"

  defp save_failed(reason) when is_atom(reason) do
    case Quillex.Files.TextFile.describe_error(reason) do
      "unknown POSIX error" -> "Save failed: #{inspect(reason)}"
      words -> "Save failed: #{words}"
    end
  end

  defp save_failed(reason), do: "Save failed: #{inspect(reason)}"

  # ===========================================================================
  # Private Helpers - Editor Settings
  # ===========================================================================

  # Updates editor settings (word wrap, line numbers) and re-renders.
  # This syncs the TextField to the buffer first, then rebuilds with new settings.
  defp update_editor_settings(scene, new_state) do
    # Update the IconMenu checkmarks to reflect new state
    new_menus = Quillex.RootScene.Renderizer.build_menus(new_state)
    # put_child sends message to child but returns :ok, not scene
    Scenic.Scene.put_child(scene, :icon_menu, {:update_menus, new_menus})

    {:noreply, render_snapshot(scene, new_state)}
  end

  # ===========================================================================
  # Private Helpers - Find/Search
  # ===========================================================================

  # Shows the search bar and optionally pre-fills with word under cursor.
  # Options:
  # - replace_mode: true to show replace row (Ctrl+H)
  #
  # This is the BUFFER's find, and only that. The project pane is a separate
  # surface with its own fields (see open_project_search/2): two boxes, two
  # jobs, no interaction between them.
  # The overlay rectangle has to follow the bar's HEIGHT. It is what tells the
  # editor pane which clicks belong to the bar, and the bar grows a second row
  # when the replacement field appears — with a stale one-row rectangle, every
  # click on the replacement field looked to the pane like a click in the
  # document, so the pane took the keyboard and the field went dead.
  defp refresh_search_overlay_rect(scene, state) do
    gate_editors(scene, Quillex.RootScene.Renderizer.search_bar_overlay_rect(state))

    :ok
  end

  # Shrink find-and-replace back to plain find, keeping the bar and the query.
  defp hide_replace_row(scene) do
    old_state = scene.assigns.state
    new_state = %{old_state | show_replace: false}

    new_graph =
      Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, new_state)

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: new_graph)
      |> push_graph(new_graph)

    Scenic.Scene.put_child(new_scene, :search_bar, :disable_replace_mode)
    refresh_search_overlay_rect(new_scene, new_state)
    {:noreply, new_scene}
  end

  defp show_search_bar(scene, opts \\ [])

  defp show_search_bar(%{assigns: %{state: state}} = scene, _opts)
       when is_confirm_dialog_up(state),
       do: {:noreply, scene}

  defp show_search_bar(%{assigns: %{state: %{compare: compare}}} = scene, _opts)
       when is_covering(compare),
       do: {:noreply, say_covered(scene)}

  defp show_search_bar(scene, opts) do
    replace_mode = Keyword.get(opts, :replace_mode, false)
    old_state = scene.assigns.state

    # What you have HIGHLIGHTED wins. Selecting a word and pressing Ctrl+F is
    # a person saying which word; anything the bar happens to remember is a
    # worse answer to a question they have just answered.
    {initial_query, initial_position} =
      cond do
        (selection = selected_in_buffer(old_state)) != "" ->
          {selection, selection_start(old_state)}

        old_state.show_search_bar and old_state.search_query != "" ->
          {old_state.search_query, nil}

        true ->
          {word_under_cursor(old_state), nil}
      end

    cond do
      # Already showing: grow into replace mode (and keep everything else)
      old_state.show_search_bar and replace_mode ->
        new_state = %{old_state | show_replace: true}

        new_graph =
          Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, new_state)

        new_scene =
          scene
          |> assign(state: new_state)
          |> assign(graph: new_graph)
          |> push_graph(new_graph)

        Scenic.Scene.put_child(new_scene, :search_bar, :enable_replace_mode)
        refresh_search_overlay_rect(new_scene, new_state)
        # Ctrl+H from the clicked document: the bar was on screen but not
        # holding the keyboard, and growing it did not hand it over.
        {:noreply, grant_keyboard(new_scene, :search_bar)}

      true ->
        do_show_search_bar(scene, old_state, initial_query, initial_position, replace_mode)
    end
  end

  # The word under the cursor — read from the BUFFER (the source of truth),
  # not by calling synchronously into the live TextField. That call blocks on
  # whatever the component is rendering; on a large document it timed out
  # and crashed the scene.
  # What the active buffer has highlighted, as a single line of query.
  #
  # A selection spanning lines is not a search term — a query field holds one
  # line — so a multi-line selection is declined rather than flattened into
  # something nobody asked to search for.
  defp selected_in_buffer(state) do
    with buf_ref when not is_nil(buf_ref) <- state.active_buf,
         {:ok, buf_state} <- Quillex.Buffer.Process.fetch_buf(buf_ref),
         text when is_binary(text) <- Quillex.Buffer.Core.Selection.selected_text(buf_state),
         false <- String.contains?(text, "\n") do
      String.trim(text)
    else
      _ -> ""
    end
  end

  defp selection_start(state) do
    with buf_ref when not is_nil(buf_ref) <- state.active_buf,
         {:ok, %{selection: %{start: start_pos, end: end_pos}}} <-
           Quillex.Buffer.Process.fetch_buf(buf_ref) do
      min(start_pos, end_pos)
    else
      _ -> nil
    end
  end

  defp word_under_cursor(state) do
    alias ScenicWidgets.TextField.State, as: TFState

    with buf_ref when not is_nil(buf_ref) <- state.active_buf,
         {:ok, buf_state} <- Quillex.Buffer.Process.fetch_buf(buf_ref),
         %{line: line, col: col} <- buf_state.cursor do
      TFState.word_at(buf_state.data, {line, col}) || ""
    else
      _ -> ""
    end
  end

  # ── The project-search pane ───────────────────────────────────────────────

  # Ctrl+Shift+F, Ctrl+Shift+H, and Search → Find in Project all land here.
  # Opening seeds the query field once — from what the pane last searched for,
  # or the word under the cursor — and hands the pane the keyboard. From then
  # on the field is the pane's.
  defp open_project_search(%{assigns: %{state: state}} = scene, _opts)
       when is_confirm_dialog_up(state),
       do: {:noreply, scene}

  defp open_project_search(scene, opts) do
    old_state = scene.assigns.state
    focus = Keyword.get(opts, :focus, :query)
    remembered = Quillex.RadixCache.ProjectSearchStore.get_state().query

    # Same order as the find bar's, and for the same reason: double-clicking a
    # symbol and pressing Ctrl+Shift+F is the way you go looking for its other
    # references, and the last thing you searched for is not what you meant.
    seed =
      cond do
        (selection = selected_in_buffer(old_state)) != "" -> selection
        remembered != "" -> remembered
        true -> word_under_cursor(old_state)
      end

    root = old_state.file_nav_path || File.cwd!()
    Quillex.RadixCache.ProjectSearchStore.set_root(root)
    Quillex.RadixCache.ProjectSearchStore.set_query(seed)

    # Both of those are CASTS, and the snapshot the pane's model is built from
    # below is only written when they have been handled. Without waiting, the
    # pane opens holding the previous project's root — and then never learns
    # better, because nothing else will publish until somebody searches.
    Quillex.RadixCache.ProjectSearchStore.sync()
    Quillex.RadixCache.ViewStore.open_project_search()

    new_state = %{
      old_state
      | side_mode: :search,
        show_project_search: true,
        file_nav_memory: remember_file_nav(scene, old_state, %{side_mode: :search}),
        project_search_query: seed,
        project_search_focus_field: focus,
        keyboard_owner: :side_pane
    }

    new_graph =
      Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, new_state)

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: new_graph)
      |> push_graph(new_graph)

    # The pane owns the keyboard while it is up, so the editor must let go of
    # it — otherwise every character typed into the query field is also typed
    # into the document.
    blur_editors(new_scene)

    # Built from the STORE rather than from this scene's cached snapshot. The
    # cache is only as fresh as the last publish, and a pane opened before the
    # project's root had been published would never learn it — clearing an
    # already-empty query publishes nothing, so nothing would come along
    # later to tell it either. It would sit there unable to say which project
    # it was about to search.
    Scenic.Scene.put_child(
      new_scene,
      :project_search_pane,
      {:update_model,
       Quillex.RadixCache.ProjectSearchStore.get_state()
       |> Quillex.GUI.SearchPaneModel.build(new_scene.assigns[:search_pane_model])}
    )

    Scenic.Scene.put_child(new_scene, :project_search_pane, {:set_query, seed})
    Scenic.Scene.put_child(new_scene, :project_search_pane, {:focus_field, focus})
    Scenic.Scene.put_child(new_scene, :project_search_pane, :focus)

    {:noreply, new_scene}
  end

  # Visit a search result. It opens into the PREVIEW tab — one reusable slot,
  # so walking thirty results leaves one tab open rather than thirty. The
  # outgoing preview is closed unless it has unsaved work or the user promoted
  # it; the incoming buffer takes the slot.
  defp open_preview_at(scene, path, {line, col}) do
    old_state = scene.assigns.state

    case Quillex.API.FileAPI.open(path) do
      {:ok, %{buffer_ref: buf_ref}} ->
        # Land on the match AND mark it. Arriving at a line with nothing
        # highlighted leaves you to find, by eye, the thing you just clicked
        # on — so the buffer is given the same query the pane ran, which
        # marks every occurrence in this file, and then the cursor is put on
        # the one that was clicked.
        #
        # In that order: setting the search jumps to the FIRST match, so a
        # cursor set before it would be immediately overridden.
        search = Quillex.RadixCache.ProjectSearchStore.get_state()

        {:ok, _snapshot} =
          Quillex.Buffer.dispatch(buf_ref, [
            {:search_at, search.query,
             [case_sensitive: search.case_sensitive, regex: search.regex], {line, col}}
          ])

        # Keyboard stays with the pane: browsing results is the point, and the
        # next result is one more click away. Clicking in the editor takes it
        # back, through the ordinary focus routing in handle_regular_left_press.
        {:noreply, assign(scene, state: take_preview_slot(old_state, buf_ref))}

      {:error, reason} ->
        Quillex.RadixCache.ViewStore.show_status(to_string(reason), :warning)
        {:noreply, scene}
    end
  end

  defp open_selected_preview(scene, nil), do: {:noreply, scene}

  defp open_selected_preview(scene, match) do
    open_preview_at(scene, match.path, {match.line, match.col})
  end

  # A file that was already open is only switched to. Its tab was opened on
  # purpose (or is the preview already), so it does not become provisional,
  # and the preview slot keeps the tab it had: the next result would
  # otherwise close a tab the user opened themselves.
  defp take_preview_slot(old_state, buf_ref) do
    if Enum.any?(old_state.buffers, &(&1.uuid == buf_ref.uuid)) do
      old_state
    else
      close_stale_preview(old_state, buf_ref)
      %{old_state | preview_buf_uuid: buf_ref.uuid}
    end
  end

  # The previous preview goes away when the next result takes the slot — but
  # never if it holds content that is not on disk. Losing typed work to a click
  # on a search result would be indefensible; an extra tab is merely untidy.
  defp close_stale_preview(%{preview_buf_uuid: nil}, _incoming), do: :ok

  defp close_stale_preview(%{preview_buf_uuid: uuid}, %{uuid: uuid}), do: :ok

  defp close_stale_preview(%{preview_buf_uuid: uuid} = state, _incoming) do
    case Enum.find(state.buffers, &(&1.uuid == uuid)) do
      nil -> :ok
      stale -> if Quillex.Buffer.unsaved?(stale), do: :ok, else: Quillex.Buffer.close(stale)
    end
  end

  # A preview tab stops being provisional the moment it is edited — typing in a
  # file is the clearest possible statement that you meant to open it. It also
  # stops existing when the buffer does.
  #
  # A file deleted on disk promotes the tab for the same reason: the buffer is
  # now the only copy of that content, which is not something a provisional tab
  # is allowed to be. Promoting is quieter than a modal on a search-result
  # click, and it leaves the deliberate close — which does prompt — as the only
  # way the content can go.
  #
  # Public so unit tests can pin it directly.
  @doc false
  def surviving_preview(nil, _buffers), do: nil

  def surviving_preview(uuid, buffers) do
    case Enum.find(buffers, &(&1.uuid == uuid)) do
      nil -> nil
      buf -> if Quillex.Buffer.unsaved?(buf), do: nil, else: uuid
    end
  end

  # Promotion: the tab stops being provisional and becomes an ordinary one.
  # Both gestures that mean "I am staying here" — double-clicking the tab, and
  # editing the file — come through here.
  defp promote_preview(scene, uuid) do
    state = scene.assigns.state

    if state.preview_buf_uuid == uuid do
      new_state = %{state | preview_buf_uuid: nil}
      render_snapshot(scene, new_state)
    else
      scene
    end
  end

  defdelegate side_pane_open?(state), to: Quillex.RootScene.Renderizer
  defdelegate side_pane_id(state), to: Quillex.RootScene.Renderizer

  # ── Version Control ───────────────────────────────────────────────────────

  # Not from under a dialog, which would be left asking about something else.
  defp toggle_version_control(scene) do
    state = scene.assigns.state

    cond do
      keyboard_overlay_open?(%{state | show_search_bar: false}) -> :ok
      state.vcs.active? -> VcsStore.leave()
      true -> VcsStore.enter()
    end

    {:noreply, scene}
  end

  # ── What to compare, and against what ──

  defp open_picker(scene, side) when is_atom(side),
    do: open_picker(scene, BasePickerModel.new(side))

  defp open_picker(scene, picker) do
    state = scene.assigns.state

    if state.vcs.repo == nil or Quillex.RootScene.Renderizer.modal_open?(state) do
      scene
    else
      VcsStore.load_refs()
      blur_editors(scene)

      for id <- [:changes_pane, :bisect_pane, :search_bar],
          do: Scenic.Scene.put_child(scene, id, :blur)

      gate_editors(scene, true)
      scene = clear_hover_under_modal(scene)

      picker = Map.put(picker, :back_to, state.keyboard_owner)
      state = %{scene.assigns.state | vcs_picker: picker, keyboard_owner: :base_picker}
      graph = Quillex.RootScene.Renderizer.add_base_picker(scene.assigns.graph, state)
      scene |> assign(state: state, graph: graph) |> push_graph(graph)
    end
  end

  defp close_picker(%{assigns: %{state: %{vcs_picker: nil}}} = scene), do: scene

  defp close_picker(scene) do
    VcsStore.stop_choosing()
    BisectStore.stop_choosing()
    %{vcs_picker: %{back_to: owner}} = state = scene.assigns.state
    graph = Scenic.Graph.delete(scene.assigns.graph, :base_picker_dialog)

    scene
    |> assign(state: %{state | vcs_picker: nil, base_asked: asked_still(state)}, graph: graph)
    |> push_graph(graph)
    |> give_back(owner)
  end

  # The two ends of a bisect: the second begins it, and the dialog waits for what
  # comes of that. See put_bisect_picker/1.
  defp choose(scene, %{side: :bad}, id) do
    bad = BasePickerModel.revision(scene.assigns.state.vcs, id)
    ask_next(scene, Map.put(BasePickerModel.new(:good), :bad, bad))
  end

  defp choose(scene, %{side: :good, bad: bad}, id) do
    BisectStore.start(bad, BasePickerModel.revision(scene.assigns.state.vcs, id))
    scene
  end

  defp choose(scene, %{side: :command}, id) do
    last = scene.assigns.state.bisect.run
    picker = BisectCommandModel.new(:prepare, last && last.prepare)
    ask_next(scene, Map.put(picker, :command, BisectCommandModel.command(id)))
  end

  # Shown in full, and agreed to, before it is run.
  defp choose(scene, %{side: :prepare, command: command}, id) do
    prepare = BisectCommandModel.command(id)
    scene = close_picker(scene)
    folder = scene.assigns.state.bisect.session.folder

    prompt(
      scene,
      {:bisect_run, command, prepare},
      BisectCommandModel.consent(command, prepare, folder)
    )
  end

  # A name from the list is there. What was typed is looked up first, and the
  # dialog waits for that: see put_picker/1.
  defp choose(scene, %{side: side} = picker, {:typed, revspec}) do
    VcsStore.choose(side, revspec)
    change_picker(scene, %{picker | trying: revspec})
  end

  defp choose(scene, %{side: side}, id) do
    revision = BasePickerModel.revision(scene.assigns.state.vcs, id)
    if side == :base, do: VcsStore.set_base(revision), else: VcsStore.set_target(revision)
    close_picker(scene)
  end

  # The next question, in the same dialog: its filter is empty again.
  defp ask_next(scene, picker) do
    picker = Map.put(picker, :back_to, scene.assigns.state.vcs_picker.back_to)
    Scenic.Scene.put_child(scene, :base_picker, {:set_filter, ""})
    change_picker(scene, picker)
  end

  # Asked and closed, it is not asked again until there has been a base.
  defp asked_still(state), do: if(lacking_base(state) != nil, do: state.base_asked)

  defp change_picker(scene, picker) do
    state = %{scene.assigns.state | vcs_picker: picker}
    model = Quillex.RootScene.Renderizer.base_picker_model(state)
    Scenic.Scene.put_child(scene, :base_picker, {:set_model, model})
    assign(scene, state: state)
  end

  # After the store has said something: the names it was asked for, or that
  # there is nothing to compare with, and then the user is asked. Not before
  # the sidebar is there: the editor is replaced with it, on top of a dialog.
  defp put_picker(%{assigns: %{state: %{vcs_picker: nil} = state}} = scene) do
    lack = lacking_base(state)

    # Under another dialog the question waits: `base_asked` is not set.
    ask? =
      lack != nil and lack != state.base_asked and state.side_mode == :changes and
        not Quillex.RootScene.Renderizer.modal_open?(state)

    cond do
      ask? -> scene |> assign(state: %{state | base_asked: lack}) |> open_picker(:base)
      lack == nil and state.vcs.load == :idle -> assign(scene, state: %{state | base_asked: nil})
      true -> scene
    end
  end

  # Whoever asks something else is not told of the comparison but by the names.
  defp put_picker(%{assigns: %{state: %{vcs_picker: %{side: side} = picker}}} = scene)
       when side not in [:base, :target],
       do: change_picker(scene, picker)

  # What was typed is in use, or is refused and can be corrected. A dialog that
  # opened by itself goes when there is a base after all.
  defp put_picker(%{assigns: %{state: %{vcs_picker: picker, vcs: vcs} = state}} = scene) do
    answered? = state.base_asked != nil and vcs.load == :idle and lacking_base(state) == nil

    cond do
      picker.trying != nil and Map.fetch!(vcs.comparison, picker.side) == picker.trying ->
        close_picker(scene)

      # The last commit, by a name of its own: that is the other view.
      picker.trying != nil and vcs.showing == :uncommitted ->
        close_picker(scene)

      picker.trying != nil and vcs.refused != nil ->
        change_picker(scene, %{picker | trying: nil})

      answered? ->
        close_picker(scene)

      true ->
        change_picker(scene, picker)
    end
  end

  # ── A bisect ──

  # From the menu: to the panel of the one there is, or to the questions.
  defp open_bisect(scene) do
    state = scene.assigns.state

    cond do
      state.bisect.phase == :none ->
        open_picker(scene, :bad)

      Quillex.RootScene.Renderizer.bisect_pane?(state) ->
        grant_keyboard(scene, :bisect_pane)

      true ->
        ViewStore.open_changes()
        BisectStore.open_panel()
        scene
    end
  end

  defp answer_bisect(scene, :undo) do
    BisectStore.undo()
    scene
  end

  defp answer_bisect(scene, answer) do
    BisectStore.mark(answer)
    scene
  end

  # The panel comes or goes, or was there already and now has the keyboard. A new
  # one is drawn with it: it cannot be told before it is there. What was on screen
  # is `old`, by which the list below knows that it has to move.
  defp show_bisect(scene, old, take_keyboard?) do
    state = scene.assigns.state
    there? = Quillex.RootScene.Renderizer.bisect_pane?(state)
    lost? = state.keyboard_owner == :bisect_pane and not there?
    take? = take_keyboard? and not keyboard_overlay_open?(state)
    drawn = if take?, do: %{state | keyboard_owner: :bisect_pane}, else: state
    shown = assign(scene, state: %{state | bisect: old})
    scene = shown |> render_snapshot(drawn) |> put_bisect()

    cond do
      take? ->
        grant_keyboard(scene, :bisect_pane)

      lost? ->
        grant_keyboard(scene, if(state.side_mode == :changes, do: :side_pane, else: :buffer))

      true ->
        scene
    end
  end

  defp put_bisect(%{assigns: %{state: state}} = scene) do
    if Quillex.RootScene.Renderizer.bisect_pane?(state) do
      model = Quillex.RootScene.Renderizer.bisect_pane_model(state)
      Scenic.Scene.put_child(scene, :bisect_pane, {:set_model, model})
    end

    scene
  end

  # It has begun, or has to be allowed first; or it was refused, and that is said
  # where the other name can be chosen.
  defp put_bisect_picker(
         %{assigns: %{state: %{vcs_picker: %{side: side} = picker, bisect: bisect}}} = scene
       )
       when side in [:bad, :good] do
    if bisect.phase != :none or bisect.asking?,
      do: close_picker(scene),
      else: change_picker(scene, picker)
  end

  defp put_bisect_picker(scene), do: scene

  # As put_trust_prompt/1.
  defp put_bisect_trust(%{assigns: %{state: %{bisect: %{asking?: false}} = state}} = scene) do
    if match?(%{about: :bisect_trust}, state.vcs_prompt), do: close_prompt(scene), else: scene
  end

  defp put_bisect_trust(%{assigns: %{state: %{vcs: vcs} = state}} = scene) do
    if Quillex.RootScene.Renderizer.modal_open?(state),
      do: scene,
      else: prompt(scene, :bisect_trust, Staging.bisect_trust_question(vcs.repo.root))
  end

  defp ask_command(scene) do
    last = scene.assigns.state.bisect.run
    open_picker(scene, BisectCommandModel.new(:command, last && last.command))
  end

  defp copy_of_bisect(%{assigns: %{state: %{bisect: %{session: session}}}} = scene, what) do
    {text, name} =
      case {what, session.result} do
        {:id, {:found, id}} -> {id, "the commit's id"}
        {:folder, _} -> {session.folder, "the path of the copy"}
      end

    case Quillex.Buffer.ClipboardAdapter.copy_result(text) do
      :ok -> {:noreply, say(scene, "Copied #{name}")}
      {:error, reason} -> clipboard_failed(scene, :copy, reason)
    end
  end

  defp lacking_base(%{
         vcs: %{showing: :branches, load: :idle, repo: repo, status: %{head: head}} = vcs
       })
       when repo != nil and head != nil do
    now = vcs.comparison
    gone? = match?({:base_gone, _}, now.note)

    if now.base == nil or gone?, do: {repo.root, now.base}
  end

  defp lacking_base(_state), do: nil

  # An open menu lies where the list or the editor is about to be redrawn, and
  # its icons are replaced with the layout: it could not say that it closed.
  defp close_menu(scene) do
    Scenic.Scene.put_child(scene, :icon_menu, {:close_menu})

    gate_editors(scene, pane_overlay(scene.assigns.state))
  end

  defp enter_version_control(scene) do
    close_menu(scene)
    ViewStore.open_changes()

    state = scene.assigns.state
    tree = remember_file_nav(scene, state, %{side_mode: :changes})

    carry_tree(assign(scene, state: %{state | changes_take_keyboard?: true, carried_tree: tree}))
  end

  # The list goes on where the navigator was: the same folders are open, once it is
  # known what repository they are in, and the same row is at the top. That only
  # when every file is listed: of a few changes there is no such row.
  defp carry_tree(%{assigns: %{state: %{carried_tree: {_, _} = carried} = state}} = scene)
       when state.vcs.repo != nil do
    {folder, tree} = carried
    root = state.vcs.repo.root

    VcsStore.open_as(
      for path <- tree.expanded,
          {:ok, relative} <- [Quillex.Buffer.PathIdentity.below(path, root)],
          do: relative <> "/"
    )

    top = if state.vcs.view.show_unmodified?, do: top_row(folder, tree, root, state)
    assign(scene, state: %{state | carried_tree: nil, carried_top: top})
  end

  defp carry_tree(scene), do: scene

  defp top_row(folder, %{expanded: expanded, scroll_offset: {_x, y}}, root, state) do
    height = Quillex.RootScene.Renderizer.file_nav_theme(state).item_height
    index = trunc(y / height)

    with %{id: path, type: type} <-
           folder |> Quillex.Utils.FileTree.build() |> in_sight(expanded) |> Enum.at(index),
         {:ok, relative} <- Quillex.Buffer.PathIdentity.below(path, root) do
      %{
        path: if(type == :group, do: relative <> "/", else: relative),
        below: index * height - y
      }
    else
      # Nothing in it, or not in the repository.
      _none -> nil
    end
  end

  defp in_sight(items, expanded) do
    Enum.flat_map(items, fn item ->
      [item | if(item.id in expanded, do: in_sight(item.children, expanded), else: [])]
    end)
  end

  # The sidebar goes last: see close_changes_once_off/1.
  defp leave_version_control(scene) do
    scene = scene |> close_picker() |> close_prompt()
    close_menu(scene)

    state = %{
      scene.assigns.state
      | changes_take_keyboard?: false,
        landing: nil,
        base_asked: nil,
        commit_due?: false,
        commit_once?: false,
        carried_tree: nil,
        carried_top: nil
    }

    scene |> assign(state: state) |> grant_keyboard(:buffer) |> close_changes_once_off()
  end

  # When the comparison is off the screen, so that the editor is laid out in the
  # whole window once, not in half of it first.
  defp close_changes_once_off(%{assigns: %{state: state}} = scene) do
    if not state.vcs.active? and state.compare == :off and state.diff.state == :none and
         state.side_mode == :changes,
       do: ViewStore.close_changes()

    scene
  end

  # The list changed. The active file is selected if nothing else is, or if it
  # was not in the list until now: the user has just made it a change.
  defp select_if_new(%{assigns: %{state: %{vcs: vcs} = state}} = scene, old_state) do
    unselected? = vcs.selected == nil and vcs.load == :idle
    new? = active_change(%{state | vcs: old_state.vcs}) == nil

    if unselected? or new?, do: select_active_change(scene), else: scene
  end

  # The active file's row is the selected one, if it is one of the changes. If
  # it is not, whatever was selected still is: the list is not where the user
  # went. Asked when another file comes to the front, and by `select_if_new/2`.
  defp select_active_change(scene) do
    state = scene.assigns.state

    if state.vcs.active? do
      case active_change(state) do
        nil -> :ok
        path -> VcsStore.select(path)
      end
    end

    scene
  end

  defp active_path(%{active_buf: nil}), do: nil
  defp active_path(%{active_buf: buf}), do: buf.path

  # The active file as the list names it, or nil if it is not in the list. With
  # a revision for the target the list is not about the files in the editor, and
  # neither is what of it is staged.
  defp active_change(%{vcs: %{comparison: %{target: revspec}}}) when is_binary(revspec), do: nil

  defp active_change(%{vcs: %{repo: repo, changes: changes}} = state) do
    with path when is_binary(path) and repo != nil <- active_path(state),
         {:ok, relative} <- Quillex.Buffer.PathIdentity.below(path, repo.root),
         true <- Enum.any?(changes, &(&1.path == relative and &1.area != :staged)) do
      relative
    else
      _not_a_change -> nil
    end
  end

  # `at` is where to go in it: its first change, its last, or nowhere (:as_it_was).
  defp open_change(scene, id, keyboard, at \\ :first) do
    vcs = scene.assigns.state.vcs

    case ChangesPaneModel.find(vcs, id) do
      nil ->
        open_unmodified(scene, ChangesPaneModel.unmodified(vcs, id), keyboard)

      change ->
        VcsStore.select(change.path, change.area)
        scene = assign(scene, state: %{scene.assigns.state | landing: nil, unopened: nil})

        cond do
          vcs.comparison.target != :working_copy or change.area == :staged ->
            show_changed_revision(scene, change, keyboard, at)

          ChangesPaneModel.openable?(change) ->
            open_changed_file(scene, change.path, keyboard, at)

          true ->
            scene
        end
    end
  end

  # Refreshed away between the click and here.
  defp open_unmodified(scene, nil, _keyboard), do: scene

  # The row of a file that is all staged is there twice.
  defp open_unmodified(scene, {:staged, change}, keyboard),
    do: open_change(scene, ChangesPaneModel.row_id(change), keyboard)

  # On neither side is there a file: DiffStore opens it as it is in the target, and
  # with no change in it that is all there is to show (`compare_layout/1`).
  defp open_unmodified(%{assigns: %{state: %{vcs: vcs} = state}} = scene, {:file, path}, keyboard)
       when is_binary(vcs.comparison.target) do
    VcsStore.select(path, nil)
    DiffStore.show_target(path)
    scene = assign(scene, state: %{state | landing: nil, unopened: nil})
    if keyboard == :buffer, do: grant_keyboard(scene, :buffer), else: scene
  end

  # A file as any other. What was compared last stays where the next one is
  # counted from.
  defp open_unmodified(%{assigns: %{state: state}} = scene, {:file, path}, keyboard) do
    scene = assign(scene, state: %{state | landing: nil, unopened: nil})

    case Quillex.API.FileAPI.open(Path.join(state.vcs.repo.root, path)) do
      {:ok, _opened} ->
        if keyboard == :buffer, do: grant_keyboard(scene, :buffer), else: scene

      {:error, reason} ->
        ViewStore.show_status("#{path}: #{reason}", :error)
        scene
    end
  end

  # There is a list where there was none. If one was selected before, the target
  # has just become the working copy, and that file may be in no tab. In one, it is
  # at the place where the user left it, and stays there.
  defp open_working_file(%{assigns: %{state: %{vcs: vcs} = state}} = scene) do
    change =
      vcs.selected &&
        Enum.find(vcs.changes, &(Change.key(&1) == {vcs.area, vcs.selected}))

    if vcs.active? and vcs.comparison.target == :working_copy and change != nil,
      do:
        open_change(
          scene,
          ChangesPaneModel.row_id(change),
          :side_pane,
          if(in_a_tab?(state, change), do: :as_it_was, else: :first)
        ),
      else: scene
  end

  defp in_a_tab?(%{buffers: buffers, vcs: %{repo: repo}}, change) do
    path = Path.join(repo.root, change.path)

    Enum.any?(
      buffers,
      &(is_binary(&1.path) and Quillex.Buffer.PathIdentity.same_file?(&1.path, path))
    )
  end

  # There is no file to open: DiffStore reads both sides, and has a tab for this.
  defp show_changed_revision(scene, change, keyboard, at) do
    DiffStore.show_target(change.path)
    landing = if change.status != :deleted, do: %{path: change.path, at: at}
    scene = assign(scene, state: %{scene.assigns.state | landing: landing})
    scene = if keyboard == :buffer, do: grant_keyboard(scene, :buffer), else: scene
    land(scene)
  end

  defp open_changed_file(scene, path, keyboard, at) do
    case Quillex.API.FileAPI.open(Path.join(scene.assigns.state.vcs.repo.root, path)) do
      {:ok, _opened} ->
        landing = if at != :as_it_was, do: %{path: path, at: at}
        scene = assign(scene, state: %{scene.assigns.state | landing: landing})
        scene = if keyboard == :buffer, do: grant_keyboard(scene, :buffer), else: scene
        # On show already, nothing more will be said about it.
        land(scene)

      # It is still the file that was chosen, and what was on show before would
      # be taken for it. The diff may know better why (a binary file).
      {:error, reason} ->
        unopened = %{path: path, reason: to_string(reason)}
        recompare(assign(scene, state: %{scene.assigns.state | unopened: unopened}))
    end
  end

  # ── Side by side ──

  # The editor area follows the diff, the open document and the list.
  defp recompare(scene) do
    state = scene.assigns.state

    case compare_layout(state) do
      same when same == state.compare -> scene
      compare -> put_compare(scene, compare)
    end
  end

  defp compare_layout(%{diff: diff, vcs: vcs} = state) do
    change = Enum.find(vcs.changes, &(Change.key(&1) == {diff.area, diff.path}))
    active_is_change? = diff.state == :waiting and active_change(state) != nil

    # Of two revisions, a file that is the same in both is shown once.
    same? =
      vcs.view.show_unmodified? and is_binary(diff.target) and diff.state == :ready and
        change == nil

    case {diff, state.unopened} do
      _ when same? -> :off
      {%{state: :waiting, path: path}, %{path: path, reason: reason}} -> {:message, reason}
      _ -> Comparison.layout(state.compare, diff, change, active_is_change?)
    end
  end

  defp put_compare(scene, compare) do
    # A find bar over a document that is out of sight finds nothing to show.
    scene =
      if Comparison.covered?(compare) and scene.assigns.state.show_search_bar do
        {:noreply, scene} = hide_search_bar(scene)
        scene
      else
        scene
      end

    old_state = scene.assigns.state
    # What is open hangs over an area that is about to change.
    close_menu(scene)
    scene = render_snapshot(scene, %{old_state | compare: compare})
    replace_menus(scene, old_state)
    state = scene.assigns.state

    overlay = Quillex.RootScene.Renderizer.modal_open?(state) or pane_overlay(state)
    gate_editors(scene, overlay)

    cond do
      # A dialog has it, and gives it back when it closes.
      overlay == true ->
        scene

      state.keyboard_due? and not Comparison.covered?(compare) ->
        grant_keyboard(scene, :buffer)

      # To what can be seen now: see grant_keyboard/2.
      state.keyboard_owner == :buffer and Comparison.covered?(compare) ->
        grant_keyboard(scene, :buffer)

      state.keyboard_owner == :base_pane and compare != :both ->
        grant_keyboard(scene, :buffer)

      true ->
        scene
    end
  end

  # A file asked for has arrived: to the change that was asked for in it.
  defp land(%{assigns: %{state: %{landing: nil}}} = scene), do: scene

  # To the first change of a commit in a bisect, whose file may be on show already
  # from the commit before it. The keyboard stays where it is.
  defp land(%{assigns: %{state: %{landing: %{commit: id, at: at} = landing} = state}} = scene) do
    case state.diff do
      %{state: :ready, path: path, right: %{revision: %{id: ^id}}} when path == landing.path ->
        go_to_change(scene, at)
        assign(scene, state: %{state | landing: nil})

      _on_its_way ->
        scene
    end
  end

  # To a line of a commit. Until it is there the same file is on show from
  # another comparison.
  defp land(%{assigns: %{state: %{landing: %{commit: id} = landing} = state}} = scene) do
    case state.diff do
      %{state: :ready, path: path, right: %{revision: %{id: ^id}}} when path == landing.path ->
        scene = assign(scene, state: %{state | landing: nil})
        Scenic.Scene.put_child(scene, :buffer_pane, {:go_to, {landing.line, 1}})

        if landing.blame == :base and not state.diff.left.absent? do
          line = Comparison.line_before(DiffStore.get_state().hunks, landing.line)
          Scenic.Scene.put_child(scene, :base_pane, {:go_to, {line, 1}})
          grant_keyboard(scene, :base_pane)
        else
          grant_keyboard(scene, :buffer)
        end

      _on_its_way ->
        scene
    end
  end

  defp land(%{assigns: %{state: %{landing: landing, diff: diff} = state}} = scene) do
    cond do
      diff.path != landing.path or diff.state in [:loading, :waiting] ->
        scene

      diff.state == :ready ->
        go_to_change(scene, landing.at)
        assign(scene, state: %{state | landing: nil})

      true ->
        assign(scene, state: %{state | landing: nil})
    end
  end

  # A commit of the bisect is compared from now on, and its first file selected: it
  # is what it changed that is asked about.
  defp land_on_step(%{assigns: %{state: %{vcs: vcs} = state}} = scene, old_state) do
    with :going <- state.bisect.phase,
         %{id: id} when id != nil <- vcs.comparison.right,
         true <- vcs.comparison.right != old_state.vcs.comparison.right,
         %{status: status, path: path} when status != :deleted <-
           Enum.find(vcs.changes, &(&1.path == vcs.selected)) do
      land(assign(scene, state: %{state | landing: %{path: path, at: :first, commit: id}}))
    else
      _nothing_to_go_to -> scene
    end
  end

  defp go_to_change(scene, at) do
    starts = DiffStore.get_state().change_starts

    case if(at == :first, do: List.first(starts), else: List.last(starts)) do
      nil -> :ok
      {_left, line} -> Scenic.Scene.put_child(scene, :buffer_pane, {:go_to, {line, 1}})
    end
  end

  # The user went to another file than the one on its way.
  defp forget_landing_elsewhere(%{assigns: %{state: %{landing: nil}}} = scene), do: scene

  # Or its tab has come, and is not in the list by the name of a file.
  defp forget_landing_elsewhere(
         %{assigns: %{state: %{landing: %{path: path}, active_buf: %{revision_of: path}}}} = scene
       ),
       do: scene

  defp forget_landing_elsewhere(%{assigns: %{state: state}} = scene) do
    if active_change(state) == state.landing.path,
      do: scene,
      else: assign(scene, state: %{state | landing: nil})
  end

  # Among all the files the one in the editor has a row, changed or not.
  defp mark_open_file(%{assigns: %{state: %{vcs: %{view: %{show_unmodified?: true}}}}} = scene),
    do: put_changes(scene)

  defp mark_open_file(scene), do: scene

  # Not a tab the user chose: the comparison opened it, for what comes next.
  defp uncover(%{assigns: %{state: %{active_buf: %{revision_of: path}}}} = scene)
       when is_binary(path),
       do: scene

  # A tab chosen while something else lies over the editor. A changed file is
  # selected in its place; for any other there is nothing to compare, and it
  # is what the user wants to see.
  defp uncover(%{assigns: %{state: %{compare: compare} = state}} = scene)
       when is_covering(compare) do
    if active_change(state) == nil, do: VcsStore.deselect(state.diff.path)
    grant_keyboard(scene, :buffer)
  end

  defp uncover(scene), do: scene

  defp unless_overlaid(scene, fun) do
    if keyboard_overlay_open?(%{scene.assigns.state | show_search_bar: false}),
      do: scene,
      else: fun.(scene)
  end

  defp other_side(%{assigns: %{state: %{compare: :both, keyboard_owner: :buffer}}} = scene),
    do: grant_keyboard(scene, :base_pane)

  defp other_side(scene), do: grant_keyboard(scene, :buffer)

  # Past the last change of a file is the first one of the next.
  defp step_change(%{assigns: %{state: %{landing: landing}}} = scene, _step)
       when landing != nil and not is_map_key(landing, :commit),
       do: scene

  defp step_change(scene, step) do
    %{cursor: %{line: line}} = Scenic.PubSub.get!(PaneStore.source())

    case scene.assigns.state.compare == :both and
           Comparison.step(DiffStore.get_state().change_starts, line, step) do
      none when none in [nil, false] ->
        step_file(scene, step, if(step == :next, do: :first, else: :last))

      line ->
        Scenic.Scene.put_child(scene, :buffer_pane, {:go_to, {line, 1}})
        grant_keyboard(scene, :buffer)
    end
  end

  # An edit of the document at its caret, so it goes by way of the pane, as all
  # of them do; and in the base there is nothing to write.
  defp revert_change(%{assigns: %{state: %{compare: :off}}} = scene), do: scene

  defp revert_change(%{assigns: %{state: %{compare: compare}}} = scene)
       when is_covering(compare),
       do: say_covered(scene)

  defp revert_change(%{assigns: %{state: %{keyboard_owner: :base_pane}}} = scene),
    do: refuse_edit(scene)

  defp revert_change(%{assigns: %{state: %{diff: %{right: %{editable?: false}}}}} = scene),
    do: refuse_edit(scene, :target)

  defp revert_change(scene) do
    %{cursor: %{line: line}} = Scenic.PubSub.get!(PaneStore.source())

    case DiffStore.reversal(line) do
      {:ok, action} ->
        to_working(scene, action)

      reason ->
        ViewStore.show_status(Comparison.not_reverted(reason, scene.assigns.state.diff), :info)
        scene
    end
  end

  # ── Staging ──

  # What is staged is what the last commit has not got: the box is there once that is
  # what is compared, and the list of it is in the sidebar. For this once, if it is not
  # one of the user's settings.
  defp go_to_commit(scene) do
    state = scene.assigns.state
    asked = %{state | commit_due?: true, commit_once?: not state.vcs.view.commit?}

    if not Quillex.RootScene.Renderizer.commit_box?(asked) do
      VcsStore.show(:uncommitted)
      ViewStore.open_changes()
    end

    settle_commit_box(redraw(scene, asked))
  end

  # The box has just come, for somebody who asked for it; or it has gone, and the
  # keyboard must not be left with it.
  defp settle_commit_box(scene) do
    state = scene.assigns.state
    there? = Quillex.RootScene.Renderizer.commit_box?(state)

    cond do
      there? and state.commit_due? and not keyboard_overlay_open?(state) ->
        grant_keyboard(assign(scene, state: %{state | commit_due?: false}), :commit_box)

      there? or state.commit_due? ->
        scene

      # Something else is compared by now: that was the once.
      true ->
        scene = assign(scene, state: %{state | commit_once?: false})

        if state.keyboard_owner == :commit_box,
          do:
            grant_keyboard(scene, if(state.side_mode == :changes, do: :side_pane, else: :buffer)),
          else: scene
    end
  end

  # What was written stays in the store.
  defp put_commit_away(%{assigns: %{state: %{commit_once?: true} = state}} = scene),
    do: settle_commit_box(redraw(scene, %{state | commit_once?: false}))

  defp put_commit_away(scene), do: scene

  # The field to filter with has just come, for somebody who is going to type in it;
  # or it has gone, with what was in it.
  defp follow_filter_field(%{assigns: %{state: %{vcs: vcs}}} = scene, %{vcs: old}) do
    case {old.view.filter?, vcs.view.filter?} do
      {false, true} ->
        scene = grant_keyboard(scene, :side_pane)
        Scenic.Scene.put_child(scene, :changes_pane, {:focus, :filter})
        scene

      {true, false} ->
        Scenic.Scene.put_child(scene, :changes_pane, {:set_filter, ""})
        scene

      _the_same ->
        scene
    end
  end

  # From a key or the menu: of the file on show, the change the caret is in or
  # the lines selected, on the side that has the keyboard.
  defp staging(scene, action) do
    %{vcs: vcs, diff: diff} = scene.assigns.state

    case Staging.refusal(vcs, diff, action) do
      nil -> staging(scene, action, diff.state)
      reason -> say(scene, reason)
    end
  end

  defp staging(scene, action, :ready) do
    {side, pane} =
      if scene.assigns.state.keyboard_owner == :base_pane,
        do: {:left, :base},
        else: {:right, :main}

    act_on(scene, action, Staging.pick(side, Scenic.PubSub.get!(PaneStore.source(pane))))
  end

  # There are no lines to point at: a binary file, or one that is gone.
  defp staging(scene, action, _no_text) do
    %{vcs: vcs, diff: diff} = scene.assigns.state

    case listed(vcs, diff, action) do
      nil -> say(scene, Staging.no_part(:no_change, action))
      change -> act(scene, action, {:files, [change]}, nil)
    end
  end

  defp act_on(scene, action, pick) do
    %{vcs: vcs, diff: diff} = scene.assigns.state

    case DiffStore.part(pick, action) do
      {:ok, part, lines} ->
        act(scene, action, {:part, part}, lines)

      # Its text is the same: it is the whole of the file that was changed, by a
      # mode, say.
      :no_change ->
        case {DiffStore.get_state().change_count, listed(vcs, diff, action)} do
          {0, %Change{} = change} -> act(scene, action, {:files, [change]}, nil)
          _another_line -> say(scene, Staging.no_part(:no_change, action))
        end

      # Being compared, or all of the other kind.
      nothing ->
        say(scene, Staging.no_part(nothing, action))
    end
  end

  # The file's entry that an action is for: only what is staged is unstaged.
  defp listed(vcs, diff, action) do
    area = if action == :unstage, do: :staged, else: :unstaged
    Enum.find(vcs.changes, &(Change.key(&1) == {area, diff.path}))
  end

  defp act(scene, :stage, what, _lines) do
    VcsStore.stage(what)
    scene
  end

  defp act(scene, :unstage, what, _lines) do
    VcsStore.unstage(what)
    scene
  end

  # Refused before anybody is asked about it.
  defp act(scene, :discard, what, lines) do
    case VcsStore.check_saved(what, :discard) do
      :ok -> prompt(scene, {:discard, what}, Staging.question(what, lines))
      {:error, error} -> say(scene, error.message)
    end
  end

  defp say(scene, message) do
    ViewStore.show_status(message, :info)
    scene
  end

  # What came of the last write, whoever is looking at what.
  defp tell_outcome(%{assigns: %{state: %{vcs: %{outcome: same}}}} = scene, %{
         vcs: %{outcome: same}
       }),
       do: scene

  defp tell_outcome(%{assigns: %{state: %{vcs: %{outcome: outcome}}}} = scene, _old_state)
       when outcome != nil do
    ViewStore.show_status(outcome.message, if(outcome.ok?, do: :info, else: :error))
    if outcome.ok? and outcome.action == :commit, do: put_commit_away(scene), else: scene
  end

  defp tell_outcome(scene, _old_state), do: scene

  # ── Blame ──

  # Beside the text the keyboard is in. On the other side it moves over.
  defp toggle_blame(scene) do
    state = scene.assigns.state
    pane = if state.keyboard_owner == :base_pane, do: :base, else: :main

    if Comparison.covered?(state.compare) do
      say_covered(scene)
    else
      VcsStore.set_blame(:pane, if(state.vcs.blame.pane == pane, do: nil, else: pane))
      scene
    end
  end

  defp open_line_commit(scene), do: open_commit_at_caret(scene, nil)

  # Of the commit on show it is the left side that was there before.
  defp blame_before(%{assigns: %{state: %{vcs: %{blame: %{pane: nil}, back: %{}}}}} = scene) do
    VcsStore.set_blame(:pane, :base)
    scene
  end

  defp blame_before(scene), do: open_commit_at_caret(scene, :base)

  defp open_commit_at_caret(scene, blame) do
    case BlameStore.pane() do
      nil ->
        say(scene, "Turn on Blame first")

      pane ->
        %{cursor: %{line: line}} = Scenic.PubSub.get!(PaneStore.source(pane))
        open_commit_of(scene, pane, line, blame)
    end
  end

  # `blame` is the side to go on blaming in the commit.
  defp open_commit_of(scene, pane, line, blame) do
    case BlameStore.at(pane, line) do
      {:ok, %{commit: commit, path: path, line: line}} ->
        VcsStore.open_commit(commit, path, blame)
        landing = %{path: path, line: line, commit: commit.id, blame: blame}
        assign(scene, state: %{scene.assigns.state | landing: landing})

      :uncommitted ->
        say(scene, "This line is not committed yet")

      :nothing ->
        say(scene, "There is no commit to show for this line")

      :reading ->
        say(scene, "Blame is still being read")

      :changed ->
        say(scene, "The text has just changed. Try again")
    end
  end

  # ── Reviewing ──

  defp tell_review_news(%{assigns: %{state: %{vcs: %{review_news: news}}}} = scene, old_state) do
    if news != nil and news != old_state.vcs.review_news,
      do: ViewStore.show_status(news.message, if(news.ok?, do: :info, else: :error))

    scene
  end

  # The keys are nobody's while the checklist is off.
  defp tick_shown(%{assigns: %{state: %{vcs: %{view: %{checklist?: false}}}}} = scene), do: scene

  defp tick_shown(scene) do
    vcs = scene.assigns.state.vcs
    change = ChangesPaneModel.selected_change(vcs)

    case change && ChangesPaneModel.reviewed(vcs, change) do
      nil ->
        say(scene, "There is no changed file on show to tick")

      reviewed ->
        VcsStore.review(change, reviewed != true)
        scene
    end
  end

  defp go_to_unreviewed(%{assigns: %{state: %{vcs: %{view: %{checklist?: false}}}}} = scene),
    do: scene

  defp go_to_unreviewed(scene) do
    case ChangesPaneModel.next_unreviewed(scene.assigns.state.vcs) do
      nil -> say(scene, "Every file is reviewed")
      id -> open_change(scene, id, :buffer)
    end
  end

  # Something is to be written to a repository for the first time. Under another
  # dialog the question waits: the store says it again with its next snapshot.
  defp put_trust_prompt(%{assigns: %{state: %{vcs: %{asking: nil}} = state}} = scene) do
    if match?(%{about: :trust}, state.vcs_prompt), do: close_prompt(scene), else: scene
  end

  defp put_trust_prompt(%{assigns: %{state: %{vcs: vcs} = state}} = scene) do
    if Quillex.RootScene.Renderizer.modal_open?(state),
      do: scene,
      else: prompt(scene, :trust, Staging.trust_question(vcs.repo.root))
  end

  defp prompt(scene, about, {title, message}) do
    state = scene.assigns.state

    {id, yes} =
      case about do
        :trust -> {:vcs_trust_prompt, "Allow"}
        :bisect_trust -> {:bisect_trust_prompt, "Allow"}
        {:discard, _what} -> {:vcs_discard_prompt, "Discard"}
        {:bisect_run, _command, _prepare} -> {:bisect_run_prompt, "Run"}
      end

    graph =
      ScenicWidgets.ConfirmDialog.add_to_graph(
        scene.assigns.graph,
        %{
          frame: state.frame,
          theme: dialog_theme(state),
          title: title,
          message: message,
          buttons: [{:discard, yes}, {:cancel, "Cancel"}],
          default: :cancel
        },
        id: id
      )

    # No pane has the keyboard while it is up.
    prompt = %{about: about, id: id, back_to: state.keyboard_owner}
    state = %{state | vcs_prompt: prompt, keyboard_owner: :vcs_prompt}
    scene = scene |> assign(state: state, graph: graph) |> push_graph(graph)
    blur_editors(scene)

    for id <- [:changes_pane, :bisect_pane, :search_bar],
        do: Scenic.Scene.put_child(scene, id, :blur)

    gate_editors(scene, true)
    clear_hover_under_modal(scene)
  end

  defp close_prompt(%{assigns: %{state: %{vcs_prompt: nil}}} = scene), do: scene

  defp close_prompt(scene) do
    %{vcs_prompt: %{id: id, back_to: owner}} = state = scene.assigns.state
    graph = Scenic.Graph.delete(scene.assigns.graph, id)

    scene
    |> assign(state: %{state | vcs_prompt: nil}, graph: graph)
    |> push_graph(graph)
    |> give_back(owner)
  end

  # A dialog has closed. The panes beside the document take the keyboard without
  # touching its gate, which the dialog shut: a click in it would be lost.
  defp give_back(scene, owner) do
    scene = grant_keyboard(scene, owner)
    gate_editors(scene, pane_overlay(scene.assigns.state))
    scene
  end

  defp step_file(scene, step, at) do
    vcs = scene.assigns.state.vcs
    ids = ChangesPaneModel.order(vcs)

    case ChangesPaneModel.beside(ids, vcs, step) do
      nil ->
        ViewStore.show_status("There is no #{step} changed file", :info)
        scene

      id ->
        # Against the last commit an id is a pair, with the section it is in.
        ViewStore.show_status(if(is_tuple(id), do: elem(id, 1), else: id), :info)
        open_change(scene, id, :buffer, at)
    end
  end

  # What acts on the text acts on the working copy, wherever the keyboard is.
  defp to_working(%{assigns: %{state: %{compare: compare}}} = scene, _action)
       when is_covering(compare),
       do: say_covered(scene)

  defp to_working(scene, action) do
    Scenic.Scene.put_child(scene, :buffer_pane, {:action, action})
    scene
  end

  # Except what acts at the caret: that says which side is meant.
  defp to_editable(%{assigns: %{state: %{keyboard_owner: :base_pane}}} = scene, _action),
    do: refuse_edit(scene)

  defp to_editable(scene, action), do: to_working(scene, action)

  defp to_focused_side(%{assigns: %{state: %{keyboard_owner: :base_pane}}} = scene, action) do
    Scenic.Scene.put_child(scene, :base_pane, {:action, action})
    scene
  end

  defp to_focused_side(scene, action), do: to_working(scene, action)

  defp refuse_edit(scene, side \\ :base) do
    ViewStore.show_status(Comparison.refusal(scene.assigns.state.diff, side), :info)
    scene
  end

  defp side(:base_pane), do: :left
  defp side(:buffer_pane), do: :right

  defp say_covered(scene) do
    ViewStore.show_status("There is no text of this file to do that in", :info)
    scene
  end

  # The keyboard off both sides; and both told what lies over the editor area.
  # `overlay` is as the text field takes it, a rectangle counted from the
  # corner of the whole area: each pane is given it as it lies over that pane.
  # And the message of a commit, which is typed in as they are.
  defp blur_editors(scene) do
    for id <- [:buffer_pane, :base_pane, :commit_box, :bisect_pane],
        do: Scenic.Scene.put_child(scene, id, :blur)

    :ok
  end

  defp gate_editors(scene, overlay) do
    state = scene.assigns.state
    layout = Quillex.RootScene.Renderizer.editor_layout(state)
    covered? = Comparison.covered?(state.compare)

    # A document that is out of sight has no click coming to it.
    Scenic.Scene.put_child(
      scene,
      :buffer_pane,
      {:set_overlay_open, covered? or over_pane(overlay, layout.editor, layout.buffer_pane)}
    )

    if layout.base_pane,
      do:
        Scenic.Scene.put_child(
          scene,
          :base_pane,
          {:set_overlay_open, over_pane(overlay, layout.editor, layout.base_pane)}
        )

    :ok
  end

  defp over_pane(everywhere_or_nowhere, _editor, _pane) when is_boolean(everywhere_or_nowhere),
    do: everywhere_or_nowhere

  defp over_pane(%{x: x, y: y} = rect, editor, pane),
    do: %{rect | x: x - (pane.pin.x - editor.pin.x), y: y - (pane.pin.y - editor.pin.y)}

  defp put_changes(%{assigns: %{state: %{side_mode: :changes} = state}} = scene) do
    model = Quillex.RootScene.Renderizer.changes_pane_model(state)
    Scenic.Scene.put_child(scene, :changes_pane, {:set_model, model})
    show_carried_top(scene, model)
  end

  defp put_changes(scene), do: scene

  # Once all the folders that are open have been read, or the row would move on.
  defp show_carried_top(%{assigns: %{state: %{carried_top: %{} = top} = state}} = scene, model) do
    read? =
      state.vcs
      |> ChangesPaneModel.open_folders()
      |> Enum.all?(&is_map_key(state.tree.folders, &1))

    row = Enum.find(model.rows, &(&1.id in [top.path, {:unstaged, top.path}]))

    if read? and row != nil do
      Scenic.Scene.put_child(scene, :changes_pane, {:show_at, row.id, top.below})
      assign(scene, state: %{state | carried_top: nil})
    else
      scene
    end
  end

  defp show_carried_top(scene, _model), do: scene

  # New menus shut an open Select under the pointer, so only when they differ.
  defp replace_menus(scene, old_state) do
    alias Quillex.RootScene.Renderizer
    menus = Renderizer.build_menus(scene.assigns.state)

    if menus != Renderizer.build_menus(old_state),
      do: Scenic.Scene.put_child(scene, :icon_menu, {:update_menus, menus})
  end

  # The navigator is a process, and another pane in its slot ends it. What the
  # user had opened, selected and scrolled to is kept here for the next one.
  defp remember_file_nav(scene, %{side_mode: :files, show_file_nav: true} = state, %{
         side_mode: side_mode
       })
       when side_mode != :files do
    {:ok, [tree]} = Scenic.Scene.fetch_child(scene, :file_nav)
    {state.file_nav_path || File.cwd!(), tree}
  end

  defp remember_file_nav(_scene, state, _view), do: state.file_nav_memory

  # Back on screen, or closed by the user: what was kept has served.
  defp forget_file_nav(%{assigns: %{state: %{side_mode: :files} = state}} = scene),
    do: assign(scene, state: %{state | file_nav_memory: nil})

  defp forget_file_nav(scene), do: scene

  # Hand the keyboard to exactly one pane.
  #
  # Both halves matter and both used to be done by hand at each call site: the
  # winner is told to focus, the loser is told to blur, AND the state records
  # who won — because the renderizer rebuilds the buffer pane from that state,
  # and a rebuild that disagrees hands the keyboard back to a pane that was
  # supposed to have let go of it.
  #
  # Asked for a document that is out of sight, it goes to what can be seen, and
  # to the document when that is on the screen again.
  defp grant_keyboard(%{assigns: %{state: %{compare: compare}}} = scene, :buffer)
       when is_covering(compare) do
    scene = give_keyboard(scene, if(compare == :base_only, do: :base_pane, else: :side_pane))
    # Lifts what a menu or a dialog left on the base; the document's own stays.
    gate_editors(scene, false)
    assign(scene, state: %{scene.assigns.state | keyboard_due?: true})
  end

  defp grant_keyboard(scene, owner)
       when owner in [:buffer, :base_pane, :side_pane, :commit_box, :bisect_pane, :search_bar] do
    scene = give_keyboard(scene, owner)
    assign(scene, state: %{scene.assigns.state | keyboard_due?: false})
  end

  @keyboard_children %{
    buffer: :buffer_pane,
    base_pane: :base_pane,
    commit_box: :commit_box,
    bisect_pane: :bisect_pane,
    search_bar: :search_bar
  }

  defp give_keyboard(scene, owner) do
    state = scene.assigns.state
    children = Map.put(@keyboard_children, :side_pane, side_pane_id(state))
    {winner, losers} = Map.pop!(children, owner)

    # The find bar STAYS on screen when the document is clicked — it is not
    # thrown away by a click — but it must let go of the keyboard. One that is
    # not on screen is nobody to tell, and the same goes for the side pane.
    for {_owner, id} <- losers, do: Scenic.Scene.put_child(scene, id, :blur)

    # Owning a document and retaining an overlay gate are contradictory: the
    # gate is a second, independent lock on the editor's key handling. In
    # particular, opening a file from the navigator comes through this path; a
    # stale menu/modal gate otherwise leaves wheel and pointer input blocked on
    # the newly opened document despite its focus flag. The find bar is over
    # the document, and its clicks are its own.
    case owner do
      sidebar when sidebar in [:side_pane, :commit_box, :bisect_pane] ->
        :ok

      :search_bar ->
        gate_editors(scene, Quillex.RootScene.Renderizer.search_bar_overlay_rect(state))

      _document ->
        gate_editors(scene, false)
    end

    Scenic.Scene.put_child(scene, winner, :focus)
    assign(scene, state: %{state | keyboard_owner: owner})
  end

  defp do_show_search_bar(scene, old_state, initial_query, initial_position, replace_mode) do
    new_state = %{
      old_state
      | show_search_bar: true,
        search_query: initial_query,
        show_replace: replace_mode,
        keyboard_owner: :search_bar
    }

    # Blur the buffer pane BEFORE re-rendering. Showing the search bar
    # changes the layout, which recreates the pane — and the OUTGOING
    # instance stays alive, and focused, for a short window afterwards.
    # Blurring after the render leaves that dying instance eligible for
    # keystrokes, so the first characters of a search query get inserted
    # into the document (observed corrupting line 1 of an open file).
    blur_editors(scene)

    # The find bar takes the keyboard from the tree too (QA B-093).
    if side_pane_open?(old_state),
      do: Scenic.Scene.put_child(scene, side_pane_id(old_state), :blur)

    # Belt and braces: mark that an overlay owns the keyboard. Focus is
    # granted/revoked by async messages, so blur alone leaves a window; the
    # overlay flag gates key input independently of the focus flag.
    #
    # The bar's RECTANGLE, not a blanket `true`. Told `true`, the pane drops
    # every click as "meant for the overlay" — and since the bar no longer
    # closes when the document is clicked, that left no way to get the
    # keyboard back at all.
    gate_editors(scene, Quillex.RootScene.Renderizer.search_bar_overlay_rect(new_state))

    # Reuse existing graph to preserve component PIDs and avoid race conditions
    new_graph =
      Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, new_state)

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: new_graph)
      |> push_graph(new_graph)

    # Belt-and-braces: the freshly created pane is built unfocused, but say
    # so explicitly in case it was created before this state landed.
    blur_editors(new_scene)

    # Ctrl+F over an open replace bar drops replace mode here, and with it
    # the row's frame and its share of the document's input gate. The bar
    # must drop the row too, or a click on the still-drawn replacement field
    # falls through to the document and the next key edits the file.
    if old_state.show_search_bar and old_state.show_replace and not replace_mode do
      Scenic.Scene.put_child(new_scene, :search_bar, :disable_replace_mode)
    end

    # A new bar is born focused; one already open (the document was clicked)
    # has to be told, or the keys typed next reach nobody.
    Scenic.Scene.put_child(new_scene, :search_bar, :focus)

    # If we have an initial query, perform search
    if String.length(initial_query) > 0 do
      Scenic.Scene.put_child(new_scene, :search_bar, {:set_query, initial_query})

      action =
        if initial_position,
          do: {:search_at, initial_query, [], initial_position},
          else: {:search, initial_query}

      Scenic.Scene.put_child(new_scene, :buffer_pane, {:action, action})
    end

    {:noreply, new_scene}
  end

  # Hides the search bar and clears search state.
  defp hide_search_bar(scene) do
    new_state = %{
      scene.assigns.state
      | show_search_bar: false,
        show_replace: false,
        search_query: "",
        search_replace_query: "",
        search_focused_field: :search,
        search_current_match: 0,
        search_total_matches: 0,
        keyboard_owner: :buffer
    }

    # Clear search in TextField
    Scenic.Scene.put_child(scene, :buffer_pane, {:action, :clear_search})

    # Reuse existing graph to preserve component PIDs and avoid race conditions
    old_state = scene.assigns.state

    new_graph =
      Quillex.RootScene.Renderizer.render(scene.assigns.graph, scene, old_state, new_state)

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: new_graph)
      |> push_graph(new_graph)

    # The overlay is gone: release the keyboard gate, then refocus.
    gate_editors(new_scene, false)

    {:noreply, grant_keyboard(new_scene, :buffer)}
  end

  # Performs search and updates state.
  defp perform_search(scene, query, state) do
    Scenic.Scene.put_child(scene, :buffer_pane, {:action, {:search, query, state.search_opts}})

    new_scene = scene |> assign(state: state)
    {:noreply, new_scene}
  end

  # ===========================================================================
  # Private Helpers - File Picker
  # ===========================================================================

  # The folder the pickers open in: the working directory, as before. Once the
  # project folder is deleted under the editor (a removed worktree) the OS has
  # no working directory to give, and `File.cwd!()` raised in Save As, the very
  # gesture that rescues the unsaved work: the root scene crash-looped and the
  # window went with every buffer (QA B-333). The nearest folder that still
  # exists above the project stands in.
  defp picker_root(state) do
    case File.cwd() do
      {:ok, cwd} -> cwd
      {:error, _reason} -> nearest_existing_dir(state.file_nav_path)
    end
  end

  defp nearest_existing_dir(path) do
    parent = Path.dirname(path)

    if File.dir?(path) or parent == path,
      do: path,
      else: nearest_existing_dir(parent)
  end

  # Shows the file picker modal (for opening files).
  defp show_file_picker(%{assigns: %{state: state}} = scene) when is_confirm_dialog_up(state),
    do: {:noreply, scene}

  defp show_file_picker(scene) do
    new_state = %{scene.assigns.state | show_file_picker: true}
    project_root = picker_root(new_state)

    # Add the file picker component to the graph
    graph =
      scene.assigns.graph
      |> ScenicWidgets.FilePicker.add_to_graph(
        %{
          frame: new_state.frame,
          start_path: project_root,
          project_root: project_root,
          home_path: System.user_home!(),
          mode: :open,
          theme: dialog_theme(new_state)
        },
        id: :file_picker
      )

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: graph)
      |> push_graph(graph)

    # Blur the buffer pane so keystrokes go to FilePicker, not TextField
    blur_editors(new_scene)
    gate_editors(new_scene, true)
    new_scene = clear_hover_under_modal(new_scene)

    {:noreply, new_scene}
  end

  # Shows the file picker modal in save mode (for saving files).
  # Ctrl+Shift+S queued behind a Ctrl+W still names the buffer that has just
  # closed (its :radix_buffers snapshot has not reached this scene yet): no
  # dialog for it. One would be bound to a buffer that is gone, and its Save
  # onto an existing name crashed this scene (QA B-321, as B-320). Nor over a
  # dialog: the prompts' own Save hands its buffer to the 2-arity (QA B-323).
  defp show_file_picker_save(%{assigns: %{state: state}} = scene)
       when is_confirm_dialog_up(state),
       do: {:noreply, scene}

  defp show_file_picker_save(%{assigns: %{state: %{active_buf: %{uuid: _} = buf_ref}}} = scene) do
    case Quillex.Buffer.Process.fetch_buf(buf_ref) do
      {:error, :not_found} -> {:noreply, scene}
      {:ok, _buf} -> show_file_picker_save(scene, buf_ref)
    end
  end

  defp show_file_picker_save(scene),
    do: show_file_picker_save(scene, scene.assigns.state.active_buf)

  defp show_file_picker_save(scene, buf_ref_to_save, kept_path \\ nil) do
    # The dialog holds the keyboard, as Go to Line and the finder do: a
    # re-render must not hand it to the find bar or to the document under the
    # modal, and the root's side-pane chords must stop.
    new_state = %{
      scene.assigns.state
      | show_file_picker: true,
        save_as_buf: buf_ref_to_save,
        keyboard_owner: :file_picker
    }

    project_root = picker_root(new_state)

    # Get the saved buffer's name as default filename
    default_filename =
      case buf_ref_to_save do
        nil ->
          "untitled.txt"

        buf_ref ->
          case Quillex.Buffer.Process.fetch_buf(buf_ref) do
            {:ok, buf} ->
              case buf.source do
                %{filepath: file_path} when is_binary(file_path) ->
                  # If buffer has a file path, use its basename
                  Path.basename(file_path)

                _ ->
                  # Otherwise use buffer name or default
                  buf.name || "untitled.txt"
              end

            _ ->
              "untitled.txt"
          end
      end

    # Back from "Replace it?" with Cancel: the same folder and the typed name.
    {start_path, default_filename} =
      if kept_path,
        do: {Path.dirname(kept_path), Path.basename(kept_path)},
        else: {project_root, default_filename}

    # Add the file picker component in save mode. The close prompt's Save can
    # open it while a Save As picker is already up (Ctrl+W under it): replace
    # that one, or two pickers race to save, the hidden one under its own
    # name (QA B-312).
    graph =
      scene.assigns.graph
      |> Scenic.Graph.delete(:file_picker)
      |> ScenicWidgets.FilePicker.add_to_graph(
        %{
          frame: new_state.frame,
          start_path: start_path,
          project_root: project_root,
          home_path: System.user_home!(),
          mode: :save,
          filename: default_filename,
          font: Quillex.GUI.Theme.editor_font(14),
          theme: dialog_theme(new_state)
        },
        id: :file_picker
      )

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: graph)
      |> push_graph(graph)

    # IMPORTANT: Blur the buffer pane so keystrokes go to FilePicker, not TextField
    blur_editors(new_scene)
    gate_editors(new_scene, true)
    new_scene = clear_hover_under_modal(new_scene)

    # The tree and the find bar keep their own key requests: left focused, they
    # took the name box's arrows, Enter and letters as well.
    if side_pane_open?(new_state),
      do: Scenic.Scene.put_child(new_scene, side_pane_id(new_state), :blur)

    if new_state.show_search_bar, do: Scenic.Scene.put_child(new_scene, :search_bar, :blur)

    # The bar reads Esc itself, focused or not, and so does the name box. The
    # root's own guard below (B-216) hung on which of the two casts landed
    # first; marked as covered, the bar leaves this Esc alone (QA B-262).
    put_search_bar_overlay(new_scene, true)

    {:noreply, new_scene}
  end

  # Hides the file picker modal and optionally opens a file.
  # Cancelling a Save As that a tab-menu batch asked for stops the batch too.
  defp hide_file_picker(scene, file_path \\ nil) do
    new_state = %{
      scene.assigns.state
      | show_file_picker: false,
        close_after_save_as: nil,
        save_as_buf: nil,
        pending_tab_context_close: []
    }

    # Remove the file picker from the graph
    graph =
      scene.assigns.graph
      |> Scenic.Graph.delete(:file_picker)

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: graph)
      |> push_graph(graph)

    # Refocus the buffer pane, taking the keyboard off the tree or the find
    # bar as well (QA B-092)
    new_scene = grant_keyboard(new_scene, :buffer)
    put_search_bar_overlay(new_scene, false)

    # If a file was selected, open it
    if file_path do
      open_file(new_scene, file_path)
    else
      {:noreply, new_scene}
    end
  end

  # Hides the file picker modal and saves the current buffer to the specified path.
  defp hide_file_picker_and_save(scene, file_path) do
    new_state = %{scene.assigns.state | show_file_picker: false}

    # Remove the file picker from the graph
    graph =
      scene.assigns.graph
      |> Scenic.Graph.delete(:file_picker)

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: graph)
      |> push_graph(graph)

    gate_editors(new_scene, false)
    put_search_bar_overlay(new_scene, false)

    # Save the current buffer to the specified path
    save_buffer_as(new_scene, file_path)
  end

  # ===========================================================================
  # Private Helpers - Unsaved Changes Prompt
  # ===========================================================================

  # Try to close a specific buffer. If it has unsaved changes, show the
  # Save/Discard/Cancel dialog and wait for a response before acting.
  # Clean buffers are closed immediately (no dialog shown).
  #
  # The close decision needs the authoritative dirty? flag. The :radix_buffers
  # snapshot keeps scene Refs fresh via edge-casts, but those hop through
  # two mailboxes (Buffer.Process → BufferManager → publish) — a synchronous
  # fresh-read from Buffer.Process is the race-free authority for a decision
  # as consequential as discarding a buffer.
  #
  # A buffer whose process is gone is already closed: the close is on its way
  # to this scene as the next :radix_buffers snapshot, and key events queued
  # before it (Ctrl+W tapped again) still name the old active buffer (QA B-317).
  # Likewise a close while the prompt is up: the dialog takes the keyboard only
  # once it has started, and a second one would stack on it (QA B-318).
  defp try_close_buffer(%{assigns: %{state: %{show_unsaved_prompt: true}}} = scene, _buf_ref),
    do: {:noreply, scene}

  defp try_close_buffer(scene, %Quillex.Buffer.Ref{} = buf_ref) do
    case Quillex.Buffer.Process.fetch_buf(buf_ref) do
      {:error, :not_found} ->
        {:noreply, scene}

      {:ok, buf_state} ->
        close_or_prompt(scene, Quillex.Buffer.Ref.generate(buf_state))
    end
  end

  defp close_or_prompt(scene, fresh_buf_ref) do
    case decide_close(scene.assigns.state, fresh_buf_ref) do
      :noop ->
        {:noreply, scene}

      {:close, br} ->
        handle_cast({:action, {:close_buffer, br}}, scene)

      {:show_prompt, br, _new_state} ->
        show_unsaved_prompt(scene, br)
    end
  end

  # Try to close the currently active buffer.
  # Returns {:noreply, scene} if there is no active buffer.
  defp try_close_active_buffer(scene) do
    case scene.assigns.state.active_buf do
      nil -> {:noreply, scene}
      buf_ref -> try_close_buffer(scene, buf_ref)
    end
  end

  # Fresh-read the Ref from Buffer.Process. The authoritative dirty? flag
  # lives in the buffer's own GenServer state — the copy in scene.assigns is a
  # cached snapshot from the last time RootScene actively applied an action.
  defp refresh_buf_ref(%Quillex.Buffer.Ref{} = buf_ref) do
    {:ok, buf_state} = Quillex.Buffer.Process.fetch_buf(buf_ref)
    Quillex.Buffer.Ref.generate(buf_state)
  end

  @doc false
  # Pure decision function for the close-buffer workflow. Public so unit tests
  # can exercise it without a live Scenic.Scene.
  #
  #   nil                       → :noop (nothing to close)
  #   dirty?, or deleted-on-disk → {:show_prompt, buf_ref, new_state}
  #   anything else              → {:close, buf_ref}
  #
  # Both prompt cases are the same question — "this content is not on disk,
  # do you want it?" — so they get one dialog, never two stacked on top of
  # each other. `Quillex.Buffer.unsaved?/1` is the single definition of which
  # buffers that covers; the quit path uses it too.
  def decide_close(%Quillex.RootScene.State{} = state, active_buf) do
    case active_buf do
      nil ->
        :noop

      %Quillex.Buffer.Ref{} = buf_ref ->
        if Quillex.Buffer.unsaved?(buf_ref) do
          new_state = %{state | show_unsaved_prompt: true, pending_close_buf_ref: buf_ref}
          {:show_prompt, buf_ref, new_state}
        else
          {:close, buf_ref}
        end
    end
  end

  # Show the "Unsaved Changes" confirmation dialog.
  # Stores the pending buf_ref in state so the dialog response handlers can
  # retrieve it. Blurs the buffer pane so keystrokes (s/d/Escape) reach the
  # dialog component rather than the editor.
  defp show_unsaved_prompt(scene, buf_ref) do
    state = scene.assigns.state
    buf_name = buf_ref.name || "untitled"
    new_state = %{state | show_unsaved_prompt: true, pending_close_buf_ref: buf_ref}

    graph =
      scene.assigns.graph
      |> ScenicWidgets.ConfirmDialog.add_to_graph(
        %{
          frame: new_state.frame,
          theme: dialog_theme(new_state),
          title: "Unsaved Changes",
          message: unsaved_prompt_message(buf_ref, buf_name),
          buttons: [{:save, "Save"}, {:discard, "Discard"}, {:cancel, "Cancel"}],
          default: :save
        },
        id: :unsaved_prompt
      )

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: graph)
      |> push_graph(graph)

    # Blur the buffer pane so keystrokes go to the dialog, not the editor, and
    # gate it so a click on a button does not also land in the document under
    # it (QA B-097, as B-038's Delete prompt).
    blur_editors(new_scene)
    gate_editors(new_scene, true)
    new_scene = clear_hover_under_modal(new_scene)

    {:noreply, new_scene}
  end

  # A file deleted underneath us wins the wording even when the buffer is also
  # dirty: it is the more alarming half of the story and it already implies the
  # other one — nothing here is on disk. "Save" means writing the file back out
  # at the path it used to live at, which is exactly the escape hatch you want
  # when the buffer is the last copy in existence.
  defp unsaved_prompt_message(%Quillex.Buffer.Ref{external_change: :deleted}, buf_name) do
    "\"#{ScenicWidgets.DisplayText.visible(buf_name)}\" was deleted on disk.\n\n" <>
      "This buffer is the only remaining copy of its contents. " <>
      "Save it back to disk before closing?"
  end

  defp unsaved_prompt_message(%Quillex.Buffer.Ref{}, buf_name) do
    "Save changes to \"#{ScenicWidgets.DisplayText.visible(buf_name)}\" before closing?"
  end

  # Marks the deleted-on-disk entries in the quit prompt's buffer list.
  defp deleted_note(%{external_change: :deleted}), do: "  (deleted on disk)"
  defp deleted_note(%{}), do: ""

  # Hide the "Unsaved Changes" dialog and restore focus to the buffer pane.
  # Returns the new scene directly (not {:noreply, scene}) so callers can
  # continue processing — e.g. save the buffer and then close it in sequence.
  defp hide_unsaved_prompt(scene) do
    new_state = %{scene.assigns.state | show_unsaved_prompt: false, pending_close_buf_ref: nil}

    graph =
      scene.assigns.graph
      |> Scenic.Graph.delete(:unsaved_prompt)

    new_scene =
      scene
      |> assign(state: new_state)
      |> assign(graph: graph)
      |> push_graph(graph)

    # Refocus the buffer pane, taking the keyboard off the tree too (QA B-094).
    keyboard_after_prompt(new_scene)
  end

  defp hide_quit_prompt(scene) do
    state = %{scene.assigns.state | show_unsaved_prompt: false, quit_dirty_buffers: []}
    graph = Scenic.Graph.delete(scene.assigns.graph, :quit_prompt)
    new_scene = scene |> assign(state: state) |> assign(graph: graph) |> push_graph(graph)
    keyboard_after_prompt(new_scene)
  end

  # A prompt stacked on the Save As dialog (Ctrl+W or Ctrl+Q behind it) hands
  # the keyboard back to the dialog's name box. Refocusing the document under
  # the modal sent the typed file name into the buffer, and Enter to both
  # (QA B-211).
  defp keyboard_after_prompt(%{assigns: %{state: %{show_file_picker: true}}} = scene) do
    blur_editors(scene)
    gate_editors(scene, true)
    {:ok, [picker | _]} = Scenic.Scene.child(scene, :file_picker)
    send(picker, {:focus_filename, 0})
    scene
  end

  defp keyboard_after_prompt(scene), do: grant_keyboard(scene, :buffer)

  # Saves the current buffer to a new file path.
  # Writes the buffer the picker was opened for, not whichever is active now:
  # Ctrl+N behind the dialog used to make Save write the new, empty one (QA B-209).
  defp save_buffer_as(scene, file_path) do
    case scene.assigns.state.save_as_buf do
      nil ->
        Logger.warning("No active buffer to save")
        {:noreply, scene}

      buf_ref ->
        Logger.info("Saving buffer as: #{file_path}")

        # Use the buffer's save_as action
        result = Quillex.Buffer.save_as(buf_ref, file_path)
        Logger.info("save_as result: #{inspect(result)}")

        case result do
          {:ok, updated_buf} ->
            Logger.info("Successfully saved to: #{file_path}, new name: #{updated_buf.name}")
            saved(buf_ref)
            VcsStore.look_again()

            new_buf_ref = updated_buf.ref

            # Update the buffers list with the new Ref
            old_state = scene.assigns.state

            updated_buffers =
              Enum.map(old_state.buffers, fn b ->
                if b.uuid == buf_ref.uuid, do: new_buf_ref, else: b
              end)

            # Update state with new buffers list and active_buf
            active_buf =
              if match?(%{uuid: uuid} when uuid == buf_ref.uuid, old_state.active_buf),
                do: new_buf_ref,
                else: old_state.active_buf

            new_state = %{
              old_state
              | buffers: updated_buffers,
                active_buf: active_buf,
                close_after_save_as: nil,
                save_as_buf: nil
            }

            # Re-render to update the tab bar with new filename
            new_graph =
              Quillex.RootScene.Renderizer.render(
                scene.assigns.graph,
                scene,
                old_state,
                new_state
              )

            new_scene =
              scene
              |> assign(state: new_state)
              |> assign(graph: new_graph)
              |> push_graph(new_graph)

            # The document takes the keyboard back from the dialog, and from a
            # tree or find bar that held it before.
            new_scene = grant_keyboard(new_scene, :buffer)

            # Save from an Unsaved Changes prompt: the close it asked for, then
            # the rest of the tab-menu batch, if one asked (Q-001).
            if old_state.close_after_save_as == buf_ref.uuid do
              {:noreply, closed_scene} =
                handle_cast({:action, {:close_buffer, new_buf_ref}}, new_scene)

              advance_tab_context_close(closed_scene)
            else
              {:noreply, new_scene}
            end

          # The picker has already gone: give the keyboard back to the
          # document and say why nothing was written, as Ctrl+S does.
          {:error, reason} ->
            Logger.warning("Failed to save file: #{inspect(reason)}")

            state = %{
              scene.assigns.state
              | close_after_save_as: nil,
                save_as_buf: nil,
                pending_tab_context_close: []
            }

            scene = scene |> assign(state: state) |> grant_keyboard(:buffer)
            show_status(scene, save_failed(reason), :error)

          other ->
            Logger.warning("Unexpected save_as result: #{inspect(other)}")
            {:noreply, scene}
        end
    end
  end

  # Opens a file and creates a new buffer for it.
  defp open_file(scene, file_path) do
    Logger.info("Opening file: #{file_path}")

    case Quillex.API.FileAPI.open(file_path) do
      {:ok, %{buffer_ref: _buf_ref, lines: lines, bytes: bytes}} ->
        Logger.info("Opened file with #{lines} lines, #{bytes} bytes")

        # The FileAPI.open already switches to the new buffer and broadcasts
        # the :new_buffer_opened message, so we just need to wait for that
        {:noreply, scene}

      {:error, reason} ->
        Logger.warning("Failed to open file: #{reason}")
        Quillex.RadixCache.ViewStore.show_status(to_string(reason), :warning)
        {:noreply, scene}
    end
  end

  defp ask_to_replace(scene, path) do
    state = scene.assigns.state

    graph =
      scene.assigns.graph
      |> Scenic.Graph.delete(:file_picker)
      |> ScenicWidgets.ConfirmDialog.add_to_graph(
        %{
          frame: state.frame,
          theme: dialog_theme(state),
          title:
            "#{ScenicWidgets.DisplayText.visible(Path.basename(path))} already exists. Replace it?",
          message:
            "Replacing it overwrites the file in #{ScenicWidgets.DisplayText.visible(Path.dirname(path))}.",
          buttons: [{:discard, "Replace"}, {:cancel, "Cancel"}],
          default: :cancel
        },
        id: :save_replace_prompt
      )

    new_state = %{
      state
      | show_file_picker: false,
        show_save_replace_prompt: true,
        pending_save_replace: path
    }

    # The picker already blurred the editor and set its overlay gate; both
    # stay until the prompt is answered.
    {:noreply, scene |> assign(state: new_state, graph: graph) |> push_graph(graph)}
  end

  defp hide_save_replace_prompt(scene) do
    state = %{scene.assigns.state | pending_save_replace: nil, show_save_replace_prompt: false}
    graph = Scenic.Graph.delete(scene.assigns.graph, :save_replace_prompt)
    scene |> assign(state: state, graph: graph) |> push_graph(graph)
  end

  defp save_as_target_open_elsewhere?(%{save_as_buf: nil}, _path), do: false

  defp save_as_target_open_elsewhere?(%{save_as_buf: buf_ref}, path),
    do: Quillex.Buffer.open_elsewhere?(buf_ref, path)

  defp save_as_buffer_path(%{save_as_buf: nil}), do: nil

  defp save_as_buffer_path(%{save_as_buf: buf_ref}) do
    {:ok, buf} = Quillex.Buffer.Process.fetch_buf(buf_ref)

    case buf.source do
      %{filepath: path} when is_binary(path) -> path
      _ -> nil
    end
  end

  defp hide_nav_delete_prompt(scene) do
    state = %{scene.assigns.state | pending_nav_delete: [], show_nav_delete_prompt: false}
    graph = Scenic.Graph.delete(scene.assigns.graph, :nav_delete_prompt)
    new_scene = scene |> assign(state: state, graph: graph) |> push_graph(graph)
    # Through grant_keyboard, not a bare :focus put: the tree had the
    # keyboard (the prompt came from its menu) and must be blurred, or the
    # tree and the document both act on every key.
    grant_keyboard(new_scene, :buffer)
  end

  defp entry_word(1), do: "entry"
  defp entry_word(_count), do: "entries"

  # The Delete prompt names what it deletes, so a right-click that landed on
  # the wrong row is caught before the disk is touched (QA B-010).
  defp delete_targets(paths) do
    names = paths |> Enum.take(3) |> Enum.map_join(", ", &"\"#{delete_target_name(&1)}\"")

    case length(paths) - 3 do
      more when more > 0 -> "#{names} and #{more} more"
      _ -> names
    end
  end

  # Drawn in a dialog message, which breaks lines on \n (QA B-343)
  defp delete_target_name(path) do
    name = ScenicWidgets.DisplayText.visible(Path.basename(path))
    if File.dir?(path), do: name <> "/", else: name
  end

  defp format_nav_error({:destination_exists, path}),
    do: "#{Path.basename(path)} already exists"

  defp format_nav_error({:duplicate_destination, path}),
    do: "two selected entries are both named #{Path.basename(path)}"

  defp format_nav_error({:missing_source, path}), do: "#{Path.basename(path)} no longer exists"
  defp format_nav_error({:invalid_target, path}), do: "#{path} is not a directory"
  defp format_nav_error(:move_into_self), do: "a directory cannot be moved into itself"
  defp format_nav_error(:already_in_target), do: "the selection is already in that directory"

  defp format_nav_error({:move_into_descendant, _source, _target}),
    do: "a directory cannot be moved into its descendant"

  # The OS refused the rename. EINVAL is a folder moved into itself through a
  # symlink the path checks above cannot see (QA B-235).
  defp format_nav_error({:move_failed, source, _target, :einval}),
    do: "#{Path.basename(source)} cannot be moved into itself"

  defp format_nav_error({:move_failed, source, _target, posix}) when is_atom(posix),
    do: "could not move #{Path.basename(source)}: #{:file.format_error(posix)}"

  defp format_nav_error({:rename_failed, source, _destination, posix}) when is_atom(posix),
    do: "could not rename #{Path.basename(source)}: #{:file.format_error(posix)}"

  defp format_nav_error(:empty_name), do: "the name is empty"
  defp format_nav_error(:invalid_name), do: "a name cannot be . or .. or hold a / or \\"

  defp format_nav_error(reason), do: inspect(reason)

  # A delete refused somewhere INSIDE a selected folder names the blocker
  # from that folder down ("box/ro"), not by a bare name the user never
  # selected (QA B-305). A selected entry itself keeps its own name.
  defp delete_blocker_name(path, selected) do
    case Enum.find(selected, &String.starts_with?(path, &1 <> "/")) do
      nil -> Path.basename(path)
      folder -> Path.relative_to(path, Path.dirname(folder))
    end
  end
end
