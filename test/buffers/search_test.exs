defmodule Quillex.Buffer.Core.SearchTest do
  use ExUnit.Case, async: true

  alias Quillex.Buffer.Core.Search
  alias Quillex.Structs.BufState

  defp buf(lines), do: BufState.new(%{name: "search-test", data: lines})

  describe "matches/2" do
    test "reports 1-based grapheme columns, not byte offsets, after multibyte text" do
      # The em dash is three bytes; the first match after it used to land two
      # columns to the right (and carry the wrong matched text).
      assert Search.matches(["self—caused, the essence, the"], "the") ==
               [{1, 14, "the"}, {1, 27, "the"}]
    end

    test "is case-insensitive and keeps the matched text's own case" do
      assert Search.matches(["The cat, THE hat, the bat"], "the") ==
               [{1, 1, "The"}, {1, 10, "THE"}, {1, 19, "the"}]
    end

    test "matches unicode caselessly" do
      assert Search.matches(["ÜBER über"], "über") == [{1, 1, "ÜBER"}, {1, 6, "über"}]
    end

    test "does not overlap matches and walks every line" do
      assert Search.matches(["aaa", "", "xaax"], "aa") == [{1, 1, "aa"}, {3, 2, "aa"}]
    end

    test "regex metacharacters in the query are literal" do
      assert Search.matches(["a.c abc"], "a.c") == [{1, 1, "a.c"}]
    end
  end

  describe "matches/3 options" do
    test "case_sensitive matches only the exact casing" do
      lines = ["The cat, THE hat, the bat"]

      assert Search.matches(lines, "the", case_sensitive: true) == [{1, 19, "the"}]
      assert length(Search.matches(lines, "the", case_sensitive: false)) == 3
    end

    test "regex treats the query as a pattern" do
      assert Search.matches(["a.c abc"], "a.c", regex: true) == [{1, 1, "a.c"}, {1, 5, "abc"}]
    end

    test "regex and case_sensitive compose" do
      lines = ["Foo1 foo2 FOO3"]

      assert Search.matches(lines, "foo\\d", regex: true, case_sensitive: true) ==
               [{1, 6, "foo2"}]
    end

    test "columns stay grapheme-based under regex" do
      assert Search.matches(["self—caused, the essence"], "th\\w", regex: true) ==
               [{1, 14, "the"}]
    end

    test "the default is unchanged: literal and case-insensitive" do
      assert Search.matches(["a.c abc"], "a.c", []) == [{1, 1, "a.c"}]
    end

    # Regex.scan(return: :index) gives the whole match AND one tuple per
    # capture group; the scan took exactly one, so the first match of any
    # pattern with a group raised inside the buffer process.
    test "a pattern with capture groups matches as a whole" do
      assert Search.matches(["foo bar foo"], "(f)(o+)", regex: true) ==
               [{1, 1, "foo"}, {1, 9, "foo"}]
    end
  end

  describe "compile/2" do
    test "reports a pattern the user is midway through typing" do
      assert {:error, message} = Search.compile("foo(", regex: true)
      assert is_binary(message)
      assert message =~ "parenthes"
    end

    test "an unclosed group is harmless when the query is literal" do
      assert {:ok, _regex} = Search.compile("foo(", [])
      assert Search.matches(["a foo( b"], "foo(") == [{1, 3, "foo("}]
    end
  end

  describe "search options are remembered by the buffer" do
    test "a case-sensitive search stays case-sensitive when the text changes under it" do
      b = buf(["the THE", "x"]) |> Search.set("THE", case_sensitive: true)
      assert b.search_matches == [{1, 5, "THE"}]

      # An edit elsewhere triggers resync/2, which must re-read the document
      # the same way the original search did rather than reverting to caseless.
      edited = %{b | data: ["the THE", "y"]}
      assert Search.resync(edited, b).search_matches == [{1, 5, "THE"}]
    end

    test "clearing forgets the options along with the query" do
      b = buf(["a"]) |> Search.set("a", regex: true) |> Search.clear()
      assert b.search_query == nil
      assert b.search_opts == []
    end
  end

  describe "mark/3" do
    # An open find bar's query reaching a tab switched to (QA B-358).
    test "marks the matches and the next one after the cursor, but leaves the cursor" do
      b = buf(["one two one", "one"])
      b = %{b | cursor: %{b.cursor | line: 1, col: 5}} |> Search.mark("one", [])

      assert b.search_matches == [{1, 1, "one"}, {1, 9, "one"}, {2, 1, "one"}]
      assert b.search_current_index == 1
      assert {b.cursor.line, b.cursor.col} == {1, 5}
    end

    test "wraps to the first match when none follows the cursor" do
      b = buf(["one", "two"])
      b = %{b | cursor: %{b.cursor | line: 2, col: 4}} |> Search.mark("one", [])

      assert b.search_current_index == 0
      assert {b.cursor.line, b.cursor.col} == {2, 4}
    end
  end

  describe "set/2" do
    test "starts at the match under or after the cursor and moves the cursor to it" do
      b = buf(["one two one", "one"])
      b = %{b | cursor: %{b.cursor | line: 1, col: 5}} |> Search.set("one")

      assert b.search_current_index == 1
      assert {b.cursor.line, b.cursor.col} == {1, 9}
    end

    test "a cursor inside a word counts that word as current" do
      b = buf(["one two one"])
      b = %{b | cursor: %{b.cursor | line: 1, col: 10}} |> Search.set("one")

      assert b.search_current_index == 1
      assert {b.cursor.line, b.cursor.col} == {1, 9}
    end

    test "wraps to the first match when the cursor is past them all" do
      b = buf(["one two", "x"])
      b = %{b | cursor: %{b.cursor | line: 2, col: 2}} |> Search.set("one")

      assert b.search_current_index == 0
      assert {b.cursor.line, b.cursor.col} == {1, 1}
    end

    test "an empty query clears the search and leaves the cursor alone" do
      b = buf(["one"]) |> Search.set("one") |> Search.set("")
      assert b.search_query == nil and b.search_matches == []
    end
  end

  # QA B-373: the caret went to the match and the selection stayed behind,
  # so the next key replaced text on a line the view had left.
  describe "a jump to a match and the selection" do
    test "a selection elsewhere is dropped by set, next and previous" do
      selected = %{
        buf(["hello world", "beta", "beta"])
        | selection: %{start: {1, 1}, end: {1, 6}}
      }

      selected = %{selected | cursor: %{selected.cursor | line: 1, col: 6}}

      assert Search.set(selected, "beta").selection == nil

      found = %{Search.set(selected, "beta") | selection: %{start: {1, 1}, end: {1, 6}}}
      assert Search.next(found).selection == nil
      assert Search.previous(found).selection == nil
    end

    test "a selection that is the match stays: Ctrl+F seeded from a selected word" do
      selection = %{start: {1, 1}, end: {1, 6}}
      selected = %{buf(["hello world"]) | selection: selection}

      assert Search.set_at(selected, "hello", [], {1, 1}).selection == selection
    end
  end

  # QA B-374: `foo` selected and replaced by `x`: the selection stayed on
  # {1,1}..{1,4}, now over `x b`, and the next key deleted ` b`.
  describe "a replace and the selection" do
    test "Replace of the last match drops the selection it rewrote" do
      selection = %{start: {1, 1}, end: {1, 4}}
      b = %{buf(["foo bar"]) | selection: selection} |> Search.set_at("foo", [], {1, 1})
      assert b.selection == selection

      b = Search.replace(b, "x")
      assert b.data == ["x bar"]
      assert b.selection == nil
      assert {b.cursor.line, b.cursor.col} == {1, 2}
    end

    test "Replace All that leaves no match drops the selection, the caret stays in its line" do
      b = buf(["foofoofoo"]) |> Search.set("foo")
      b = %{b | cursor: %{b.cursor | line: 1, col: 7}, selection: %{start: {1, 7}, end: {1, 10}}}

      b = Search.replace_all(b, "x")
      assert b.data == ["xxx"]
      assert b.selection == nil
      assert {b.cursor.line, b.cursor.col} == {1, 4}
    end

    test "the project pane's replace into an open buffer drops the selection too" do
      b = %{buf(["foo bar"]) | selection: %{start: {1, 1}, end: {1, 4}}}

      b = Search.replace_matches(b, [{1, 1, "foo"}], "x")
      assert b.data == ["x bar"]
      assert b.selection == nil
    end
  end

  # QA B-375: `foo` selected left to right (caret {1,4}), Ctrl+F seeded from
  # it: the caret jumped to {1,1}, so after Esc Shift+Right shrank the
  # selection to `f` instead of extending it to `foo `.
  describe "a search seeded from the selection keeps its caret" do
    defp selected_foo(lines) do
      b = buf(lines)

      %{b | cursor: %{b.cursor | line: 1, col: 4}, selection: %{start: {1, 1}, end: {1, 4}}}
      |> Search.set_at("foo", [], {1, 1})
    end

    test "Ctrl+F's search keeps the selected match current, not the next one" do
      b = buf(["foo bar foo"])

      b =
        %{b | cursor: %{b.cursor | line: 1, col: 4}, selection: %{start: {1, 1}, end: {1, 4}}}
        |> Search.set("foo")

      assert b.search_current_index == 0
      assert b.selection == %{start: {1, 1}, end: {1, 4}}
      assert {b.cursor.line, b.cursor.col} == {1, 4}
    end

    test "the caret stays at the selection's end" do
      b = selected_foo(["foo bar foo"])
      assert b.selection == %{start: {1, 1}, end: {1, 4}}
      assert {b.cursor.line, b.cursor.col} == {1, 4}
    end

    test "Find Next goes to the match right after the selection, even one touching it" do
      b = selected_foo(["foofoo bar"]) |> Search.next()
      assert {b.cursor.line, b.cursor.col} == {1, 4}
      assert b.search_current_index == 1
    end

    test "Find Previous goes to the match before the selection, not the selection itself" do
      b = selected_foo(["foo bar foo"]) |> Search.previous()
      assert {b.cursor.line, b.cursor.col} == {1, 9}
      assert b.search_current_index == 1
    end
  end

  # QA B-133: F3 after a click went to the match after the LAST one visited,
  # not the next one after the caret (line 2 from a caret on line 3).
  describe "next/1 and previous/1 start from the cursor" do
    test "next goes to the first match after the cursor, not after the old index" do
      b = buf(["xa", "xa", "xa", "xa", "xa"]) |> Search.set("a")
      b = %{b | cursor: %{b.cursor | line: 3, col: 3}} |> Search.next()

      assert {b.cursor.line, b.cursor.col} == {4, 2}
      assert b.search_current_index == 3
    end

    test "previous goes to the last match before the cursor" do
      b = buf(["xa", "xa", "xa", "xa", "xa"]) |> Search.set("a")
      b = %{b | cursor: %{b.cursor | line: 3, col: 3}} |> Search.previous()

      assert {b.cursor.line, b.cursor.col} == {3, 2}
      assert b.search_current_index == 2
    end

    test "from a match, next and previous step one and wrap" do
      b = buf(["xa", "xa", "xa"]) |> Search.set("a")
      assert Search.next(b).search_current_index == 1
      assert Search.previous(b).search_current_index == 2

      last = %{b | cursor: %{b.cursor | line: 3, col: 2}}
      assert Search.next(last).search_current_index == 0
    end
  end

  describe "replace/2" do
    test "replaces the current match and moves to the next one" do
      b = buf(["one two one", "one"]) |> Search.set("one") |> Search.replace("1")

      assert b.data == ["1 two one", "one"]
      assert b.search_matches == [{1, 7, "one"}, {2, 1, "one"}]
      assert b.search_current_index == 0
      assert {b.cursor.line, b.cursor.col} == {1, 7}
    end

    test "advances past a replacement that still matches (case-insensitive)" do
      b = buf(["the cat the hat"]) |> Search.set("the") |> Search.replace("THE")

      assert b.data == ["THE cat the hat"]
      # both still match; the current one is the untouched second occurrence
      assert b.search_current_index == 1
      assert {b.cursor.line, b.cursor.col} == {1, 9}

      b = Search.replace(b, "THE")
      assert b.data == ["THE cat THE hat"]
      # nothing follows the last replacement: wrap to the first match
      assert b.search_current_index == 0
    end

    test "splices by grapheme after multibyte text" do
      b = buf(["self—caused the essence"]) |> Search.set("the") |> Search.replace("THE")
      assert b.data == ["self—caused THE essence"]
    end

    test "is a single undo step" do
      b = buf(["one two one"]) |> Search.set("one") |> Search.replace("1")
      assert length(b.undo_stack) == 1
    end
  end

  describe "resync/2" do
    test "recomputes matches after the text changed, without moving the cursor" do
      before = buf(["the cat", "the hat"]) |> Search.set("the")
      after_edit = %{before | data: ["cat", "the hat"]}

      synced = Search.resync(after_edit, before)
      assert synced.search_matches == [{2, 1, "the"}]
      assert synced.search_current_index == 0
      assert synced.cursor == before.cursor
    end

    # resync runs after every edit, outside the action rescue: an edit that
    # made a grouped pattern match took the buffer process down.
    test "an edit that creates a match for a grouped regex" do
      before = buf(["abc"]) |> Search.set("(qq)", regex: true)
      after_edit = %{before | data: ["abc qq"]}

      assert Search.resync(after_edit, before).search_matches == [{1, 5, "qq"}]
    end

    # Replace All emptied the matches; its undo brought them back with the
    # first one current, far from the caret: the bar said 1/5 with the caret
    # on the 4th, and F3 jumped to 5/5 (QA B-361).
    test "matches coming back after none: the current one is at the cursor" do
      lines = ["foo bar foo", "Foo baz foo.", "foo"]
      found = buf(lines) |> Search.set("foo")
      found = %{found | cursor: %{found.cursor | line: 2, col: 9}}

      emptied = Search.resync(%{found | data: ["XY bar XY", "XY baz XY.", "XY"]}, found)
      assert emptied.search_matches == []

      undone = Search.resync(%{emptied | data: lines}, emptied)
      assert length(undone.search_matches) == 5
      assert undone.search_current_index == 3
      assert undone.cursor == found.cursor
    end

    test "is a no-op without an active search or when the text is unchanged" do
      b = buf(["the"])
      assert Search.resync(b, b) == b
      b2 = Search.set(b, "the")
      assert Search.resync(b2, b2) == b2
    end
  end

  describe "replace_all/2" do
    test "a match on every line of a big document is replaced in one quick pass" do
      # A walk and a copy of the line list per match was quadratic: Replace
      # All froze a 100,000-line buffer for two minutes (QA B-110).
      lines = for i <- 1..50_000, do: "line #{i}: the quick brown fox"
      b = buf(lines) |> Search.set("the")

      {micros, replaced} = :timer.tc(fn -> Search.replace_all(b, "THE") end)

      assert div(micros, 1000) < 2_000, "Replace All took #{div(micros, 1000)} ms"
      assert hd(replaced.data) == "line 1: THE quick brown fox"
      assert List.last(replaced.data) == "line 50000: THE quick brown fox"
      assert length(replaced.data) == 50_000
    end

    test "two matches on one line both go in, the later columns first" do
      b = buf(["ab ab", "x", "ab"]) |> Search.set("ab")
      assert Search.replace_all(b, "long").data == ["long long", "x", "long"]
    end

    test "replaces every match, right to left, as one undo step" do
      b = buf(["the the", "x the"]) |> Search.set("the") |> Search.replace_all("a")
      assert b.data == ["a a", "x a"]
      assert b.search_matches == []
      assert length(b.undo_stack) == 1
    end

    # QA B-072: a line break pasted into the replacement went INSIDE one
    # element of the line list: two lines drawn on top of each other, and a
    # CRLF file saved with a bare LF in the middle.
    test "a line break in the replacement is a line break in the document" do
      b = buf(["one zz two", "three zz"]) |> Search.set("zz") |> Search.replace_all("a\nb")
      assert b.data == ["one a", "b two", "three a", "b"]

      b = buf(["x zz y"]) |> Search.set("zz") |> Search.replace_all("a\r\nb\rc")
      assert b.data == ["x a", "b", "c y"]
    end

    test "one Replace with a line break splits the line and steps past what it wrote" do
      b = buf(["one zz two", "three zz"]) |> Search.set("zz") |> Search.replace("a\r\nzz")
      assert b.data == ["one a", "zz two", "three zz"]
      # The replacement's own `zz` (line 2) is not the next match: line 3's is.
      assert Enum.at(b.search_matches, b.search_current_index) == {3, 7, "zz"}
    end

    test "a line the replacement does not touch is left exactly as it was" do
      assert Search.splice_lines(["lone\rcr", "zz"], [{{2, 1, "zz"}, "a\nb"}]) ==
               ["lone\rcr", "a", "b"]
    end
  end

  # Q-009: with Regex on, the replacement is a template ($n, \\n, $0, $$);
  # with it off, every character is literal.
  describe "regex replacement templates" do
    test "$n and \\n insert that group's capture, $0 the whole match" do
      b = buf(["a=1, b=2"]) |> Search.set("(\\w)=(\\d)", regex: true)
      assert Search.replace_all(b, "$2:$1").data == ["1:a, 2:b"]
      assert Search.replace_all(b, "\\2<\\1").data == ["1<a, 2<b"]
      assert Search.replace_all(b, "[$0]").data == ["[a=1], [b=2]"]
    end

    test "$$ is a literal dollar; an unmatched or missing group is empty" do
      b = buf(["x1 y"]) |> Search.set("([a-z])(\\d)?", regex: true)
      assert Search.replace_all(b, "$$$1$2$7").data == ["$x1 $y"]
    end

    test "with Regex off the replacement is literal" do
      b = buf(["a=1"]) |> Search.set("a=1")
      assert Search.replace_all(b, "$0 \\1 $$").data == ["$0 \\1 $$"]
    end

    test "captures come from the match in its line, so lookarounds hold" do
      b = buf(["x-ab y-ab"]) |> Search.set("(?<=y-)(a)(b)", regex: true)
      assert Search.replace_all(b, "$2$1").data == ["x-ab y-ba"]
    end

    test "replace/2 expands the current match and moves past its replacement" do
      b = buf(["k1 k2"]) |> Search.set("k(\\d)", regex: true) |> Search.replace("<$1>")
      assert b.data == ["<1> k2"]
      assert Search.replace(b, "<$1>").data == ["<1> <2>"]
    end

    test "replace_matches/4 expands each occurrence against the given query" do
      b = buf(["k1 k2"])
      occurrences = [{1, 4, "k2"}]

      assert Search.replace_matches(b, occurrences, "$1", {"k(\\d)", regex: true}).data == [
               "k1 2"
             ]
    end

    # QA B-178: a pattern that prefers to match nothing finds its real matches
    # only on the scan's retry after the empty one at the same place.
    test "a pattern that prefers an empty match replaces its real matches too" do
      b = buf(["axxb"]) |> Search.set("x*?", regex: true)
      assert Search.replace_all(b, "-").data == [Regex.replace(~r/x*?/u, "axxb", "-")]

      b = buf(["axxb"]) |> Search.set("|x", regex: true)
      assert Search.replace_all(b, "[$0]").data == [Regex.replace(~r/|x/u, "axxb", "[\\0]")]
    end

    test "found_at? holds for a match found on the retry after an empty one" do
      assert Search.found_at?(["axxb"], {1, 2, "x"}, "x*?", regex: true)
      assert Search.found_at?(["axxb"], {1, 2, ""}, "x*?", regex: true)
      refute Search.found_at?(["abxb"], {1, 2, "x"}, "x*?", regex: true)
    end
  end
end
