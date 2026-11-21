# Draft for B-110: add to test/buffers/search_test.exs inside the
# `describe "replace_all/2"` block (search_test.exs:197). Red on today's
# code (it takes tens of seconds, far past the budget), green with
# qa/patches/B-110-linear-replace-all.DRAFT.diff.

    test "a match on every line of a big document is replaced in one quick pass" do
      # A walk and a copy of the line list per match was quadratic (QA B-110).
      lines = for i <- 1..100_000, do: "line #{i}: the quick brown fox"
      b = buf(lines) |> Search.set("the")

      {micros, replaced} = :timer.tc(fn -> Search.replace_all(b, "THE") end)

      assert div(micros, 1000) < 2_000, "Replace All took #{div(micros, 1000)} ms"
      assert hd(replaced.data) == "line 1: THE quick brown fox"
      assert List.last(replaced.data) == "line 100000: THE quick brown fox"
      assert length(replaced.data) == 100_000
    end

    test "two matches on one line both go in, the later columns first" do
      b = buf(["ab ab", "x", "ab"]) |> Search.set("ab")
      assert Search.replace_all(b, "long").data == ["long long", "x", "long"]
    end
