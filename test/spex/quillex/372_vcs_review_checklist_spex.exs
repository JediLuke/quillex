defmodule Quillex.VcsReviewChecklistSpex do
  @moduledoc """
  The review checklist is there for whoever turns it on, in the menu. Until then
  there is nothing of it: no box, no count, no row, and its keys do nothing. What
  was ticked is kept.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.VcsStore
  alias ScenicMcp.Probes

  setup_all do
    {:ok, scratch: start!()}
  end

  @rows ~w(vcs_reviewed vcs_next_unreviewed vcs_hide_reviewed)

  defp boxes, do: Enum.map(rows(), & &1.check) |> Enum.uniq()
  defp said, do: Enum.join(header(), " ")

  defp switch(on?) do
    if child_state(:icon_menu).active_menu == nil, do: open_menu()
    click_name("icon_menu_vcs_vcs_review_checklist")
    assert wait_until(fn -> VcsStore.get_state().view.checklist? == on? end)
    settle()
    # It is a switch, and the menu stays for the next.
    assert child_state(:icon_menu).active_menu == :vcs
  end

  defp close_the_menu do
    Probes.send_keys("escape", [])
    assert wait_until(fn -> child_state(:icon_menu).active_menu == nil end)
    settle()
  end

  spex "The review checklist" do
    scenario "off, as it is at first" do
      then_ "there is nothing of it in the list or the menu", context do
        enter_branches!()
        assert row_ids() == fixture_paths()
        assert boxes() == [nil]
        refute said() =~ "reviewed"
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
        assert said() =~ "0 of 6 reviewed"
        for id <- @rows, do: assert(menu_item(:vcs, id) != nil)
        close_the_menu()
        click_name("row_pane_check_notes.txt")
        assert wait_until(fn -> row("notes.txt").check == true end)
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
        close_the_menu()
        leave!()
        {:ok, context}
      end
    end
  end
end
