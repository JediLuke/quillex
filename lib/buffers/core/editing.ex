defmodule Quillex.Buffer.Core.Navigation do
  @moduledoc "Pure cursor and document-navigation transitions."
  alias Quillex.Structs.BufState.Cursor
  alias Quillex.Buffer.Core.Position
  require Logger

  def move_cursor(%{cursor: c} = buf, {line, col})
      when is_integer(line) and is_integer(col) and line >= 1 and col >= 1 do
    # Clamp into the document. A cursor outside the buffer is not a
    # meaningful state: it crashed the next edit (String.split_at on the
    # nil line), and it is reachable in normal use — click below the last
    # line, or carry a line-26 cursor onto a 3-line buffer during a switch.
    # Clamping is also the behaviour users expect from every editor.
    %{buf | cursor: c |> Cursor.move(Position.clamp(buf.data, {line, col}))}
  end

  def move_cursor(%{cursor: _c} = buf, {line, _col} = coords) when is_integer(line) do
    Logger.warning("CANT MOVE TO #{inspect(coords)}")
    # %{buf | cursor: c |> Cursor.move(coords)}
    buf
  end

  def move_cursor(%{cursor: c, selection: _selection} = buf, :line_end)
      when buf.selection != nil do
    current_line = Enum.at(buf.data, c.line - 1) || ""
    # need extra column cause of zero vs one based indexing, columns start at 1 god damnit!!
    new_col = String.length(current_line) + 1
    new_cursor = c |> Cursor.move({c.line, new_col})
    %{buf | cursor: new_cursor, selection: nil}
  end

  def move_cursor(%{cursor: c} = buf, :line_end) do
    current_line = Enum.at(buf.data, c.line - 1) || ""
    # need extra column cause of zero vs one based indexing, columns start at 1 god damnit!!
    new_col = String.length(current_line) + 1
    move_cursor(buf, {c.line, new_col})
  end

  def move_cursor(%{cursor: c, selection: _selection} = buf, :line_start)
      when buf.selection != nil do
    # Move cursor to beginning of current line (column 1) and clear selection
    new_cursor = c |> Cursor.move({c.line, 1})
    %{buf | cursor: new_cursor, selection: nil}
  end

  def move_cursor(%{cursor: c} = buf, :line_start) do
    # Move cursor to beginning of current line (column 1)
    new_cursor = c |> Cursor.move({c.line, 1})
    %{buf | cursor: new_cursor}
  end

  def move_cursor(%{cursor: c, selection: _selection} = buf, :doc_start)
      when buf.selection != nil do
    # Ctrl+Home: move cursor to very first character of document, clear selection
    new_cursor = c |> Cursor.move({1, 1})
    %{buf | cursor: new_cursor, selection: nil}
  end

  def move_cursor(%{cursor: c} = buf, :doc_start) do
    # Ctrl+Home: move cursor to very first character of document
    new_cursor = c |> Cursor.move({1, 1})
    %{buf | cursor: new_cursor}
  end

  def move_cursor(%{cursor: c, selection: _selection} = buf, :doc_end)
      when buf.selection != nil do
    # Ctrl+End: move cursor to end of last line in document, clear selection
    last_line = length(buf.data)
    last_col = String.length(Enum.at(buf.data, last_line - 1) || "") + 1
    new_cursor = c |> Cursor.move({last_line, last_col})
    %{buf | cursor: new_cursor, selection: nil}
  end

  def move_cursor(%{cursor: c} = buf, :doc_end) do
    # Ctrl+End: move cursor to end of last line in document
    last_line = length(buf.data)
    last_col = String.length(Enum.at(buf.data, last_line - 1) || "") + 1
    new_cursor = c |> Cursor.move({last_line, last_col})
    %{buf | cursor: new_cursor}
  end

  # Page Up / Page Down are Up and Down by a screenful, so they run through
  # the same transition: the line is clamped to the document, the column to
  # the line, and the column the cursor wants is left alone. They used to
  # carry `c.col` onto the new line untouched, which put the cursor past the
  # end of any shorter line it landed on.
  def move_cursor(%{cursor: c} = buf, {:page_up, n}) when is_integer(n) and n > 0 do
    %{buf | cursor: move_cursor_with_bounds(buf, c, :up, n), selection: nil}
  end

  def move_cursor(%{cursor: c} = buf, {:page_down, n}) when is_integer(n) and n > 0 do
    %{buf | cursor: move_cursor_with_bounds(buf, c, :down, n), selection: nil}
  end

  # Handle cursor movement when there's an active selection
  # This must come before the general move_cursor/3 clause for pattern matching to work correctly
  def move_cursor(%{selection: selection} = buf, direction, count) when selection != nil do
    # TODO no idea how this is gonna work with multiple cursor...
    c = buf.cursor

    # When there's a selection, position cursor at the appropriate end of selection
    # based on the direction of movement
    {start_line, start_col} = selection.start
    {end_line, end_col} = selection.end

    # Normalize selection - determine which end is actually the start/end
    {{sel_start_line, sel_start_col}, {sel_end_line, sel_end_col}} =
      if start_line < end_line or (start_line == end_line and start_col <= end_col) do
        {selection.start, selection.end}
      else
        {selection.end, selection.start}
      end

    # Position cursor at the appropriate end of selection based on direction.
    # Collapsing onto an edge of the selection is an absolute move — it puts
    # the cursor somewhere the user chose by selecting there — so it takes the
    # wanted column with it, and Down from a collapsed selection then aims at
    # the edge it collapsed onto.
    positioned_cursor =
      case direction do
        :left ->
          # When moving left, start from the beginning of selection
          Cursor.move(c, {sel_start_line, sel_start_col})

        :right ->
          # When moving right, start from the end of selection
          Cursor.move(c, {sel_end_line, sel_end_col})

        :up ->
          # When moving up, start from the beginning of selection
          Cursor.move(c, {sel_start_line, sel_start_col})

        :down ->
          # When moving down, start from the end of selection
          Cursor.move(c, {sel_end_line, sel_end_col})

        _ ->
          # For other directions, default to current cursor position
          c
      end

    new_cursor = move_cursor_with_bounds(buf, positioned_cursor, direction, count)

    %{buf | cursor: new_cursor, selection: nil}
  end

  def move_cursor(buf, direction, x) do
    # TODO no idea how this is gonna work with multiple cursor...
    c = buf.cursor

    new_cursor = move_cursor_with_bounds(buf, c, direction, x)

    %{buf | cursor: new_cursor}
  end

  @doc """
  Move a cursor one step in a direction, kept inside the document.

  Vertical and horizontal movement differ in what they do to the column the
  cursor wants. Up and Down land on `min(desired_col, end of that line)` and
  leave the wanted column where it was, so a run of short lines is something
  the cursor walks over rather than something that resets it. Left and Right
  establish a new wanted column, because the user just chose one.
  """
  def move_cursor_with_bounds(buf, cursor, direction, count) do
    case direction do
      :up ->
        move_to_line(buf, cursor, max(1, cursor.line - count))

      :down ->
        move_to_line(buf, cursor, min(length(buf.data), cursor.line + count))

      # Left at column 1 and Right at the end of a line cross the line break,
      # as in every editor; so Shift+Left/Right can select across it (QA B-068).
      :left when cursor.col == 1 and cursor.line > 1 ->
        above = Cursor.move(cursor, {cursor.line - 1, end_col(buf, cursor.line - 1)})
        if count > 1, do: move_cursor_with_bounds(buf, above, :left, count - 1), else: above

      :left ->
        Cursor.move(cursor, {cursor.line, max(1, cursor.col - count)})

      :right ->
        last_col = end_col(buf, cursor.line)

        if cursor.col >= last_col and cursor.line < length(buf.data) do
          below = Cursor.move(cursor, {cursor.line + 1, 1})
          if count > 1, do: move_cursor_with_bounds(buf, below, :right, count - 1), else: below
        else
          Cursor.move(cursor, {cursor.line, min(last_col, cursor.col + count)})
        end
    end
  end

  defp move_to_line(buf, cursor, line) do
    Cursor.move_vertical(cursor, {line, end_col(buf, line)})
  end

  # The column just past the last character of a line — where the caret sits
  # when it is at the end of it. Columns are one-based, hence the + 1.
  defp end_col(buf, line) do
    String.length(Enum.at(buf.data, line - 1, "")) + 1
  end
