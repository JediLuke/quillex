defmodule Quillex.GUI.BlameNotesTest do
  use ExUnit.Case, async: true

  alias Quillex.GUI.BlameNotes
  alias Quillex.VCS.Blame

  @now ~U[2026-12-23 12:00:00Z]

  defp commit(attrs) do
    struct!(
      %Blame.Commit{
        id: "a4465ae" <> String.duplicate("0", 33),
        short: "a4465ae",
        author: "Ann",
        authored_at: DateTime.add(@now, -3, :day),
        subject: "Subject",
        message: "Subject"
      },
      attrs
    )
  end

  defp note(attrs) do
    commit = commit(attrs)
    line = %{commit: commit.id, path: "a", line: 1}
    blame = %Blame{text: ["x"], lines: [line], commits: %{commit.id => commit}}
    payload = BlameNotes.payload(blame, [line, nil], %{uuid: "u", lines: ["x", ""]}, @now)
    assert payload.runs == [{1, 1, commit.id}]
    {payload.notes[commit.id], payload.columns}
  end

  test "a note says who and when, in the room there is" do
    assert {%{text: "a4465ae Ann        3d"}, _} = note(%{})

    {note, columns} =
      note(%{author: "Bartholomew Longname", authored_at: DateTime.add(@now, -330, :day)})

    assert note.text == "a4465ae Bartholom… 11mo"
    assert String.length(note.text) <= columns
    # A longer short id, in a large repository, does not push it out.
    assert {%{text: "a4465ae Ann" <> _}, _} = note(%{short: "a4465aef012"})
  end

  test "ages" do
    for {seconds, short, long} <- [
          {-50, "now", "just now"},
          {59, "now", "just now"},
          {60, "1m", "1 minute ago"},
          {7_200, "2h", "2 hours ago"},
          {8 * 86_400, "1w", "1 week ago"},
          {800 * 86_400, "2y", "2 years ago"}
        ] do
      at = DateTime.add(@now, -seconds)
      assert BlameNotes.age(at, @now) == short
      assert BlameNotes.long_age(at, @now) == long
    end
  end

  test "the rest is what the commit said, cut where it goes on, and which it is" do
    long = Enum.map_join(1..40, " ", fn _ -> "word" end)

    {%{tip: tip}, _} =
      note(%{message: "Subject\n\n#{long}\n#{String.duplicate("line\n", 30)}end"})

    assert hd(tip) == "Subject"
    assert Enum.all?(tip, &(String.length(&1) <= 300))
    assert Enum.any?(tip, &(&1 =~ ~r/\A… \d+ more\z/))
    assert ["", "Ann · 3 days ago", "2026-12-20 12:00 UTC", "a4465ae" <> _] = Enum.take(tip, -4)
    {%{tip: [first | _]}, _} = note(%{message: String.duplicate("é", 400)})
    assert String.length(first) == 300
  end

  test "whoever wrote it with the author is named" do
    {%{tip: tip}, _} = note(%{message: "Subject\n\nCo-authored-by: Bob <bob@example.com>"})

    assert ["Subject", "", "Ann · " <> _, _date, "with Bob <bob@example.com>", "a4465ae" <> _] =
             tip
  end
end
