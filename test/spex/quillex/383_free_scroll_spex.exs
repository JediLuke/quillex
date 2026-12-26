defmodule Quillex.FreeScrollSpex do
  @moduledoc """
  The middle button held down scrolls the text towards the pointer, any way, from four
  arrows drawn where it was pressed: in a file by itself and on either side of a
  comparison, where the other side goes along.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  setup_all do
    scratch = start!()
    old = for n <- 1..400, do: String.duplicate("line #{n} of a long one. ", 12)
    ScratchRepo.commit_files(scratch, %{"long.txt" => Enum.join(old, "\n")}, "Long")
    now = List.insert_at(old, 2, "another")
    ScratchRepo.write(scratch, "long.txt", Enum.join(now, "\n"))
    {:ok, scratch: scratch}
  end

  defp middle(action, at) do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    Scenic.ViewPort.Input.send(viewport, {:cursor_button, {:btn_middle, action, [], at}})
  end

  defp arrows?(id),
    do: Scenic.Graph.get(:sys.get_state(child_pid(id)).assigns.graph, :free_scroll) != []

  defp still?(id) do
    before = offsets(child_state(id))
    Process.sleep(200)
    offsets(child_state(id)) == before
  end

  # Pressed in the middle of a pane, moved about, over the sidebar too, and let go there.
  defp scroll_about(id, picture) do
    {x, y} = point_in(id)
    before = child_state(id)
    owner = root_state().keyboard_owner
    Probes.send_mouse_move(x, y)
    middle(1, {x, y})
    assert wait_until(fn -> arrows?(id) end)
    assert still?(id)

    Probes.send_mouse_move(x + 80, y + 120)

    assert wait_until(fn ->
             now = offsets(child_state(id))
             now.offset_y > before.scroll.offset_y + 200 and now.offset_x > 20
           end)

    if folder = System.get_env("VCS_PICTURES") do
      {_, 0} = System.cmd("xwd", ["-root", "-silent", "-out", "#{folder}/383_#{picture}.xwd"])
    end

    # Back to where it was pressed it rests, still held.
    Probes.send_mouse_move(x, y)
    Process.sleep(100)
    assert still?(id) and arrows?(id)

    far = offsets(child_state(id))
    Probes.send_mouse_move(20, y - 200)

    assert wait_until(fn ->
             now = offsets(child_state(id))
             now.offset_x == 0 and now.offset_y < far.offset_y
           end)

    middle(0, {20, y - 200})
    assert wait_until(fn -> not arrows?(id) end)
    assert still?(id)

    after_it = child_state(id)
    assert after_it.cursor == before.cursor and after_it.selection == before.selection
    assert root_state().keyboard_owner == owner
  end

  spex "Free scroll with the middle button" do
    scenario "a file by itself" do
      then_ "it goes the pointer's way for as long as the button is down", context do
        path = ScratchRepo.path(context.scratch, "long.txt")
        {:ok, ref} = Quillex.Buffer.open(%{filepath: path})
        assert wait_until(fn -> root_state().active_buf.uuid == ref.uuid end)
        settle()
        scroll_about(:buffer_pane, "alone")
        # The pointer is the editor's again, and so is a press.
        {x, y} = point_in(:buffer_pane)
        Probes.click(x, y)
        assert wait_until(fn -> elem(working().cursor, 0) > 1 end)
        {:ok, context}
      end
    end

    scenario "side by side" do
      then_ "either side does, and the other is level with it", context do
        enter!()
        show!("long.txt")

        for id <- [:base_pane, :buffer_pane] do
          scroll_about(id, id)
          assert wait_until(&level?/0)
          assert working().scroll.offset_y > 0
        end

        {:ok, context}
      end
    end
  end
end
