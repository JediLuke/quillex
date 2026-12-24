defmodule Quillex.VcsTypedRevisionSpex do
  @moduledoc """
  A revision that is typed into "Compare against" is looked up before anything
  is compared with it. One that names nothing is refused there, in words, and
  can be corrected; what was compared before stays.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias ScenicMcp.{Probes, Query}

  setup_all do
    {:ok, scratch: start!(:list)}
  end

  defp picker, do: child_state(:base_picker)
  defp picker_says, do: Enum.map_join(picker().header.lines, " ", & &1.text)

  defp typed!(text) do
    Probes.send_text(text)
    assert wait_until(fn -> picker().filter_text == text end)
    settle()
  end

  spex "A typed revision" do
    scenario "that is not one" do
      then_ "is refused in the dialog, which stays", context do
        enter_branches!()
        assert VcsStore.get_state().comparison.base == "main"
        Probes.click_element("row_pane_header_base")
        assert wait_until(fn -> picker() != nil end)
        settle()
        typed!("mian~2")
        Probes.send_keys("enter", [])
        assert wait_until(fn -> picker_says() =~ "'mian~2' does not name a revision" end)
        assert Query.text_visible?("does not name a revision")
        settle()
        assert picker() != nil
        assert VcsStore.get_state().comparison.base == "main"
        assert VcsStore.get_state().comparison.note == nil
        assert row_ids() == fixture_paths()
        {:ok, context}
      end

      then_ "the complaint goes with the next character, and the right one is taken", context do
        Probes.send_keys("backspace", [])
        assert wait_until(fn -> picker().filter_text == "mian~" end)
        assert wait_until(fn -> not (picker_says() =~ "does not name") end)

        for _ <- 1..5, do: Probes.send_keys("backspace", [])
        assert wait_until(fn -> picker().filter_text == "" end)
        typed!("HEAD~1")
        Probes.send_keys("enter", [])
        assert wait_until(fn -> picker() == nil end)
        assert wait_until(fn -> VcsStore.get_state().comparison.base == "HEAD~1" end)
        {:ok, context}
      end

      then_ "Escape after a refusal leaves everything as it was", context do
        settle()
        Probes.click_element("row_pane_header_base")
        assert wait_until(fn -> picker() != nil end)
        settle()
        typed!("nothing-like-it")
        Probes.send_keys("enter", [])
        assert wait_until(fn -> picker_says() =~ "does not name a revision" end)
        Probes.send_keys("escape", [])
        assert wait_until(fn -> picker() == nil end)
        settle()
        assert VcsStore.get_state().comparison.base == "HEAD~1"

        # And it is not remembered against the next one to open it.
        Probes.click_element("row_pane_header_base")
        assert wait_until(fn -> picker() != nil end)
        refute picker_says() =~ "does not name"
        Probes.send_keys("escape", [])
        assert wait_until(fn -> picker() == nil end)
        leave!()
        {:ok, context}
      end
    end
  end
end
