defmodule Quillex.SideNav.RenameEditingTest do
  @moduledoc """
  The file navigator's inline rename box is a single-line text input, and
  these pin the caret arithmetic that makes it one.

  It used to be a picture of one. Starting a rename seeded `rename_value`
  with the file's basename and set `rename_replace_on_input: true`, so the
  first character typed threw the name away — the box looked pre-filled and
  behaved blank. There was no caret position anywhere in the state either:
  the renderer drew `rename_value <> "|"`, typing appended, and Left/Right
  fell through to the tree's own arrow-key navigation, moving the selection
  underneath the open rename box.

  `ScenicWidgets.SideNav.Reducer`'s rename primitives are the seam worth
  testing: pure `%State{} -> %State{}`, no viewport, no component process.
  They live in scenic-widget-contrib, whose own suite cannot build here
  (scenic_driver_local wants cairo headers), so its tests live in quillex —
  the same arrangement as `test/text_field/`.
  """

  use ExUnit.Case, async: true

  alias ScenicWidgets.SideNav.Reducer
  alias ScenicWidgets.SideNav.State

  # Only the rename fields matter to these functions; the rest of a SideNav
  # state (tree, scroll, frame, theme) is untouched by every one of them.
  defp renaming(value, caret) do
    %State{renaming_id: "/tmp/project/#{value}", rename_value: value, rename_caret: caret}
  end

  defp caret(state), do: state.rename_caret

  describe "starting a rename" do
    test "seeds the existing basename with the caret at the end" do
      state = Reducer.start_rename(%State{}, "/tmp/project/notes.txt")

      assert state.renaming_id == "/tmp/project/notes.txt"
      assert state.rename_value == "notes.txt"
      assert state.rename_caret == String.length("notes.txt")
    end

    test "the seeded name survives the first keystroke" do
      # The reported bug, in one assertion: typing used to discard the name.
      state =
        %State{}
        |> Reducer.start_rename("/tmp/project/notes.txt")
        |> Reducer.rename_insert("2")

      assert state.rename_value == "notes.txt2"
    end

    test "a directory keeps only its basename, not its path" do
      state = Reducer.start_rename(%State{}, "/tmp/project/nested/dir")
      assert state.rename_value == "dir"
    end
  end

  describe "caret movement" do
    test "Left and Right walk the name one grapheme at a time" do
      state = renaming("notes.txt", 9)

      assert state |> Reducer.rename_caret_left() |> caret() == 8

      assert state
             |> Reducer.rename_caret_left()
             |> Reducer.rename_caret_left()
             |> caret() == 7

      assert renaming("notes.txt", 3) |> Reducer.rename_caret_right() |> caret() == 4
    end

    test "the caret stops at both ends instead of running off them" do
      assert renaming("notes.txt", 0) |> Reducer.rename_caret_left() |> caret() == 0
      assert renaming("notes.txt", 9) |> Reducer.rename_caret_right() |> caret() == 9
    end

    test "Home and End jump to the ends" do
      assert renaming("notes.txt", 4) |> Reducer.rename_caret_home() |> caret() == 0
      assert renaming("notes.txt", 4) |> Reducer.rename_caret_end() |> caret() == 9
    end

    test "moving the caret never touches the name" do
      state = renaming("notes.txt", 4)

      for moved <- [
            Reducer.rename_caret_left(state),
            Reducer.rename_caret_right(state),
            Reducer.rename_caret_home(state),
            Reducer.rename_caret_end(state)
          ] do
        assert moved.rename_value == "notes.txt"
      end
    end
  end

  describe "typing" do
    test "inserts at the caret, not at the end" do
      # Left-arrow back off the extension, then type: the user's actual path.
      state =
        %State{}
        |> Reducer.start_rename("/tmp/project/notes.txt")
        |> Reducer.rename_caret_left()
        |> Reducer.rename_caret_left()
        |> Reducer.rename_caret_left()
        |> Reducer.rename_caret_left()
        |> Reducer.rename_insert("-v2")

      assert state.rename_value == "notes-v2.txt"
      assert state.rename_caret == 8
    end

    test "inserting at the start keeps the whole name after it" do
      state = renaming("notes.txt", 0) |> Reducer.rename_insert("my-")

      assert state.rename_value == "my-notes.txt"
      assert state.rename_caret == 3
    end

    test "counts graphemes, not bytes" do
      state = renaming("résumé.txt", 6) |> Reducer.rename_insert("!")

      assert state.rename_value == "résumé!.txt"
      assert state.rename_caret == 7
    end
  end

  describe "deleting" do
    test "Backspace removes the grapheme before the caret" do
      state = renaming("notes.txt", 5) |> Reducer.rename_backspace()

      assert state.rename_value == "note.txt"
      assert state.rename_caret == 4
    end

    test "Backspace at the start of the name is a no-op" do
      state = renaming("notes.txt", 0)
      assert Reducer.rename_backspace(state) == state
    end

    test "Delete removes the grapheme at the caret and leaves the caret put" do
      state = renaming("notes.txt", 4) |> Reducer.rename_delete()

      assert state.rename_value == "note.txt"
      assert state.rename_caret == 4
    end

    test "Delete at the end of the name is a no-op" do
      state = renaming("notes.txt", 9)

      assert Reducer.rename_delete(state) == state
    end

    test "the name can be cleared and retyped without the caret going negative" do
      state =
        Enum.reduce(1..12, renaming("notes.txt", 9), fn _, acc ->
          Reducer.rename_backspace(acc)
        end)

      assert state.rename_value == ""
      assert state.rename_caret == 0
      assert Reducer.rename_insert(state, "x").rename_value == "x"
    end
  end

  # B-032: Ctrl+A did nothing, so a new name could only be typed after the
  # old one, or after backspacing it away a character at a time.
  describe "select all (Ctrl+A)" do
    defp selected_all(value), do: renaming(value, 0) |> Reducer.rename_select_all()

    test "a rename starts with nothing selected" do
      assert Reducer.start_rename(%State{}, "/tmp/project/notes.txt").rename_anchor == nil
    end

    test "typing replaces the whole name" do
      state = selected_all("notes.txt") |> Reducer.rename_insert("r")

      assert state.rename_value == "r"
      assert state.rename_caret == 1

      # The selection is spent: the next character appends.
      assert Reducer.rename_insert(state, "x").rename_value == "rx"
    end

    test "Backspace and Delete clear the whole name" do
      for edit <- [&Reducer.rename_backspace/1, &Reducer.rename_delete/1] do
        state = selected_all("résumé.txt") |> edit.()

        assert state.rename_value == ""
        assert state.rename_caret == 0
        assert state.rename_anchor == nil
      end
    end

    test "Left collapses to the start, Right to the end, without editing" do
      left = selected_all("notes.txt") |> Reducer.rename_caret_left()
      assert {left.rename_value, left.rename_caret, left.rename_anchor} == {"notes.txt", 0, nil}

      right = selected_all("notes.txt") |> Reducer.rename_caret_right()

      assert {right.rename_value, right.rename_caret, right.rename_anchor} ==
               {"notes.txt", 9, nil}
    end

    test "Home and End drop the selection" do
      assert selected_all("notes.txt") |> Reducer.rename_caret_home() |> Map.get(:rename_anchor) ==
               nil

      assert selected_all("notes.txt") |> Reducer.rename_caret_end() |> Map.get(:rename_anchor) ==
               nil
    end

    test "an empty name has nothing to select" do
      state = selected_all("")

      assert state.rename_anchor == nil
      assert Reducer.rename_insert(state, "x").rename_value == "x"
    end
  end

  # QA B-193: the box ignored Shift and Ctrl, so Shift+Home selected nothing
  # (typing then prefixed the old name) and Ctrl+← stepped one letter.
  describe "Shift and Ctrl with the arrows, Home and End" do
    test "Shift+Home from the end selects the whole name, and typing replaces it" do
      state = renaming("empty_dir", 9) |> Reducer.rename_select_to(:home)

      assert Reducer.rename_selection(state) == {0, 9}
      assert Reducer.rename_insert(state, "Q").rename_value == "Q"
    end

    test "Shift+End from the start selects to the end" do
      state = renaming("notes.txt", 0) |> Reducer.rename_select_to(:end)

      assert Reducer.rename_selected_text(state) == "notes.txt"
    end

    test "Shift+← twice selects the last two graphemes, keeping the anchor" do
      state =
        renaming("café", 4)
        |> Reducer.rename_select_to(:left)
        |> Reducer.rename_select_to(:left)

      assert {caret(state), state.rename_anchor} == {2, 4}
      assert Reducer.rename_selected_text(state) == "fé"
    end

    test "Shift+→ back onto the anchor leaves nothing selected" do
      state =
        renaming("notes", 3)
        |> Reducer.rename_select_to(:left)
        |> Reducer.rename_select_to(:right)

      assert Reducer.rename_selection(state) == nil
      assert Reducer.rename_insert(state, "x").rename_value == "notxes"

      backspaced = Reducer.rename_backspace(state)
      assert {backspaced.rename_value, Reducer.rename_selection(backspaced)} == {"noes", nil}
    end

    test "a Shift move after Ctrl+A extends from the far end of the selection" do
      state = selected_all("notes.txt") |> Reducer.rename_select_to(:left)

      assert Reducer.rename_selection(state) == {0, 8}
    end

    test "Ctrl+← and Ctrl+→ step a word, as the one-line TextField does" do
      state = renaming("dir with spaces", 15)

      once = Reducer.rename_move(state, :word_left)
      assert caret(once) == 9
      assert once |> Reducer.rename_move(:word_left) |> caret() == 4
      assert renaming("dir with spaces", 0) |> Reducer.rename_move(:word_right) |> caret() == 4
      assert renaming("dir with spaces", 15) |> Reducer.rename_move(:word_right) |> caret() == 15
      assert renaming("dir with spaces", 0) |> Reducer.rename_move(:word_left) |> caret() == 0
    end

    test "a word move drops the selection and steps from the caret" do
      state = selected_all("dir with spaces") |> Reducer.rename_move(:word_left)

      assert {caret(state), Reducer.rename_selection(state)} == {9, nil}
    end

    test "Ctrl+Shift+← selects the word before the caret" do
      state = renaming("dir with spaces", 15) |> Reducer.rename_select_to(:word_left)

      assert Reducer.rename_selected_text(state) == "spaces"
    end

    test "the plain moves still collapse a selection to its edge" do
      assert selected_all("notes") |> Reducer.rename_move(:left) |> caret() == 0
      assert selected_all("notes") |> Reducer.rename_move(:right) |> caret() == 5
      assert renaming("notes", 2) |> Reducer.rename_move(:home) |> caret() == 0
      assert renaming("notes", 2) |> Reducer.rename_move(:end) |> caret() == 5
    end

    # QA B-195
    test "Ctrl+Backspace / Ctrl+Delete delete a word, by the Ctrl+← / → rule" do
      back = renaming("dir with spaces", 15) |> Reducer.rename_delete_word(:word_left)
      assert {back.rename_value, caret(back)} == {"dir with ", 9}

      forward = renaming("dir with spaces", 0) |> Reducer.rename_delete_word(:word_right)
      assert {forward.rename_value, caret(forward)} == {"with spaces", 0}
    end

    test "Ctrl+Backspace / Ctrl+Delete at the edge, or with a selection" do
      at_start = renaming("notes", 0)
      assert Reducer.rename_delete_word(at_start, :word_left) == at_start
      at_end = renaming("notes", 5)
      assert Reducer.rename_delete_word(at_end, :word_right) == at_end

      assert selected_all("dir with spaces")
             |> Reducer.rename_delete_word(:word_left)
             |> Map.fetch!(:rename_value) == ""
    end
  end

  # QA B-203: the one-line TextField's double-click rule, a run of \w.
  describe "double-click selects the word under the pointer" do
    test "in notes.txt it is notes, the caret at the word's start" do
      state = renaming("notes.txt", 9) |> Reducer.rename_select_word(2)

      assert Reducer.rename_selected_text(state) == "notes"
      assert caret(state) == 0
    end

    test "the extension is a word of its own, and so is a word between spaces" do
      assert renaming("notes.txt", 0)
             |> Reducer.rename_select_word(7)
             |> Reducer.rename_selected_text() ==
               "txt"

      assert renaming("dir with spaces", 0)
             |> Reducer.rename_select_word(5)
             |> Reducer.rename_selected_text() == "with"
    end

    test "just after a word selects that word; past the end too" do
      assert renaming("dir with", 0)
             |> Reducer.rename_select_word(3)
             |> Reducer.rename_selected_text() ==
               "dir"

      assert renaming("dir with", 0)
             |> Reducer.rename_select_word(8)
             |> Reducer.rename_selected_text() ==
               "with"
    end

    test "unicode letters are word characters, a lone dot is not" do
      assert renaming("café.md", 0)
             |> Reducer.rename_select_word(1)
             |> Reducer.rename_selected_text() ==
               "café"

      off = renaming(". .", 0) |> Reducer.rename_select_word(1)
      assert Reducer.rename_selection(off) == nil
      assert caret(off) == 1
    end

    test "typing replaces the selected word" do
      state =
        renaming("notes.txt", 9) |> Reducer.rename_select_word(2) |> Reducer.rename_insert("Q")

      assert state.rename_value == "Q.txt"
    end
  end

  describe "bringing the renamed row's label into view (QA B-378)" do
    alias ScenicWidgets.SideNav.Item

    # A short name and one wider than the 250 px pane, scrolled `offset_x` right.
    defp tree_scrolled(offset_x, tree \\ nil) do
      wide = String.duplicate("w", 120)

      tree =
        tree ||
          [
            %Item{id: "/p/short.txt", title: "short.txt", type: :page},
            %Item{id: "/p/#{wide}", title: wide, type: :page}
          ]

      state = State.new(%{frame: Widgex.Frame.new(pin: {0, 0}, size: {250, 600}), tree: tree})
      %{state | scroll: Widgex.Scroll.ScrollReducer.scroll_to(state.scroll, offset_x, 0)}
    end

    test "a label scrolled off the pane's left edge is scrolled back in" do
      state = tree_scrolled(10_000)
      assert state.scroll.offset_x > 300, "setup: the tree did not scroll sideways"
      assert Reducer.show_rename_label(state, "/p/short.txt").scroll.offset_x == 0
    end

    test "a label already in view leaves the tree where it is" do
      state = tree_scrolled(0)
      assert Reducer.show_rename_label(state, "/p/short.txt").scroll == state.scroll
    end

    test "a row nested past half the pane is brought to where a top-level name sits" do
      # d1/d2/…/d12/leaf.txt, every folder open: the leaf's label starts past 125 px.
      leaf = %Item{id: "/p/leaf.txt", title: "leaf.txt", type: :page}

      tree =
        Enum.reduce(12..1//-1, [leaf], fn n, children ->
          [
            %Item{
              id: "/p/d#{n}",
              title: "d#{n}",
              type: :group,
              expanded: true,
              children: children
            }
          ]
        end)

      state = tree_scrolled(0, tree)
      %{depth: 12} = state.item_bounds["/p/leaf.txt"]
      shown = Reducer.show_rename_label(state, "/p/leaf.txt")

      assert shown.scroll.offset_x ==
               min(
                 12 * state.theme.indent,
                 state.scroll.content_width - state.scroll.viewport_width
               )

      assert shown.scroll.offset_x > 0
    end
  end
end
