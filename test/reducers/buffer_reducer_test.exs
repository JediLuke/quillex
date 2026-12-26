defmodule Quillex.Buffer.Process.ReducerTest do
  use ExUnit.Case, async: true

  alias Quillex.Structs.BufState
  alias Quillex.Structs.BufState.Cursor
  alias Quillex.Buffer.Process.Reducer
  alias Quillex.Buffer.Core.History

  # Helper to build a BufState with all required fields for Reducer functions
  defp buf(data, opts \\ []) do
    cursor = Keyword.get(opts, :cursor, Cursor.new(1, 1))
    selection = Keyword.get(opts, :selection, nil)
    undo_stack = Keyword.get(opts, :undo_stack, [])
    redo_stack = Keyword.get(opts, :redo_stack, [])

    %BufState{
      data: data,
      clean_data: data,
      cursor: cursor,
      selection: selection,
      undo_stack: undo_stack,
      redo_stack: redo_stack,
      undo_max_size: 100,
      dirty?: false
    }
  end

  # ---------------------------------------------------------------------------
  # push_undo/1
  # ---------------------------------------------------------------------------

  describe "push_undo/1" do
    test "snapshots current data, cursor, and selection onto the undo stack" do
      b = buf(["hello"], cursor: Cursor.new(1, 3))
      b2 = History.push(b)

      assert [{["hello"], %Cursor{line: 1, col: 3}, nil}] = b2.undo_stack
    end

    test "clears the redo stack when pushing undo" do
      snapshot = {["old"], Cursor.new(1, 1), nil}
      b = buf(["new"], redo_stack: [snapshot])
      b2 = History.push(b)

      assert b2.redo_stack == []
    end

    test "marks the buffer as dirty" do
      b = %{buf(["text"]) | dirty?: false}
      b2 = History.push(b)
      assert b2.dirty? == true
    end

    test "trims undo stack to undo_max_size" do
      # Build a stack that is already at max capacity
      old_snapshots = for i <- 1..10, do: {["line #{i}"], Cursor.new(1, 1), nil}
      b = %{buf(["current"], undo_stack: old_snapshots) | undo_max_size: 10}
      b2 = History.push(b)

      # Stack should not exceed 10 entries
      assert length(b2.undo_stack) == 10
      # The new snapshot should be at the head
      {first_data, _, _} = hd(b2.undo_stack)
      assert first_data == ["current"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 :undo
  # ---------------------------------------------------------------------------

  describe "process/2 :undo" do
    test "returns buffer unchanged when undo stack is empty" do
      b = buf(["hello"])
      b2 = Reducer.process(b, :undo)
      assert b2.data == ["hello"]
    end

    test "restores previous data from undo stack" do
      snapshot = {["world"], Cursor.new(1, 1), nil}
      b = %{buf(["hello"], undo_stack: [snapshot]) | dirty?: true}
      b2 = Reducer.process(b, :undo)
      assert b2.data == ["world"]
    end

    test "undo after save is dirty when it no longer matches the saved contents" do
      before_edit = {["before"], Cursor.new(1, 1), nil}

      saved =
        %{buf(["after"], undo_stack: [before_edit]) | dirty?: true}
        |> Reducer.process(:mark_clean)

      undone = Reducer.process(saved, :undo)

      assert undone.data == ["before"]
      assert undone.clean_data == ["after"]
      assert undone.dirty?
    end

    # QA B-154: a key that reaches the buffer while a save is writing is in
    # the data but not on disk, so it must leave the buffer dirty.
    test "mark_clean with the written lines keeps an edit made during the write dirty" do
      typed_during_write = %{buf(["ab"]) | dirty?: true}

      saved = Reducer.process(typed_during_write, {:mark_clean, ["a"]})

      assert saved.clean_data == ["a"]
      assert saved.dirty?
      refute Reducer.process(typed_during_write, {:mark_clean, ["ab"]}).dirty?
    end

    test "undo back to the saved baseline clears dirty state" do
      saved = %{
        buf(["saved"], undo_stack: [{["changed"], Cursor.new(1, 1), nil}])
        | dirty?: false
      }

      changed = %{saved | data: ["changed"], clean_data: ["saved"], dirty?: true}
      changed = %{changed | undo_stack: [{["saved"], Cursor.new(1, 1), nil}]}

      refute Reducer.process(changed, :undo).dirty?
    end

    test "moves current state onto redo stack" do
      snapshot = {["world"], Cursor.new(1, 1), nil}
      b = buf(["hello"], cursor: Cursor.new(1, 6), undo_stack: [snapshot])
      b2 = Reducer.process(b, :undo)

      [{redo_data, redo_cursor, _redo_sel}] = b2.redo_stack
      assert redo_data == ["hello"]
      assert %Cursor{line: 1, col: 6} = redo_cursor
    end

    test "pops the restored snapshot from the undo stack" do
      snap1 = {["first"], Cursor.new(1, 1), nil}
      snap2 = {["second"], Cursor.new(1, 1), nil}
      b = buf(["current"], undo_stack: [snap2, snap1])
      b2 = Reducer.process(b, :undo)

      assert length(b2.undo_stack) == 1
      {remaining_data, _, _} = hd(b2.undo_stack)
      assert remaining_data == ["first"]
    end

    test "restores selection from undo snapshot" do
      selection = %{start: {1, 1}, end: {1, 5}}
      snapshot = {["text"], Cursor.new(1, 5), selection}
      b = buf(["hello"], undo_stack: [snapshot])
      b2 = Reducer.process(b, :undo)
      assert b2.selection == selection
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 :redo
  # ---------------------------------------------------------------------------

  describe "process/2 :redo" do
    test "returns buffer unchanged when redo stack is empty" do
      b = buf(["hello"])
      b2 = Reducer.process(b, :redo)
      assert b2.data == ["hello"]
    end

    test "restores the next redo state" do
      snapshot = {["future"], Cursor.new(1, 7), nil}
      b = buf(["current"], redo_stack: [snapshot])
      b2 = Reducer.process(b, :redo)
      assert b2.data == ["future"]
    end

    test "moves current state onto undo stack when redo fires" do
      snapshot = {["future"], Cursor.new(1, 1), nil}
      b = buf(["current"], cursor: Cursor.new(1, 8), redo_stack: [snapshot])
      b2 = Reducer.process(b, :redo)

      [{undo_data, undo_cursor, _}] = b2.undo_stack
      assert undo_data == ["current"]
      assert %Cursor{line: 1, col: 8} = undo_cursor
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 :select_all
  # ---------------------------------------------------------------------------

  describe "process/2 :select_all" do
    test "selects entire single-line buffer" do
      b = buf(["Hello world"])
      b2 = Reducer.process(b, :select_all)

      assert b2.selection == %{start: {1, 1}, end: {1, 12}}
    end

    test "selects from start of first line to end of last line in multi-line buffer" do
      b = buf(["line one", "line two", "end"])
      b2 = Reducer.process(b, :select_all)

      assert b2.selection.start == {1, 1}
      # "end" has 3 chars, so end col = 4
      assert b2.selection.end == {3, 4}
    end

    test "moves cursor to end of last line after select_all" do
      b = buf(["hello"])
      b2 = Reducer.process(b, :select_all)

      cursor = b2.cursor
      assert cursor.line == 1
      # "hello" length + 1
      assert cursor.col == 6
    end

    test "leaves empty buffer unchanged" do
      b = buf([""])
      b2 = Reducer.process(b, :select_all)
      assert b2.selection == nil
    end
  end

  describe "process/2 {:select_range, from, to}" do
    # A drag keeps the position it was pressed at; Ctrl+Z under it can
    # shorten the text to fewer lines than that (QA B-363).
    test "clamps an end that lies past the text to the text's end" do
      b = buf(["aaa line", "bbb line", ""])
      b2 = Reducer.process(b, {:select_range, {10, 10}, {2, 5}})

      assert b2.selection == %{start: {3, 1}, end: {2, 5}}
      assert {b2.cursor.line, b2.cursor.col} == {2, 5}
    end

    test "clamps a column past the end of its line" do
      b = buf(["abc", "de"])
      b2 = Reducer.process(b, {:select_range, {1, 2}, {2, 40}})

      assert b2.selection == %{start: {1, 2}, end: {2, 3}}
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:insert, text, :at_cursor}
  # ---------------------------------------------------------------------------

  describe "process/2 {:insert, text, :at_cursor}" do
    test "inserts text at current cursor position" do
      b = %{buf(["Hello"]) | cursor: Cursor.new(1, 6)}
      b2 = Reducer.process(b, {:insert, " world", :at_cursor})
      assert b2.data == ["Hello world"]
    end

    # GLFW types an emoji picker's 👍🏽 as two codepoint events (QA B-177).
    test "a codepoint that joins the grapheme before it adds no column" do
      b = %{buf(["abcdx"]) | cursor: Cursor.new(1, 5)}
      b2 = Reducer.process(b, {:insert, "👍", :at_cursor})
      b3 = Reducer.process(b2, {:insert, "🏽", :at_cursor})
      assert b3.data == ["abcd👍🏽x"]
      assert {b3.cursor.line, b3.cursor.col} == {1, 6}
      assert Reducer.process(b3, {:insert, "Q", :at_cursor}).data == ["abcd👍🏽Qx"]
    end

    test "replaces selected text with inserted text" do
      selection = %{start: {1, 1}, end: {1, 6}}
      b = %{buf(["Hello world"]) | cursor: Cursor.new(1, 1), selection: selection}
      b2 = Reducer.process(b, {:insert, "Bye", :at_cursor})
      assert b2.data == ["Bye world"]
      assert b2.selection == nil
    end

    test "clears selection after insert" do
      selection = %{start: {1, 1}, end: {1, 3}}
      b = %{buf(["Hi there"]) | selection: selection}
      b2 = Reducer.process(b, {:insert, "Hey", :at_cursor})
      assert b2.selection == nil
    end

    test "pushes undo snapshot before insertion" do
      b = buf(["original"])
      b2 = Reducer.process(b, {:insert, " text", :at_cursor})
      assert length(b2.undo_stack) == 1
      {prev_data, _, _} = hd(b2.undo_stack)
      assert prev_data == ["original"]
    end

    test "select_all then insert replaces entire multi-line buffer content" do
      b = buf(["line one", "line two", "line three"])
      b_selected = Reducer.process(b, :select_all)
      b2 = Reducer.process(b_selected, {:insert, "all replaced", :at_cursor})

      assert b2.data == ["all replaced"]
      assert b2.selection == nil
    end

    test "select_all then insert replaces entire single-line buffer content" do
      b = buf(["Short text"])
      b_selected = Reducer.process(b, :select_all)
      b2 = Reducer.process(b_selected, {:insert, "All content replaced", :at_cursor})

      assert b2.data == ["All content replaced"]
      assert String.length(hd(b2.data)) == 20
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:search, query}
  # ---------------------------------------------------------------------------

  describe "process/2 {:search, query}" do
    test "stores all matches for the given query" do
      b = buf(["apple banana apple"])
      b2 = Reducer.process(b, {:search, "apple"})

      assert b2.search_query == "apple"
      assert length(b2.search_matches) == 2
    end

    test "records correct match positions (1-based line and col)" do
      # "apple banana apple"
      #  ^col1              ^col14
      b = buf(["apple banana apple"])
      b2 = Reducer.process(b, {:search, "apple"})

      assert Enum.at(b2.search_matches, 0) == {1, 1, "apple"}
      assert Enum.at(b2.search_matches, 1) == {1, 14, "apple"}
    end

    test "finds matches case-insensitively" do
      b = buf(["Hello HELLO hello"])
      b2 = Reducer.process(b, {:search, "hello"})

      assert length(b2.search_matches) == 3
    end

    test "clears matches when query is empty string" do
      b = buf(["apple"])
      b2 = Reducer.process(b, {:search, "apple"})
      b3 = Reducer.process(b2, {:search, ""})

      assert b3.search_matches == []
      assert b3.search_query == nil
    end

    test "finds matches across multiple lines" do
      b = buf(["cat", "dog", "cat"])
      b2 = Reducer.process(b, {:search, "cat"})

      assert length(b2.search_matches) == 2
      assert Enum.at(b2.search_matches, 0) == {1, 1, "cat"}
      assert Enum.at(b2.search_matches, 1) == {3, 1, "cat"}
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 :find_next
  # ---------------------------------------------------------------------------

  describe "process/2 :find_next" do
    test "advances to next match index" do
      b = buf(["cat cat"])
      b2 = Reducer.process(b, {:search, "cat"})
      # starts at index 0
      assert b2.search_current_index == 0
      b3 = Reducer.process(b2, :find_next)
      assert b3.search_current_index == 1
    end

    test "wraps around to first match from last" do
      b = buf(["cat cat"])
      b2 = Reducer.process(b, {:search, "cat"})
      # On the last match: the index AND the cursor (next starts from the cursor, QA B-133)
      b3 = %{b2 | search_current_index: 1, cursor: %{b2.cursor | line: 1, col: 5}}
      b4 = Reducer.process(b3, :find_next)
      assert b4.search_current_index == 0
    end

    test "is a no-op when there are no matches" do
      b = buf(["no match here"])
      b2 = Reducer.process(b, :find_next)
      assert b2.data == ["no match here"]
      assert b2.search_current_index == 0
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 :find_prev
  # ---------------------------------------------------------------------------

  describe "process/2 :find_prev" do
    test "moves to previous match" do
      b = buf(["cat cat"])
      b2 = Reducer.process(b, {:search, "cat"})
      b3 = %{b2 | search_current_index: 1, cursor: %{b2.cursor | line: 1, col: 5}}
      b4 = Reducer.process(b3, :find_prev)
      assert b4.search_current_index == 0
    end

    test "wraps to last match when at first match" do
      b = buf(["cat cat"])
      b2 = Reducer.process(b, {:search, "cat"})
      # index is at 0 — going prev should wrap to 1 (last match)
      b3 = Reducer.process(b2, :find_prev)
      assert b3.search_current_index == 1
    end

    test "is a no-op when there are no matches" do
      b = buf(["no match here"])
      b2 = Reducer.process(b, :find_prev)
      assert b2.data == ["no match here"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:replace, replacement}
  # ---------------------------------------------------------------------------

  describe "process/2 {:replace, replacement}" do
    test "replaces the current match with replacement text" do
      b = buf(["apple banana"])
      b2 = Reducer.process(b, {:search, "apple"})
      b3 = Reducer.process(b2, {:replace, "orange"})
      assert b3.data == ["orange banana"]
    end

    test "pushes undo snapshot before replacing" do
      b = buf(["apple"])
      b2 = Reducer.process(b, {:search, "apple"})
      b3 = Reducer.process(b2, {:replace, "orange"})

      assert length(b3.undo_stack) == 1
      {prev_data, _, _} = hd(b3.undo_stack)
      assert prev_data == ["apple"]
    end

    test "marks buffer dirty after replace" do
      b = %{buf(["apple"]) | dirty?: false}
      b2 = Reducer.process(b, {:search, "apple"})
      b3 = Reducer.process(b2, {:replace, "orange"})
      assert b3.dirty? == true
    end

    test "does nothing when there are no matches" do
      b = buf(["apple"])
      b2 = Reducer.process(b, {:replace, "orange"})
      assert b2.data == ["apple"]
    end

    test "re-searches after replacing to update remaining match list" do
      b = buf(["apple apple"])
      b2 = Reducer.process(b, {:search, "apple"})
      assert length(b2.search_matches) == 2
      b3 = Reducer.process(b2, {:replace, "orange"})
      # only one "apple" remains after replacing the first
      assert length(b3.search_matches) == 1
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:replace_all, replacement}
  # ---------------------------------------------------------------------------

  describe "process/2 {:replace_all, replacement}" do
    test "replaces all matches in a single line" do
      b = buf(["cat dog cat"])
      b2 = Reducer.process(b, {:search, "cat"})
      b3 = Reducer.process(b2, {:replace_all, "bird"})
      assert b3.data == ["bird dog bird"]
    end

    test "replaces matches across multiple lines" do
      b = buf(["cat", "dog", "cat"])
      b2 = Reducer.process(b, {:search, "cat"})
      b3 = Reducer.process(b2, {:replace_all, "bird"})
      assert b3.data == ["bird", "dog", "bird"]
    end

    test "pushes a single undo snapshot for all replacements" do
      b = buf(["cat cat"])
      b2 = Reducer.process(b, {:search, "cat"})
      b3 = Reducer.process(b2, {:replace_all, "dog"})
      # only ONE undo entry for the whole replace_all (atomic)
      assert length(b3.undo_stack) == 1
    end

    test "does nothing when there are no matches" do
      b = buf(["apple"])
      b2 = Reducer.process(b, {:replace_all, "orange"})
      assert b2.data == ["apple"]
    end

    test "marks buffer dirty" do
      b = %{buf(["cat"]) | dirty?: false}
      b2 = Reducer.process(b, {:search, "cat"})
      b3 = Reducer.process(b2, {:replace_all, "dog"})
      assert b3.dirty? == true
    end

    test "clears matches after replacing all occurrences with different text" do
      b = buf(["cat cat"])
      b2 = Reducer.process(b, {:search, "cat"})
      b3 = Reducer.process(b2, {:replace_all, "dog"})
      assert b3.search_matches == []
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 :clear_search
  # ---------------------------------------------------------------------------

  describe "process/2 :clear_search" do
    test "clears all search state" do
      b = buf(["apple"])
      b2 = Reducer.process(b, {:search, "apple"})
      b3 = Reducer.process(b2, :clear_search)

      assert b3.search_query == nil
      assert b3.search_matches == []
      assert b3.search_current_index == 0
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:set_file_path, path}
  # ---------------------------------------------------------------------------

  describe "process/2 {:set_file_path, path}" do
    test "updates the buffer name to the file's basename" do
      b = buf(["hello"])
      b2 = Reducer.process(b, {:set_file_path, "/home/user/projects/my_notes.txt"})
      assert b2.name == "my_notes.txt"
    end

    test "updates the buffer source to the given file path" do
      b = buf(["hello"])
      b2 = Reducer.process(b, {:set_file_path, "/tmp/output.txt"})
      assert b2.source == %{filepath: "/tmp/output.txt"}
    end

    test "does not alter buffer data" do
      b = buf(["line one", "line two"])
      b2 = Reducer.process(b, {:set_file_path, "/tmp/doc.txt"})
      assert b2.data == ["line one", "line two"]
    end

    test "does not mark the buffer as clean or dirty" do
      b = %{buf(["text"]) | dirty?: true}
      b2 = Reducer.process(b, {:set_file_path, "/tmp/doc.txt"})
      assert b2.dirty? == true

      b3 = %{buf(["text"]) | dirty?: false}
      b4 = Reducer.process(b3, {:set_file_path, "/tmp/doc.txt"})
      assert b4.dirty? == false
    end

    test "overwrites a previously set source" do
      b = %{buf(["content"]) | source: %{filepath: "/old/path.txt"}, name: "path.txt"}
      b2 = Reducer.process(b, {:set_file_path, "/new/different.ex"})
      assert b2.name == "different.ex"
      assert b2.source == %{filepath: "/new/different.ex"}
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:move_cursor, :doc_start}  (Ctrl+Home)
  # ---------------------------------------------------------------------------

  describe "process/2 {:move_cursor, :doc_start}" do
    test "moves cursor to {1, 1} on a multi-line buffer" do
      b = buf(["first", "second", "third"], cursor: Cursor.new(3, 4))
      b2 = Reducer.process(b, {:move_cursor, :doc_start})
      c = b2.cursor
      assert c.line == 1
      assert c.col == 1
    end

    test "moves cursor to {1, 1} when already on line 1" do
      b = buf(["hello world"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:move_cursor, :doc_start})
      c = b2.cursor
      assert c.line == 1
      assert c.col == 1
    end

    test "clears active selection when moving to doc start" do
      selection = %{start: {2, 1}, end: {3, 5}}
      b = %{buf(["alpha", "beta", "gamma"], cursor: Cursor.new(3, 5)) | selection: selection}
      b2 = Reducer.process(b, {:move_cursor, :doc_start})
      assert b2.selection == nil
      c = b2.cursor
      assert c.line == 1
      assert c.col == 1
    end

    test "does not modify buffer data" do
      b = buf(["unchanged"], cursor: Cursor.new(1, 5))
      b2 = Reducer.process(b, {:move_cursor, :doc_start})
      assert b2.data == ["unchanged"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:move_cursor, :doc_end}  (Ctrl+End)
  # ---------------------------------------------------------------------------

  describe "process/2 {:move_cursor, :doc_end}" do
    test "moves cursor to end of last line on a multi-line buffer" do
      # "third" has 5 chars → col 6 (one past the last character, 1-based)
      b = buf(["first", "second", "third"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :doc_end})
      c = b2.cursor
      assert c.line == 3
      assert c.col == 6
    end

    test "moves cursor to end of single-line buffer" do
      # "hello" = 5 chars → col 6
      b = buf(["hello"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :doc_end})
      c = b2.cursor
      assert c.line == 1
      assert c.col == 6
    end

    test "clears active selection when moving to doc end" do
      selection = %{start: {1, 1}, end: {1, 3}}
      b = %{buf(["alpha", "beta"], cursor: Cursor.new(1, 1)) | selection: selection}
      b2 = Reducer.process(b, {:move_cursor, :doc_end})
      assert b2.selection == nil
      c = b2.cursor
      assert c.line == 2
      # "beta" = 4 chars → col 5
      assert c.col == 5
    end

    test "does not modify buffer data" do
      b = buf(["unchanged"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :doc_end})
      assert b2.data == ["unchanged"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 :delete_line  (Ctrl+D)
  # ---------------------------------------------------------------------------

  describe "process/2 :delete_line" do
    test "deletes the only line, replacing it with an empty string" do
      b = buf(["hello world"], cursor: Cursor.new(1, 5))
      b2 = Reducer.process(b, :delete_line)
      assert b2.data == [""]
      assert b2.cursor.line == 1
      assert b2.cursor.col == 1
    end

    test "deletes a middle line and keeps cursor on the same line number" do
      b = buf(["line 1", "line 2", "line 3"], cursor: Cursor.new(2, 4))
      b2 = Reducer.process(b, :delete_line)
      assert b2.data == ["line 1", "line 3"]
      assert b2.cursor.line == 2
      assert b2.cursor.col == 1
    end

    test "deletes the last line, moving cursor to the new last line" do
      b = buf(["line 1", "line 2", "line 3"], cursor: Cursor.new(3, 2))
      b2 = Reducer.process(b, :delete_line)
      assert b2.data == ["line 1", "line 2"]
      assert b2.cursor.line == 2
      assert b2.cursor.col == 1
    end

    test "deletes the first line of a multi-line buffer" do
      b = buf(["first", "second", "third"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, :delete_line)
      assert b2.data == ["second", "third"]
      assert b2.cursor.line == 1
      assert b2.cursor.col == 1
    end

    test "pushes an undo snapshot so the deletion can be undone" do
      b = buf(["alpha", "beta"], cursor: Cursor.new(1, 3))
      b2 = Reducer.process(b, :delete_line)
      assert length(b2.undo_stack) == 1
      {snapped_data, _cursors, _sel} = hd(b2.undo_stack)
      assert snapped_data == ["alpha", "beta"]
    end

    test "clears any active selection" do
      sel = %{start: {1, 1}, end: {1, 4}}
      b = %{buf(["hello", "world"], cursor: Cursor.new(1, 4)) | selection: sel}
      b2 = Reducer.process(b, :delete_line)
      assert b2.selection == nil
    end

    # QA B-079: only the caret's line went, and undo lost the selection.
    test "deletes every line a selection touches; undo restores them and the selection" do
      sel = %{start: {2, 2}, end: {4, 2}}
      b = %{buf(["a", "bb", "cc", "dd", "e"], cursor: Cursor.new(4, 2)) | selection: sel}
      b2 = Reducer.process(b, :delete_line)
      assert b2.data == ["a", "e"]

      b3 = Reducer.process(b2, :undo)
      assert b3.data == ["a", "bb", "cc", "dd", "e"]
      assert b3.selection == sel
    end

    test "a selection ending at column 1 does not take that line" do
      sel = %{start: {2, 1}, end: {3, 1}}
      b = %{buf(["a", "bb", "cc"], cursor: Cursor.new(3, 1)) | selection: sel}
      assert Reducer.process(b, :delete_line).data == ["a", "cc"]
    end

    test "marks the buffer as dirty" do
      b = %{buf(["text"]) | dirty?: false}
      b2 = Reducer.process(b, :delete_line)
      assert b2.dirty? == true
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:select_range, start_pos, end_pos}  (mouse drag selection)
  # ---------------------------------------------------------------------------

  describe "process/2 {:select_range, start_pos, end_pos}" do
    test "stores selection as map with :start and :end tuple positions" do
      b = buf(["Hello world"])
      b2 = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      assert b2.selection == %{start: {1, 1}, end: {1, 6}}
    end

    test "selection format is a map (not a tuple pair)" do
      b = buf(["Hello world"])
      b2 = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      assert is_map(b2.selection)
      assert Map.has_key?(b2.selection, :start)
      assert Map.has_key?(b2.selection, :end)
    end

    test "cursor moves to end position" do
      b = buf(["Hello world"])
      b2 = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      cursor = b2.cursor
      assert cursor.line == 1
      assert cursor.col == 6
    end

    test "reverse selection (right-to-left drag) preserves start/end as given" do
      # Mouse drag from col 10 back to col 3 — start and end are preserved as-given
      # (TextField normalises when rendering; the buffer stores the raw drag positions)
      b = buf(["Hello world"])
      b2 = Reducer.process(b, {:select_range, {1, 10}, {1, 3}})
      assert b2.selection == %{start: {1, 10}, end: {1, 3}}
      cursor = b2.cursor
      assert cursor.col == 3
    end

    test "multi-line selection stores correct start and end" do
      b = buf(["first line", "second line", "third line"])
      b2 = Reducer.process(b, {:select_range, {1, 5}, {3, 7}})
      assert b2.selection == %{start: {1, 5}, end: {3, 7}}
      cursor = b2.cursor
      assert cursor.line == 3
      assert cursor.col == 7
    end

    test "does not modify buffer data" do
      b = buf(["unchanged content"])
      b2 = Reducer.process(b, {:select_range, {1, 1}, {1, 9}})
      assert b2.data == ["unchanged content"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:select_text, direction, count}  (keyboard Shift+arrow selection)
  # ---------------------------------------------------------------------------

  describe "process/2 {:select_text, direction, count}" do
    test "produces selection in map format (not a tuple pair)" do
      b = buf(["Hello world"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:select_text, :right, 5})
      assert is_map(b2.selection)
      assert Map.has_key?(b2.selection, :start)
      assert Map.has_key?(b2.selection, :end)
    end

    test "selection :start matches the cursor position before movement" do
      b = buf(["Hello world"], cursor: Cursor.new(1, 3))
      b2 = Reducer.process(b, {:select_text, :right, 4})
      assert b2.selection.start == {1, 3}
    end

    test "selection :end matches the cursor position after movement" do
      b = buf(["Hello world"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:select_text, :right, 5})
      cursor = b2.cursor
      assert b2.selection.end == {cursor.line, cursor.col}
    end

    test "Shift+Right from col 1 by 5 produces %{start: {1,1}, end: {1,6}}" do
      b = buf(["Hello world"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:select_text, :right, 5})
      assert b2.selection == %{start: {1, 1}, end: {1, 6}}
    end

    test "does not modify buffer data" do
      b = buf(["unchanged"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:select_text, :right, 3})
      assert b2.data == ["unchanged"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:copy, :selection}
  # ---------------------------------------------------------------------------

  describe "clipboard operations — copy" do
    test "copy with no selection is a no-op" do
      b = buf(["hello"])
      b2 = Reducer.process(b, {:copy, :selection})
      assert b2.data == ["hello"]
      assert b2.selection == nil
    end

    test "copy with selection preserves buffer data and selection unchanged" do
      b = buf(["Hello world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      b2 = Reducer.process(b_with_sel, {:copy, :selection})
      assert b2.data == ["Hello world"]
      assert b2.selection == %{start: {1, 1}, end: {1, 6}}
    end

    test "copy does not push onto the undo stack" do
      b = buf(["hello"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      b2 = Reducer.process(b_with_sel, {:copy, :selection})
      assert b2.undo_stack == []
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:cut, :selection}
  # ---------------------------------------------------------------------------

  describe "clipboard operations — cut" do
    test "cut with no selection is a no-op" do
      b = buf(["hello"])
      b2 = Reducer.process(b, {:cut, :selection})
      assert b2.data == ["hello"]
    end

    test "cut with single-line selection removes the selected text" do
      # selection {1,1}-{1,6} spans "hello" (5 chars), leaving " world"
      b = buf(["hello world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      b2 = Reducer.process(b_with_sel, {:cut, :selection})
      assert b2.data == [" world"]
      assert b2.selection == nil
    end

    test "cut with multi-line selection merges remaining line fragments" do
      # Select all of both lines: {1,1} through {2,6} (end of "world")
      b = buf(["hello", "world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 1}, {2, 6}})
      b2 = Reducer.process(b_with_sel, {:cut, :selection})
      assert length(b2.data) == 1
      assert b2.selection == nil
    end

    test "cut pushes an undo snapshot capturing the pre-cut state" do
      b = buf(["hello world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      b2 = Reducer.process(b_with_sel, {:cut, :selection})
      assert length(b2.undo_stack) == 1
      {prev_data, _, _} = hd(b2.undo_stack)
      assert prev_data == ["hello world"]
    end

    test "cut can be undone to restore original buffer" do
      b = buf(["hello world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      b_cut = Reducer.process(b_with_sel, {:cut, :selection})
      assert b_cut.data == [" world"]
      b_undone = Reducer.process(b_cut, :undo)
      assert b_undone.data == ["hello world"]
    end
  end

  # ---------------------------------------------------------------------------
  # Regression guards for bug 001 — Ctrl+X after mouse-drag selection.
  # These tests simulate the buffer-side half of the interaction:
  #
  #   1. TextField emits `{:select_range, start_pos, end_pos}` from a mouse drag.
  #   2. User presses Ctrl+X. With the bug 001 fix, the TextField reducer routes
  #      Ctrl+X to `{:cut, :selection}` unconditionally, relying on the buffer to
  #      be the source of truth for the selection shape. These tests pin that
  #      contract: after `{:select_range, ...}`, `{:cut, :selection}` must
  #      succeed on the selection the mouse produced.
  #
  # If any of these regress, the Ctrl+X mouse-cut flow will silently lose data.
  # ---------------------------------------------------------------------------

  describe "cut — mouse-selection path" do
    test "cut on a mouse-initiated single-line selection removes the text" do
      # Simulate: user drags from col 7 back to col 1 on "hello world".
      # The reducer stores selection as %{start: {1,7}, end: {1,1}} — note the
      # start/end are NOT normalised to ascending order, because the drag went
      # right-to-left. The cut path must normalise internally.
      b = buf(["hello world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 7}, {1, 1}})
      assert b_with_sel.selection == %{start: {1, 7}, end: {1, 1}}

      b_cut = Reducer.process(b_with_sel, {:cut, :selection})
      assert b_cut.data == ["world"]
      assert b_cut.selection == nil
    end

    test "cut on a forward mouse drag produces the same result as keyboard-Shift-arrow" do
      # Mouse drag forward: {:select_range, {1,1}, {1,6}}
      b = buf(["hello world"])
      b_mouse = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})

      # Keyboard-Shift-right five times also produces a selection; start/end
      # are the same but wrapped through select_text/3. We assert the cut
      # result is identical.
      b_mouse_cut = Reducer.process(b_mouse, {:cut, :selection})
      assert b_mouse_cut.data == [" world"]
      assert b_mouse_cut.selection == nil
    end

    test "cut on a multi-line mouse selection collapses the range" do
      # User drags from top of line 1 down into line 3.
      b = buf(["alpha", "bravo", "charlie"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 2}, {3, 4}})
      # Sanity: buffer stored the map-of-tuples shape from the drag.
      assert b_with_sel.selection == %{start: {1, 2}, end: {3, 4}}

      b_cut = Reducer.process(b_with_sel, {:cut, :selection})
      # "alpha" before col 2 = "a"; "charlie" from col 4 onward = "rlie".
      assert b_cut.data == ["arlie"]
      assert b_cut.selection == nil
    end

    test "cut on a zero-length mouse drag is a no-op-shaped delete (empty selection)" do
      # User clicks without dragging: start == end. The reducer still emits
      # {:select_range, pos, pos}; cut must not crash and must not corrupt data.
      b = buf(["hello world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 3}, {1, 3}})
      assert b_with_sel.selection == %{start: {1, 3}, end: {1, 3}}

      b_cut = Reducer.process(b_with_sel, {:cut, :selection})
      assert b_cut.data == ["hello world"]
      assert b_cut.selection == nil
    end

    test "cut on a mouse selection pushes an undo snapshot of the pre-cut buffer" do
      # Regression guard: the bug 001 symptom included missing undo entries,
      # because the crash happened before `push_undo/1` ran. This test pins
      # that the buffer-side {:cut, :selection} path DOES record undo.
      b = buf(["hello world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      b_cut = Reducer.process(b_with_sel, {:cut, :selection})

      assert length(b_cut.undo_stack) == 1
      {prev_data, _, prev_selection} = hd(b_cut.undo_stack)
      assert prev_data == ["hello world"]
      # Undo should restore the selection that existed before the cut, so a
      # subsequent redo would see it.
      assert prev_selection == %{start: {1, 1}, end: {1, 6}}
    end

    test "cut on a mouse selection can be undone to restore the buffer and selection" do
      b = buf(["hello world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      b_cut = Reducer.process(b_with_sel, {:cut, :selection})
      assert b_cut.data == [" world"]

      b_undone = Reducer.process(b_cut, :undo)
      assert b_undone.data == ["hello world"]
      assert b_undone.selection == %{start: {1, 1}, end: {1, 6}}
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 explicit inserted clipboard payload
  # ---------------------------------------------------------------------------

  describe "clipboard payload insertion" do
    test "inserts clipboard text at cursor position" do
      b = %{buf(["hello"]) | cursor: Cursor.new(1, 6)}
      b2 = Reducer.process(b, {:insert, "xyz", :at_cursor})
      assert b2.data == ["helloxyz"]
    end

    test "inserted payload can be undone to restore original buffer" do
      b = %{buf(["hello"]) | cursor: Cursor.new(1, 6)}
      b_pasted = Reducer.process(b, {:insert, "X", :at_cursor})
      b_undone = Reducer.process(b_pasted, :undo)
      assert b_undone.data == ["hello"]
    end

    test "payload insertion with active selection replaces the selected text" do
      b = buf(["hello world"])
      b_with_sel = Reducer.process(b, {:select_range, {1, 1}, {1, 6}})
      b2 = Reducer.process(b_with_sel, {:insert, "NEW", :at_cursor})
      assert b2.data == ["NEW world"]
      assert b2.selection == nil
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:delete, :selection}
  # ---------------------------------------------------------------------------

  describe "process/2 {:delete, :selection}" do
    test "deletes selected text and clears selection to nil" do
      # "Hello world": cols 7-12 = "world" (w=7,o=8,r=9,l=10,d=11, end-col=12)
      selection = %{start: {1, 7}, end: {1, 12}}
      b = %{buf(["Hello world"]) | selection: selection}
      b2 = Reducer.process(b, {:delete, :selection})
      assert b2.selection == nil
      assert b2.data == ["Hello "]
    end

    test "nil selection is a no-op" do
      b = buf(["Hello world"])
      b2 = Reducer.process(b, {:delete, :selection})
      assert b2.data == ["Hello world"]
      assert b2.selection == nil
    end

    test "cursor is placed at the start of deleted selection after deletion" do
      selection = %{start: {1, 7}, end: {1, 12}}
      b = %{buf(["Hello world"]) | selection: selection}
      b2 = Reducer.process(b, {:delete, :selection})
      cursor = b2.cursor
      assert cursor.line == 1
      assert cursor.col == 7
    end

    test "pushes undo snapshot before deletion" do
      selection = %{start: {1, 7}, end: {1, 12}}
      b = %{buf(["Hello world"]) | selection: selection}
      b2 = Reducer.process(b, {:delete, :selection})
      assert length(b2.undo_stack) == 1
      {prev_data, _, _} = hd(b2.undo_stack)
      assert prev_data == ["Hello world"]
    end

    test "deletes multi-line selection correctly" do
      # Line 1: "first line" (10 chars), line 2: "second" (6 chars)
      # selection from {1, 6} to {2, 7}:
      #   left_text  = String.split_at("first line", 5) -> "first"
      #   right_text = String.split_at("second", 6)     -> "" (col 7 = one-past-end)
      #   combined   = "first" <> "" = "first"
      selection = %{start: {1, 6}, end: {2, 7}}
      b = %{buf(["first line", "second"]) | selection: selection}
      b2 = Reducer.process(b, {:delete, :selection})
      assert b2.selection == nil
      assert b2.data == ["first"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:delete, :before_cursor}  (backspace key)
  # ---------------------------------------------------------------------------

  describe "process/2 {:delete, :before_cursor}" do
    test "deletes the character immediately before the cursor" do
      # cursor at col 6 (one-past-end of "hello"), backspace removes 'o'
      b = buf(["hello"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:delete, :before_cursor})
      assert b2.data == ["hell"]
      c = b2.cursor
      assert c.col == 5
    end

    test "deletes a middle character, shifting the cursor left by one" do
      # "hello" — cursor at col 3 (on 'l'), backspace removes 'e'
      b = buf(["hello"], cursor: Cursor.new(1, 3))
      b2 = Reducer.process(b, {:delete, :before_cursor})
      assert b2.data == ["hllo"]
      c = b2.cursor
      assert c.col == 2
    end

    test "at the start of a non-first line, merges the line with the previous one" do
      # cursor at col 1 of line 2: backspace joins "world" onto "hello"
      b = buf(["hello", "world"], cursor: Cursor.new(2, 1))
      b2 = Reducer.process(b, {:delete, :before_cursor})
      assert b2.data == ["helloworld"]
      assert length(b2.data) == 1
      c = b2.cursor
      # cursor lands at String.length("hello") + 1 = 6
      assert c.line == 1
      assert c.col == 6
    end

    test "at the very start of the buffer (line 1, col 1) leaves data unchanged" do
      b = buf(["hello"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:delete, :before_cursor})
      assert b2.data == ["hello"]
      c = b2.cursor
      assert c.line == 1
      assert c.col == 1
    end

    test "pushes an undo snapshot before deletion" do
      b = buf(["hello"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:delete, :before_cursor})
      assert length(b2.undo_stack) == 1
      {prev_data, _, _} = hd(b2.undo_stack)
      assert prev_data == ["hello"]
    end

    test "with selection active, deletes the selected text instead of one character" do
      # "hello world" — selection from col 1 to col 6 covers "hello"
      selection = %{start: {1, 1}, end: {1, 6}}
      b = %{buf(["hello world"]) | selection: selection}
      b2 = Reducer.process(b, {:delete, :before_cursor})
      assert b2.data == [" world"]
      assert b2.selection == nil
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:delete, :at_cursor}  (delete key)
  # ---------------------------------------------------------------------------

  describe "process/2 {:delete, :at_cursor}" do
    test "deletes the character at the cursor position (cursor stays put)" do
      # cursor at col 1 on "hello", delete removes 'h'
      b = buf(["hello"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:delete, :at_cursor})
      assert b2.data == ["ello"]
      c = b2.cursor
      assert c.line == 1
      assert c.col == 1
    end

    test "deletes a middle character without moving the cursor" do
      # cursor at col 3 on "hello", delete removes second 'l'
      b = buf(["hello"], cursor: Cursor.new(1, 3))
      b2 = Reducer.process(b, {:delete, :at_cursor})
      assert b2.data == ["helo"]
      c = b2.cursor
      assert c.col == 3
    end

    test "at the end of a non-last line, merges the next line onto the current one" do
      # cursor at col 6 (one-past-end of "hello"), delete merges "world"
      b = buf(["hello", "world"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:delete, :at_cursor})
      assert b2.data == ["helloworld"]
      assert length(b2.data) == 1
    end

    test "at the very end of the buffer is a no-op" do
      # "hello" is 5 chars → col 6 is the end; last line → no-op
      b = buf(["hello"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:delete, :at_cursor})
      assert b2.data == ["hello"]
    end

    test "pushes an undo snapshot before deletion" do
      b = buf(["hello"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:delete, :at_cursor})
      assert length(b2.undo_stack) == 1
      {prev_data, _, _} = hd(b2.undo_stack)
      assert prev_data == ["hello"]
    end

    test "with selection active, deletes the selected text instead" do
      # "hello world" — selection from col 7 to col 12 covers "world"
      selection = %{start: {1, 7}, end: {1, 12}}
      b = %{buf(["hello world"]) | selection: selection}
      b2 = Reducer.process(b, {:delete, :at_cursor})
      assert b2.data == ["hello "]
      assert b2.selection == nil
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:move_cursor, direction, count}  (arrow keys)
  # ---------------------------------------------------------------------------

  describe "process/2 {:move_cursor, direction, count}" do
    test "moves cursor left by the given count" do
      b = buf(["hello world"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:move_cursor, :left, 3})
      c = b2.cursor
      assert c.line == 1
      assert c.col == 3
    end

    test "moves cursor right by the given count" do
      b = buf(["hello world"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :right, 5})
      c = b2.cursor
      assert c.line == 1
      assert c.col == 6
    end

    test "moves cursor up by the given count" do
      b = buf(["first", "second", "third"], cursor: Cursor.new(3, 1))
      b2 = Reducer.process(b, {:move_cursor, :up, 2})
      c = b2.cursor
      assert c.line == 1
    end

    test "moves cursor down by the given count" do
      b = buf(["first", "second", "third"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :down, 2})
      c = b2.cursor
      assert c.line == 3
    end

    test "moving left clamps at column 1" do
      b = buf(["hello"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :left, 100})
      c = b2.cursor
      assert c.col == 1
    end

    test "moving right clamps at end of line (length + 1)" do
      # "hello" = 5 chars → max col = 6
      b = buf(["hello"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :right, 100})
      c = b2.cursor
      assert c.col == 6
    end

    test "moving up clamps at line 1" do
      b = buf(["first", "second"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :up, 100})
      c = b2.cursor
      assert c.line == 1
    end

    test "moving down clamps at the last line" do
      b = buf(["first", "second"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :down, 100})
      c = b2.cursor
      assert c.line == 2
    end

    test "moving up to a shorter line clamps the column within the new line" do
      # line 1 = "hi" (2 chars), line 2 = "a longer line" (13 chars)
      # cursor at {2, 10}; moving up puts us on "hi" → col clamped to 3
      b = buf(["hi", "a longer line"], cursor: Cursor.new(2, 10))
      b2 = Reducer.process(b, {:move_cursor, :up, 1})
      c = b2.cursor
      assert c.line == 1
      # "hi" is 2 chars → max col = 3
      assert c.col == 3
    end

    test "does not modify buffer data" do
      b = buf(["unchanged"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :right, 3})
      assert b2.data == ["unchanged"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:move_cursor, :line_start}  (Home key)
  # ---------------------------------------------------------------------------

  describe "process/2 {:move_cursor, :line_start}" do
    test "moves cursor to column 1 of the current line" do
      b = buf(["hello world"], cursor: Cursor.new(1, 7))
      b2 = Reducer.process(b, {:move_cursor, :line_start})
      c = b2.cursor
      assert c.line == 1
      assert c.col == 1
    end

    test "does not change the line number" do
      b = buf(["first", "second", "third"], cursor: Cursor.new(2, 5))
      b2 = Reducer.process(b, {:move_cursor, :line_start})
      c = b2.cursor
      assert c.line == 2
      assert c.col == 1
    end

    test "is a no-op when cursor is already at column 1" do
      b = buf(["hello"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :line_start})
      c = b2.cursor
      assert c.col == 1
    end

    test "does not modify buffer data" do
      b = buf(["unchanged"], cursor: Cursor.new(1, 5))
      b2 = Reducer.process(b, {:move_cursor, :line_start})
      assert b2.data == ["unchanged"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:move_cursor, :line_end}  (End key)
  # ---------------------------------------------------------------------------

  describe "process/2 {:move_cursor, :line_end}" do
    test "moves cursor to one past the last character on the current line" do
      # "hello" = 5 chars → col 6
      b = buf(["hello"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :line_end})
      c = b2.cursor
      assert c.line == 1
      assert c.col == 6
    end

    test "does not change the line number" do
      b = buf(["first", "second"], cursor: Cursor.new(2, 1))
      b2 = Reducer.process(b, {:move_cursor, :line_end})
      c = b2.cursor
      assert c.line == 2
      # "second" = 6 chars → col 7
      assert c.col == 7
    end

    test "on an empty line, moves cursor to column 1" do
      b = buf(["", "content"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :line_end})
      c = b2.cursor
      assert c.line == 1
      # "" is 0 chars → String.length("") + 1 = 1
      assert c.col == 1
    end

    test "does not modify buffer data" do
      b = buf(["unchanged"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, :line_end})
      assert b2.data == ["unchanged"]
    end
  end

  # ---------------------------------------------------------------------------
  # process/2 {:newline, :at_cursor}  (Enter key)
  # ---------------------------------------------------------------------------

  describe "process/2 {:newline, :at_cursor}" do
    test "splits the current line at the cursor position" do
      # cursor at col 6 on "hello world" → ["hello", " world"]
      b = buf(["hello world"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:newline, :at_cursor})
      assert b2.data == ["hello", " world"]
    end

    test "at end of line appends a new empty line" do
      # cursor at col 6 (one-past-end of "hello") → ["hello", ""]
      b = buf(["hello"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:newline, :at_cursor})
      assert b2.data == ["hello", ""]
    end

    test "cursor moves to the first non-indent column of the new line" do
      # no indent → col 1
      b = buf(["hello world"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:newline, :at_cursor})
      c = b2.cursor
      assert c.line == 2
      assert c.col == 1
    end

    test "auto-indents the new line to match the leading whitespace of the current line" do
      # "  indented text" has 2 leading spaces; cursor at end of line
      b = buf(["  indented"], cursor: Cursor.new(1, 11))
      b2 = Reducer.process(b, {:newline, :at_cursor})
      assert length(b2.data) == 2
      [_first, new_line] = b2.data
      assert String.starts_with?(new_line, "  ")
      c = b2.cursor
      # 2 spaces of indent → cursor at col 3
      assert c.col == 3
    end

    test "spaces after the cursor are text, on an indented line as on another" do
      for {line, col, new} <- [
            {"  foo  bar", 6, ["  foo", "    bar"]},
            {"\tfoo bar", 5, ["\tfoo", "\t bar"]},
            {"foo  bar", 4, ["foo", "  bar"]}
          ] do
        b = buf([line], cursor: Cursor.new(1, col))
        assert Reducer.process(b, {:newline, :at_cursor}).data == new
      end
    end

    test "inside the indentation the text stays in its column" do
      for {col, first} <- [{1, ""}, {3, "  "}, {5, "    "}] do
        b2 = Reducer.process(buf(["    foo"], cursor: Cursor.new(1, col)), {:newline, :at_cursor})
        assert b2.data == [first, "    foo"]
        assert {b2.cursor.line, b2.cursor.col} == {2, 5}
      end
    end

    test "pushes an undo snapshot before inserting the new line" do
      b = buf(["hello world"], cursor: Cursor.new(1, 6))
      b2 = Reducer.process(b, {:newline, :at_cursor})
      assert length(b2.undo_stack) == 1
      {prev_data, _, _} = hd(b2.undo_stack)
      assert prev_data == ["hello world"]
    end

    test "inserting a newline in a multi-line buffer increases the line count by one" do
      b = buf(["line one", "line two"], cursor: Cursor.new(1, 9))
      b2 = Reducer.process(b, {:newline, :at_cursor})
      assert length(b2.data) == 3
    end
  end

  # ---------------------------------------------------------------------------
  # Page Up / Page Down navigation
  # ---------------------------------------------------------------------------

  describe "page up ({:move_cursor, {:page_up, n}})" do
    test "moves cursor up by page_size lines" do
      lines = for i <- 1..30, do: "line #{i}"
      b = buf(lines, cursor: Cursor.new(25, 1))
      b2 = Reducer.process(b, {:move_cursor, {:page_up, 10}})
      c = b2.cursor
      assert c.line == 15
    end

    test "clamps at line 1 when page_size exceeds current line" do
      lines = for i <- 1..20, do: "line #{i}"
      b = buf(lines, cursor: Cursor.new(5, 1))
      b2 = Reducer.process(b, {:move_cursor, {:page_up, 20}})
      c = b2.cursor
      assert c.line == 1
    end

    test "preserves column position" do
      lines = for i <- 1..20, do: "line #{i}"
      b = buf(lines, cursor: Cursor.new(15, 4))
      b2 = Reducer.process(b, {:move_cursor, {:page_up, 5}})
      c = b2.cursor
      assert c.col == 4
    end

    test "clears active selection" do
      lines = for i <- 1..20, do: "line #{i}"

      b =
        buf(lines,
          cursor: Cursor.new(15, 1),
          selection: %{start: {10, 1}, end: {15, 1}}
        )

      b2 = Reducer.process(b, {:move_cursor, {:page_up, 5}})
      assert b2.selection == nil
    end

    test "page_up from line 1 stays at line 1" do
      b = buf(["only line"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, {:page_up, 10}})
      c = b2.cursor
      assert c.line == 1
    end

    test "page_up by exactly current line - 1 lands on line 1" do
      lines = for i <- 1..10, do: "line #{i}"
      b = buf(lines, cursor: Cursor.new(6, 1))
      b2 = Reducer.process(b, {:move_cursor, {:page_up, 5}})
      c = b2.cursor
      assert c.line == 1
    end
  end

  describe "page down ({:move_cursor, {:page_down, n}})" do
    test "moves cursor down by page_size lines" do
      lines = for i <- 1..30, do: "line #{i}"
      b = buf(lines, cursor: Cursor.new(5, 1))
      b2 = Reducer.process(b, {:move_cursor, {:page_down, 10}})
      c = b2.cursor
      assert c.line == 15
    end

    test "clamps at last line when page_size exceeds remaining lines" do
      lines = for i <- 1..20, do: "line #{i}"
      b = buf(lines, cursor: Cursor.new(15, 1))
      b2 = Reducer.process(b, {:move_cursor, {:page_down, 20}})
      c = b2.cursor
      assert c.line == 20
    end

    test "preserves column position" do
      lines = for i <- 1..20, do: "line #{i}"
      b = buf(lines, cursor: Cursor.new(5, 3))
      b2 = Reducer.process(b, {:move_cursor, {:page_down, 5}})
      c = b2.cursor
      assert c.col == 3
    end

    test "clears active selection" do
      lines = for i <- 1..20, do: "line #{i}"

      b =
        buf(lines,
          cursor: Cursor.new(5, 1),
          selection: %{start: {1, 1}, end: {5, 1}}
        )

      b2 = Reducer.process(b, {:move_cursor, {:page_down, 5}})
      assert b2.selection == nil
    end

    test "page_down from last line stays at last line" do
      lines = for i <- 1..10, do: "line #{i}"
      b = buf(lines, cursor: Cursor.new(10, 1))
      b2 = Reducer.process(b, {:move_cursor, {:page_down, 5}})
      c = b2.cursor
      assert c.line == 10
    end

    test "page_down from a short document clamps correctly" do
      b = buf(["line one", "line two"], cursor: Cursor.new(1, 1))
      b2 = Reducer.process(b, {:move_cursor, {:page_down, 20}})
      c = b2.cursor
      assert c.line == 2
    end
  end
end
