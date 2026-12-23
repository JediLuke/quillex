defmodule Quillex.Buffer.Process.Reducer do
  require Logger
  alias Quillex.Buffer.Core.{Document, History, Navigation, Position, Selection}
  alias Quillex.Structs.BufState
  alias Quillex.Buffer.Core.Search

  # ===========================================================================
  # UNDO/REDO HELPERS
  # ===========================================================================

  @doc """
  Process undo action - restore previous state from undo stack.
  """
  def process(%BufState{} = buf, :undo), do: History.undo(buf)

  # Process redo action - restore state from redo stack.
  def process(%BufState{} = buf, :redo), do: History.redo(buf)

  # ===========================================================================
  # SEARCH ACTIONS
  # ===========================================================================

  # Set search query and find all matches. The three-element form carries the
  # options the query is to be read under (:case_sensitive, :regex); the buffer
  # keeps them so every later recompute reads the document the same way.
  def process(%BufState{} = buf, {:search, query, opts})
      when is_binary(query) and query != "" and is_list(opts) do
    Search.set(buf, query, opts)
  end

  def process(%BufState{} = buf, {:search, _empty, _opts}) do
    Search.set(buf, nil)
  end

  # Mark a query's matches without moving the cursor (an open find bar's
  # query reaching a buffer switched to).
  def process(%BufState{} = buf, {:mark_search, query, opts})
      when is_binary(query) and query != "" and is_list(opts) do
    Search.mark(buf, query, opts)
  end

  def process(%BufState{} = buf, {:search_at, query, opts, position})
      when is_binary(query) and query != "" do
    Search.set_at(buf, query, opts, position)
  end

  def process(%BufState{} = buf, {:search, query}) when is_binary(query) and query != "" do
    Search.set(buf, query)
  end

  def process(%BufState{} = buf, {:search, _empty}) do
    # Empty or nil query - clear search
    Search.set(buf, nil)
  end

  # Navigate to next search match.
  def process(%BufState{search_matches: []} = buf, :find_next), do: buf

  def process(%BufState{} = buf, :find_next) do
    Search.next(buf)
  end

  # Navigate to previous search match.
  def process(%BufState{search_matches: []} = buf, :find_prev), do: buf

  def process(%BufState{} = buf, :find_prev) do
    Search.previous(buf)
  end

  # Clear search state.
  def process(%BufState{} = buf, :clear_search) do
    Search.clear(buf)
  end

  # ===========================================================================
  # REPLACE ACTIONS
  # ===========================================================================

  # Replace the current search match with replacement text.
  # After replacing, re-searches and moves to the next match.
  def process(%BufState{search_matches: []} = buf, {:replace, _replacement}), do: buf

  def process(
        %BufState{} = buf,
        {:replace, replacement}
      )
      when is_binary(replacement) do
    Search.replace(buf, replacement)
  end

  # Replace all search matches with replacement text.
  # Replaces from last match to first to preserve positions.
  def process(%BufState{search_matches: []} = buf, {:replace_all, _replacement}), do: buf

  def process(
        %BufState{} = buf,
        {:replace_all, replacement}
      )
      when is_binary(replacement) do
    Search.replace_all(buf, replacement)
  end

  # Replace a named set of occurrences — what the search pane's per-match and
  # per-file buttons do. Unlike {:replace_all, _} this does not consult the
  # buffer's own search state, so a replace driven from the pane neither needs
  # nor disturbs a search running in the editor.
  def process(%BufState{} = buf, {:replace_matches, occurrences, replacement})
      when is_list(occurrences) and is_binary(replacement) do
    Search.replace_matches(buf, occurrences, replacement)
  end

  # The same, for occurrences found by a `{query, opts}` search: with Regex on
  # the replacement is a template, expanded per occurrence.
  def process(%BufState{} = buf, {:replace_matches, occurrences, replacement, {query, opts}})
      when is_list(occurrences) and is_binary(replacement) do
    Search.replace_matches(buf, occurrences, replacement, {query, opts})
  end

  # ===========================================================================
  # EXISTING BUFFER ACTIONS (with undo support)
  # ===========================================================================

  # Set the buffer data directly (used for syncing from TextField on resize/switch)
  def process(%Quillex.Structs.BufState{} = buf, {:set_data, lines}) when is_list(lines) do
    %{buf | data: lines}
  end

  # File ▸ Reload from Disk: a revert the user asked for. Unlike an external
  # reload it is one undo step, so Ctrl+Z puts the unsaved text back exactly
  # (History.undo recomputes dirty? against clean_data).
  def process(%BufState{} = buf, {:revert_to_disk, lines}) when is_list(lines) do
    %{
      History.push(buf)
      | data: lines,
        clean_data: lines,
        selection: nil,
        dirty?: false,
        external_change: nil
    }
  end

  # Whole lines for whole lines, from line `first` on, in one undo step: a change
  # put back to what it was in another version. It was worked out from a copy of
  # the text, so nothing is done to one that has changed since. A document is
  # never without a line.
  def process(%BufState{} = buf, {:replace_lines, first, was, lines, line_count}) do
    {before, rest} = Enum.split(buf.data, first - 1)
    {found, rest} = Enum.split(rest, length(was))

    if found == was and length(buf.data) == line_count do
      [_ | _] = data = before ++ lines ++ rest

      buf
      |> History.push()
      |> Map.merge(%{data: data, selection: nil, dirty?: true})
      |> Navigation.move_cursor({min(first, length(data)), 1})
    else
      buf
    end
  end

  # Replace a clean document after its backing file changes. External reloads
  # are a new baseline, not an undoable user edit. Preserve the cursor where
  # possible, clamp it into the new document, and clear stale selection/history.
  def process(%BufState{} = buf, {:reload_from_disk, lines}) when is_list(lines) do
    cursor = {buf.cursor.line, buf.cursor.col}

    %{
      buf
      | data: lines,
        clean_data: lines,
        selection: nil,
        dirty?: false,
        external_change: nil,
        undo_stack: [],
        redo_stack: []
    }
    |> Navigation.move_cursor(cursor)
  end

  # The file's line ending, as found on (re)load.
  def process(%BufState{} = buf, {:set_line_ending, ending}) when ending in [:lf, :crlf] do
    %{buf | line_ending: ending}
  end

  # Set the cursor position directly (used for syncing from TextField on resize/switch)
  # Also clears selection since clicking to position cursor should deselect
  def process(%Quillex.Structs.BufState{} = buf, {:set_cursor, {line, col}})
      when line >= 1 and col >= 1 do
    buf
    |> Navigation.move_cursor({line, col})
    |> Map.put(:selection, nil)
  end

  def process(%Quillex.Structs.BufState{} = buf, {:move_cursor, direction, x}) do
    buf |> Navigation.move_cursor(direction, x)
  end

  def process(%Quillex.Structs.BufState{} = buf, {:move_cursor, :line_end}) do
    buf |> Navigation.move_cursor(:line_end)
  end

  def process(%Quillex.Structs.BufState{} = buf, {:move_cursor, :line_start}) do
    buf |> Navigation.move_cursor(:line_start)
  end

  def process(%Quillex.Structs.BufState{} = buf, {:move_cursor, :doc_start}) do
    buf |> Navigation.move_cursor(:doc_start)
  end

  def process(%Quillex.Structs.BufState{} = buf, {:move_cursor, :doc_end}) do
    buf |> Navigation.move_cursor(:doc_end)
  end

  def process(%Quillex.Structs.BufState{} = buf, {:move_cursor, {:page_up, n}})
      when is_integer(n) and n > 0 do
    buf |> Navigation.move_cursor({:page_up, n})
  end

  def process(%Quillex.Structs.BufState{} = buf, {:move_cursor, {:page_down, n}})
      when is_integer(n) and n > 0 do
    buf |> Navigation.move_cursor({:page_down, n})
  end

  def process(%Quillex.Structs.BufState{} = buf, {:select_text, direction, count}) do
    buf |> Selection.select_text(direction, count)
  end

  # Extend (or start) a selection to an absolute position. Shift+Up/Down under
  # word wrap arrives here rather than as {:select_text, :up, 1}: which
  # character is "one row up" depends on how the view wrapped the line, which
  # only the widget knows, so it resolves the position and sends it whole.
  def process(%Quillex.Structs.BufState{} = buf, {:select_to, {line, col}})
      when line >= 1 and col >= 1 do
    buf |> Selection.select_to({line, col})
  end

  # Shift+Home / Shift+End. The target is named rather than given, because
  # only the buffer knows where this line actually ends — the pane's copy of
  # the document is a mirror, and a mirror can be one buffer switch out of
  # date.
  def process(%Quillex.Structs.BufState{cursor: c} = buf, {:select_to, :line_start}) do
    Selection.select_to(buf, {c.line, 1})
  end

  def process(%Quillex.Structs.BufState{cursor: c} = buf, {:select_to, :line_end}) do
    text = Enum.at(buf.data, c.line - 1, "")
    Selection.select_to(buf, {c.line, String.length(text) + 1})
  end

  # Ctrl+Shift+Home / Ctrl+Shift+End, named for the same reason: text typed
  # a moment earlier may still be on its way, so only the buffer knows
  # where the document ends when the key is acted on.
  def process(%Quillex.Structs.BufState{} = buf, {:select_to, :doc_start}) do
    Selection.select_to(buf, {1, 1})
  end

  def process(%Quillex.Structs.BufState{data: data} = buf, {:select_to, :doc_end}) do
    last = length(data)
    Selection.select_to(buf, {last, String.length(List.last(data)) + 1})
  end

  def process(%Quillex.Structs.BufState{} = buf, :clear_selection) do
    %{buf | selection: nil}
  end

  def process(%Quillex.Structs.BufState{} = buf, :select_all) do
    Selection.select_all(buf)
  end

  # Select a range from start to end position (used for mouse drag selection)
  #
  # Both ends are clamped to the text: a drag keeps the position it was
  # pressed at, and an edit made while the button is down (Ctrl+Z, Ctrl+X)
  # can shorten the text under it (QA B-363).
  def process(%Quillex.Structs.BufState{} = buf, {:select_range, start_pos, end_pos}) do
    # Convert positions to selection format and update cursor
    {start_line, start_col} = Position.clamp(buf.data, start_pos)
    {end_line, end_col} = Position.clamp(buf.data, end_pos)

    # Create selection structure using tuple format: %{start: {line, col}, end: {line, col}}
    selection = %{
      start: {start_line, start_col},
      end: {end_line, end_col}
    }

    # Update cursor to end position using proper Cursor struct
    new_cursor = Quillex.Structs.BufState.Cursor.new(end_line, end_col)
    %{buf | cursor: new_cursor, selection: selection}
  end

  # Enter over a selection replaces it, as typing does: one undo step that
  # deletes the selected text, then breaks the line there. Leaving the
  # selection in place let the next key replace a stale range on another line
  # (QA B-061).
  def process(%BufState{} = buf, {:newline, mode}) when mode in [:at_cursor, :no_indent] do
    buf
    |> History.push()
    |> Selection.delete_selected_text()
    |> insert_newline(mode)
  end

  # here `below_cursor` implies the cursor is in NORMAL mode, though I dunno if it makes any difference really
  def process(%BufState{} = buf, {:newline, :below_cursor}) do
    c = buf.cursor
    current_line = Enum.at(buf.data, c.line - 1) || ""
    indent = extract_leading_whitespace(current_line)

    buf
    |> History.push()
    |> Document.insert_new_line(:at_cursor)
    |> apply_indent_to_new_line(c.line + 1, indent)
    |> Navigation.move_cursor({c.line + 1, String.length(indent) + 1})
  end

  def process(%BufState{} = buf, {:insert, text, :at_cursor}) do
    c = buf.cursor

    # Push undo BEFORE making changes
    buf_with_undo = History.push(buf)

    # Handle selection replacement - delete selection first, then insert normally
    if buf.selection != nil do
      # Delete the selected text and clear selection
      buf_after_deletion = Selection.delete_selected_text(buf_with_undo)
      cursor = buf_after_deletion.cursor

      # Use multi-line insert function which returns {buffer, final_cursor_pos}
      {buf_after_insert, {final_line, final_col}} =
        Document.insert_multi_line_text(
          buf_after_deletion,
          {cursor.line, cursor.col},
          text
        )

      # Move cursor to the final position
      Navigation.move_cursor(buf_after_insert, {final_line, final_col})
    else
      # No selection - normal insertion and cursor movement
      # Use multi-line insert function which returns {buffer, final_cursor_pos}
      {buf_after_insert, {final_line, final_col}} =
        Document.insert_multi_line_text(buf_with_undo, {c.line, c.col}, text)

      # Move cursor to the final position
      Navigation.move_cursor(buf_after_insert, {final_line, final_col})
    end
  end

  # Tab and Shift+Tab with a selection spanning lines indent and unindent
  # every selected line, as one undo step, the selection kept (README: "Tab
  # and Shift+Tab indent and unindent"; QA B-063). Tab used to replace the
  # lines with one tab; Shift+Tab unindented the caret's line only. Empty
  # lines are not indented, so no trailing whitespace is made.
  def process(%BufState{selection: %{start: {l1, _}, end: {l2, _}}} = buf, {:indent, :selection})
      when l1 != l2 do
    shift_selected_lines(buf, fn
      "" -> {"", 0}
      line -> {"\t" <> line, 1}
    end)
  end

  def process(%BufState{selection: %{start: {l1, _}, end: {l2, _}}} = buf, {:unindent, tab_width})
      when l1 != l2 and is_integer(tab_width) and tab_width > 0 do
    shift_selected_lines(buf, fn line ->
      remove = unindent_width(line, tab_width)
      {String.slice(line, remove..-1//1), -remove}
    end)
  end

  def process(%BufState{cursor: cursor} = buf, {:unindent, tab_width})
      when is_integer(tab_width) and tab_width > 0 do
    line = Enum.at(buf.data, cursor.line - 1, "")
    remove = unindent_width(line, tab_width)

    if remove == 0 do
      buf
    else
      new_line = String.slice(line, remove..-1//1) || ""

      buf
      |> History.push()
      |> Map.update!(:data, &List.replace_at(&1, cursor.line - 1, new_line))
      |> Navigation.move_cursor({cursor.line, max(1, cursor.col - remove)})
    end
  end

  def process(%BufState{cursor: c} = buf, {:insert, :line, clipboard_text, :below_cursor_line}) do
    # minus one index for zero based index but then plus one cause it's the next line, so they cancel and it's just c.line
    buf_with_undo = History.push(buf)
    new_data = List.insert_at(buf_with_undo.data, c.line, clipboard_text)
    %{buf_with_undo | data: new_data}
  end

  def process(%BufState{} = buf, :empty_buffer) do
    buf
    |> History.push()
    |> Document.empty_buffer()
  end

  def process(%BufState{} = buf, {:delete, :before_cursor}) do
    # Push undo BEFORE making changes
    buf_with_undo = History.push(buf)

    # If there's a selection, delete the selection instead of just one character
    if buf.selection != nil do
      Selection.delete_selected_text(buf_with_undo)
    else
      cursor = buf_with_undo.cursor
      Document.delete_char_before_cursor(buf_with_undo, cursor)
    end
    |> unless_unchanged(buf)
  end

  def process(%BufState{} = buf, {:delete, :at_cursor}) do
    # Push undo BEFORE making changes
    buf_with_undo = History.push(buf)

    # If there's a selection, delete the selection instead of just one character
    if buf.selection != nil do
      Selection.delete_selected_text(buf_with_undo)
    else
      cursor = buf_with_undo.cursor
      Document.delete_char_after_cursor(buf_with_undo, cursor)
    end
    |> unless_unchanged(buf)
  end

  # Pure clipboard-command semantics. The process shell performs the copy
  # effect before invoking these transitions; the reducer only describes the
  # resulting document change.
  def process(%BufState{} = buf, {:copy, :selection}), do: buf
  def process(%BufState{selection: nil} = buf, {:cut, :selection}), do: buf

  def process(%BufState{} = buf, {:cut, :selection}) do
    buf |> History.push() |> Selection.delete_selected_text()
  end

  # Delete selection without copying to clipboard (used by TextField cut operation)
  def process(%BufState{selection: nil} = buf, {:delete, :selection}) do
    # No selection, do nothing
    buf
  end

  def process(%BufState{} = buf, {:delete, :selection}) do
    # Push undo before deletion
    buf_with_undo = History.push(buf)
    Selection.delete_selected_text(buf_with_undo)
  end

  # Delete the entire line under the cursor (Ctrl+D), or every line a
  # selection touches (Sublime's Delete Line; QA B-079: only the caret's line
  # went, and undo lost the selection because it was cleared before the push).
  # If no line is left, the buffer becomes one empty line. The cursor goes to
  # column 1 of the line that slid up, or of the new last line.
  def process(%BufState{} = buf, :delete_line) do
    {first, last} = delete_line_range(buf)
    remaining = Enum.take(buf.data, first - 1) ++ Enum.drop(buf.data, last)

    {new_data, new_line} =
      case remaining do
        [] -> {[""], 1}
        _ -> {remaining, min(first, length(remaining))}
      end

    buf
    |> History.push()
    |> Map.merge(%{data: new_data, selection: nil})
    |> Navigation.move_cursor({new_line, 1})
    |> unless_unchanged(buf)
  end

  # Ctrl+Shift+Arrow: move a word AND take the text with you. Ctrl+Shift+Right
  # used to move the cursor a word and select nothing at all — every other
  # movement key extends the selection when Shift is held, and this one
  # quietly did not.
  def process(buf, {:select_text, :next_word}) do
    Selection.select_to(buf, Quillex.Buffer.Utils.next_word_coords(buf))
  end

  def process(buf, {:select_text, :prev_word}) do
    Selection.select_to(buf, Quillex.Buffer.Utils.prev_word_coords(buf))
  end

  def process(buf, {:move_cursor, :next_word}) do
    new_cursor_coords = Quillex.Buffer.Utils.next_word_coords(buf)

    buf
    |> Navigation.move_cursor(new_cursor_coords)
  end

  def process(buf, {:move_cursor, :prev_word}) do
    new_cursor_coords = Quillex.Buffer.Utils.prev_word_coords(buf)

    buf
    |> Navigation.move_cursor(new_cursor_coords)
  end

  # Ctrl+Backspace and Ctrl+Delete: remove a whole word rather than a
  # character. The span is the same one the word-wise cursor movement uses, so
  # deleting a word and moving over it agree about where words begin.
  # With a selection, Ctrl+Backspace / Ctrl+Delete delete it, as Backspace
  # and Delete do, rather than a word beside a selection left standing (QA
  # B-061).
  def process(%BufState{selection: %{}} = buf, {:delete, word})
      when word in [:prev_word, :next_word] do
    buf
    |> History.push()
    |> Selection.delete_selected_text()
  end

  # At a line's edge the "word" is the line break, so the lines join, as
  # Backspace and Delete join them there (QA B-175).
  def process(%BufState{} = buf, {:delete, :prev_word}) do
    {line, target_col} = Quillex.Buffer.Utils.prev_word_coords(buf)
    c = buf.cursor

    cond do
      line != c.line -> process(buf, {:delete, :before_cursor})
      target_col == c.col -> buf
      true -> delete_span(buf, line, target_col, c.col)
    end
  end

  def process(%BufState{} = buf, {:delete, :next_word}) do
    {line, target_col} = Quillex.Buffer.Utils.next_word_coords(buf)
    c = buf.cursor

    cond do
      line != c.line -> process(buf, {:delete, :at_cursor})
      target_col == c.col -> buf
      true -> delete_span(buf, line, c.col, target_col)
    end
  end

  # Mark buffer clean without writing to disk (used by FileAPI after it writes directly)
  def process(%Quillex.Structs.BufState{} = buf, :mark_clean) do
    %{buf | dirty?: false, clean_data: buf.data, external_change: nil}
  end

  # Clean means "what is on disk": the lines that were WRITTEN. An edit that
  # reached the buffer while they were being written is not among them, so
  # the buffer stays dirty (QA B-154). History compares against clean_data
  # the same way.
  def process(%Quillex.Structs.BufState{} = buf, {:mark_clean, written}) when is_list(written) do
    %{buf | dirty?: buf.data != written, clean_data: written, external_change: nil}
  end

  def process(%BufState{} = buf, {:mark_external_change, change})
      when change in [:modified, :deleted] do
    %{buf | external_change: change}
  end

  def process(%BufState{} = buf, :clear_external_change) do
    %{buf | external_change: nil}
  end

  # Update buffer name and source file path without writing to disk.
  # Used by FileAPI.save_as/1 after it has already written the file, so that
  # the buffer metadata (name, source) reflects the new file association.
  def process(%Quillex.Structs.BufState{} = buf, {:set_file_path, file_path})
      when is_binary(file_path) do
    %{buf | name: Path.basename(file_path), source: %{filepath: file_path}}
  end

  def process(%Quillex.Structs.BufState{} = _buf, {:set_overlay, :window_manager}) do
    # TODO the problem here is that we need to bubble it up to flamelex...
    :ignore
  end

  # Special case for :ignore - it's meant to be ignored, so don't log a warning
  def process(%Quillex.Structs.BufState{} = _buf, :ignore) do
    :ignore
  end

  def process(%Quillex.Structs.BufState{} = _buf, action) do
    Logger.warning("Unhandled buffer action: #{inspect(action)}")
    :ignore
  end

  # ---------------------------------------------------------------------------
  # EDITING HELPERS
  # ---------------------------------------------------------------------------

  # A delete that removed no text is not an edit: Backspace at the start of
  # the document, Delete at its end, Ctrl+D on an empty buffer. Keep where it
  # left the caret and selection, but not the undo step it pushed: that
  # marked a saved file unsaved and threw away the redo history (QA B-067).
  defp unless_unchanged(%BufState{data: data} = edited, %BufState{data: data} = before) do
    %{
      edited
      | undo_stack: before.undo_stack,
        redo_stack: before.redo_stack,
        dirty?: before.dirty?
    }
  end

  defp unless_unchanged(%BufState{} = edited, _before), do: edited

  defp delete_span(buf, line, from_col, to_col) do
    text = Enum.at(buf.data, line - 1, "")
    before = String.slice(text, 0, from_col - 1)
    rest = String.slice(text, to_col - 1, String.length(text) - to_col + 1)

    buf
    |> History.push()
    |> Map.put(:data, List.replace_at(buf.data, line - 1, before <> rest))
    |> Map.put(:dirty?, true)
    |> Navigation.move_cursor({line, from_col})
  end

  defp insert_newline(%BufState{cursor: c} = buf, :at_cursor) do
    current_line = Enum.at(buf.data, c.line - 1) || ""
    indent = extract_leading_whitespace(current_line)

    buf
    |> Document.insert_new_line(:at_cursor)
    |> apply_indent_to_new_line(c.line + 1, indent)
    |> Navigation.move_cursor({c.line + 1, String.length(indent) + 1})
  end

  # Enter with auto-indent turned off: a plain new line, cursor at column 1.
  defp insert_newline(%BufState{cursor: c} = buf, :no_indent) do
    buf
    |> Document.insert_new_line(:at_cursor)
    |> Navigation.move_cursor({c.line + 1, 1})
  end

  # One leading tab, or up to tab_width leading spaces.
  defp unindent_width("\t" <> _, _tab_width), do: 1

  defp unindent_width(line, tab_width) do
    [spaces] = Regex.run(~r/^ */, line)
    min(tab_width, String.length(spaces))
  end

  # The lines Delete Line removes: the caret's, or those a selection covers
  # (a last line it only touches at column 1 is not covered, as for Tab).
  defp delete_line_range(%BufState{selection: nil, cursor: c}), do: {c.line, c.line}

  defp delete_line_range(%BufState{selection: %{start: a, end: b}}) do
    {{first, _}, {last, last_col}} = Enum.min_max([a, b])
    if last > first and last_col == 1, do: {first, last - 1}, else: {first, last}
  end

  # Rewrite the lines a multi-line selection covers with `fun`, which returns
  # each new line and how many columns it gained (negative: lost). A last
  # line the selection only touches at column 1 is not covered (Sublime).
  # Both ends of the selection, and the caret, move with their line's text;
  # an end at column 1 of an indented line stays there, taking in the indent.
  defp shift_selected_lines(%BufState{selection: %{start: a, end: b}, cursor: c} = buf, fun) do
    {{first, _}, {last, last_col}} = Enum.min_max([a, b])
    last = if last_col == 1, do: last - 1, else: last

    # One split, one map, one join: an `Enum.at` and a `List.replace_at` per
    # covered line made Select All + Tab quadratic on a big file (QA B-111).
    {before_lines, from_first} = Enum.split(buf.data, first - 1)
    {covered, after_lines} = Enum.split(from_first, last - first + 1)
    shifted = Enum.map(covered, fun)
    shifts = first..last |> Enum.zip(shifted) |> Map.new()

    if Enum.all?(shifts, fn {_n, {_line, delta}} -> delta == 0 end) do
      buf
    else
      move = fn {line, col} ->
        case shifts do
          %{^line => {_, delta}} when delta > 0 and col == 1 -> {line, 1}
          %{^line => {_, delta}} -> {line, max(1, col + delta)}
          _ -> {line, col}
        end
      end

      data = before_lines ++ Enum.map(shifted, &elem(&1, 0)) ++ after_lines

      {cl, cc} = move.({c.line, c.col})

      buf
      |> History.push()
      |> Map.put(:data, data)
      |> Map.put(:selection, %{start: move.(a), end: move.(b)})
      |> Map.put(:cursor, Quillex.Structs.BufState.Cursor.new(cl, cc))
    end
  end

  # ---------------------------------------------------------------------------
  # AUTO-INDENT HELPERS
  # ---------------------------------------------------------------------------

  # Extract leading whitespace (spaces and tabs) from a line string.
  # Returns the whitespace prefix, or empty string if none.
  defp extract_leading_whitespace(line) do
    case Regex.run(~r/^([\t ]+)/, line) do
      [_, indent] -> indent
      _ -> ""
    end
  end

  # Apply an indent prefix to a newly inserted line. If indent is empty, returns
  # buf unchanged. Otherwise replaces any existing leading whitespace on the
  # target line with the given indent string.
  defp apply_indent_to_new_line(buf, _line_number, ""), do: buf

  defp apply_indent_to_new_line(%BufState{} = buf, line_number, indent) do
    line = Enum.at(buf.data, line_number - 1) || ""
    stripped = String.replace(line, ~r/^[\t ]+/, "")
    new_line = indent <> stripped
    new_data = List.replace_at(buf.data, line_number - 1, new_line)
    %{buf | data: new_data}
  end
end
