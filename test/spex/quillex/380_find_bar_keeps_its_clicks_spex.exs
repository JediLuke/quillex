defmodule Quillex.FindBarKeepsItsClicksSpex do
  @moduledoc """
  The find bar stays when the text under it has been clicked, or another file has
  come under it, and its buttons are still its own: a press on Next is not a press
  on the line behind it. That put the caret up there, and Next went on from it:
  matches were skipped, or the same one was found for ever.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes
  alias ScenicWidgets.SearchBar.State, as: Bar

  @every 6

  setup_all do
    scratch = start!()
    old = for n <- 1..240, do: if(rem(n, @every) == 0, do: "line #{n} needle", else: "line #{n}")
    ScratchRepo.commit_files(scratch, %{"find.txt" => Enum.join(old, "\n") <> "\n"}, "Lines")
    new = List.replace_at(old, 100, "line 101, another")
    ScratchRepo.write(scratch, "find.txt", Enum.join(new, "\n") <> "\n")
    ScratchRepo.write(scratch, "other.txt", Enum.join(old, "\n") <> "\n")
    {:ok, scratch: scratch}
  end

  defp press(id) do
    bar = child_state(:search_bar)
    w = Enum.find(Bar.widgets(bar), &(&1.id == id))
    {x, y} = bar.frame.pin.point
    Probes.click(x + w.x + w.w / 2, y + w.y + w.h / 2)
    settle()
  end

  defp find!(text) do
    Probes.send_keys("f", ["ctrl"])
    assert wait_until(fn -> child_state(:search_bar) != nil end)
    settle()
    Probes.send_text(text)
    assert wait_until(fn -> child_state(:search_bar).total_matches == div(240, @every) end)
    settle()
  end

  # Next, a number of times: each is one match further, in sight, and said on the bar.
  defp steps!(times) do
    for _ <- 1..times do
      {line, _} = working().cursor
      press(:next)
      expected = (div(line, @every) + 1) * @every
      assert {^expected, _} = working().cursor
      assert expected in top_line(working())..(top_line(working()) + 60)
      assert child_state(:search_bar).current_match == div(expected, @every)
    end
  end

  defp click_text do
    {x, y} = point_in(:buffer_pane)
    Probes.click(x, y)
    settle()
    assert root_state().keyboard_owner == :buffer
  end

  spex "The find bar keeps its clicks" do
    scenario "over a comparison" do
      given_ "a search in the working side", context do
        enter!()
        show!("find.txt")
        find!("needle")
        {:ok, context}
      end

      then_ "Next goes on by one", context do
        steps!(4)
        {:ok, context}
      end

      then_ "also after a click in the text, which leaves the bar there", context do
        click_text()
        steps!(8)
        {:ok, context}
      end

      then_ "and over another file", context do
        click_row("other.txt")

        assert wait_until(fn ->
                 length(working().lines) > 200 and root_state().compare == :both
               end)

        settle()
        Quillex.Buffer.dispatch(root_state().active_buf, {:search, "needle"})
        settle()
        steps!(8)
        {:ok, context}
      end
    end

    scenario "over a file by itself" do
      then_ "it is the same after a click in the text", context do
        leave!()
        click_text()
        steps!(8)
        {:ok, context}
      end
    end
  end
end
