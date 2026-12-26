defmodule Quillex.RadixCache.ViewStoreSideTest do
  # What the sidebar slot holds, and what it goes back to.
  use ExUnit.Case, async: false

  alias Quillex.RadixCache.{Sources, ViewStore}

  setup do
    ViewStore.close_changes()
    ViewStore.close_project_search()
    ViewStore.close_file_nav()
    ViewStore.set_file_nav_width(250)

    on_exit(fn ->
      ViewStore.close_changes()
      ViewStore.close_project_search()
      ViewStore.close_file_nav()
      ViewStore.set_file_nav_width(250)
      ViewStore.sync()
    end)
  end

  defp side do
    ViewStore.sync()
    Scenic.PubSub.subscribe(Sources.view())
    view = ViewStore.get_state()
    assert view.show_project_search == (view.side_mode == :search)
    {view.side_mode, view.show_file_nav, view.file_nav_width}
  end

  test "the changes list goes over whatever is there, as wide as that is, and gives it back" do
    for {open, {_, _, width} = before} <- [
          {fn -> :ok end, {:files, false, 250}},
          {&ViewStore.open_file_nav/0, {:files, true, 250}},
          {&ViewStore.open_project_search/0, {:search, true, 360}}
        ] do
      open.()
      assert side() == before
      ViewStore.open_changes()
      assert {:changes, _, ^width} = side()
      ViewStore.close_changes()
      assert side() == before
    end
  end

  test "a width chosen while the list is open is kept" do
    ViewStore.open_changes()
    ViewStore.set_file_nav_width(500)
    ViewStore.close_changes()
    assert side() == {:files, false, 500}
  end

  test "a search opened over the list gives way to it, and stays closed after" do
    ViewStore.open_project_search()
    ViewStore.open_changes()
    ViewStore.open_project_search()
    assert {:search, _, _} = side()
    ViewStore.close_project_search()
    assert {:changes, _, _} = side()
    ViewStore.close_changes()
    assert {:files, _, _} = side()
  end

  test "opening twice remembers what was there first, and closing twice does nothing" do
    ViewStore.open_file_nav()
    ViewStore.open_changes()
    ViewStore.open_changes()
    ViewStore.close_changes()
    ViewStore.close_changes()
    assert side() == {:files, true, 250}
  end
end
