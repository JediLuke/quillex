# DRAFT for B-348 (shift 20261018-202501). Not applied: goes to test/gui/query_edit_test.exs once
# qa/patches/B-348-query-edit.DRAFT.ex is lib/gui/query_edit.ex.
defmodule Quillex.GUI.QueryEditTest do
  use ExUnit.Case, async: true

  alias Quillex.GUI.QueryEdit

  test "typing goes in at the caret, and the caret follows it" do
    assert QueryEdit.insert({"abc", 1, false}, "X") == {"aXbc", 2}
    assert QueryEdit.insert({"abc", 0, false}, "Y") == {"Yabc", 1}
    assert QueryEdit.insert({"abc", 3, false}, "d") == {"abcd", 4}
  end

  test "a combining mark joins the grapheme before it without pushing the caret past" do
    assert QueryEdit.insert({"eb", 1, false}, "́") == {"éb", 1}
  end

  test "typing or pasting over a Ctrl+A selection replaces it" do
    assert QueryEdit.insert({"abc", 3, true}, "12") == {"12", 2}
  end

  test "Backspace and Delete take the grapheme on their side of the caret" do
    assert QueryEdit.backspace({"aXbc", 2, false}, []) == {"abc", 1}
    assert QueryEdit.backspace({"abc", 0, false}, []) == {"abc", 0}
    assert QueryEdit.delete({"aXbc", 1, false}, []) == {"abc", 1}
    assert QueryEdit.delete({"abc", 3, false}, []) == {"abc", 3}
    assert QueryEdit.backspace({"🇫🇷x", 1, false}, []) == {"x", 0}
  end

  test "Ctrl+Backspace and Ctrl+Delete take a word by the find bar's rule" do
    assert QueryEdit.backspace({"lib/foo bar.ex", 7, false}, [:ctrl]) == {" bar.ex", 0}
    assert QueryEdit.backspace({"foo bar  baz", 9, false}, [:ctrl]) == {"foo baz", 4}
    assert QueryEdit.delete({"foo bar baz", 3, false}, [:ctrl]) == {"foo baz", 3}
  end

  test "a selected query goes whole on Backspace or Delete" do
    assert QueryEdit.backspace({"abc", 3, true}, []) == {"", 0}
    assert QueryEdit.delete({"abc", 3, true}, [:ctrl]) == {"", 0}
  end

  test "Left/Right step a grapheme and stop at the ends; Home/End jump" do
    assert QueryEdit.move({"abc", 3, false}, :left, []) == {"abc", 2}
    assert QueryEdit.move({"abc", 0, false}, :left, []) == {"abc", 0}
    assert QueryEdit.move({"abc", 2, false}, :right, []) == {"abc", 3}
    assert QueryEdit.move({"abc", 3, false}, :right, []) == {"abc", 3}
    assert QueryEdit.move({"abc", 2, false}, :home, []) == {"abc", 0}
    assert QueryEdit.move({"abc", 0, false}, :end, []) == {"abc", 3}
  end

  test "Ctrl+Left/Right move a word" do
    assert QueryEdit.move({"foo bar baz", 11, false}, :left, [:ctrl]) == {"foo bar baz", 8}
    assert QueryEdit.move({"foo bar baz", 0, false}, :right, [:ctrl]) == {"foo bar baz", 3}
  end

  test "an arrow collapses a selection to its side, as a text field does" do
    assert QueryEdit.move({"abc", 3, true}, :left, []) == {"abc", 0}
    assert QueryEdit.move({"abc", 0, true}, :right, []) == {"abc", 3}
  end
end
