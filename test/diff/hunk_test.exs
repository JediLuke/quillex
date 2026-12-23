defmodule Quillex.Diff.HunkTest do
  use ExUnit.Case, async: true

  alias Quillex.Diff.Hunk

  test "counts are one when left out, and the text after the header is ignored" do
    diff =
      "diff --git a/base b/target\nindex 1..2 100644\n--- a/base\n+++ b/target\n" <>
        "@@ -119 +119,3 @@ def x do @@ -1 +1 @@\n-a\n+@@ -9 +9 @@\n+b\n+c\n" <>
        "@@ -121,2 +122,0 @@\n-" <> <<0xE9, 0xFF>> <> "\n-y\n\\ No newline at end of file\n"

    assert Hunk.parse(diff) == [
             %Hunk{old_start: 119, old_count: 1, new_start: 119, new_count: 3},
             %Hunk{old_start: 121, old_count: 2, new_start: 122, new_count: 0}
           ]
  end

  test "no headers, no hunks" do
    assert Hunk.parse("") == []
    assert Hunk.parse("diff --git a/x b/x\nold mode 100644\nnew mode 100755\n") == []
  end

  test "the line a change begins at, when one side has none" do
    [insertion, deletion] = Hunk.parse("@@ -0,0 +1,2 @@\n@@ -5,2 +6,0 @@\n")
    assert {Hunk.first_old(insertion), Hunk.first_new(insertion)} == {1, 1}
    assert {Hunk.first_old(deletion), Hunk.first_new(deletion)} == {5, 7}
  end
end
