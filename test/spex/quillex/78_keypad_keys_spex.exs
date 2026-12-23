defmodule Quillex.KeypadKeysSpex do
  @moduledoc """
  B-031: the numeric keypad is a keyboard too. Keypad Enter is Enter, and
  keypad digits are digits.

  The driver names keypad Enter `:key_kpenter` and sends no codepoint with
  it; the keypad digits are `:key_kp0`..`:key_kp9`. The document's TextField
  only answered `:key_enter`, and Go to Line matched `:key_kp_enter` and
  `"key_kp_" <> digit`, names no driver sends: so keypad Enter typed nothing
  and could not commit the prompt, and keypad digits never reached it.
  """
  use SexySpex

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers
  alias ScenicMcp.Probes

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  # A click in the text gives the document the keyboard, as a user would.
  defp focus_document do
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 400), trunc(fy + 16))
    Process.sleep(300)
  end

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp snapshot do
    {:ok, snapshot} = Quillex.Buffer.fetch(root_state().active_buf)
    snapshot
  end

  defp file_picker_state do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, child} = Scenic.Scene.child(root, :file_picker)
    pid = if is_list(child), do: List.first(child), else: child
    :sys.get_state(pid).assigns.state
  end

  spex "The keypad's Enter and digits work",
    description:
      "Keypad Enter breaks a line and commits Go to Line; keypad digits enter a line number",
    tags: [:keypad, :keyboard] do
    scenario "Keypad Enter breaks the line in the document" do
      given_ "an empty, focused document with 'ab' typed", context do
        {:ok, _ref} = Quillex.Buffer.new(%{name: "keypad-spex.txt", data: [""]})
        Process.sleep(600)
        focus_document()
        RealKeys.letter("a", [])
        RealKeys.letter("b", [])
        Process.sleep(200)
        assert snapshot().lines == ["ab"]
        {:ok, context}
      end

      when_ "keypad Enter is pressed and 'cd' typed", context do
        RealKeys.key(:key_kpenter)
        Process.sleep(200)
        RealKeys.letter("c", [])
        RealKeys.letter("d", [])
        Process.sleep(300)
        {:ok, context}
      end

      then_ "'cd' is on a new line", context do
        assert snapshot().lines == ["ab", "cd"],
               "keypad Enter did not break the line: #{inspect(snapshot().lines)}"

        {:ok, context}
      end
    end

    scenario "Go to Line takes keypad digits and keypad Enter" do
      given_ "a 30-line buffer with the cursor on line 1", context do
        {:ok, _ref} =
          Quillex.Buffer.new(%{name: "keypad-goto.txt", data: Enum.map(1..30, &"line #{&1}")})

        Process.sleep(600)
        focus_document()
        Probes.send_keys("home", [:ctrl])
        Process.sleep(200)
        assert {1, _} = snapshot().cursor
        {:ok, context}
      end

      when_ "Ctrl+G, keypad 2 and 4, keypad Enter", context do
        RealKeys.letter("g", [:ctrl])
        Process.sleep(400)
        assert root_state().show_goto_line, "Ctrl+G did not open Go to Line"
        RealKeys.key(:key_kp2, "2")
        RealKeys.key(:key_kp4, "4")
        Process.sleep(200)

        assert root_state().goto_line_input == "24",
               "keypad digits did not reach the prompt: #{inspect(root_state().goto_line_input)}"

        RealKeys.key(:key_kpenter)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the prompt is closed and the cursor is on line 24", context do
        refute root_state().show_goto_line, "keypad Enter left Go to Line open"
        assert {24, _} = snapshot().cursor
        {:ok, context}
      end
    end

    scenario "Keypad Enter opens the selected folder in the Open picker" do
      given_ "the Open picker with a folder selected by the arrow keys", context do
        focus_document()
        RealKeys.letter("o", [:ctrl])
        Process.sleep(500)
        state = file_picker_state()
        index = Enum.find_index(state.entries, &(&1.type == :directory))
        refute is_nil(index), "no folder listed in #{state.current_path}"

        for _ <- 1..(index - state.selected_index)//1 do
          RealKeys.key(:key_down)
        end

        Process.sleep(200)
        assert file_picker_state().selected_index == index
        {:ok, Map.put(context, :folder, Enum.at(state.entries, index).path)}
      end

      when_ "keypad Enter is pressed", context do
        RealKeys.key(:key_kpenter)
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the picker shows that folder", context do
        path = file_picker_state().current_path
        RealKeys.key(:key_esc)
        Process.sleep(300)
        assert path == context.folder, "keypad Enter left the picker in #{path}"
        {:ok, context}
      end
    end
  end
end
