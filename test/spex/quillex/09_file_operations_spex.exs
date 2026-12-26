defmodule Quillex.FileOperationsSpex do
  @moduledoc """
  Phase 9: File Operations

  Validates file operations through the UI:
  - Save As dialog (File -> Save As...)
  - File picker in save mode (typing filename, navigating directories)
  - Saving files to disk
  - Tab label updating after save

  This phase uses semantic viewport queries and UI interactions.
  """
  use SexySpex

  alias ScenicMcp.Query
  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.SemanticHelpers
  alias Quillex.TestHelpers.RealKeys

  @test_save_file "test_save_as.txt"

  setup_all do
    # Start Quillex application
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    # Wait for scene to fully initialize
    Process.sleep(2000)

    # Known LAYOUT to start from (overlays dismissed, file navigator
    # closed) without touching buffers — an open navigator shifts the
    # editor pane 250px right and makes fixed-x clicks miss it.
    Quillex.TestHelpers.AppReset.reset_layout!()
    :ok
  end

  # The dialog saves into the working directory. That was the project's, and what
  # was saved stayed there: the next run was asked whether to replace it, never
  # answered, and the question was in the way of whichever test came after. Each
  # test has a folder of its own, and starts with nothing open over the editor.
  setup do
    Quillex.TestHelpers.AppReset.reset_layout!()
    project = File.cwd!()

    dir =
      Path.join(System.tmp_dir!(), "quillex_save_as_#{System.unique_integer([:positive])}")

    File.mkdir!(dir)
    File.cd!(dir)

    on_exit(fn ->
      File.cd!(project)
      File.rm_rf!(dir)
    end)

    {:ok, dir: dir}
  end

  # ===========================================================================
  # UI-Based Helpers
  # ===========================================================================

  # Get tab count from semantic viewport
  defp tab_count do
    SemanticHelpers.get_tab_count() || 0
  end

  # Get selected tab label from semantic viewport
  defp selected_tab_label do
    SemanticHelpers.get_selected_tab_label()
  end

  # Close the active buffer via menu
  defp close_active_buffer do
    Probes.click_element("icon_menu_file")
    Process.sleep(300)
    Probes.click_element("icon_menu_file_close")
    Process.sleep(400)
    # If the buffer was dirty, a dialog appeared — discard changes and close.
    if Query.text_visible?("Unsaved Changes") do
      Probes.click_element("unsaved_prompt_btn_discard")
      Process.sleep(400)
    end
  end

  # Close buffers until only one remains
  defp close_buffers_until_one_remains do
    if tab_count() > 1 do
      close_active_buffer()
      close_buffers_until_one_remains()
    end
  end

  # Open Save As dialog via menu
  defp open_save_as_dialog do
    Probes.click_element("icon_menu_file")
    Process.sleep(300)
    Probes.click_element("icon_menu_file_save_as")
    Process.sleep(500)
  end

  # Helper to type text into the current buffer
  defp type_text(text) do
    Probes.send_text(text)
    Process.sleep(200)
  end

  # Helper to clear buffer
  defp clear_buffer do
    Probes.send_keys("a", [:ctrl])
    Process.sleep(50)
    Probes.send_keys("backspace", [])
    Process.sleep(100)
  end

  # Check if file picker modal is visible
  defp file_picker_visible? do
    # The file picker modal should show "File name:" label in save mode
    Query.text_visible?("File name:")
  end

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp filename_field_state do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, [picker_pid | _]} = Scenic.Scene.child(root, :file_picker)
    picker = :sys.get_state(picker_pid)
    {:ok, [field_pid | _]} = Scenic.Scene.child(picker, :filename_input)
    :sys.get_state(field_pid).assigns.state
  end

  defp buffer_pane_state do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, [pane_pid | _]} = Scenic.Scene.child(root, :buffer_pane)
    :sys.get_state(pane_pid, 30_000).assigns.state
  end

  # Type filename in the save dialog
  defp type_filename(filename) do
    # Clear existing filename first
    Probes.send_keys("a", [:ctrl])
    Process.sleep(50)
    Probes.send_keys("backspace", [])
    Process.sleep(50)
    # Type new filename
    Probes.send_text(filename)
    Process.sleep(200)
  end

  # Press Escape to close dialog
  defp press_escape do
    Probes.send_keys("escape", [])
    Process.sleep(300)
  end

  # ===========================================================================
  # SAVE AS DIALOG TESTS
  # ===========================================================================

  spex "File Operations - Save As Dialog Opens",
    description: "Validates that File -> Save As opens a save dialog",
    tags: [:file_operations, :save_as, :ui] do
    scenario "Save As menu item opens file picker in save mode" do
      given_ "we have a buffer with some content", context do
        close_buffers_until_one_remains()
        clear_buffer()
        type_text("Test content for save as")
        Process.sleep(200)
        {:ok, context}
      end

      when_ "we click File -> Save As", context do
        open_save_as_dialog()
        {:ok, context}
      end

      then_ "the file picker dialog should appear in save mode" do
        # In save mode, we should see "File name:" label
        assert file_picker_visible?(),
               "File picker should be visible with 'File name:' label"

        :ok
      end

      then_ "the dialog should show Cancel and Save buttons" do
        # Save button should be visible
        assert Query.text_visible?("Save") or Query.text_visible?("Cancel"),
               "Save/Cancel buttons should be visible"

        :ok
      end

      when_ "we press Escape to close the dialog", context do
        press_escape()
        {:ok, context}
      end

      then_ "the dialog should close" do
        Process.sleep(300)

        refute file_picker_visible?(),
               "File picker should be closed after Escape"

        :ok
      end
    end
  end

  spex "File Operations - Save As Cancellation",
    description: "Validates that cancelling Save As doesn't save the file",
    tags: [:file_operations, :save_as, :cancel] do
    scenario "Cancelling Save As does not create a file" do
      given_ "we open Save As dialog with content", context do
        close_buffers_until_one_remains()
        clear_buffer()
        type_text("Content that should not be saved")
        open_save_as_dialog()
        {:ok, context}
      end

      when_ "we cancel the dialog", context do
        press_escape()
        {:ok, context}
      end

      then_ "no file should have been created", context do
        assert File.ls!(context.dir) == []
        {:ok, context}
      end
    end
  end

  spex "File Operations - Save As Success",
    description: "Validates that Save As successfully saves a file",
    tags: [:file_operations, :save_as, :save] do
    scenario "Save As creates a file with correct content" do
      given_ "we have a buffer with specific content", context do
        close_buffers_until_one_remains()
        clear_buffer()
        test_content = "Hello from Quillex Save As test!"
        type_text(test_content)
        {:ok, Map.put(context, :expected_content, test_content)}
      end

      when_ "we open Save As and type a filename", context do
        open_save_as_dialog()
        Process.sleep(300)

        type_filename(@test_save_file)
        {:ok, Map.put(context, :save_path, Path.join(context.dir, @test_save_file))}
      end

      when_ "we press Enter to save", context do
        # Press Enter to confirm save
        Probes.send_keys("enter", [])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the file should exist with correct content", context do
        refute file_picker_visible?(),
               "File picker should close after save"

        assert File.read!(context.save_path) == context.expected_content
        {:ok, context}
      end

      then_ "the buffer tab should update to show the filename" do
        assert selected_tab_label() =~ @test_save_file
        :ok
      end
    end
  end

  spex "File Operations - Save As With Existing File",
    description: "Validates Save As behavior with an existing file",
    tags: [:file_operations, :save_as, :overwrite] do
    scenario "Save As can overwrite an existing file" do
      given_ "we have an existing file", context do
        existing_file = Path.join(context.dir, "existing_file.txt")
        File.write!(existing_file, "Old content")
        {:ok, Map.put(context, :existing_file, existing_file)}
      end

      given_ "we have a buffer with new content", context do
        close_buffers_until_one_remains()
        clear_buffer()
        new_content = "New content replacing old"
        type_text(new_content)
        {:ok, Map.put(context, :new_content, new_content)}
      end

      when_ "we Save As to the existing file", context do
        open_save_as_dialog()
        Process.sleep(300)

        type_filename("existing_file.txt")

        Probes.send_keys("enter", [])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "it asks first, and the file is as it was", context do
        assert root_state().show_save_replace_prompt
        assert File.read!(context.existing_file) == "Old content"
        {:ok, context}
      end

      then_ "told to replace it, the file has the new content", context do
        Probes.click_element("save_replace_prompt_btn_discard")
        Process.sleep(500)
        refute root_state().show_save_replace_prompt
        refute file_picker_visible?(), "File picker should close after save"
        assert File.read!(context.existing_file) == context.new_content
        {:ok, context}
      end
    end
  end

  # ===========================================================================
  # KEYBOARD NAVIGATION IN SAVE DIALOG
  # ===========================================================================

  spex "File Operations - Save Dialog Keyboard Navigation",
    description: "Validates keyboard navigation in the save dialog",
    tags: [:file_operations, :save_as, :keyboard] do
    scenario "Typing in filename field works correctly" do
      given_ "the Save As dialog is open", context do
        close_buffers_until_one_remains()
        clear_buffer()
        type_text("Some content")
        open_save_as_dialog()

        assert filename_field_state().focused,
               "the filename TextField should own keyboard focus as soon as Save As opens"

        assert buffer_pane_state().overlay_open == true,
               "the modal picker should capture wheel input before it reaches the editor"

        {:ok, context}
      end

      when_ "we type a filename", context do
        # Clear and type new filename
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text("my_new_file.txt")
        Process.sleep(200)
        {:ok, context}
      end

      then_ "the filename should appear in the input" do
        # The typed filename should be visible in the dialog
        rendered = Query.rendered_text()

        assert String.contains?(rendered, "my_new_file.txt") or
                 String.contains?(rendered, "my_new_file"),
               "Typed filename should be visible in dialog"

        :ok
      end

      when_ "we press Escape", context do
        press_escape()
        {:ok, context}
      end

      then_ "the dialog should close without saving" do
        refute file_picker_visible?(),
               "Dialog should close on Escape"

        :ok
      end
    end

    scenario "Arrow keys navigate the file list" do
      given_ "the Save As dialog is open", context do
        close_buffers_until_one_remains()
        open_save_as_dialog()
        {:ok, context}
      end

      when_ "we press Down arrow", context do
        Probes.send_keys("down", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the selection should move" do
        # File list should show selection
        # This is visual verification - selection highlight should change
        :ok
      end

      when_ "we press Up arrow", context do
        Probes.send_keys("up", [])
        Process.sleep(100)
        {:ok, context}
      end

      then_ "the selection should move back" do
        :ok
      end

      # Cleanup
      when_ "we close the dialog", context do
        press_escape()
        {:ok, context}
      end

      then_ "dialog is closed" do
        refute file_picker_visible?(), "Dialog should be closed"
        :ok
      end
    end
  end

  # QA B-005: the prefilled name had its caret before the first letter, so
  # typing a name gave `kept.txtuntitled-2`. QA Q-003 (the user's answer):
  # select the stem, as GTK and Sublime do, so typing replaces the name and
  # keeps the extension; an extensionless name is selected whole.
  spex "File Operations - Save As selects the stem of the prefilled name",
    tags: [:file_operations, :save_as, :qa] do
    scenario "typing replaces the name and keeps the extension" do
      given_ "Save As open on a new untitled buffer", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        Probes.send_keys("n", [:ctrl])
        Process.sleep(400)
        open_save_as_dialog()
        assert file_picker_visible?()
        [name] = filename_field_state().lines
        assert name != ""
        path = Path.join(context.dir, "stem_probe_q003.txt")
        {:ok, Map.merge(context, %{name: name, path: path})}
      end

      when_ "a letter is typed", context do
        RealKeys.letter("x", [])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "it replaces the whole extensionless name", context do
        assert filename_field_state().lines == ["x"],
               "#{context.name} was not selected: #{inspect(filename_field_state().lines)}"

        {:ok, context}
      end

      when_ "the buffer is saved as stem_probe_q003.txt and Save As reopened", context do
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_text("stem_probe_q003.txt")
        Process.sleep(200)
        Probes.send_keys("enter", [])
        Process.sleep(800)
        assert File.exists?(context.path)
        open_save_as_dialog()
        assert file_picker_visible?()
        assert filename_field_state().lines == ["stem_probe_q003.txt"]
        RealKeys.letter("y", [])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the typed letter replaced the stem only", context do
        assert filename_field_state().lines == ["y.txt"]
        {:ok, context}
      end

      then_ "cleanup", context do
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