end

defmodule Quillex.Buffer.Core.Document do
  @moduledoc "Pure text insertion and deletion transitions."
  alias Quillex.Structs.BufState.Cursor

  def insert_text(%{data: []} = buf, {1, 1}, text) do
    %{buf | data: [text]}
  end

  def insert_text(%{data: [""]} = buf, {1, 1}, text) do
    %{buf | data: [text]}
  end

  def insert_text(buf, {line, col}, text) do
    # updated_line = String.insert_at(Enum.at(buf.data, line - 1), col - 1, text)
    current_line = Enum.at(buf.data, line - 1) || ""
    {left_text, right_text} = String.split_at(current_line, col - 1)
    updated_line = left_text <> text <> right_text
    updated_data = List.replace_at(buf.data, line - 1, updated_line)
    %{buf | data: updated_data}
  end

  @doc """
  Insert multi-line text at the specified position.
  Returns the buffer with text inserted and the final cursor position.
  """
  # Every `\r\n` and `\n` ends a line, as on load (Quillex.Files.TextFile):
  # pasted CRLF text never leaves its `\r`s in the lines.
  def insert_multi_line_text(%{data: []} = buf, {1, 1}, text) do
    lines = String.split(text, ["\r\n", "\n"])
    updated_buf = %{buf | data: lines, dirty?: true}
    final_line = length(lines)
    final_col = String.length(List.last(lines)) + 1
    {updated_buf, {final_line, final_col}}
  end

  def insert_multi_line_text(%{data: [""]} = buf, {1, 1}, text) do
    lines = String.split(text, ["\r\n", "\n"])
    updated_buf = %{buf | data: lines, dirty?: true}
    final_line = length(lines)
    final_col = String.length(List.last(lines)) + 1
    {updated_buf, {final_line, final_col}}
  end

  def insert_multi_line_text(buf, {line, col}, text) do
    lines = String.split(text, ["\r\n", "\n"])

    case lines do
      # Single line - use regular insert_text
      [single_line] ->
        updated_buf = insert_text(buf, {line, col}, single_line)

        # Counted on the joined text: a codepoint that joins the grapheme
        # before it (a skin tone, a flag's second half, a ZWJ, a combining
        # accent) adds no column. GLFW types an emoji picker's sequence one
        # codepoint at a time, so `col + length` put the caret one grapheme
        # past where the text ended (QA B-177).
        {left_text, _right} = String.split_at(Enum.at(buf.data, line - 1), col - 1)
        final_col = String.length(left_text <> single_line) + 1
        {updated_buf, {line, final_col}}

      # Multiple lines
      [first_line | rest] ->
        # Get the current line content
        current_line = Enum.at(buf.data, line - 1) || ""
        {left_text, right_text} = String.split_at(current_line, col - 1)

        # First line: left_text + first_line
        first_updated = left_text <> first_line

        # Last line: last_line + right_text
        {middle_lines, [last_line]} = Enum.split(rest, -1)
        last_updated = last_line <> right_text

        # Build the new data structure
        {before_lines, after_lines} = Enum.split(buf.data, line - 1)
        [_current | remaining_after] = after_lines

        # Combine all parts
        new_data =
          before_lines ++ [first_updated] ++ middle_lines ++ [last_updated] ++ remaining_after

        # Calculate final cursor position
        final_line = line + length(lines) - 1
        final_col = String.length(last_line) + 1

        updated_buf = %{buf | data: new_data, dirty?: true}
        {updated_buf, {final_line, final_col}}
    end
  end

  def empty_buffer(buf) do
    # This is only used by Kommander so we shouldn't need to handle multi-cursor or anything crazy,
    # but just pointing out, we might need to update this later on to handle such cases
    %{buf | data: [""], cursor: Cursor.new(1, 1)}
  end

  # if cursor is at the end of the line, new line, else split the line, or if it's at beginning of line...
  def insert_new_line(buf, :at_cursor) do
    c = buf.cursor

    # Zero-based index for Enum but not line/col
    line_index = c.line - 1
    col_index = c.col - 1

    # Get the current line
    current_line = Enum.at(buf.data, line_index)

    # Split the current line at the cursor position
    {left_text, right_text} = String.split_at(current_line, col_index)

    # Replace the current line with the text before the cursor
    updated_data = List.replace_at(buf.data, line_index, left_text)

    # Insert the text after the cursor as a new line
    updated_data = List.insert_at(updated_data, line_index + 1, right_text)

    # Update the buffer's data and set the dirty flag
    %{buf | data: updated_data, dirty?: true}
  end

  def delete_char_before_cursor(buf, %Quillex.Structs.BufState.Cursor{} = cursor) do
    line_index = cursor.line - 1
    col_index = cursor.col - 1

    cond do
      # Cursor is not at the beginning of the line
      col_index > 0 ->
        current_line = Enum.at(buf.data, line_index)
        {left_text, right_text} = String.split_at(current_line, col_index)
        {left_text, _deleted_char} = String.split_at(left_text, -1)
        updated_line = left_text <> right_text
        updated_data = List.replace_at(buf.data, line_index, updated_line)
        # An edit establishes a column, so Cursor.move rather than a raw
        # struct update: the ghost column follows the caret.
        new_cursor = Cursor.move(cursor, {cursor.line, cursor.col - 1})
        %{buf | data: updated_data, cursor: new_cursor, dirty?: true}

      # Cursor is at the beginning of a line that's not the first line
      col_index == 0 and line_index > 0 ->
        prev_line_index = line_index - 1
        prev_line = Enum.at(buf.data, prev_line_index)
        current_line = Enum.at(buf.data, line_index)
        updated_line = prev_line <> current_line

        updated_data =
          buf.data
          |> List.delete_at(line_index)
          |> List.replace_at(prev_line_index, updated_line)

        new_cursor = Cursor.move(cursor, {cursor.line - 1, String.length(prev_line) + 1})

        %{buf | data: updated_data, cursor: new_cursor, dirty?: true}

      # Cursor is at the very beginning of the buffer
      true ->
        # Cannot delete before the start of the buffer
        buf
    end
  end

  def delete_char_after_cursor(buf, %Quillex.Structs.BufState.Cursor{} = cursor) do
    line_index = cursor.line - 1
    col_index = cursor.col - 1

    current_line = Enum.at(buf.data, line_index)

    cond do
      # Cursor is not at the end of the line
      col_index < String.length(current_line) ->
        {left_text, right_text} = String.split_at(current_line, col_index)
        {_deleted_char, remaining_text} = String.split_at(right_text, 1)
        updated_line = left_text <> remaining_text
        updated_data = List.replace_at(buf.data, line_index, updated_line)
        %{buf | data: updated_data, dirty?: true}

      # Cursor is at the end of a line that's not the last line
      col_index == String.length(current_line) and line_index < length(buf.data) - 1 ->
        next_line_index = line_index + 1
        next_line = Enum.at(buf.data, next_line_index)
        updated_line = current_line <> next_line

        updated_data =
          buf.data
          |> List.delete_at(next_line_index)
          |> List.replace_at(line_index, updated_line)

        %{buf | data: updated_data, dirty?: true}

      # Cursor is at the very end of the buffer
      true ->
        # Cannot delete after the end of the buffer
        buf
    end
  end
