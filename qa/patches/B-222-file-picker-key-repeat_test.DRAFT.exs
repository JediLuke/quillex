defmodule ScenicWidgets.FilePicker.KeyRepeatTest do
  # Copy to ../scenic-widget-contrib/test/components/file_picker_key_repeat_test.exs
  # (QA B-222): a held Up / Down in the Open picker repeats; Enter does not.
  use ExUnit.Case, async: true

  alias ScenicWidgets.FilePicker.{Reducer, State}

  setup do
    dir = Path.join(System.tmp_dir!(), "file-picker-repeat-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(dir, "a_dir"))
    for name <- ~w(b.txt c.txt d.txt), do: File.write!(Path.join(dir, name), "")
    on_exit(fn -> File.rm_rf!(dir) end)

    state =
      State.new(%{
        frame: Widgex.Frame.new(pin: {0, 0}, size: {640, 480}),
        start_path: dir,
        mode: :open
      })

    {:ok, state: state}
  end

  test "a held Down moves one row per repeat", %{state: state} do
    assert {:state, pressed} = Reducer.process_input(state, {:key, {:key_down, 1, []}})
    assert {:state, repeated} = Reducer.process_input(pressed, {:key, {:key_down, 2, []}})
    assert repeated.selected_index == pressed.selected_index + 1
  end

  test "a held Up moves one row per repeat", %{state: state} do
    state = %{state | selected_index: 3}
    assert {:state, repeated} = Reducer.process_input(state, {:key, {:key_up, 2, []}})
    assert repeated.selected_index == 2
  end

  test "a held Enter acts on the press only", %{state: state} do
    assert :noop = Reducer.process_input(state, {:key, {:key_enter, 2, []}})
    assert :noop = Reducer.process_input(state, {:key, {:key_backspace, 2, []}})
  end
end
