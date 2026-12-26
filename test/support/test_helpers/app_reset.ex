defmodule Quillex.TestHelpers.AppReset do
  @moduledoc """
  Return the running editor to a known-clean state.

  The whole spex suite shares ONE app instance, so by the later files it has
  accumulated a dozen buffers, possibly an open file navigator, a scrolled
  pane and whatever selection the previous scenario left behind. Scenarios
  written against a fresh editor then fail for reasons that have nothing to
  do with what they test — and they fail *differently* run to run, which is
  what makes such failures look random.

  Call this from a spex's `setup_all` to start from a floor rather than
  from wherever the previous file stopped.

  Buffers are closed through the buffer store rather than by clicking
  File → Close: a menu click can be lost, and a reset that silently does
  not happen is worse than no reset at all.
  """

  @doc """
  Close every buffer but one, empty it, and dismiss any overlay.

  Returns `:ok` once the editor is holding a single empty buffer (or after
  the attempt budget is spent — this is best-effort by design; it must never
  be the thing that fails a test).
  """
  def reset! do
    reset_layout!()
    close_extra_buffers()
    clear_active_buffer()
    :ok
  end

  @doc """
  Reset only the LAYOUT: dismiss overlays and close the file navigator.

  Safe for every spex, including those that deliberately build on buffers
  opened by earlier files — it touches no document state.

  Closing the navigator matters more than it sounds: while it is open the
  editor pane starts 250px to the right, so any test clicking at a fixed x
  hits the sidebar instead of the document. That single leak produced
  "the click did nothing" failures in unrelated spex for weeks.
  """
  def reset_layout! do
    dismiss_overlays()
    Quillex.RadixCache.VcsStore.leave()
    Quillex.RadixCache.VcsStore.sync()
    # What the sidebar held before the mode comes back first, to be closed too.
    Quillex.RadixCache.ViewStore.close_changes()
    Quillex.RadixCache.ViewStore.close_file_nav()
    Quillex.RadixCache.ViewStore.close_project_search()
    reset_display!()
    Process.sleep(200)
    :ok
  end

  @doc """
  Point the project (the file navigator's root, which project search uses)
  back at the working directory.

  A spex that searches its own temporary tree leaves the project rooted
  there, so the next file's project search finds nothing it wrote under
  `File.cwd!()`.
  """
  def reset_project_root! do
    Quillex.RadixCache.ViewStore.set_file_nav_path(File.cwd!())
    Process.sleep(100)
    :ok
  end

  @doc """
  Put the display settings back to their defaults.

  A spex that scales the chrome up to check that a menu still fits will set it
  back afterwards — unless the assertion between the two fails, at which point
  the zoom stays where it was for the whole rest of the run. Every window
  after it is drawn at 130%, which looks like a rendering bug and is really
  just the previous file's mess.

  The same goes for the modifier key: a spex that switches the editor to a Mac
  keyboard and fails partway leaves every later spex pressing keys the editor
  no longer answers to, which is a spectacularly confusing way to fail.

  And Action Feedback: a spex that turns it off and fails before turning it
  back on leaves every later spex waiting for "Copied" or "Applied undo"
  toasts that will never come.

  And the find bar's Match Case and Regex, which outlive the bar: left on,
  the next file's plain find matches a pattern.

  And Word Wrap, off by default. A spex that turns it on and never off left
  every later file wrapped: a long line that should scroll sideways wrapped
  instead, and a drag past the view's left edge had nothing to scroll.

  And the current line and column highlights, off by default: 40_view_guides
  turns both on from the View menu and leaves them on.

  And the sidebar's width, 250 by default: 31 and 60 drag it, and opening
  the project search pane widens it to at least 360, the pane's minimum. A
  file that measures rows against the sidebar (27's sideways wheel needs a
  row wider than it) then ran against whatever width the last file left.

  And the theme: 45, 60, 317 and 319 choose others, and a file that names a
  colour (31's divider, 33's rows) means the default theme's.
  """
  def reset_display! do
    Quillex.RadixCache.ViewStore.set_chrome_zoom(100)
    Quillex.RadixCache.ViewStore.set_text_size(24)
    Quillex.RadixCache.ViewStore.set_primary_modifier(:ctrl)
    Quillex.RadixCache.ViewStore.reset_search_opts()

    # Only a toggle exists, so read first: toggling blind would turn it off.
    unless Quillex.RadixCache.ViewStore.get_state().show_action_feedback,
      do: Quillex.RadixCache.ViewStore.toggle_action_feedback()

    if Quillex.RadixCache.ViewStore.get_state().word_wrap,
      do: Quillex.RadixCache.ViewStore.toggle_word_wrap()

    unless Quillex.RadixCache.ViewStore.get_state().highlight_matching_words,
      do: Quillex.RadixCache.ViewStore.toggle_matching_words()

    Quillex.RadixCache.ViewStore.set_current_line_highlight(false)
    Quillex.RadixCache.ViewStore.set_current_column_highlight(false)
    Quillex.RadixCache.ViewStore.set_file_nav_width(250)
    Quillex.RadixCache.ViewStore.set_diff_split(500)
    Quillex.RadixCache.ViewStore.set_theme(:alchemical_dark)

    :ok
  end

  defp dismiss_overlays do
    # Escape closes menus, the search bar and dialogs. Twice, because the
    # first may be consumed by a dropdown and the second by the search bar.
    ScenicMcp.Probes.send_keys("escape", [])
    Process.sleep(120)
    ScenicMcp.Probes.send_keys("escape", [])
    Process.sleep(180)
  end

  defp close_extra_buffers do
    Enum.reduce_while(1..20, :ok, fn _, _ ->
      case Quillex.Buffer.list() do
        buffers when length(buffers) <= 1 ->
          {:halt, :ok}

        [_keep | rest] ->
          Enum.each(rest, &Quillex.Buffer.close(&1, :discard))

          Process.sleep(200)
          {:cont, :ok}
      end
    end)
  end

  defp clear_active_buffer do
    case Quillex.Buffer.list() do
      [buf_ref | _] ->
        # Select everything and delete it, then park the cursor at the top.
        Quillex.Buffer.dispatch(buf_ref, [
          :select_all,
          {:delete, :selection},
          {:set_cursor, {1, 1}}
        ])

        Process.sleep(150)
        :ok

      _ ->
        :ok
    end
  end
end
