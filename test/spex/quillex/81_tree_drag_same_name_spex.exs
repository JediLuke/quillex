defmodule Quillex.TreeDragSameNameSpex do
  @moduledoc """
  B-039: two selected files that share a name, in different folders, dragged
  onto one directory. Both map to the same destination, so the second rename
  silently replaced the first: one file gone from disk, the status bar saying
  "Moved 2 entries", and the first file's open buffer repointed at the
  survivor (a Ctrl+S there would overwrite it too).

  The gesture is the real one: expand both folders, click one file, Ctrl+click
  the other, drag the selection onto a directory. The disk is the assertion.
  """
  use SexySpex

  alias Quillex.RadixCache.ViewStore

  setup_all do
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    Process.sleep(1_500)
    Quillex.TestHelpers.AppReset.reset!()

    root =
      Path.join(System.tmp_dir!(), "quillex_twins_spex_#{System.unique_integer([:positive])}")

    File.mkdir_p!(Path.join(root, "destination"))
    File.mkdir_p!(Path.join(root, "left"))
    File.mkdir_p!(Path.join(root, "right"))
    File.write!(Path.join(root, "left/same.txt"), "left twin\n")
    File.write!(Path.join(root, "right/same.txt"), "right twin\n")

    # Spex share one running app: put the navigator back where it was found.
    previous_nav_path = ViewStore.get_state().file_nav_path

    on_exit(fn ->
      if previous_nav_path, do: ViewStore.set_file_nav_path(previous_nav_path)
      ViewStore.sync()
      Quillex.TestHelpers.AppReset.reset!()
      File.rm_rf(root)
    end)

    ViewStore.set_file_nav_path(root)
    ViewStore.open_file_nav()
    ViewStore.sync()
    Process.sleep(700)

    {:ok, root: root}
  end

  defp nav_state do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, child} = Scenic.Scene.child(root, :file_nav)
    pid = if is_list(child), do: List.first(child), else: child
    :sys.get_state(pid).assigns.state
  end

  defp root_state do
    :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state
  end

  # The vertical middle of a row, from the same item_bounds hit_test reads.
  defp row_point(path) do
    state = nav_state()
    %{y: y, height: height} = Map.fetch!(state.item_bounds, path)

    {state.frame.pin.x + 40, state.frame.pin.y + y + height / 2 - state.scroll.offset_y}
  end

  defp pointer(action, mods, point) do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    Scenic.ViewPort.Input.send(viewport, {:cursor_button, {:btn_left, action, mods, point}})
  end

  defp move_to(point) do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    Scenic.ViewPort.Input.send(viewport, {:cursor_pos, point})
  end

  defp click(path, mods \\ []) do
    point = row_point(path)
    pointer(1, mods, point)
    pointer(0, mods, point)
    Process.sleep(350)
  end

  defp drag(source, target) do
    pointer(1, [], row_point(source))
    Process.sleep(100)
    assert nav_state().drag_source == source
    # Two moves: the first crosses the drag threshold, the second lands.
    move_to(row_point(target))
    Process.sleep(60)
    move_to(row_point(target))
    Process.sleep(60)
    assert nav_state().dragging
    assert nav_state().drag_target == target
    pointer(0, [], row_point(target))
    Process.sleep(500)
    assert nav_state().drag_source == nil
  end

  defp active_path do
    {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)
    snapshot.ref.path
  end

  spex "Dragging two same-named files into one folder",
    description: "The move is refused before either file is touched",
    tags: [:phase_81, :file_nav, :filesystem, :data_loss] do
    scenario "Same-named files from two folders are not merged into one" do
      given_ "left/same.txt (open) and right/same.txt are both selected", context do
        left = Path.join([context.root, "left", "same.txt"])
        right = Path.join([context.root, "right", "same.txt"])
        destination = Path.join(context.root, "destination")

        # A row click toggles a directory open.
        click(Path.join(context.root, "left"))
        click(Path.join(context.root, "right"))
        click(left)
        click(right, [:ctrl])

        assert MapSet.equal?(nav_state().selected_ids, MapSet.new([left, right])),
               "selection is #{inspect(nav_state().selected_ids)}"

        assert active_path() == left, "the plain click did not open left/same.txt"
        {:ok, Map.merge(context, %{left: left, right: right, destination: destination})}
      end

      when_ "the selection is dragged onto destination/", context do
        drag(context.right, context.destination)
        {:ok, context}
      end

      then_ "both files are untouched and the user is told why", context do
        assert File.read!(context.left) == "left twin\n"
        assert File.read!(context.right) == "right twin\n"
        refute File.exists?(Path.join(context.destination, "same.txt"))

        status = ViewStore.get_state().status_message

        assert status == "Move failed: two selected entries are both named same.txt",
               "status was #{inspect(status)}"

        assert active_path() == context.left,
               "the open buffer was repointed to #{inspect(active_path())}"

        {:ok, context}
      end
    end
  end
end