end

defmodule Quillex.Buffer.Core.Selection do
  @moduledoc "Pure selection creation, contraction, and deletion transitions."
  alias Quillex.Buffer.Core.{Navigation, Position}
  alias Quillex.Structs.BufState.Cursor

  # Text selection functionality
  def select_text(%{cursor: c, selection: nil} = buf, direction, count) do
    # Start a new selection at current cursor position
    selection_start = {c.line, c.col}

    # Move cursor to extend selection
    buf_with_moved_cursor = Navigation.move_cursor(buf, direction, count)
    new_cursor = buf_with_moved_cursor.cursor
    selection_end = {new_cursor.line, new_cursor.col}

    # Set selection state
    %{buf_with_moved_cursor | selection: %{start: selection_start, end: selection_end}}
  end

  def select_text(
        %{cursor: c, selection: %{start: start_pos, end: end_pos}} = buf,
        direction,
        count
      ) do
    # Handle extending existing selection with proper contraction logic
    current_cursor_pos = {c.line, c.col}

    # Calculate where cursor would move to WITHOUT using move_cursor which clears selection
    # Use move_cursor_with_bounds directly to avoid selection clearing
    new_cursor = Navigation.move_cursor_with_bounds(buf, c, direction, count)
    new_cursor_pos = {new_cursor.line, new_cursor.col}

    # Determine if this movement contracts, cancels, or extends the selection
    cond do
      # Case 1: Cursor returns exactly to start position - cancel selection
      new_cursor_pos == start_pos ->
        %{buf | cursor: new_cursor, selection: nil}

      # Case 2: Check if this is contracting the selection
      is_contracting_selection?(start_pos, end_pos, current_cursor_pos, new_cursor_pos) ->
        # Contract the selection by updating the end position
        %{buf | cursor: new_cursor, selection: %{start: start_pos, end: new_cursor_pos}}

      # Case 3: Normal extension (including reversal past start)
      true ->
        # For normal extension or reversal, just update the end position
        %{buf | cursor: new_cursor, selection: %{start: start_pos, end: new_cursor_pos}}
    end
  end

  # Helper function to determine if cursor movement is contracting a selection

  @doc """
  Extend the selection to an absolute `{line, col}`, starting one at the
  current cursor if there is none.

  The directional `select_text/3` cannot express a wrap-aware vertical move:
  "one row up" is a fact about how the view laid the text out, not about the
  document. The widget resolves it and calls this instead.
  """
  def select_to(%{cursor: c, selection: nil} = buf, {line, col}) do
    moved = Navigation.move_cursor(buf, {line, col})
    %{moved | selection: %{start: {c.line, c.col}, end: {line, col}}}
  end

  def select_to(%{selection: %{start: start_pos}} = buf, {line, col}) do
    moved = Navigation.move_cursor(buf, {line, col})

    if {line, col} == start_pos do
      %{moved | selection: nil}
    else
      %{moved | selection: %{start: start_pos, end: {line, col}}}
    end
  end

  defp is_contracting_selection?(start_pos, end_pos, current_pos, new_pos) do
    # Normalize the selection to determine actual start and end
    {actual_start, actual_end} = Position.normalize(start_pos, end_pos)

    # Check if current cursor is at the selection end and moving toward start
    cond do
      # If cursor is at the end of selection and moving toward start
      current_pos == actual_end ->
        Position.strictly_between?(new_pos, actual_start, actual_end)

      # If cursor is at the start of selection and moving toward end  
      current_pos == actual_start ->
        Position.strictly_between?(new_pos, actual_start, actual_end)

      # Otherwise, not contracting
      true ->
        false
    end
  end

  # Select all text in the buffer
  # Empty buffer, nothing to select
  def select_all(%{data: []} = buf), do: buf

  # Single empty line, nothing to select
  def select_all(%{data: [""]} = buf), do: buf

  def select_all(%{data: data} = buf) when length(data) > 0 do
    # Select from beginning of first line to end of last line
    start_pos = {1, 1}
    last_line_index = length(data)
    last_line = List.last(data) || ""
    end_pos = {last_line_index, String.length(last_line) + 1}

    # Set cursor to end of selection and create selection
    end_cursor = Cursor.new(last_line_index, String.length(last_line) + 1)
    %{buf | cursor: end_cursor, selection: %{start: start_pos, end: end_pos}}
  end

  # Delete selected text and return buffer with cursor at selection start
  @doc """
  The text a buffer currently has selected, or `""`.

  Moved here from `Quillex.Buffer.Process`, where it was private to the
  clipboard: it is a pure reading of a buffer, and copying is not the only
  thing that wants it — searching for what you have just highlighted wants it
  too.
  """
  def selected_text(%{selection: nil}), do: ""

  def selected_text(%{data: lines, selection: %{start: start_pos, end: end_pos}}) do
    {{start_line, start_col}, {end_line, end_col}} =
      if start_pos <= end_pos, do: {start_pos, end_pos}, else: {end_pos, start_pos}

    lines
    |> Enum.slice((start_line - 1)..(end_line - 1))
    |> Enum.with_index(start_line)
    |> Enum.map_join("\n", fn {line, line_no} ->
      from = if line_no == start_line, do: start_col - 1, else: 0
      to = if line_no == end_line, do: end_col - 1, else: String.length(line)
      String.slice(line, from, max(to - from, 0))
    end)
  end

  def delete_selected_text(%{selection: nil} = buf), do: buf

  def delete_selected_text(%{selection: %{start: start_pos, end: end_pos}} = buf) do
    # Normalize selection - ensure start is before end
    {{del_start_line, del_start_col}, {del_end_line, del_end_col}} =
      Position.normalize(start_pos, end_pos)

    # Handle selection within same line vs. across multiple lines
    cond do
      del_start_line == del_end_line ->
        # Selection within same line
        delete_text_within_line(buf, del_start_line, del_start_col, del_end_col)

      true ->
        # Selection across multiple lines
        delete_text_across_lines(
          buf,
          {del_start_line, del_start_col},
          {del_end_line, del_end_col}
        )
    end
    # Clear selection after deletion
    |> Map.put(:selection, nil)
    |> Map.put(:cursor, Cursor.new(del_start_line, del_start_col))
  end

  defp delete_text_within_line(buf, line, start_col, end_col) do
    current_line = Enum.at(buf.data, line - 1) || ""
    {left_text, right_text} = String.split_at(current_line, start_col - 1)
    {_deleted_text, remaining_text} = String.split_at(right_text, end_col - start_col)
    updated_line = left_text <> remaining_text
    updated_data = List.replace_at(buf.data, line - 1, updated_line)
    %{buf | data: updated_data, dirty?: true}
  end

  defp delete_text_across_lines(buf, {start_line, start_col}, {end_line, end_col}) do
    # Get text before selection on start line
    start_line_text = Enum.at(buf.data, start_line - 1) || ""
    {left_text, _} = String.split_at(start_line_text, start_col - 1)

    # Get text after selection on end line  
    end_line_text = Enum.at(buf.data, end_line - 1) || ""
    {_, right_text} = String.split_at(end_line_text, end_col - 1)

    # Combine the remaining text
    combined_line = left_text <> right_text

    # Replace lines start..end with the combined line. One split, not an
    # append per line: that was quadratic in the document (QA B-109).
    {before_lines, from_start} = Enum.split(buf.data, start_line - 1)
    after_lines = Enum.drop(from_start, end_line - start_line + 1)
    updated_data = before_lines ++ [combined_line | after_lines]

    %{buf | data: updated_data, dirty?: true}
  end
end
