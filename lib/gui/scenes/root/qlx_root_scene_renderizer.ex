defmodule Quillex.RootScene.Renderizer do
  import Scenic.Primitives, only: [group: 3, line: 3, rect: 3, rrect: 3, text: 3]

  alias Quillex.Utils.FileTree
  alias Quillex.Utils.SideNavThemes
  alias ScenicWidgets.FloatingPanel

  alias ScenicWidgets.Menu.Model.{
    Divider,
    Item,
    Section,
    Select,
    Slider,
    Stepper,
    Toggle
  }

  # Height of the top bar (TabBar + IconMenu)
  @top_bar_height 35

  # Height of the search bar
  # Taken from the component rather than guessed at. The bar owns its own
  # height, and a copy of it here drifts the moment the bar is restyled —
  # leaving the editor's frame carved for a bar of the wrong size.
  @search_bar_height ScenicWidgets.SearchBar.State.bar_height()
  @search_popup_width 480
  @search_popup_margin 12

  # Height of the line above each side of a comparison
  @comparison_header_height 26
  @overview_width 14
  # Of the buttons between the two sides: one or two, the strip is as wide.
  @margin_width 44

  # Height of the transient status notification bar
  @status_bar_height 24

  # Background colours for each severity level
  # Colour lives in Quillex.GUI.Palette — one palette for the editor and every
  # piece of chrome. Nothing in this file names a colour.

  # `_scene` is kept in the signature for API stability (callers pass the scene struct);
  # it is currently unused because rendering is pure graph-state transformation.
  # old_state is nil on init, or the previous state on updates.
  #
  # Z-ORDER STRATEGY:
  # When any component needs recreation that could affect z-order, we delete
  # and recreate ALL components in the correct order (bottom to top):
  #   1. buffer_pane (bottom)
  #   2. status_bar (above buffer, when a notification is active)
  #   3. search_bar (middle, when visible)
  #   4. tab_bar + icon_menu (top - dropdowns render above everything)

  # What a comparison adds is in a group of its own, directly above the buffer
  # pane and there from the start. So a side that comes or goes, which happens
  # with a menu open or a dialog up, is never drawn over them.
  @comparison_layer :comparison_layer

  # The two edges that can be dragged, by a pill on each: the ids of its parts,
  # and what in the state says that it is lit or held.
  @file_nav_pill %{
    group: :file_nav_resize_handle_group,
    handle: :file_nav_resize_handle,
    bubble: :file_nav_resize_bubble,
    arrow: [
      file_nav_resize_arrow_shaft: {{9, 14}, {23, 14}},
      file_nav_resize_arrow_left_up: {{9, 14}, {13, 10}},
      file_nav_resize_arrow_left_down: {{9, 14}, {13, 18}},
      file_nav_resize_arrow_right_up: {{23, 14}, {19, 10}},
      file_nav_resize_arrow_right_down: {{23, 14}, {19, 18}}
    ],
    hovered?: :file_nav_resize_hovered,
    dragging?: :file_nav_resizing
  }
  @split_pill %{
    group: :split_handle_group,
    handle: :split_handle,
    bubble: :split_bubble,
    arrow: [
      split_arrow_shaft: {{9, 14}, {23, 14}},
      split_arrow_left_up: {{9, 14}, {13, 10}},
      split_arrow_left_down: {{9, 14}, {13, 18}},
      split_arrow_right_up: {{23, 14}, {19, 10}},
      split_arrow_right_down: {{23, 14}, {19, 18}}
    ],
    hovered?: :split_hovered,
    dragging?: :split_resizing
  }

  # Guard: no frame means we cannot lay out components yet.  This happens during
  # process startup or in unit-test contexts where a bare state struct (frame: nil)
  # is passed.  Return the graph unchanged so callers don't crash.
  def render(%Scenic.Graph{} = graph, _scene, _old_state, %Quillex.RootScene.State{frame: nil}) do
    graph
  end

  def render(
        %Scenic.Graph{} = graph,
        scene,
        old_state,
        %Quillex.RootScene.State{} = state
      ) do
    layout = editor_layout(state)

    %{
      top_bar: top_bar_frame,
      side_pane: file_nav_frame,
      status_bar: status_bar_frame,
      buffer_pane: actual_buffer_frame
    } = layout

    # Find/Replace floats above the editor. Opening it must not resize or
    # recreate the buffer pane; that old layout transition was a major source
    # of perceived Ctrl+F latency on large documents.
    search_height =
      if state.show_replace,
        do: scaled(@search_bar_height * 2, state),
        else: scaled(@search_bar_height, state)

    search_bar_frame =
      if state.show_search_bar do
        margin = scaled(@search_popup_margin, state)

        FloatingPanel.frame(actual_buffer_frame,
          placement: :top_right,
          margin: margin,
          size: {search_popup_width(actual_buffer_frame, state), search_height}
        )
      else
        nil
      end

    # Check if we need full z-order rebuild
    needs_reorder = needs_reorder?(old_state, state)

    if needs_reorder do
      # Rebuild overlay children for z-order. The buffer pane is not one: it is
      # at the bottom from the first render, and is only ever given another
      # frame.
      #
      # Recreating it opens a window where the outgoing TextField is still
      # alive and focused while the incoming one has not yet registered for
      # input: keystrokes there are lost, or applied to the document by the
      # dying instance (that is how search-bar keystrokes edited the file).
      # The first wheel event after it was lost too. And a sidebar that opened
      # and closed in one breath killed the replacement while it was starting
      # up, with whatever of a comparison lay above it.
      #
      # The side pane is NOT in this list. It is a stable child like the buffer
      # pane: deleting it kills the SideNav process, and with it the expanded
      # folders, the selection and the scroll offset. Because every file
      # operation raises a status message, and a status message appearing or
      # disappearing lands here, recreating the pane meant the navigator
      # collapsed to its roots twice per drag-and-drop — once on the "Moved 2
      # entries" toast, once again when it cleared 8s later. The side pane's
      # frame is carved before the status strip (see the split above), so it is
      # not even geometrically affected by the transition that rebuilds it.
      # The tab bar is NOT in this list either, for the same reason the side
      # pane is not: every file operation raises a status message, a status
      # message appearing or disappearing lands here, and the collapse of the
      # sidebar raises one on top of its own layout change. Two rebuilds
      # arriving in the same breath killed a TabBar mid-init — the second
      # delete landing while the first replacement was still starting up.
      # render_tab_bar/5 already knows how to update a surviving instance in
      # place, and the tab bar cannot be overlapped by anything except the
      # icon-menu dropdown, which IS recreated here and so still lands above
      # it.
      # The find bar floats over the buffer pane, and is re-created only when
      # the chrome is rescaled, or when a sidebar opens: that is added above
      # it. A status message appearing or clearing does neither. Re-creating
      # the bar then wiped the replacement being typed, and handed the next key
      # to the query field, whose text a fresh bar holds selected.
      recreate_search_bar? =
        side_pane_toggled?(old_state, state) or old_state.chrome_zoom != state.chrome_zoom

      # The icons and the cursor label are re-added at the END of the graph,
      # which is ABOVE a modal the root scene added earlier (the file picker,
      # a confirm dialog). With a modal up they stay where they are: a status
      # message clearing under the Open picker drew the File icon above its
      # backdrop, and a click there opened the File menu over the picker
      # (QA B-122).
      #
      # Raised, not re-created: two layout changes in one breath killed the
      # replacement while it was starting up. Only a zoom needs new ones, for
      # another size of type.
      raise_top_bar? = not modal_open?(state)
      zoomed? = old_state != nil and old_state.chrome_zoom != state.chrome_zoom

      graph = Scenic.Graph.delete(graph, :status_bar)

      # The file nav's resize handle takes input too: re-added above the Open
      # picker's backdrop, a drag on it resized the tree under the modal
      # (QA B-127). It stays put with the icons while a modal is up.
      graph =
        if raise_top_bar?,
          do: Scenic.Graph.delete(graph, :file_nav_resize_handle_group),
          else: graph

      graph =
        if raise_top_bar? and zoomed?,
          do:
            graph
            |> Scenic.Graph.delete(:cursor_pos_label)
            |> Scenic.Graph.delete(:icon_menu),
          else: graph

      # The bar about to be re-created says where its carets are, so a zoom
      # step moves nothing but sizes (QA B-163). Not the hot path: a zoom or
      # a pane geometry change, never a keystroke.
      search_bar_carets =
        if recreate_search_bar? and search_bar_open?(old_state),
          do: fetch_search_bar_carets(scene),
          else: %{}

      graph =
        if recreate_search_bar?, do: Scenic.Graph.delete(graph, :search_bar), else: graph

      apply_buffer_pane_settings(scene, old_state, state, actual_buffer_frame)

      graph =
        if old_state == nil do
          graph
          |> do_create_buffer_pane(state, actual_buffer_frame)
          |> group(fn graph -> graph end, id: @comparison_layer)
        else
          move_component(graph, :buffer_pane, actual_buffer_frame)
        end
        |> render_comparison(scene, old_state, state, layout)

      apply_file_nav_frame(scene, old_state, state, file_nav_frame)
      apply_theme(scene, old_state, state)

      graph
      |> maybe_update_file_nav(state, file_nav_frame)
      |> maybe_move_side_pane(old_state, state, file_nav_frame)
      |> render_commit_box(scene, state, layout.commit_box)
      |> render_bisect_pane(scene, state, layout.bisect_pane)
      |> maybe_create_status_bar(state, status_bar_frame)
      |> then(fn graph ->
        if recreate_search_bar?,
          do:
            maybe_create_search_bar(graph, state, search_bar_frame,
              query_selected: not search_bar_open?(old_state),
              carets: search_bar_carets
            ),
          else: maybe_update_search_bar(graph, scene, state, search_bar_frame)
      end)
      |> update_base_picker(scene, old_state, state)
      |> then(fn graph ->
        if raise_top_bar?,
          do:
            graph
            |> maybe_create_file_nav_resize_handle(state, file_nav_frame)
            |> raise_component(:cursor_pos_label)
            |> raise_component(:icon_menu),
          else: graph
      end)
      |> render_top_bar(scene, old_state, state, top_bar_frame)
    else
      # Incremental updates - z-order preserved
      apply_buffer_pane_settings(scene, old_state, state, actual_buffer_frame)
      apply_file_nav_frame(scene, old_state, state, file_nav_frame)
      apply_theme(scene, old_state, state)

      # A bar opened here (Ctrl+F, Ctrl+H) is added at the END of the graph,
      # which paints it over the icon menu's dropdowns: the top rows of the
      # File, Edit and View menus were hidden under it (QA B-124). The icons
      # are raised above it, as the z-order path does; never above a modal
      # (QA B-122).
      raise_icons? =
        search_bar_frame != nil and Scenic.Graph.get(graph, :search_bar) == [] and
          not modal_open?(state)

      graph
      |> move_component(:buffer_pane, actual_buffer_frame)
      |> render_comparison(scene, old_state, state, layout)
      |> maybe_update_file_nav(state, file_nav_frame)
      |> maybe_move_side_pane(old_state, state, file_nav_frame)
      |> render_commit_box(scene, state, layout.commit_box)
      |> render_bisect_pane(scene, state, layout.bisect_pane)
      |> maybe_update_status_bar(state, status_bar_frame)
      |> maybe_update_search_bar(scene, state, search_bar_frame)
      |> update_base_picker(scene, old_state, state)
      |> maybe_update_file_nav_resize_handle(state, file_nav_frame)
      |> then(&if(raise_icons?, do: raise_component(&1, :icon_menu), else: &1))
      |> render_top_bar(scene, old_state, state, top_bar_frame)
    end
  end

  @doc """
  Where everything around and in the editor area is, from the state alone:
  nil for what is not on screen. While a file is compared the editor area holds
  two sides, each a header and a pane, and `buffer_pane` is the right one; what
  covers a side that has no text is at `cover`.
  """
  def editor_layout(state) do
    # Split frame: top bar and everything else below
    [top_bar, below] = Widgex.Frame.v_split(state.frame, px: scaled(@top_bar_height, state))

    # The sidebar slot holds one pane at a time; all share file_nav_width.
    {side_pane, content} =
      if side_pane_open?(state),
        do: below |> Widgex.Frame.h_split(px: state.file_nav_width) |> List.to_tuple(),
        else: {nil, below}

    # A status message takes a thin bar from the bottom of the content area
    {editor, status_bar} =
      if state.status_message do
        height = content.size.height - scaled(@status_bar_height, state)
        content |> Widgex.Frame.v_split(px: height) |> List.to_tuple()
      else
        {content, nil}
      end

    # A bisect has the upper half: the lower has what the commit changed.
    {bisect_pane, side_pane} =
      if bisect_pane?(state),
        do:
          side_pane |> Widgex.Frame.v_split(px: div(side_pane.size.height, 2)) |> List.to_tuple(),
        else: {nil, side_pane}

    {side_pane, commit_box} =
      if commit_box?(state),
        do: split_off_commit_box(side_pane, changes_pane_theme(state)),
        else: {side_pane, nil}

    %{
      top_bar: top_bar,
      side_pane: side_pane,
      bisect_pane: bisect_pane,
      commit_box: commit_box,
      status_bar: status_bar,
      editor: editor
    }
    |> Map.merge(
      editor_sides(
        state.compare,
        editor,
        state.diff_split,
        scaled(@comparison_header_height, state),
        scaled(@overview_width, state),
        if(margin_actions(state) == [], do: 0, else: scaled(@margin_width, state))
      )
    )
  end

  @doc "Is there a box to commit from, at the foot of the list of changes?"
  def commit_box?(state),
    do: state.side_mode == :changes and state.vcs.active? and state.vcs.staging != nil

  @doc "Is the panel of a bisect there, over the list of changes?"
  def bisect_pane?(state),
    do:
      state.side_mode == :changes and state.vcs.active? and state.bisect.panel? and
        state.bisect.session != nil

  # In a window too low for both the list keeps a third.
  defp split_off_commit_box(slot, theme) do
    list = slot.size.height - Quillex.GUI.CommitBox.height(theme)
    slot |> Widgex.Frame.v_split(px: max(list, div(slot.size.height, 3))) |> List.to_tuple()
  end

  @no_sides %{
    base_pane: nil,
    base_header: nil,
    working_header: nil,
    margin: nil,
    overview: nil,
    cover: nil
  }

  defp editor_sides(:off, editor, _split, _header, _strip, _margin),
    do: Map.put(@no_sides, :buffer_pane, editor)

  # What stands beside the two sides or between them is taken off first: the
  # left one has `split` thousandths of the rest.
  defp editor_sides(compare, editor, split, header, strip, margin) do
    strip = if compare == :both, do: strip, else: 0
    left = left_width(trunc(editor.size.width) - strip - margin, split)
    [headers, panes] = Widgex.Frame.v_split(editor, px: header)
    [base_header, working_header] = Widgex.Frame.h_split(headers, px: left)
    [base_pane, buffer_pane] = Widgex.Frame.h_split(panes, px: left)

    sides = %{
      base_pane: base_pane,
      buffer_pane: buffer_pane,
      base_header: base_header,
      working_header: working_header,
      margin: nil,
      overview: nil,
      cover: nil
    }

    case compare do
      :both ->
        [buffer_pane, overview] =
          Widgex.Frame.h_split(buffer_pane, px: buffer_pane.size.width - strip)

        {margin, buffer_pane} =
          if margin == 0,
            do: {nil, buffer_pane},
            else: buffer_pane |> Widgex.Frame.h_split(px: margin) |> List.to_tuple()

        %{sides | buffer_pane: buffer_pane, margin: margin, overview: overview}

      :base_only ->
        %{sides | cover: buffer_pane}

      {:message, _} ->
        Map.merge(@no_sides, %{buffer_pane: buffer_pane, cover: editor})
    end
  end

  # Neither side is ever narrower than this, unless there is no room for two.
  @side_min_width 160

  defp left_width(both, split) do
    least = min(@side_min_width, div(both, 2))
    (both * split) |> div(1000) |> max(least) |> min(both - least)
  end

  @doc """
  The left side's share of a comparison, in thousandths, that puts the
  partition at `x` of the window.
  """
  def split_at(state, x) do
    %{editor: editor, base_pane: left, buffer_pane: right} = editor_layout(state)
    range = Quillex.RadixCache.ViewStore.diff_split_range()
    between = right.pin.x - left.pin.x - left.size.width
    share = (x - between / 2 - editor.pin.x) * 1000 / (left.size.width + right.size.width)
    share |> round() |> max(range.first) |> min(range.last)
  end

  # Push changed editor settings into the LIVE buffer pane instead of
  # rebuilding it. Keeping the component's process alive keeps its input
  # registration, focus and cursor — a recreation drops input that arrives
  # while the old instance is dying (a character can vanish if you type
  # while toggling a setting).
  #
  # During a divider drag, moving the existing pane primitive gives immediate
  # elastic feedback and the viewport clips its right edge. Reframing the
  # TextField on every pointer sample would invalidate word wrapping and
  # rebuild the entire wrapped projection dozens of times per second. Commit
  # the actual child frame once, on mouse-up. Side by side nothing is wrapped,
  # and a pane that was only moved would lie over the other one.
  defp apply_buffer_pane_settings(_scene, nil, _state, _frame), do: :ok

  defp apply_buffer_pane_settings(scene, old_state, state, frame) do
    settings = buffer_pane_settings(state, frame)
    old_settings = buffer_pane_settings(old_state, editor_layout(old_state).buffer_pane)

    dragging? = state.file_nav_resizing and state.compare == :off
    dropped? = old_state.file_nav_resizing and not state.file_nav_resizing

    # The fold level is sent with the rest and is no reason to send them: the
    # pane is where it was chosen.
    changed? = Map.delete(settings, :fold_level) != Map.delete(old_settings, :fold_level)

    if (changed? or dropped?) and not dragging?,
      do: Scenic.Scene.put_child(scene, :buffer_pane, {:update_settings, settings})

    :ok
  end

  # The keys that move between changes are this program's while it compares.
  @comparison_keys for key <- [:key_down, :key_up, :key_pagedown, :key_pageup], do: {key, [:alt]}

  # What both text panes have in common, and what a live one can be given.
  defp text_pane_settings(state, frame) do
    %{
      frame: frame,
      colors: Quillex.GUI.Palette.text_field_colors(palette(state)),
      # Blame stands beside them.
      show_line_numbers: state.show_line_numbers or state.vcs.blame.pane != nil,
      show_matching_brace: state.show_matching_brace,
      highlight_current_line: state.highlight_current_line,
      highlight_current_column: state.highlight_current_column,
      auto_indent: state.auto_indent,
      tab_width: state.tab_width,
      fold_level: state.fold_level,
      gutter_menu_theme: icon_menu_theme(state),
      highlight_styles: highlight_styles(state),
      font: Quillex.GUI.Theme.editor_font(state.text_size),
      decoration_styles: Quillex.GUI.Palette.decoration_styles(palette(state)),
      annotation_styles: Quillex.GUI.Palette.annotation_styles(palette(state))
    }
  end

  # Side by side, a line must be one row on each side, or they are not level.
  defp buffer_pane_settings(state, frame) do
    alone? = state.compare == :off

    Map.merge(text_pane_settings(state, frame), %{
      wrap_mode: if(state.word_wrap and alone?, do: :word, else: :none),
      folding: alone?,
      scroll_link: not alone?,
      # Another revision's text is not to be changed.
      read_only: (state.compare == :both and not working_copy?(state)) or revision_alone?(state),
      host_keys: if(state.vcs.active?, do: @comparison_keys, else: [])
    })
  end

  @doc "Is it the working copy that is compared, or will be: not a revision, nor the index?"
  def working_copy?(%{vcs: vcs, diff: diff}),
    do: vcs.comparison.target == :working_copy and diff.target in [nil, :working_copy]

  # F3 is Find Next, and what is found is always in the working copy.
  @base_pane_keys [{:key_f3, []}, {:key_f3, [:shift]} | @comparison_keys]

  defp base_pane_settings(state, frame) do
    Map.merge(text_pane_settings(state, frame), %{
      wrap_mode: :none,
      folding: false,
      scroll_link: true,
      host_keys: @base_pane_keys
    })
  end

  # ── What to compare against ───────────────────────────────────────────────

  @doc "The dialog that asks for one side of the comparison, drawn over everything there is."
  def add_base_picker(graph, state) do
    frame = base_picker_frame(state)

    group(
      graph,
      fn graph ->
        graph
        # Takes every click that is not on the dialog; the scene closes it.
        |> rect(state.frame.size.box,
          id: :base_picker_backdrop,
          fill: {0, 0, 0, 90},
          input: [:cursor_button]
        )
        |> ScenicWidgets.RowPane.add_to_graph(
          %{
            id: :base_picker,
            frame: frame,
            model: base_picker_model(state),
            theme: changes_pane_theme(state),
            focused: true,
            filter_text: state.vcs_picker.filter
          },
          id: :base_picker,
          translate: frame.pin.point
        )
      end,
      id: :base_picker_dialog
    )
  end

  @doc "What the dialog lists now."
  def base_picker_model(%{vcs_picker: %{side: side}} = state) when side in [:command, :prepare],
    do: Quillex.GUI.BisectCommandModel.build(state.vcs_picker, mix?: mix?(state))

  def base_picker_model(state) do
    Quillex.GUI.BasePickerModel.build(state.vcs, state.vcs_picker,
      now: DateTime.utc_now(),
      refused: state.bisect.refused
    )
  end

  defp mix?(%{vcs: %{repo: %{root: root}}}), do: File.exists?(Path.join(root, "mix.exs"))

  defp base_picker_frame(state) do
    %{width: width, height: height} = state.frame.size
    w = min(scaled(700, state), width - 2 * scaled(20, state))
    h = min(scaled(560, state), height - 2 * scaled(45, state))
    Widgex.Frame.new(pin: {round((width - w) / 2), scaled(45, state)}, size: {w, h})
  end

  # The window or the theme changed under the open dialog.
  defp update_base_picker(
         graph,
         scene,
         %{vcs_picker: %{}} = old_state,
         %{vcs_picker: %{}} = state
       ) do
    frame = base_picker_frame(state)

    if base_picker_frame(old_state) != frame,
      do: Scenic.Scene.put_child(scene, :base_picker, {:update_frame, frame})

    if changes_pane_theme(old_state) != changes_pane_theme(state),
      do: Scenic.Scene.put_child(scene, :base_picker, {:set_theme, changes_pane_theme(state)})

    graph
    |> Scenic.Graph.modify(:base_picker_backdrop, &rect(&1, state.frame.size.box, []))
    |> move_component(:base_picker, frame)
  end

  defp update_base_picker(graph, _scene, _old_state, _state), do: graph

  # ── A comparison ──────────────────────────────────────────────────────────

  defp render_comparison(graph, scene, old_state, state, layout) do
    graph
    |> render_side_header(scene, :base_header, :base, state, layout.base_header)
    |> render_side_header(scene, :working_header, :working, state, layout.working_header)
    |> render_base_pane(scene, old_state, state, layout.base_pane)
    |> render_margin(scene, state, layout.margin)
    |> render_overview(scene, state, layout.overview)
    |> render_cover(state, layout.cover)
    |> render_split_pill(state, layout)
  end

  # Last in the layer, so over both sides and what is between them, and under
  # every menu and dialog. As high as the sidebar's pill.
  defp render_split_pill(graph, state, layout) do
    graph = Scenic.Graph.delete(graph, @split_pill.group)

    if layout.base_pane == nil do
      graph
    else
      %{base_pane: left, buffer_pane: pane, cover: cover} = layout
      right = cover || pane
      x = (left.pin.x + left.size.width + right.pin.x) / 2
      at = {x, pill_height(layout.side_pane || layout.editor)}
      Scenic.Graph.add_to(graph, @comparison_layer, &draw_pill(&1, @split_pill, at, state))
    end
  end

  defp render_commit_box(graph, _scene, _state, nil), do: Scenic.Graph.delete(graph, :commit_box)

  # What it says it hears of by itself.
  defp render_commit_box(graph, scene, state, frame) do
    data = %{frame: frame, theme: changes_pane_theme(state)}

    if Scenic.Graph.get(graph, :commit_box) == [] do
      # Below what floats over the panes, with the two sides of a comparison.
      Scenic.Graph.add_to(
        graph,
        @comparison_layer,
        &Quillex.GUI.CommitBox.add_to_graph(
          &1,
          Map.put(data, :focused, state.keyboard_owner == :commit_box),
          id: :commit_box,
          translate: frame.pin.point
        )
      )
    else
      Scenic.Scene.put_child(scene, :commit_box, {:update, data})
      move_component(graph, :commit_box, frame)
    end
  end

  defp render_bisect_pane(graph, _scene, _state, nil),
    do: Scenic.Graph.delete(graph, :bisect_pane)

  defp render_bisect_pane(graph, scene, state, frame) do
    theme = changes_pane_theme(state)

    if Scenic.Graph.get(graph, :bisect_pane) == [] do
      Scenic.Graph.add_to(
        graph,
        @comparison_layer,
        &ScenicWidgets.RowPane.add_to_graph(
          &1,
          %{
            id: :bisect_pane,
            tag: :bisect_pane,
            frame: frame,
            model: bisect_pane_model(state),
            theme: theme,
            focused: state.keyboard_owner == :bisect_pane
          },
          id: :bisect_pane,
          translate: frame.pin.point
        )
      )
    else
      Scenic.Scene.put_child(scene, :bisect_pane, {:update_frame, frame})
      Scenic.Scene.put_child(scene, :bisect_pane, {:set_theme, theme})
      move_component(graph, :bisect_pane, frame)
    end
  end

  @doc "The bisect as its panel shows it now."
  def bisect_pane_model(state) do
    Quillex.GUI.BisectPanelModel.build(state.bisect,
      columns: sidebar_columns(state),
      shown: state.vcs.comparison.target,
      now: DateTime.utc_now()
    )
  end

  @doc """
  The buttons there can be between the two sides, where there is anything to
  stage or unstage. Which of them a change has comes with it, from `DiffStore`.
  """
  def margin_actions(%{compare: :both, diff: %{area: area}}) when area != nil,
    do: [
      %{id: :stage, label: "+"},
      %{id: :unstage, label: "−"},
      %{id: :discard, label: "↺"}
    ]

  def margin_actions(_state), do: []

  defp render_margin(graph, _scene, _state, nil), do: Scenic.Graph.delete(graph, :margin_actions)

  # It follows the comparison by itself, and is told of scrolling by the scene.
  defp render_margin(graph, scene, state, frame) do
    data = %{
      frame: frame,
      row_height: Quillex.GUI.Theme.editor_font(state.text_size).size,
      top: ScenicWidgets.TextField.Renderer.rows_top(),
      font: Quillex.GUI.Theme.editor_font(state.text_size).name,
      actions: margin_actions(state),
      # No change has more than two.
      columns: 2,
      colors: Quillex.GUI.Palette.margin_colors(palette(state))
    }

    if Scenic.Graph.get(graph, :margin_actions) == [] do
      data = Map.put(data, :source, Quillex.RadixCache.Sources.overview())

      Scenic.Graph.add_to(
        graph,
        @comparison_layer,
        &ScenicWidgets.MarginActions.add_to_graph(&1, data,
          id: :margin_actions,
          translate: frame.pin.point
        )
      )
    else
      Scenic.Scene.put_child(scene, :margin_actions, {:update, data})
      move_component(graph, :margin_actions, frame)
    end
  end

  defp render_overview(graph, _scene, _state, nil), do: Scenic.Graph.delete(graph, :overview)

  # It follows the comparison by itself.
  defp render_overview(graph, scene, state, frame) do
    data = %{
      frame: frame,
      row_height: Quillex.GUI.Theme.editor_font(state.text_size).size,
      colors: Quillex.GUI.Palette.overview_colors(palette(state))
    }

    if Scenic.Graph.get(graph, :overview) == [] do
      data = Map.put(data, :source, Quillex.RadixCache.Sources.overview())

      Scenic.Graph.add_to(
        graph,
        @comparison_layer,
        &ScenicWidgets.OverviewStrip.add_to_graph(&1, data,
          id: :overview,
          translate: frame.pin.point
        )
      )
    else
      Scenic.Scene.put_child(scene, :overview, {:update, data})
      move_component(graph, :overview, frame)
    end
  end

  defp render_side_header(graph, _scene, id, _side, _state, nil),
    do: Scenic.Graph.delete(graph, id)

  defp render_side_header(graph, scene, id, side, state, frame) do
    data = %{side: side, frame: frame, theme: comparison_theme(state)}

    if Scenic.Graph.get(graph, id) == [] do
      Scenic.Graph.add_to(
        graph,
        @comparison_layer,
        &Quillex.GUI.ComparisonHeader.add_to_graph(&1, data, id: id, translate: frame.pin.point)
      )
    else
      Scenic.Scene.put_child(scene, id, {:update, Map.delete(data, :side)})
      move_component(graph, id, frame)
    end
  end

  defp render_base_pane(graph, _scene, _old_state, _state, nil),
    do: Scenic.Graph.delete(graph, :base_pane)

  defp render_base_pane(graph, scene, old_state, state, frame) do
    settings = base_pane_settings(state, frame)

    if Scenic.Graph.get(graph, :base_pane) == [] do
      Scenic.Graph.add_to(graph, @comparison_layer, &create_base_pane(&1, state, settings))
    else
      old_frame = editor_layout(old_state).base_pane

      if old_frame == nil or base_pane_settings(old_state, old_frame) != settings,
        do: Scenic.Scene.put_child(scene, :base_pane, {:update_settings, settings})

      move_component(graph, :base_pane, frame)
    end
  end

  defp create_base_pane(graph, state, settings) do
    alias Quillex.RadixCache.{HighlightStore, PaneStore, Sources}
    buf = Scenic.PubSub.get!(PaneStore.source(:base))

    data =
      Map.merge(settings, %{
        id: :base_pane,
        initial_text: Enum.join(buf.data, "\n"),
        mode: :multi_line,
        input_mode: :store_backed,
        source: PaneStore.source(:base),
        dispatch: PaneStore.Base,
        buffer_id: buf.uuid,
        highlight_source: HighlightStore.source(:base),
        decoration_source: Sources.decorations(:base),
        annotation_source: Sources.annotations(:base),
        # It has a caret, and may be selected in and copied from.
        editable: true,
        read_only: true,
        focused: state.keyboard_owner == :base_pane,
        # A dialog that is up already will not be opened again to say so.
        overlay_open: modal_open?(state),
        border_sides: [:left, :right],
        cursor_mode: :cursor,
        viewport_buffer_lines: 5
      })

    ScenicWidgets.TextField.add_to_graph(graph, data,
      id: :base_pane,
      translate: settings.frame.pin.point
    )
  end

  # Over the document, which is still there and must not be mistaken for what
  # was asked for.
  defp render_cover(graph, _state, nil), do: Scenic.Graph.delete(graph, :comparison_cover)

  defp render_cover(graph, state, frame) do
    theme = comparison_theme(state)
    columns = trunc((frame.size.width - 4 * theme.padding) / (theme.font_size * 0.6))

    sentence =
      case state.compare do
        :base_only -> Quillex.GUI.Comparison.gone(state.diff)
        {:message, sentence} -> sentence
      end

    lines = ScenicWidgets.DisplayText.visible(sentence) |> wrap_words(columns)
    line_height = round(theme.font_size * 1.6)
    top = (frame.size.height - length(lines) * line_height) / 2

    graph
    |> Scenic.Graph.delete(:comparison_cover)
    |> Scenic.Graph.add_to(@comparison_layer, fn graph ->
      group(
        graph,
        fn graph ->
          graph = rect(graph, {frame.size.width, frame.size.height}, fill: theme.cover)

          lines
          |> Enum.with_index(1)
          |> Enum.reduce(graph, fn {line, row}, graph ->
            text(graph, line,
              fill: theme.text,
              font: theme.font,
              font_size: theme.font_size,
              text_align: :center,
              translate: {frame.size.width / 2, top + row * line_height}
            )
          end)
        end,
        id: :comparison_cover,
        translate: frame.pin.point
      )
    end)
  end

  defp wrap_words(sentence, columns) do
    sentence
    |> String.split(" ")
    |> Enum.chunk_while(
      nil,
      fn
        word, nil ->
          {:cont, word}

        word, line ->
          longer = line <> " " <> word
          if String.length(longer) <= columns, do: {:cont, longer}, else: {:cont, line, word}
      end,
      &{:cont, &1, nil}
    )
  end

  defp comparison_theme(state) do
    palette(state)
    |> Quillex.GUI.Palette.comparison_theme()
    |> Map.merge(%{font: :ibm_plex_mono, font_size: scaled(14, state), padding: scaled(8, state)})
  end

  # A theme change repaints every surviving child in place. Rebuilding them
  # instead would work, but the side pane would lose its expanded folders and
  # its scroll offset — the same failure a status toast used to cause — and the
  # open dropdown would close under the pointer that just chose the theme.
  defp apply_theme(_scene, nil, _state), do: :ok

  # The chrome zoom is part of what a theme IS here — it decides every font
  # size and every control's size in the chrome. Comparing only `:theme` meant
  # zooming repainted nothing: the frames moved, because the layout reads the
  # zoom directly, and the type stayed exactly where it was. Tabs at 13pt in a
  # bar that had grown to 52.
  #
  # And so is the WINDOW, because `max_dropdown_height/1` is measured from it.
  # A window made smaller left the menus holding the height they were built
  # with, so the View dropdown believed it had room it no longer had: it drew
  # past the bottom of the viewport, and would not scroll, because by its own
  # arithmetic there was nothing to scroll.
  defp apply_theme(
         _scene,
         %{theme: theme, chrome_zoom: zoom, frame: frame},
         %{theme: theme, chrome_zoom: zoom, frame: frame}
       ),
       do: :ok

  defp apply_theme(scene, _old_state, state) do
    p = palette(state)

    Scenic.Scene.put_child(scene, :tab_bar, {:set_theme, tab_bar_theme(state)})
    Scenic.Scene.put_child(scene, :icon_menu, {:set_theme, icon_menu_theme(state)})

    Scenic.Scene.put_child(
      scene,
      :cursor_pos_label,
      {:set_theme, %{color: p.chrome_fg, background: p.chrome_selected_bg}}
    )

    if side_pane_open?(state) do
      theme =
        case state.side_mode do
          :search -> search_pane_theme(state)
          :changes -> changes_pane_theme(state)
          :files -> file_nav_theme(state)
        end

      Scenic.Scene.put_child(scene, side_pane_id(state), {:set_theme, theme})
    end

    :ok
  end

  # apply_file_nav_frame/4 hands the sidebar children their new frames, and
  # each rebuilds its own graph from that frame's SIZE. Their POSITION is the
  # translate this scene gave them in add_to_graph, and nothing else ever
  # revisited it: zooming the chrome made the tab bar taller, the nav frame
  # moved down to make room, and the navigator and its path header stayed
  # put, half under the tabs. Same rule as for the buffer pane.
  defp maybe_move_side_pane(graph, _old_state, _state, nil), do: graph
  defp maybe_move_side_pane(graph, nil, _state, _frame), do: graph

  defp maybe_move_side_pane(graph, old_state, state, frame) do
    if side_pane_geometry_changed?(old_state, state) do
      if state.side_mode != :files do
        move_component(graph, side_pane_id(state), frame)
      else
        {header_frame, content_frame} = file_nav_frames(state, frame)

        graph
        |> move_component(:file_nav_path_header, header_frame)
        |> move_component(:file_nav, content_frame)
      end
    else
      graph
    end
  end

  defp side_pane_geometry_changed?(old_state, state) do
    old_state.file_nav_width != state.file_nav_width or old_state.frame != state.frame or
      old_state.chrome_zoom != state.chrome_zoom or
      commit_box?(old_state) != commit_box?(state) or
      bisect_pane?(old_state) != bisect_pane?(state)
  end

  defp apply_file_nav_frame(_scene, _old_state, _state, nil), do: :ok

  # First render: there is no pane to move yet, it is about to be created.
  defp apply_file_nav_frame(_scene, nil, _state, _frame), do: :ok

  defp apply_file_nav_frame(scene, old_state, state, frame) do
    if old_state.file_nav_width != state.file_nav_width or old_state.frame != state.frame or
         old_state.file_nav_path != state.file_nav_path or old_state.theme != state.theme or
         old_state.chrome_zoom != state.chrome_zoom or
         commit_box?(old_state) != commit_box?(state) or
         bisect_pane?(old_state) != bisect_pane?(state) do
      if state.side_mode != :files do
        Scenic.Scene.put_child(scene, side_pane_id(state), {:update_frame, frame})
      else
        {header_frame, content_frame} = file_nav_frames(state, frame)
        Scenic.Scene.put_child(scene, :file_nav, {:update_frame, content_frame})

        Scenic.Scene.put_child(scene, :file_nav_path_header, {
          :update,
          project_path_header_data(state, header_frame)
        })
      end
    end

    :ok
  end

  defp highlight_styles(%{syntax_highlighting: true}), do: Quillex.GUI.Theme.highlight_styles()
  defp highlight_styles(_state), do: %{}

  # Never wider than the pane it searches: in a narrow window the
  # bar ran left over the pane, covering its × and toggles and taking their
  # clicks (QA B-165).
  defp search_popup_width(pane_frame, state) do
    editor_w = pane_frame.size.width - 2 * scaled(@search_popup_margin, state)
    min(scaled(@search_popup_width, state), max(editor_w, 1))
  end

  @doc "Is anything showing in the sidebar slot?"
  def side_pane_open?(%{side_mode: :files, show_file_nav: on?}), do: on?
  def side_pane_open?(%{side_mode: mode}) when mode in [:search, :changes], do: true

  @doc "Which child occupies the sidebar slot, when anything does."
  def side_pane_id(%{side_mode: :files}), do: :file_nav
  def side_pane_id(%{side_mode: :search}), do: :project_search_pane
  def side_pane_id(%{side_mode: :changes}), do: :changes_pane

  # Create search bar if frame is provided (search bar visible)
  @doc """
  Where the find bar floats, counted from the corner of the editor area.

  The pane is told an overlay is open so it stops acting on keys. Told `true`
  it also drops every CLICK, which is right for a dropdown and wrong for the
  find bar: clicking back into the document is how you resume editing, and a
  pane that ignores the click can never be handed the keyboard again. Given
  the rectangle instead, it drops only the clicks that land on the bar.
  """
  def search_bar_overlay_rect(state) do
    %{editor: editor, buffer_pane: pane_frame} = editor_layout(state)

    height =
      if state.show_replace,
        do: scaled(@search_bar_height * 2, state),
        else: scaled(@search_bar_height, state)

    frame =
      FloatingPanel.frame(pane_frame,
        placement: :top_right,
        margin: scaled(@search_popup_margin, state),
        size: {search_popup_width(pane_frame, state), height}
      )

    %{
      x: frame.pin.x - editor.pin.x,
      y: frame.pin.y - editor.pin.y,
      width: frame.size.width,
      height: frame.size.height
    }
  end

  defp maybe_create_search_bar(graph, state, frame, opts \\ [])

  defp maybe_create_search_bar(graph, _state, nil, _opts), do: graph

  defp maybe_create_search_bar(graph, state, %Widgex.Frame{} = frame, opts) do
    search_bar_data = %{
      id: :search_bar,
      frame: frame,
      query: state.search_query,
      replace_mode: state.show_replace,
      # A bar re-created over a moved pane (side pane opened, chrome zoomed)
      # comes back as it was: the replacement typed, the field that had the
      # keyboard, and the query NOT selected, or the next key would wipe it.
      replace_query: state.search_replace_query,
      focused_field: state.search_focused_field,
      query_selected: Keyword.get(opts, :query_selected, true),
      carets: Keyword.get(opts, :carets, %{}),
      # A status message rebuilds the graph and with it this bar: the new
      # one must not come up holding the keyboard after the document was
      # clicked, or every key the document handles is answered twice.
      focused: state.keyboard_owner == :search_bar,
      # The same rebuild must not reset what the bar shows: a fresh bar said
      # 0/0 over highlighted matches, and drew Match Case / Regex off while
      # the search kept running with them.
      current_match: state.search_current_match,
      total_matches: state.search_total_matches,
      case_sensitive: Keyword.fetch!(state.search_opts, :case_sensitive),
      regex: Keyword.fetch!(state.search_opts, :regex),
      theme: Quillex.GUI.Palette.search_bar_theme(palette(state))
    }

    graph
    |> ScenicWidgets.SearchBar.add_to_graph(
      search_bar_data,
      id: :search_bar,
      translate: frame.pin.point
    )
  end

  # Two rebuilds in one breath (a zoom key held down) can leave the outgoing
  # bar in scene.children while it is already stopping: a call to it exits.
  # Losing the carets then (caret at the end, as before) beats taking the
  # root scene down over them. Same guard as get_first_visible_line/1.
  defp fetch_search_bar_carets(scene) do
    case Scenic.Scene.fetch_child(scene, :search_bar) do
      {:ok, [%{carets: carets}]} -> carets
      {:ok, _none_or_several} -> %{}
    end
  catch
    :exit, _stopping -> %{}
  end

  # Update search bar (add/remove) without full rebuild
  defp maybe_update_search_bar(graph, _scene, _state, nil) do
    # Search bar should be hidden
    case Scenic.Graph.get(graph, :search_bar) do
      [] -> graph
      _existing -> Scenic.Graph.delete(graph, :search_bar)
    end
  end

  defp maybe_update_search_bar(graph, scene, state, %Widgex.Frame{} = frame) do
    case Scenic.Graph.get(graph, :search_bar) do
      [] ->
        # Added last, so painted over everything added before it: the
        # caller re-adds the icon menu after it (QA B-124).
        maybe_create_search_bar(graph, state, frame)

      _existing ->
        Scenic.Scene.put_child(scene, :search_bar, {:update_frame, frame})

        # The bar draws itself at its own origin; where it sits is this
        # node's translate. A window resize moves the frame without
        # re-creating the bar, which stayed at its old place: off a narrowed
        # window (QA B-152).
        Scenic.Graph.modify(
          graph,
          :search_bar,
          &Scenic.Primitive.put_transform(&1, :translate, frame.pin.point)
        )
    end
  end

  # Create the sidebar child. The caller has already matched a %Widgex.Frame{},
  # so there is no "no frame" case to handle here.
  defp maybe_create_file_nav(graph, %{side_mode: :search} = state, %Widgex.Frame{} = frame) do
    graph
    |> ScenicWidgets.SearchPane.add_to_graph(
      %{
        frame: frame,
        # From the STORE, not this scene's cached snapshot. The cache is
        # written when the scene handles the store's publish — which it cannot
        # do while it is still inside the message that opened the pane and
        # pointed the search at a new project. Built from the cache, the pane
        # is born holding the previous project's root and never learns better,
        # because nothing publishes again until somebody searches.
        model:
          Quillex.RadixCache.ProjectSearchStore.get_state()
          |> Quillex.GUI.SearchPaneModel.build(),
        query: state.project_search_query,
        focus_field: state.project_search_focus_field,
        theme: search_pane_theme(state),
        focused: state.keyboard_owner == :side_pane
      },
      id: :project_search_pane,
      translate: frame.pin.point
    )
  end

  defp maybe_create_file_nav(graph, %{side_mode: :changes} = state, %Widgex.Frame{} = frame) do
    ScenicWidgets.RowPane.add_to_graph(
      graph,
      %{
        id: :changes_pane,
        frame: frame,
        model: changes_pane_model(state),
        theme: changes_pane_theme(state),
        focused: state.keyboard_owner == :side_pane,
        filter_text: state.vcs.view.filter
      },
      id: :changes_pane,
      translate: frame.pin.point
    )
  end

  defp maybe_create_file_nav(graph, state, %Widgex.Frame{} = frame) do
    # Build file tree from current path
    nav_root = state.file_nav_path || File.cwd!()
    file_tree = FileTree.build(nav_root)

    # Sized against the editor's text, but deliberately smaller than it —
    # see SideNavThemes.for_editor/1.
    side_nav_theme = file_nav_theme(state)

    {header_frame, content_frame} = file_nav_frames(state, frame)

    side_nav_data = %{
      frame: content_frame,
      tree: file_tree,
      active_id: state.active_buf && state.active_buf.path,
      theme: Map.put(side_nav_theme, :border_sides, [:left, :right, :bottom]),
      # Lets a drop on the empty space below the tree mean "move to the top
      # level"; without it there is no way to drag a file back out of a
      # subdirectory, because the root has no row of its own to aim at.
      root_id: nav_root
    }

    side_nav_data = Map.merge(side_nav_data, remembered_tree(state.file_nav_memory, nav_root))

    graph
    |> Quillex.GUI.ProjectPathHeader.add_to_graph(
      project_path_header_data(state, header_frame),
      id: :file_nav_path_header,
      translate: header_frame.pin.point
    )
    |> ScenicWidgets.SideNav.add_to_graph(
      side_nav_data,
      id: :file_nav,
      translate: content_frame.pin.point
    )
  end

  # The tree as it was when another pane took its place, if this is that tree.
  # Files may have gone since: what was selected must still be there.
  defp remembered_tree({root, tree}, root) do
    %{
      tree
      | selected_ids: Enum.filter(tree.selected_ids, &File.exists?/1),
        focused_id: if(tree.focused_id && File.exists?(tree.focused_id), do: tree.focused_id)
    }
  end

  defp remembered_tree(_none_or_another, _root), do: %{}

  @doc "The changed files as the sidebar shows them now."
  def changes_pane_model(state) do
    Quillex.GUI.ChangesPaneModel.build(state.vcs,
      folder: state.file_nav_path || File.cwd!(),
      columns: sidebar_columns(state),
      now: DateTime.utc_now(),
      tree: state.tree,
      open: open_file(state)
    )
  end

  # A file that is the same in both of two revisions is shown without a comparison.
  defp revision_alone?(%{compare: :off, vcs: %{active?: true}, active_buf: %{revision_of: path}}),
    do: is_binary(path)

  defp revision_alone?(_state), do: false

  # The file in the editor, for its row among all the files there are. Of two
  # revisions neither has a file there, and the one that is chosen is selected.
  defp open_file(%{
         vcs:
           %{view: %{show_unmodified?: true}, comparison: %{target: :working_copy}, repo: %{}} =
             vcs,
         active_buf: %{path: path}
       })
       when is_binary(path) do
    case Quillex.Buffer.PathIdentity.below(path, vcs.repo.root) do
      {:ok, relative} -> relative
      :outside -> nil
    end
  end

  defp open_file(_state), do: nil

  # The font is monospaced: every character is 0.6 of its size.
  defp sidebar_columns(state) do
    theme = changes_pane_theme(state)
    trunc((state.file_nav_width - 2 * theme.padding) / (theme.small_font_size * 0.6))
  end

  defp file_nav_frames(state, frame) do
    Widgex.Frame.v_split(frame, px: scaled(27, state)) |> List.to_tuple()
  end

  defp project_path_header_data(state, frame) do
    palette = palette(state)

    %{
      frame: frame,
      path: state.file_nav_path || File.cwd!(),
      theme: %{
        # A quiet breadcrumb, not another selected/hovered row.
        background: palette.pane_bg,
        border: palette.pane_border,
        dim_text: palette.pane_dim,
        font: :ibm_plex_mono,
        # Sized to fit the header's OWN height, not only to the nav's ratio: a
        # breadcrumb wants air above and below its text, and at a big chrome
        # zoom the nav's 0.7-of-24 label was tall enough to touch both edges
        # of the strip. Whichever is smaller keeps it looking like a label.
        font_size: min(file_nav_theme(state).font_size, round(frame.size.height * 0.5))
      }
    }
  end

  # The pane is chrome, so it is sized off the chrome zoom rather than the
  # editor's text size — a 24pt document must not turn the sidebar into a
  # billboard. Same reasoning as SideNavThemes.for_editor/1.
  # Every piece of chrome's theme is built by a NAMED function, and the same
  # function is used to create it and to repaint it. They used to be written
  # inline at the point of creation, which is why zooming the chrome moved the
  # frames and left the type behind: the repaint path had nothing to call but
  # the palette, and a palette carries colours.
  defp tab_bar_theme(state) do
    palette(state)
    |> Quillex.GUI.Palette.tab_bar_theme()
    |> Map.merge(%{
      font: :ibm_plex_mono,
      italic_font: :ibm_plex_mono_italic,
      height: scaled(35, state),
      min_tab_width: scaled(100, state),
      max_tab_width: scaled(200, state),
      tab_padding: scaled(12, state),
      close_button_size: scaled(16, state),
      close_button_margin: scaled(8, state),
      font_size: scaled(13, state)
    })
  end

  defp icon_menu_theme(state) do
    palette(state)
    |> Quillex.GUI.Palette.icon_menu_theme()
    |> Map.merge(%{
      font: :ibm_plex_mono,
      height: scaled(35, state),
      icon_button_size: scaled(35, state),
      icon_font_size: scaled(16, state),
      dropdown_item_height: scaled(28, state),
      dropdown_slider_height: scaled(52, state),
      dropdown_font_size: scaled(13, state),
      max_dropdown_height: max_dropdown_height(state),
      max_dropdown_width: max_dropdown_width(state)
    })
  end

  defp file_nav_theme(state),
    do: SideNavThemes.for_editor(scaled(24, state), palette(state))

  defp search_pane_theme(state) do
    # Sized off the FILE NAVIGATOR, not off numbers of its own. The two share
    # the sidebar slot and show the same kind of thing — a list of file names
    # — and the pane's 13pt against the navigator's 17 made them look like
    # two applications. A result's file name is now exactly the size the
    # navigator would have drawn it, and everything else in the pane is
    # measured from that.
    label = SideNavThemes.nav_font_size(scaled(24, state))

    palette(state)
    |> Quillex.GUI.Palette.search_pane_theme()
    |> Map.merge(%{
      font: :ibm_plex_mono,
      font_size: label,
      # Secondary type — the status line, the settings, the scope tree — a
      # step down from the results rather than a fixed 11.
      small_font_size: max(11, round(label * 0.8)),
      # The navigator's own row: the glyph plus breathing space.
      row_height: label + 10,
      field_height: label + 14,
      indent: 16
    })
  end

  # Sized as the search pane is, for the same reason: they share the slot.
  defp changes_pane_theme(state) do
    search = search_pane_theme(state)

    palette(state)
    |> Quillex.GUI.Palette.row_pane_theme()
    |> Map.merge(
      Map.take(search, [:font, :font_size, :small_font_size, :row_height, :field_height])
    )
    |> Map.merge(%{indent: 16, padding: 8})
  end

  @side_panes [:file_nav, :project_search_pane, :changes_pane]

  # Update the sidebar (add/remove/swap) without full rebuild
  defp maybe_update_file_nav(graph, _state, nil) do
    Enum.reduce([:file_nav_path_header | @side_panes], graph, &Scenic.Graph.delete(&2, &1))
  end

  defp maybe_update_file_nav(graph, state, %Widgex.Frame{} = frame) do
    wanted = side_pane_id(state)
    graph = Enum.reduce(@side_panes -- [wanted], graph, &Scenic.Graph.delete(&2, &1))

    graph =
      if wanted == :file_nav, do: graph, else: Scenic.Graph.delete(graph, :file_nav_path_header)

    case Scenic.Graph.get(graph, wanted) do
      [] ->
        maybe_create_file_nav(graph, state, frame)

      _existing ->
        graph
    end
  end

  # The scene mirrors the store snapshot; before the first one lands, draw
  # the pane empty rather than crash on nil.
  @doc false
  def project_search_snapshot(%{project_search: nil}), do: empty_search_snapshot()
  def project_search_snapshot(%{project_search: snapshot}), do: snapshot

  @doc false
  def empty_search_snapshot do
    %{
      root: nil,
      query: "",
      status: :idle,
      files: [],
      excluded: MapSet.new(),
      dismissed: MapSet.new(),
      dismissed_files: MapSet.new(),
      active_match: nil,
      error: nil,
      case_sensitive: false,
      regex: false,
      open_buffers_only: false,
      show_ignored_files: false,
      apply_custom_excludes: true
    }
  end

  defp maybe_create_file_nav_resize_handle(graph, _state, nil), do: graph

  defp maybe_create_file_nav_resize_handle(
         graph,
         %{project_search_settings_open?: true},
         _frame
       ),
       do: graph

  defp maybe_create_file_nav_resize_handle(graph, state, %Widgex.Frame{} = frame) do
    at = {frame.pin.x + frame.size.width, pill_height(frame)}
    draw_pill(graph, @file_nav_pill, at, state)
  end

  @doc "How far down the window the sidebar's pill is."
  def file_nav_pill_height(state), do: pill_height(editor_layout(state).side_pane)

  defp pill_height(frame), do: frame.pin.y + frame.size.height * 0.9

  # A round button with arrows to both sides, the middle of it at `{x, y}`:
  # Scenic cannot change the pointer over an edge that can be dragged.
  defp draw_pill(graph, ids, {x, y}, state) do
    # No taller than the drawn bubble (28 while dragged): the pill sits on the
    # tree's scrollbar column, and an invisible margin above and below it took
    # presses on the visible thumb, so the drag resized the sidebar (QA B-250).
    {hit_width, hit_height} = {32, 28}
    dragging? = Map.fetch!(state, ids.dragging?)
    bubble_size = if dragging?, do: 28, else: 24

    handle_state =
      cond do
        dragging? -> :dragging
        Map.fetch!(state, ids.hovered?) -> :hovered
        true -> :idle
      end

    {fill, stroke, arrow} = Quillex.GUI.Palette.handle_colors(palette(state), handle_state)

    group(
      graph,
      fn g ->
        g
        |> rect({hit_width, hit_height},
          id: ids.handle,
          fill: {:color, {0, 0, 0, 0}},
          input: [:cursor_pos, :cursor_button]
        )
        |> rrect({bubble_size, bubble_size, bubble_size / 2},
          id: ids.bubble,
          fill: fill,
          stroke: {1, stroke},
          translate: {(hit_width - bubble_size) / 2, (hit_height - bubble_size) / 2}
        )
        |> then(fn g ->
          Enum.reduce(ids.arrow, g, fn {id, line}, g ->
            line(g, line, id: id, stroke: {2, arrow})
          end)
        end)
      end,
      id: ids.group,
      translate: {x - hit_width / 2, y - hit_height / 2}
    )
  end

  # Re-added at the END of the graph, so never while a modal is up: it would
  # land above the modal's backdrop and take drags under it (QA B-127).
  defp maybe_update_file_nav_resize_handle(graph, state, frame) do
    if modal_open?(state) do
      graph
    else
      graph
      |> Scenic.Graph.delete(:file_nav_resize_handle_group)
      |> maybe_create_file_nav_resize_handle(state, frame)
    end
  end

  # A modal leaves a pill where it is in the graph (above), so one lit by
  # a pointer resting on it when a modal opened from the keyboard stayed lit
  # under the backdrop (QA B-252). The root scene recolours it idle in place
  # as the modal opens. A no-op when the pill is not drawn.
  @doc false
  def idle_pills(graph, state) do
    {fill, stroke, arrow} = Quillex.GUI.Palette.handle_colors(palette(state), :idle)

    Enum.reduce([@file_nav_pill, @split_pill], graph, fn ids, graph ->
      graph =
        Scenic.Graph.modify(graph, ids.bubble, fn primitive ->
          primitive
          |> Scenic.Primitive.put_style(:fill, fill)
          |> Scenic.Primitive.put_style(:stroke, {1, stroke})
        end)

      Enum.reduce(ids.arrow, graph, fn {id, _line}, graph ->
        Scenic.Graph.modify(graph, id, &Scenic.Primitive.put_style(&1, :stroke, {2, arrow}))
      end)
    end)
  end

  # Create status bar (transient notification strip at bottom of content area)
  defp maybe_create_status_bar(graph, _state, nil), do: graph

  defp maybe_create_status_bar(graph, state, %Widgex.Frame{} = frame) do
    bg_color = Quillex.GUI.Palette.status_color(palette(state), state.status_severity)
    {w, h} = {frame.size.width, frame.size.height}
    {tx, ty} = frame.pin.point
    msg = state.status_message || ""

    graph
    |> group(
      fn g ->
        g
        |> rect({w, h}, fill: bg_color)
        # The strip is one line: a newline in a file name is drawn as ␊ (QA B-342)
        |> text(ScenicWidgets.DisplayText.visible(msg),
          translate: {scaled(8, state), h - scaled(6, state)},
          fill: palette(state).status_fg,
          font_size: scaled(14, state)
        )
      end,
      id: :status_bar,
      translate: {tx, ty}
    )
  end

  # Update status bar (add/remove/refresh) without full rebuild
  defp maybe_update_status_bar(graph, _state, nil) do
    case Scenic.Graph.get(graph, :status_bar) do
      [] -> graph
      _existing -> Scenic.Graph.delete(graph, :status_bar)
    end
  end

  defp maybe_update_status_bar(graph, state, %Widgex.Frame{} = frame) do
    graph
    |> Scenic.Graph.delete(:status_bar)
    |> maybe_create_status_bar(state, frame)
  end

  # Map severity atom to a background colour tuple
  defp palette(state), do: Quillex.GUI.Palette.get(state.theme)

  # Render top bar (tab bar + icon menu)
  defp render_top_bar(graph, scene, old_state, state, frame) do
    icon_menu_width = icon_strip_width(state)
    # "Ln 12, Col 34" label between the tabs and the icon menu (3.6): a
    # CursorPosLabel subscribed to the pane source — updates per keystroke
    # with no involvement from this scene (the store line in miniature).
    # Wide enough for five-digit lines and four-digit columns
    # ("Ln 12345, Col 1234") at 13pt mono, so the label keeps its even padding
    # instead of crowding the edges once a file gets long.
    cursor_label_width = scaled(170, state)
    tab_bar_width = frame.size.width - icon_menu_width - cursor_label_width

    tab_bar_frame =
      Widgex.Frame.new(
        pin: frame.pin.point,
        size: {tab_bar_width, frame.size.height}
      )

    cursor_label_frame =
      Widgex.Frame.new(
        pin: {elem(frame.pin.point, 0) + tab_bar_width, elem(frame.pin.point, 1)},
        size: {cursor_label_width, frame.size.height}
      )

    icon_menu_frame =
      Widgex.Frame.new(
        pin:
          {elem(frame.pin.point, 0) + tab_bar_width + cursor_label_width,
           elem(frame.pin.point, 1)},
        size: {icon_menu_width, frame.size.height}
      )

    graph
    |> render_tab_bar(scene, old_state, state, tab_bar_frame)
    |> render_cursor_pos_label(scene, old_state, state, cursor_label_frame)
    |> render_icon_menu(scene, old_state, state, icon_menu_frame)
  end

  defp render_cursor_pos_label(graph, scene, old_state, state, frame) do
    case Scenic.Graph.get(graph, :cursor_pos_label) do
      [] ->
        graph
        |> ScenicWidgets.CursorPosLabel.add_to_graph(
          %{
            frame: frame,
            source: cursor_source(state),
            font: %{name: :ibm_plex_mono, size: scaled(13, state)},
            color: palette(state).chrome_fg,
            background: palette(state).chrome_selected_bg
          },
          id: :cursor_pos_label,
          translate: frame.pin.point
        )

      _existing ->
        if old_state && old_state.frame != state.frame,
          do: Scenic.Scene.put_child(scene, :cursor_pos_label, {:update_frame, frame})

        if old_state && cursor_source(old_state) != cursor_source(state),
          do:
            Scenic.Scene.put_child(scene, :cursor_pos_label, {:set_source, cursor_source(state)})

        move_component(graph, :cursor_pos_label, frame)
    end
  end

  # Whose caret the label names: the document's, unless a comparison lies over
  # it. Then it is the base's, or nobody's.
  defp cursor_source(%{compare: :base_only}), do: Quillex.RadixCache.PaneStore.source(:base)
  defp cursor_source(%{compare: {:message, _}}), do: nil
  defp cursor_source(_state), do: Quillex.RadixCache.PaneStore.source()

  defp render_tab_bar(graph, scene, old_state, state, frame) do
    needs_update = needs_tab_bar_recreation?(old_state, state)

    case {Scenic.Graph.get(graph, :tab_bar), needs_update} do
      {[], _} ->
        do_create_tab_bar(graph, state, frame)

      {_existing, false} ->
        if old_state.frame != state.frame,
          do: Scenic.Scene.put_child(scene, :tab_bar, {:update_frame, frame})

        move_component(graph, :tab_bar, frame)

      {_existing, true} ->
        # Message the surviving TabBar instead of delete+recreate: recreation
        # churn under rapid successive snapshots (e.g. dirty-flip then close)
        # can kill a TabBar mid-init.
        {tabs, selected_id} = derive_tabs(state)
        Scenic.Scene.put_child(scene, :tab_bar, {:set_tabs, tabs, selected_id})

        if old_state.frame != state.frame,
          do: Scenic.Scene.put_child(scene, :tab_bar, {:update_frame, frame})

        move_component(graph, :tab_bar, frame)
    end
  end

  defp render_icon_menu(graph, scene, old_state, state, frame) do
    case Scenic.Graph.get(graph, :icon_menu) do
      [] ->
        menus = build_menus(state)
        preserved = preserved_icon_menu_state(scene)

        icon_menu_data = %{
          frame: frame,
          menus: menus,
          active_menu: preserved.active_menu,
          dropdown_scroll: preserved.dropdown_scroll,
          show_shortcuts: state.show_menu_shortcuts,
          # the library's theme defaults to the built-in :roboto_mono; quillex ships IBM Plex
          theme: icon_menu_theme(state)
        }

        graph
        |> ScenicWidgets.IconMenu.add_to_graph(
          icon_menu_data,
          id: :icon_menu,
          translate: frame.pin.point
        )

      _existing ->
        if old_state && old_state.show_menu_shortcuts != state.show_menu_shortcuts,
          do:
            Scenic.Scene.put_child(
              scene,
              :icon_menu,
              {:show_shortcuts, state.show_menu_shortcuts}
            )

        if old_state && old_state.frame != state.frame,
          do: Scenic.Scene.put_child(scene, :icon_menu, {:update_frame, frame})

        move_component(graph, :icon_menu, frame)
    end
  end

  defp preserved_icon_menu_state(scene) do
    child =
      case Scenic.Scene.child(scene, :icon_menu) do
        {:ok, children} when is_list(children) ->
          Enum.find(children, &(is_pid(&1) and Process.alive?(&1)))

        {:ok, pid} when is_pid(pid) ->
          if Process.alive?(pid), do: pid

        _ ->
          nil
      end

    if child do
      try do
        state = :sys.get_state(child, 100).assigns.state
        %{active_menu: state.active_menu, dropdown_scroll: state.dropdown_scroll}
      catch
        :exit, _ -> %{active_menu: nil, dropdown_scroll: 0}
      end
    else
      %{active_menu: nil, dropdown_scroll: 0}
    end
  end

  defp move_component(graph, id, frame) do
    Scenic.Graph.modify(graph, id, fn primitive ->
      Scenic.Primitive.put_transform(primitive, :translate, frame.pin.point)
    end)
  end

  # To the end of the graph, above everything there is. A component goes by the
  # name in its primitive, so what is put back is the same process.
  defp raise_component(graph, id) do
    case Scenic.Graph.get(graph, id) do
      [primitive] -> graph |> Scenic.Graph.delete(id) |> Scenic.Graph.add(primitive)
      # The first render is about to add it.
      [] -> graph
    end
  end

  # Check if tab bar needs recreation
  # Initial render
  defp needs_tab_bar_recreation?(nil, _new_state), do: true

  defp needs_tab_bar_recreation?(old_state, new_state) do
    # Compare buffer UUIDs (order matters for tabs)
    old_uuids = Enum.map(old_state.buffers, & &1.uuid)
    new_uuids = Enum.map(new_state.buffers, & &1.uuid)
    buffers_changed = old_uuids != new_uuids

    # Compare selected buffer
    selection_changed = selected_tab(old_state) != selected_tab(new_state)

    # Compare dirty states (tab labels change when dirty flag changes)
    old_dirty = Enum.map(old_state.buffers, & &1.dirty?)
    new_dirty = Enum.map(new_state.buffers, & &1.dirty?)
    dirty_changed = old_dirty != new_dirty

    # External conflicts are durable buffer metadata. Unlike the transient
    # status message, the tab marker remains until reload/save resolves it.
    old_external = Enum.map(old_state.buffers, & &1.external_change)
    new_external = Enum.map(new_state.buffers, & &1.external_change)
    external_changed = old_external != new_external

    # Promotion out of the preview slot is a visible change (the label loses
    # its italics) with no other trace in the buffer list.
    preview_changed = old_state.preview_buf_uuid != new_state.preview_buf_uuid

    # Save As of a clean buffer (an empty untitled one) changes nothing above,
    # only the name its tab shows.
    names_changed =
      Enum.map(old_state.buffers, & &1.name) != Enum.map(new_state.buffers, & &1.name)

    buffers_changed or selection_changed or dirty_changed or external_changed or preview_changed or
      names_changed
  end

  # Helper to create tab bar
  # Build tabs from open buffers: "! " prefixed when the file changed or vanished
  # underneath us, " *" appended when there are unsaved edits.
  # Public so unit tests can pin the label format directly.
  @doc false
  def derive_tabs(state) do
    tabs =
      Enum.map(state.buffers, fn buf ->
        label = tab_label(buf)

        %{
          id: buf.uuid,
          label: label,
          closeable: true,
          # Italic marks the reusable preview tab — the one a search result
          # opens into, which the next result replaces. Slant rather than
          # colour, so it survives every theme and every kind of colour vision.
          style: if(buf.uuid == state.preview_buf_uuid, do: :italic, else: :normal)
        }
      end)

    {tabs, selected_tab(state)}
  end

  # The active buffer's, unless it is out of sight under a comparison.
  defp selected_tab(%{active_buf: nil}), do: nil

  defp selected_tab(%{active_buf: buf, compare: compare}),
    do: if(Quillex.GUI.Comparison.covered?(compare), do: nil, else: buf.uuid)

  # The external-change marker leads the label, and that position is the whole
  # point of it. The TabBar truncates a label that outgrows its tab by cutting
  # the tail ("really_long_name..."), and tabs are narrowest exactly when many
  # files are open — which is when a file changing or being deleted underneath
  # you is most likely to go unnoticed. A trailing "!" is the first thing the
  # truncation eats; a leading one always survives.
  #
  # ":modified" and ":deleted" deliberately share one marker. The status
  # message that accompanies the transition already says which happened, and
  # both demand the same thing of you — decide whether to reload or save over
  # the disk. The tab only has to say "look at me".
  #
  # The dirty marker stays a suffix. It is truncatable for the same reason, but
  # it is routine rather than urgent, it follows the convention every other
  # editor uses, and unsaved work has a real safety net regardless: closing a
  # dirty buffer (or quitting) prompts. Nothing prompts you about a file that
  # vanished from disk.
  defp tab_label(buf) do
    if(buf.external_change, do: "! ", else: "") <>
      buf.name <>
      if(buf.dirty?, do: " *", else: "")
  end

  defp do_create_tab_bar(graph, state, frame) do
    {tabs, selected_id} = derive_tabs(state)

    tab_bar_data = %{
      frame: frame,
      tabs: tabs,
      selected_id: selected_id,
      # the library's theme defaults to the built-in :roboto_mono; quillex ships IBM Plex
      theme: tab_bar_theme(state)
    }

    graph
    |> ScenicWidgets.TabBar.add_to_graph(
      tab_bar_data,
      id: :tab_bar,
      translate: frame.pin.point
    )
  end

  defp theme_swatches do
    Map.new(Quillex.GUI.Palette.themes(), fn {id, _label} ->
      palette = Quillex.GUI.Palette.get(id)
      {id, [palette.editor_bg, palette.editor_fg, palette.accent, palette.chrome_bg]}
    end)
  end

  # One cell for each icon, left to right.
  @menu_ids [:file, :edit, :view, :vcs, :help]
  @icon_cell 35

  @doc "How much of the top bar the menu icons take, in pixels."
  def icon_strip_width(state), do: length(@menu_ids) * scaled(@icon_cell, state)

  defp command_item(id) do
    command = Quillex.Commands.fetch!(id)

    %Item{
      id: Atom.to_string(id),
      label: command.label,
      # Rendered, not stored: the registry spells shortcuts with "Mod", and
      # what that key is called depends on the keyboard — Quillex.Shortcuts.
      shortcut: Quillex.Shortcuts.render(command.shortcut),
      tooltip: command.description
    }
  end

  @doc """
  Build menus with current toggle states from state.
  """
  def build_menus(%Quillex.RootScene.State{} = state) do
    menus = editor_menus(state)
    {before_help, [help]} = Enum.split(menus, -1)
    menus = before_help ++ [vcs_menu(state), help]
    @menu_ids = Enum.map(menus, & &1.id)
    menus
  end

  @algorithms [
    patience: "Patience",
    histogram: "Histogram",
    myers: "Myers",
    minimal: "Minimal"
  ]

  @algorithm_tooltips %{
    patience:
      "Matches the lines that occur only once first. Moved and rewritten functions stay readable.",
    histogram: "Like Patience, and copes better with lines that repeat. Usually the fastest.",
    myers: "The classic method: a small set of changes, though it can pair unrelated braces.",
    minimal: "Myers, working longer to find the smallest set of changes."
  }

  @whitespace [
    all: "Show all changes",
    eol: "Ignore at line ends",
    amount: "Ignore amount",
    ignore: "Ignore all"
  ]

  @whitespace_tooltips %{
    all: "Every difference counts, including spaces and tabs.",
    eol: "Spaces added or removed at the end of a line are not shown as changes.",
    amount:
      "A run of spaces counts the same as one space; indentation changes of existing whitespace are hidden.",
    ignore: "Whitespace is ignored completely, even where it was added or removed inside a line."
  }

  @sorts [path: "Path", name: "Name", status: "Kind of change", most_changed: "Most changed"]

  @vcs_moves [:vcs_next_change, :vcs_previous_change, :vcs_next_file, :vcs_previous_file]

  @doc """
  The Version Control menu. Built from the state alone, so it can be
  compared with the one on show to tell whether that has to be replaced.
  """
  def vcs_menu(%{vcs: vcs} = state) do
    compare = Quillex.Commands.fetch!(:vcs_compare)

    %{
      id: :vcs,
      icon: :vcs,
      tooltip: "Version control",
      items:
        [
          %Toggle{
            id: "vcs_compare",
            label: compare.label,
            checked?: vcs.active?,
            shortcut: Quillex.Shortcuts.render(compare.shortcut),
            tooltip: compare.description
          }
        ] ++
          no_repository(vcs, state) ++
          [
            %Divider{id: "vcs_how_divider"},
            %Section{id: "vcs_how", label: "HOW TO COMPARE"},
            %Select{
              id: "vcs_algorithm",
              label: "Method",
              value: vcs.options.algorithm,
              options: @algorithms,
              option_width: scaled(110, state),
              closed_caret: :left,
              tooltip: Map.fetch!(@algorithm_tooltips, vcs.options.algorithm)
            },
            %Select{
              id: "vcs_whitespace",
              label: "Whitespace",
              value: vcs.options.whitespace,
              options: @whitespace,
              option_width: scaled(190, state),
              closed_caret: :left,
              tooltip: Map.fetch!(@whitespace_tooltips, vcs.options.whitespace)
            },
            %Toggle{
              id: "vcs_ignore_blank_lines",
              label: "Ignore blank lines",
              checked?: vcs.options.ignore_blank_lines,
              tooltip: "Blank lines added or removed are not shown as changes."
            },
            %Toggle{
              id: "vcs_intraline",
              label: "Changes within lines",
              checked?: vcs.options.intraline,
              tooltip: "Mark which part of a changed line is different."
            },
            %Divider{id: "vcs_show_divider"},
            %Section{id: "vcs_show", label: "SHOW"},
            %Toggle{
              id: "vcs_collapse_unchanged",
              label: "Collapse unchanged lines",
              checked?: vcs.options.collapse_unchanged,
              tooltip: "Hide long runs of lines that are the same. A click shows them again."
            },
            %Select{
              id: "vcs_sort",
              label: "Sorted by",
              value: vcs.view.sort,
              options: @sorts,
              option_width: scaled(130, state),
              closed_caret: :left,
              tooltip: "The order of the files, which going to the next one follows."
            },
            %Toggle{
              id: "vcs_include_untracked",
              label: "Include untracked files",
              checked?: vcs.options.include_untracked,
              tooltip: "List files that are not under version control yet."
            },
            %Toggle{
              id: "vcs_review_checklist",
              label: "Review checklist",
              checked?: vcs.view.checklist?,
              tooltip: "A box beside each file, to tick what you have been through."
            },
            %Divider{id: "vcs_move_divider"}
          ] ++
          for id <- @vcs_moves do
            %Item{command_item(id) | enabled?: vcs.active? and vcs.changes != []}
          end ++
          [
            %Item{command_item(:vcs_other_side) | enabled?: state.compare == :both}
          ] ++
          checklist_rows(vcs) ++
          [%Divider{id: "vcs_blame_divider"}] ++
          blame_rows(vcs, state) ++
          [%Divider{id: "vcs_bisect_divider"}] ++
          bisect_rows(vcs, state.bisect) ++
          [
            %Divider{id: "vcs_change_divider"},
            %Item{
              command_item(:vcs_revert_change)
              | enabled?: state.compare == :both and working_copy?(state)
            },
            %Divider{id: "vcs_staging_divider"}
          ] ++
          staging_rows(vcs) ++
          [
            %Divider{id: "vcs_refresh_divider"},
            %Item{command_item(:vcs_refresh) | enabled?: vcs.active?}
          ]
    }
  end

  defp no_repository(%{active?: true, availability: :no_repository}, state) do
    folder = ScenicWidgets.DisplayText.visible(state.file_nav_path)
    [%Item{id: "vcs_no_repository", label: "No repository found at #{folder}", enabled?: false}]
  end

  defp no_repository(_vcs, _state), do: []

  # What there is to do with the checklist is there while it is on.
  defp checklist_rows(%{view: %{checklist?: false}}), do: []

  defp checklist_rows(vcs) do
    [
      %Divider{id: "vcs_review_divider"},
      reviewed_row(vcs),
      %Item{
        command_item(:vcs_next_unreviewed)
        | enabled?: vcs.active? and vcs.changes != []
      },
      %Toggle{
        id: "vcs_hide_reviewed",
        label: "Hide reviewed files",
        checked?: vcs.view.hide_reviewed?,
        tooltip: "List only the files you have not ticked, or that have changed since."
      }
    ]
  end

  # Of the file on show. A tick that is out of date is none.
  defp reviewed_row(vcs) do
    change = Quillex.GUI.ChangesPaneModel.selected_change(vcs)
    reviewed = change && Quillex.GUI.ChangesPaneModel.reviewed(vcs, change)
    item = command_item(:vcs_reviewed)

    %Toggle{
      id: item.id,
      label: item.label,
      shortcut: item.shortcut,
      tooltip: item.tooltip,
      checked?: reviewed == true,
      enabled?: vcs.active? and reviewed != nil
    }
  end

  # What there is to do with blame is there while it is on show: the menu is long.
  defp blame_rows(vcs, state) do
    on? = vcs.active? and vcs.blame.pane != nil
    item = command_item(:vcs_blame)

    toggle = %Toggle{
      id: item.id,
      label: item.label,
      shortcut: item.shortcut,
      tooltip: item.tooltip,
      checked?: on?,
      enabled?: vcs.active? and MapSet.member?(vcs.capabilities, :blame)
    }

    options = [
      %Toggle{
        id: "vcs_blame_whitespace",
        label: "Ignore whitespace in blame",
        checked?: vcs.blame.ignore_whitespace?,
        tooltip: "Look past commits that only changed spaces."
      },
      %Toggle{
        id: "vcs_blame_moves",
        label: "Follow moved lines",
        checked?: vcs.blame.follow_moves?,
        tooltip: "Look past commits that only moved or copied a line. Slower."
      },
      command_item(:vcs_open_commit)
    ]

    before = if on? or vcs.back != nil, do: [command_item(:vcs_blame_before)], else: []
    back = if vcs.back != nil, do: [command_item(:vcs_back)], else: []

    [%{toggle | enabled?: toggle.enabled? and not covered?(state)}] ++
      if(on?, do: options, else: []) ++ before ++ back
  end

  # As with blame, the answers are there while there is something to answer.
  defp bisect_rows(vcs, bisect) do
    item = command_item(:vcs_bisect)

    label =
      case bisect.phase do
        :none -> item.label
        :offered -> "Resume Bisect (step #{Quillex.VCS.Bisect.step(bisect.session)})…"
        :going -> "Bisect (step #{Quillex.VCS.Bisect.step(bisect.session)})"
        :watching -> "Bisect in a Terminal"
      end

    able? = vcs.active? and vcs.repo != nil and MapSet.member?(vcs.capabilities, :bisect)
    free? = bisect.doing == nil and not match?(%{state: :running}, bisect.run)

    answers =
      for id <- [:vcs_bisect_good, :vcs_bisect_bad, :vcs_bisect_skip],
          bisect.phase == :going,
          do: %Item{command_item(id) | enabled?: free? and bisect.session.result == nil}

    undo =
      if bisect.phase == :going,
        do: [
          %Item{
            command_item(:vcs_bisect_undo)
            | enabled?: free? and bisect.session.answers != []
          }
        ],
        else: []

    [%Item{item | label: label, enabled?: able?}] ++ answers ++ undo
  end

  defp covered?(state), do: Quillex.GUI.Comparison.covered?(state.compare)

  # Offered where there can be something to do; what a caret is on is looked at
  # when the command is given.
  defp staging_rows(vcs) do
    any? = fn area ->
      vcs.active? and vcs.staging != nil and Enum.any?(vcs.changes, &(&1.area == area))
    end

    [
      %Item{command_item(:vcs_stage) | enabled?: any?.(:unstaged)},
      %Item{command_item(:vcs_unstage) | enabled?: any?.(:staged)},
      %Item{command_item(:vcs_discard) | enabled?: any?.(:unstaged)},
      %Item{command_item(:vcs_undo_discard) | enabled?: vcs.active? and vcs.undo != nil},
      %Item{
        command_item(:vcs_commit)
        | enabled?: vcs.active? and MapSet.member?(vcs.capabilities, :staging)
      }
    ]
  end

  @not_side_by_side "Not available while comparing side by side."

  # The rows that would put a line in another row than its other half.
  defp unless_comparing(row, %{compare: :off}), do: row

  defp unless_comparing(%Toggle{} = row, _state),
    do: %{row | enabled?: false, checked?: false, tooltip: @not_side_by_side}

  defp unless_comparing(row, _state),
    do: %{row | enabled?: false, tooltip: @not_side_by_side}

  defp editor_menus(state) do
    [
      %{
        id: :file,
        icon: :file,
        tooltip: "File commands",
        items: [
          # Open a document, write a document, reconcile with disk, close.
          # Four jobs, four groups — the run of seven undivided rows read as
          # one list in which Save As and Verify File looked equally routine.
          command_item(:new),
          command_item(:open),
          %Divider{id: "file_write_divider"},
          command_item(:save),
          command_item(:save_as),
          %Divider{id: "file_disk_divider"},
          %Item{
            id: "verify",
            label: "Verify File",
            tooltip: "Check whether the file on disk differs from this buffer."
          },
          %Item{
            id: "reload",
            label: "Reload from Disk",
            tooltip: "Discard buffer contents and reread the file from disk."
          },
          %Divider{id: "file_close_divider"},
          command_item(:close)
        ]
      },
      %{
        id: :edit,
        icon: :edit,
        tooltip: "Editing commands",
        items: [
          command_item(:undo),
          command_item(:redo),
          %Divider{id: "edit_clipboard_divider"},
          command_item(:cut),
          command_item(:copy),
          command_item(:paste),
          %Divider{id: "edit_selection_divider"},
          command_item(:select_all),
          command_item(:delete_line),
          %Divider{id: "edit_find_divider"},
          command_item(:find),
          command_item(:find_replace),
          command_item(:find_next),
          # Searching one buffer and searching the whole project are different
          # jobs on different surfaces; the divider says so.
          %Divider{id: "edit_project_divider"},
          command_item(:find_in_project),
          command_item(:replace_in_project),
          %Divider{id: "edit_navigate_divider"},
          command_item(:search_filename),
          command_item(:goto_line)
        ]
      },
      %{
        id: :view,
        icon: :view,
        tooltip: "View and editor controls",
        items:
          [
            # What is on screen, then how the text itself is drawn, then folding,
            # then sizes, then the palette, then preferences about the interface.
            %Toggle{
              id: "file_nav",
              label: "File Navigator",
              checked?: state.show_file_nav,
              tooltip: "Show or hide the project file navigator."
            },
            %Divider{id: "view_text_divider"},
            %Toggle{
              id: "line_numbers",
              label: "Line Numbers",
              checked?: state.show_line_numbers,
              tooltip: "Show or hide source line numbers beside the editor."
            },
            %Toggle{
              id: "word_wrap",
              label: "Word Wrap",
              checked?: state.word_wrap,
              tooltip: "Wrap long lines at word boundaries instead of scrolling horizontally."
            }
            |> unless_comparing(state),
            %Toggle{
              id: "auto_indent",
              label: "Auto Indent",
              checked?: state.auto_indent,
              tooltip:
                "Carry the current line's indentation onto the next one when you press Enter."
            },
            %Toggle{
              id: "matching_brace",
              label: "Show Matching Brace",
              checked?: state.show_matching_brace,
              tooltip: "Outline a brace beside the cursor and its matching partner."
            },
            %Toggle{
              id: "current_line_highlight",
              label: "Highlight Current Line",
              checked?: state.highlight_current_line,
              tooltip: "Draw a subtle horizontal guide beneath the current line."
            },
            %Toggle{
              id: "current_column_highlight",
              label: "Highlight Current Column",
              checked?: state.highlight_current_column,
              tooltip: "Draw a subtle vertical guide beneath the current column."
            },
            %Toggle{
              id: "syntax_highlighting",
              label: "Syntax Highlighting",
              checked?: state.syntax_highlighting,
              tooltip:
                "Mark keywords, names, strings and comments by weight, slant and underline (no colour needed)."
            },
            # Folding is three controls that belong together and read as one
            # idea. They used to sit alone below Zoom, after everything else,
            # which made "Set Fold Level" look like an afterthought rather than
            # the third member of a group.
            %Divider{id: "view_folding_divider"},
            unless_comparing(%{command_item(:toggle_fold) | flush_left?: true}, state),
            unless_comparing(%{command_item(:unfold_all) | flush_left?: true}, state),
            %Select{
              id: "fold_level",
              label: "Set Fold Level",
              value: state.fold_level,
              options: [1, 2, 3, 4, 5],
              closed_caret: :left,
              tooltip: "Collapse all code blocks at the selected nesting level or deeper."
            }
            |> unless_comparing(state),
            %Divider{id: "view_display_divider"},
            %Slider{
              id: "text_size",
              label: "Text Size",
              value: state.text_size,
              min: Quillex.RadixCache.ViewStore.text_size_range().first,
              max: Quillex.RadixCache.ViewStore.text_size_range().last,
              tooltip: "Change the active editor font size from 12 to 72 points."
            },
            %Slider{
              id: "tab_width",
              label: "Tab Stops",
              value: state.tab_width,
              min: 2,
              max: 12,
              step: 1,
              tooltip: "Set the visual distance between tab stops from 2 to 12 spaces."
            },
            %Stepper{
              id: "chrome_zoom",
              label: "Zoom",
              value: state.chrome_zoom,
              min: Quillex.RadixCache.ViewStore.chrome_zoom_range().first,
              max: Quillex.RadixCache.ViewStore.chrome_zoom_range().last,
              step: 10,
              tooltip:
                "Scale application chrome independently from editor text. " <>
                  "Click the number to type one. " <>
                  "#{Quillex.Commands.shortcut(:zoom_in)} and " <>
                  "#{Quillex.Commands.shortcut(:zoom_out)} change it; " <>
                  "#{Quillex.Commands.shortcut(:zoom_reset)} resets it."
            },
            %Divider{id: "view_theme_divider"},
            %Select{
              id: "theme",
              label: "Theme",
              value: state.theme,
              options: Quillex.GUI.Palette.themes(),
              swatches: theme_swatches(),
              closed_caret: :left,
              options_full_width?: true,
              tooltip: "Choose the colour scheme used by the editor and the whole interface."
            },
            %Divider{id: "view_interface_divider"},
            %Toggle{
              id: "action_feedback",
              label: "Action Feedback",
              checked?: state.show_action_feedback,
              tooltip:
                "Show low-level confirmations such as copied text, undo, and reload actions."
            },
            %Toggle{
              id: "menu_shortcuts",
              label: "Keyboard Shortcuts in Menus",
              checked?: state.show_menu_shortcuts,
              tooltip: "Show or hide the right-aligned shortcut column in menus."
            },
            # Which key means "command". A Mac user's hands know ⌘; a Linux
            # user's know Ctrl; and someone with a foot in both camps knows
            # whichever they decided on, which is why this is a setting and not
            # a detection. Changing it re-letters every shortcut in every menu.
            %Divider{id: "view_modifier_divider"},
            %Select{
              id: "primary_modifier",
              label: "Command Key",
              value: state.primary_modifier,
              options: Quillex.Shortcuts.choices(),
              option_width: scaled(130, state),
              closed_caret: :left,
              tooltip:
                "Choose the main shortcut modifier. Select Command when using a Mac keyboard."
            },
            # Changing a setting changes this session. Making it the one every
            # session starts with is a separate, deliberate act — so it is a
            # command sitting under the settings it saves, not a toggle.
            %Divider{id: "view_defaults_divider"},
            %Item{
              id: "save_default_settings",
              label: "Save Settings as Default",
              flush_left?: true,
              tooltip: "Start every future session with the settings you have now."
            }
            # Search exclusions live beside the project-search controls; they
            # are not a view preference.
          ]
          |> List.flatten()
      },
      %{
        id: :help,
        icon: :help,
        tooltip: "Help and keyboard shortcuts",
        items: [
          %Item{
            id: "about",
            label: "About Quillex",
            tooltip: "Show Quillex version and project information."
          },
          %Item{id: "shortcuts", label: "Keyboard Shortcuts"}
        ]
      }
    ]
  end

  defp scaled(value, state), do: max(1, round(value * state.chrome_zoom / 100))

  # How much room a dropdown has beneath the top bar. The View menu has grown
  # to five groups and scales with the chrome zoom, so at some combination of
  # zoom and window height it stops fitting — and a row below the window edge
  # cannot be clicked, which makes a feature that IS in the menu unreachable.
  # Handing the widget the number lets it clamp and scroll instead.
  defp max_dropdown_height(%{frame: nil}), do: nil

  defp max_dropdown_height(state) do
    max(state.frame.size.height - scaled(@top_bar_height, state) - 8, 100)
  end

  # The dropdown hangs off the right of the window and extends leftward, so
  # what bounds it is the window — not the icon strip it is anchored to, which
  # is narrow and was truncating every label longer than that.
  defp max_dropdown_width(%{frame: nil}), do: nil
  defp max_dropdown_width(state), do: max(state.frame.size.width - 16, 200)

  # Whether something above the buffer pane has to be put on top again. The pane
  # itself is never replaced: a switch of the active buffer publishes another
  # document on its source, and settings and frame are applied in place.
  defp needs_reorder?(nil, _new_state), do: true

  defp needs_reorder?(old_state, new_state) do
    status_bar_changed = old_state.status_message == nil != (new_state.status_message == nil)

    side_pane_toggled?(old_state, new_state) or status_bar_changed or
      old_state.chrome_zoom != new_state.chrome_zoom
  end

  @doc false
  # A dialog or picker the root scene draws over everything, with a backdrop.
  def modal_open?(state) do
    state.show_goto_line or state.show_file_finder or state.show_unsaved_prompt or
      state.show_file_picker or state.show_nav_delete_prompt or
      state.show_save_settings_prompt or state.show_save_replace_prompt or
      state.show_project_replace_prompt or Map.get(state, :show_about, false) or
      Map.get(state, :show_shortcuts, false) or state.vcs_picker != nil or
      state.vcs_prompt != nil
  end

  # The first render has no old state, and no bar.
  defp search_bar_open?(nil), do: false
  defp search_bar_open?(%{show_search_bar: open?}), do: open?

  defp side_pane_toggled?(nil, _new_state), do: true

  defp side_pane_toggled?(old_state, new_state),
    do: side_pane_open?(old_state) != side_pane_open?(new_state)

  # Helper to create the buffer_pane TextField
  defp do_create_buffer_pane(graph, state, frame) do
    # Fetch buffer to get content for the initial render (the TextField
    # hydrates from the pane's retained snapshot when one exists)
    {:ok, buf} = Quillex.Buffer.Process.fetch_buf(state.active_buf)

    # Who holds the keyboard is recorded in the state, not inferred here. This
    # line used to read `not state.show_search_bar`, which meant that every
    # time the pane was recreated while the project search pane was open, the
    # buffer quietly took the keyboard back without the pane losing it — and
    # both consumed each keystroke.
    buffer_focused = state.keyboard_owner == :buffer and not state.show_search_bar

    text_field_data =
      buffer_pane_settings(state, frame)
      |> Map.merge(%{
        initial_text: Enum.join(buf.data, "\n"),
        initial_cursor: {buf.cursor.line, buf.cursor.col},
        mode: :multi_line,
        # STORE-BACKED: TextField is a pure view over the PANE — a stable
        # source/dispatch pair that never changes for the widget's life.
        # PaneStore follows the active buffer behind this contract, so buffer
        # switches are invisible here (see the store contract in
        # ScenicWidgets.TextField docs).
        input_mode: :store_backed,
        dispatch: Quillex.RadixCache.PaneStore,
        source: Quillex.RadixCache.PaneStore.source(),
        buffer_id: buf.uuid,
        # Token spans for whatever the pane shows, from the highlight store;
        # the style map says how each class is drawn (empty = plain text).
        highlight_source: Quillex.RadixCache.HighlightStore.source(),
        # Silent until a file is compared.
        decoration_source: Quillex.RadixCache.Sources.decorations(:main),
        # And until blame is asked for.
        annotation_source: Quillex.RadixCache.Sources.annotations(:main),
        # QA A5: a thin line either side of the text pane, none on top/bottom
        # (top would double the tab bar's edge; bottom hugs the window edge)
        border_sides: [:left, :right],
        editable: true,
        focused: buffer_focused,
        cursor_mode: :cursor,
        viewport_buffer_lines: 5,
        id: :buffer_pane
      })

    graph
    |> ScenicWidgets.TextField.add_to_graph(
      text_field_data,
      id: :buffer_pane,
      translate: frame.pin.point
    )
  end
end
