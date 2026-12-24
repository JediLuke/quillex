defmodule Quillex.VcsReviewChecklistSpex do
  @moduledoc """
  The review checklist is there for whoever turns it on, behind the gear. Until then
  there is nothing of it: no box, no count, no row, and its keys do nothing. What
  was ticked is kept.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias ScenicMcp.Probes

  setup_all do
    {:ok, scratch: start!(:list)}
  end

  @rows ~w(vcs_reviewed vcs_next_unreviewed)

  defp boxes, do: Enum.map(files(), & &1.check) |> Enum.uniq()
  defp said, do: said_on_bar(:changes)

  defp switch(on?) do
    setting("checklist")
    assert VcsStore.get_state().view.checklist? == on?
  end

  spex "The review checklist" do
    scenario "off, as it is at first" do
      then_ "there is nothing of it in the list or the menu", context do
        enter_branches!()
        assert row_ids() == fixture_paths()
        assert boxes() == [nil]
        assert said() == ["6"]
        for id <- @rows, do: assert(menu_item(:vcs, id) == nil)
        {:ok, context}
      end

      then_ "its keys do nothing", context do
        click_row("notes.txt")
        await_split!("notes.txt")
        Probes.send_keys("v", ["ctrl", "alt"])
        settle()
        assert VcsStore.get_state().reviews == %{}
        Probes.send_keys("n", ["ctrl", "alt"])
        settle()
        assert VcsStore.get_state().selected == "notes.txt"
        assert working().lines == ["not tracked", ""]
        {:ok, context}
      end
    end

    scenario "on, and off again" do
      then_ "there are boxes, the count, and the rows", context do
        switch(true)
        assert boxes() == [false]
        assert Enum.any?(child_state(:changes_pane).header.settings, &(&1.id == :hide_reviewed))
        for id <- @rows, do: assert(menu_item(:vcs, id) != nil)
        click_name("row_pane_check_notes.txt")
        assert wait_until(fn -> said() == ["6", "· 1 reviewed"] end)
        settle()
        {:ok, context}
      end

      then_ "off it is gone, and what was ticked is there when it is on again", context do
        VcsStore.set_view(:hide_reviewed?, true)
        settle()
        refute "notes.txt" in row_ids()
        switch(false)
        assert boxes() == [nil]
        assert "notes.txt" in row_ids()
        switch(true)
        VcsStore.set_view(:hide_reviewed?, false)
        settle()
        assert row("notes.txt").check == true
        leave!()
        {:ok, context}
      end
    end
  end
end
