defmodule Quillex.UnsavedClosePromptSpex do
  @moduledoc """
  Phase 16: Unsaved-Changes Confirmation Dialog

  Validates the full close-buffer workflow when a buffer has unsaved changes.
  When the user tries to close a dirty buffer (Ctrl+W or tab close button),
  a ConfirmDialog appears with three choices:

    - Save    (S key)    — write buffer to disk, then close
    - Discard (D key)    — close without saving (changes lost)
    - Cancel  (Escape)   — leave buffer open with changes intact

  Scenarios covered:
    1. Dirty buffer shows dialog on Ctrl+W
    2. Clean buffer closes immediately on Ctrl+W (no dialog)
    3. Discard closes buffer without saving
    4. Cancel keeps buffer open with content intact
    5. Save saves then closes (file-backed buffer)
    6. Tab close button on dirty buffer shows dialog
    7. Clean buffer whose file was DELETED on disk also shows the dialog

  Scenario 7 is the one that is not about editing at all. `dirty?` is false —
  the user never typed a thing — and the buffer is nonetheless the only place
  that content still exists, because the file went away underneath it. Closing
  it used to be silent.
  """
  use SexySpex

  alias ScenicMcp.Query
  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.SemanticHelpers
  alias Quillex.TestHelpers.FileOpener
  alias Quillex.TestHelpers.RealKeys

  @tmp_dir "/tmp/quillex_close_prompt_test"

  setup_all do
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    File.mkdir_p!(@tmp_dir)
    Process.sleep(2000)

    # Known LAYOUT to start from (overlays dismissed, file navigator
    # closed) without touching buffers — an open navigator shifts the
    # editor pane 250px right and makes fixed-x clicks miss it.
    Quillex.TestHelpers.AppReset.reset_layout!()
    :ok
  end

  # ===========================================================================
  # Helpers
  # ===========================================================================

  defp type_text(text) do
    Probes.send_text(text)
    Process.sleep(200)
  end

  # Close all tabs except the last one, discarding any unsaved-changes dialogs
  # that appear along the way.  Safe to call regardless of dirty state.
  defp force_close_all_but_one do
    count = SemanticHelpers.get_tab_count() || 0

    if count > 1 do
      Probes.click_element("icon_menu_file")
      Process.sleep(300)
      Probes.click_element("icon_menu_file_close")
      Process.sleep(400)

      # If the buffer was dirty, a dialog will have appeared — discard it.
      if Query.text_visible?("Unsaved Changes") do
        Probes.click_element("unsaved_prompt_btn_discard")
        Process.sleep(400)
      end

      force_close_all_but_one()
    end
  end

  defp tmp_file_path(name), do: Path.join(@tmp_dir, name)

  # The external-file poller runs on a 500ms timer; give it a few turns.
  defp wait_for_deleted_mark(ref, attempts \\ 30)
  defp wait_for_deleted_mark(_ref, 0), do: false

  defp wait_for_deleted_mark(ref, attempts) do
    {:ok, snapshot} = Quillex.Buffer.fetch(ref)

    if snapshot.ref.external_change == :deleted do
      true
    else
      Process.sleep(200)
      wait_for_deleted_mark(ref, attempts - 1)
    end
  end

  defp active_lines do
    state = :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state
    {:ok, snapshot} = Quillex.Buffer.fetch(state.active_buf)
    snapshot.lines
  end

  # ===========================================================================
  # SPEX 1: Dirty buffer shows dialog on Ctrl+W
  # ===========================================================================

  spex "UnsavedClosePrompt - Ctrl+W on dirty buffer shows confirmation dialog",
    description: "Pressing Ctrl+W with unsaved changes shows the unsaved-changes dialog",
    tags: [:unsaved_close_prompt, :ctrl_w, :dirty] do
    scenario "Ctrl+W on a dirty buffer shows the confirmation dialog" do
      given_ "the app is open with a single clean buffer", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        force_close_all_but_one()
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(100)
        {:ok, context}
      end

      when_ "we type text to make the buffer dirty", context do
        type_text("hello dirty")
        {:ok, context}
      end

      when_ "we press Ctrl+W", context do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the confirmation dialog is visible with the expected title" do
        rendered = Query.rendered_text()

        assert String.contains?(rendered, "Unsaved Changes"),
               "Dialog title 'Unsaved Changes' should be visible. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "the dialog shows Save, Discard, and Cancel buttons" do
        rendered = Query.rendered_text()

        assert String.contains?(rendered, "Save"),
               "Dialog should show 'Save' button. Got: #{inspect(rendered)}"

        assert String.contains?(rendered, "Discard"),
               "Dialog should show 'Discard' button. Got: #{inspect(rendered)}"

        assert String.contains?(rendered, "Cancel"),
               "Dialog should show 'Cancel' button. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "the buffer tab is still present while dialog is shown" do
        count = SemanticHelpers.get_tab_count() || 0

        assert count >= 1,
               "Buffer tab should still be present while dialog is shown. Tab count: #{count}"

        :ok
      end

      then_ "printable input is captured by the modal and cannot edit behind it", context do
        before = active_lines()
        type_text("q")

        assert active_lines() == before,
               "a printable codepoint must not reach the document behind a modal"

        {:ok, context}
      end

      then_ "cleanup: dismiss dialog with Escape" do
        # Leave clean state for subsequent tests — Escape cancels without closing
        Probes.send_keys("escape", [])
        Process.sleep(400)
        :ok
      end
    end
  end

  # ===========================================================================
  # SPEX 1b: Stale-cache regression — dirty flip happens inside Buffer.Process
  # only, with no intervening RootScene action that would refresh its cached
  # Ref. RootScene must consult the live buffer (not its stale dirty? cache)
  # when deciding whether to show the unsaved-changes dialog on Ctrl+W.
  # ===========================================================================

  spex "UnsavedClosePrompt - Ctrl+W on file-backed buffer with stale RootScene cache",
    description:
      "Ctrl+W shows dialog even when dirty flag was set only inside Buffer.Process (stale cache regression)",
    tags: [:unsaved_close_prompt, :ctrl_w, :dirty, :regression, :stale_cache] do
    scenario "Ctrl+W shows dialog even when dirty flag was set only inside Buffer.Process (stale cache regression)" do
      given_ "the app is open and other tabs are closed", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        force_close_all_but_one()
        {:ok, context}
      end

      given_ "a file-backed buffer is open (buffer_backed mode, TextField writes to Buffer.Process)",
             context do
        stale_file = tmp_file_path("stale_cache_regression.txt")
        File.write!(stale_file, "original content\n")

        case FileOpener.open_file(stale_file) do
          :ok ->
            Process.sleep(500)
            tab_name = Path.basename(stale_file)
            SemanticHelpers.wait_for_tab(tab_name, 3000)

          {:error, reason} ->
            flunk("Could not open temp file via FileOpener: #{inspect(reason)}")
        end

        {:ok, Map.put(context, :stale_file, stale_file)}
      end

      when_ "we type directly into the buffer (dirties Buffer.Process; RootScene cache stays stale)",
            context do
        # Direct typing through TextField → Buffer.Process. RootScene is not
        # subscribed to {:buffers, uuid} PubSub, so its cached Ref remains
        # dirty?: false. We deliberately do NOT switch tabs, save, or open a
        # menu before pressing Ctrl+W — those would refresh RootScene's cache
        # and mask the regression.
        type_text("stale cache regression")
        {:ok, context}
      end

      when_ "we press Ctrl+W with no intervening RootScene action", context do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the unsaved-changes dialog is visible" do
        rendered = Query.rendered_text()

        assert String.contains?(rendered, "Unsaved Changes"),
               "Dialog must appear even though only Buffer.Process knew the buffer was dirty. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "the file-backed tab is still present while dialog is shown" do
        count = SemanticHelpers.get_tab_count() || 0

        assert count >= 1,
               "File-backed tab should still be present while dialog is shown. Tab count: #{count}"

        :ok
      end

      then_ "cleanup: discard the dirty buffer and remove temp file", context do
        # Dialog is open — Discard throws the changes away and closes the buffer
        Probes.click_element("unsaved_prompt_btn_discard")
        Process.sleep(500)

        # Defensive: if the dialog somehow remained, escape it so subsequent
        # spex don't inherit a modal.
        if Query.text_visible?("Unsaved Changes") do
          Probes.send_keys("escape", [])
          Process.sleep(300)
        end

        File.rm(context.stale_file)
        {:ok, context}
      end
    end
  end

  # ===========================================================================
  # SPEX 2: Clean buffer closes immediately on Ctrl+W
  # ===========================================================================

  spex "UnsavedClosePrompt - Ctrl+W on clean buffer closes immediately",
    description: "A clean (unmodified) buffer closes without showing any dialog",
    tags: [:unsaved_close_prompt, :ctrl_w, :clean] do
    scenario "Ctrl+W on a clean new buffer closes without dialog" do
      given_ "we open a fresh clean buffer with Ctrl+N", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        initial_count = SemanticHelpers.get_tab_count() || 1

        Probes.send_keys("n", [:ctrl])
        Process.sleep(400)

        case SemanticHelpers.wait_for_tab_count(initial_count + 1, 3000) do
          {:ok, _} -> :ok
          {:error, reason} -> flunk("Ctrl+N did not open a new tab: #{inspect(reason)}")
        end

        new_count = SemanticHelpers.get_tab_count() || 0
        {:ok, Map.put(context, :count_before_close, new_count)}
      end

      when_ "we press Ctrl+W to close the clean buffer", context do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "no confirmation dialog appears" do
        rendered = Query.rendered_text()

        refute String.contains?(rendered, "Unsaved Changes"),
               "Dialog should NOT appear for a clean buffer. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "the tab count decreases by one", context do
        count = SemanticHelpers.get_tab_count() || 0
        expected = context.count_before_close - 1

        assert count == expected,
               "Tab count should be #{expected} after clean close, got #{count}"

        {:ok, context}
      end
    end
  end

  # ===========================================================================
  # SPEX 3: Discard closes buffer without saving
  # ===========================================================================

  spex "UnsavedClosePrompt - Discard closes buffer without saving",
    description: "Pressing D (discard) in the dialog closes the buffer without saving",
    tags: [:unsaved_close_prompt, :discard] do
    scenario "Discard on the unsaved-changes dialog removes the tab" do
      given_ "we have a dirty buffer open alongside an existing tab", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        # Open a second buffer so closing the dirty one leaves at least one tab
        Probes.send_keys("n", [:ctrl])
        Process.sleep(400)
        type_text("discard test content")
        count_before = SemanticHelpers.get_tab_count() || 1
        {:ok, Map.put(context, :count_before, count_before)}
      end

      when_ "we press Ctrl+W to trigger the dialog", context do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the dialog is visible" do
        assert Query.text_visible?("Unsaved Changes"),
               "Unsaved changes dialog should be visible before discard"

        :ok
      end

      when_ "we click Discard", context do
        Probes.click_element("unsaved_prompt_btn_discard")
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the dialog disappears" do
        rendered = Query.rendered_text()

        refute String.contains?(rendered, "Unsaved Changes"),
               "Dialog should have closed after discard. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "the buffer tab is removed from the tab bar", context do
        count = SemanticHelpers.get_tab_count() || 0
        expected = context.count_before - 1

        assert count == expected,
               "Tab count should drop to #{expected} after discard. Got: #{count}"

        {:ok, context}
      end
    end
  end

  # ===========================================================================
  # SPEX 4: Cancel keeps buffer open
  # ===========================================================================

  spex "UnsavedClosePrompt - Cancel keeps buffer open with content intact",
    description: "Pressing Escape (cancel) in the dialog keeps the buffer open",
    tags: [:unsaved_close_prompt, :cancel] do
    scenario "Cancel on the unsaved-changes dialog leaves the buffer intact" do
      given_ "we have a dirty buffer open", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        # Open a fresh buffer so the cancel test doesn't close the last tab
        Probes.send_keys("n", [:ctrl])
        Process.sleep(400)
        type_text("cancel test content")
        count = SemanticHelpers.get_tab_count() || 1
        {:ok, Map.put(context, :tab_count, count)}
      end

      when_ "we press Ctrl+W to trigger the dialog", context do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the dialog is visible" do
        assert Query.text_visible?("Unsaved Changes"),
               "Unsaved changes dialog should be visible"

        :ok
      end

      when_ "we press Escape to cancel", context do
        Probes.send_keys("escape", [])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the dialog disappears" do
        rendered = Query.rendered_text()

        refute String.contains?(rendered, "Unsaved Changes"),
               "Dialog should close after cancel. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "the buffer tab count is unchanged", context do
        count = SemanticHelpers.get_tab_count() || 0

        assert count == context.tab_count,
               "Tab count should remain #{context.tab_count} after cancel. Got: #{count}"

        {:ok, context}
      end

      then_ "the buffer content is still visible" do
        rendered = Query.rendered_text()

        assert String.contains?(rendered, "cancel test content"),
               "Buffer content should still contain typed text after cancel. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "cleanup: force-discard the dirty buffer" do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)

        if Query.text_visible?("Unsaved Changes") do
          Probes.click_element("unsaved_prompt_btn_discard")
          Process.sleep(400)
        end

        :ok
      end
    end
  end

  # ===========================================================================
  # SPEX 5: Save saves then closes (file-backed buffer)
  # ===========================================================================

  spex "UnsavedClosePrompt - Save action saves changes and closes the buffer",
    description: "Pressing S (save) in the dialog writes changes to disk and removes the tab",
    tags: [:unsaved_close_prompt, :save, :file] do
    scenario "Save on unsaved-changes dialog saves file on disk and removes tab" do
      given_ "a temp file exists and is open in Quillex", context do
        save_file = tmp_file_path("save_then_close.txt")
        File.write!(save_file, "original content")

        case FileOpener.open_file(save_file) do
          :ok ->
            Process.sleep(500)
            tab_name = Path.basename(save_file)
            SemanticHelpers.wait_for_tab(tab_name, 3000)

          {:error, reason} ->
            flunk("Could not open temp file via FileOpener: #{inspect(reason)}")
        end

        {:ok, Map.put(context, :save_file, save_file)}
      end

      given_ "we edit the buffer to make it dirty", context do
        Probes.send_keys("end", [])
        Process.sleep(50)
        type_text(" — edited")

        assert wait_for_active_lines(["original content — edited"]) ==
                 ["original content — edited"],
               "the edit should land at the end of the line"

        count_before = SemanticHelpers.get_tab_count()
        assert is_integer(count_before) and count_before >= 2, "the tab bar should be drawn"
        {:ok, Map.put(context, :count_before, count_before)}
      end

      when_ "we press Ctrl+W to trigger the dialog", context do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the dialog is visible for the file-backed buffer" do
        assert Query.text_visible?("Unsaved Changes"),
               "Unsaved changes dialog should appear for edited file buffer"

        :ok
      end

      when_ "we press Enter, which takes the default button: Save", context do
        RealKeys.key(:key_enter)
        # Allow time for file write and tab removal
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the dialog disappears" do
        rendered = Query.rendered_text()

        refute String.contains?(rendered, "Unsaved Changes"),
               "Dialog should close after save. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "the buffer tab is removed", context do
        count = SemanticHelpers.get_tab_count()
        expected = context.count_before - 1

        assert count == expected,
               "Tab count should drop to #{expected} after save-and-close. Got: #{inspect(count)}"

        refute Path.expand(context.save_file) in Enum.map(Quillex.Buffer.list(), & &1.path),
               "the saved file's buffer should be closed"

        {:ok, context}
      end

      then_ "the file on disk holds exactly the edited text", context do
        disk_content = File.read!(context.save_file)

        assert disk_content == "original content — edited",
               "File on disk should have updated content after save. Got: #{inspect(disk_content)}"

        {:ok, context}
      end

      then_ "cleanup: remove temp file", context do
        File.rm(context.save_file)
        {:ok, context}
      end
    end
  end

  # ===========================================================================
  # SPEX 6: Tab close button on dirty buffer shows dialog
  # ===========================================================================

  spex "UnsavedClosePrompt - Tab close button on dirty buffer shows dialog",
    description: "Clicking the × close button on a dirty tab shows the confirmation dialog",
    tags: [:unsaved_close_prompt, :tab_button, :dirty] do
    scenario "Tab close button triggers the unsaved-changes dialog" do
      given_ "we have a base tab and a second dirty tab open", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        force_close_all_but_one()

        # Open a second tab and make it dirty
        Probes.send_keys("n", [:ctrl])
        Process.sleep(400)
        type_text("tab close button test")

        # Capture the UUID of the selected (dirty) tab for direct close-button click
        tab_id = SemanticHelpers.get_selected_tab_id()

        if is_nil(tab_id) do
          flunk("Could not get selected tab ID — tab bar not found")
        end

        {:ok, Map.put(context, :dirty_tab_id, tab_id)}
      end

      when_ "we click the close button on the dirty tab", context do
        # Construct the semantic ID for the close button using the tab UUID.
        # This avoids label-collision issues when multiple tabs share the same
        # "untitled" label.
        close_id = "tab_bar_close_#{context.dirty_tab_id}"
        Probes.click_element(close_id)
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the confirmation dialog appears" do
        rendered = Query.rendered_text()

        assert String.contains?(rendered, "Unsaved Changes"),
               "Dialog should appear when closing dirty tab via close button. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "the dirty tab is still present in the tab bar" do
        count = SemanticHelpers.get_tab_count() || 0

        assert count >= 2,
               "Both tabs should still be present while dialog is shown. Tab count: #{count}"

        :ok
      end

      then_ "cleanup: discard to close the dirty buffer" do
        Probes.click_element("unsaved_prompt_btn_discard")
        Process.sleep(400)
        :ok
      end
    end
  end

  # ===========================================================================
  # SPEX 7: A file deleted on disk makes an UNEDITED buffer prompt too
  # ===========================================================================

  spex "UnsavedClosePrompt - Ctrl+W on a buffer whose file was deleted shows the dialog",
    description:
      "A clean buffer whose file vanished from disk is the only copy of its contents, so closing it asks first",
    tags: [:unsaved_close_prompt, :ctrl_w, :clean, :external_delete] do
    scenario "Ctrl+W on a clean buffer whose file was deleted on disk prompts" do
      given_ "a clean file-backed buffer is open", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        force_close_all_but_one()

        deleted_file = tmp_file_path("deleted_under_us.txt")
        File.write!(deleted_file, "the only copy of this line")

        case FileOpener.open_file(deleted_file) do
          :ok ->
            Process.sleep(500)
            SemanticHelpers.wait_for_tab(Path.basename(deleted_file), 3000)

          {:error, reason} ->
            flunk("Could not open temp file via FileOpener: #{inspect(reason)}")
        end

        ref = Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(deleted_file)))

        if is_nil(ref) do
          flunk("Could not find the buffer for #{deleted_file}")
        end

        {:ok, context |> Map.put(:deleted_file, deleted_file) |> Map.put(:ref, ref)}
      end

      when_ "the file is deleted on disk underneath it", context do
        File.rm!(context.deleted_file)
        {:ok, context}
      end

      then_ "the buffer is still clean, and marked as deleted", context do
        assert wait_for_deleted_mark(context.ref),
               "the supervised poller should have marked the buffer deleted"

        {:ok, snapshot} = Quillex.Buffer.fetch(context.ref)

        refute snapshot.ref.dirty?,
               "the user never edited this buffer; the whole point is that it is clean"

        {:ok, context}
      end

      when_ "we press Ctrl+W to close it", context do
        count_before = SemanticHelpers.get_tab_count() || 0
        Probes.send_keys("w", [:ctrl])
        Process.sleep(500)
        {:ok, Map.put(context, :count_before, count_before)}
      end

      then_ "the confirmation dialog appears instead of a silent close" do
        rendered = Query.rendered_text()

        assert String.contains?(rendered, "Unsaved Changes"),
               "a clean buffer whose file was deleted must not close silently. Got: #{inspect(rendered)}"

        :ok
      end

      then_ "the dialog says the file was deleted rather than talking about edits", context do
        rendered = Query.rendered_text()
        name = Path.basename(context.deleted_file)

        # Quoted-and-full-stopped, which the transient status bar line is not —
        # otherwise this assertion would pass on the status message alone.
        assert String.contains?(rendered, "\"#{name}\" was deleted on disk."),
               "the prompt should explain what actually happened. Got: #{inspect(rendered)}"

        assert String.contains?(rendered, "only remaining copy"),
               "the prompt should say why it matters. Got: #{inspect(rendered)}"

        {:ok, context}
      end

      then_ "the tab is still there while the dialog is up", context do
        count = SemanticHelpers.get_tab_count() || 0

        assert count == context.count_before,
               "no tab should have gone anywhere yet. Expected #{context.count_before}, got #{count}"

        {:ok, context}
      end

      when_ "we press Escape to cancel", context do
        Probes.send_keys("escape", [])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the buffer survives with its contents", context do
        count = SemanticHelpers.get_tab_count() || 0

        assert count == context.count_before,
               "cancelling must leave the buffer open. Expected #{context.count_before}, got #{count}"

        {:ok, snapshot} = Quillex.Buffer.fetch(context.ref)

        assert snapshot.lines == ["the only copy of this line"],
               "the content must still be there. Got: #{inspect(snapshot.lines)}"

        {:ok, context}
      end

      then_ "cleanup: discard the buffer explicitly", context do
        Quillex.Buffer.close(context.ref, :discard)
        Process.sleep(300)
        File.rm(context.deleted_file)
        {:ok, context}
      end
    end
  end

  # ===========================================================================
  # SPEX 8: The prompt's Save writes the buffer being CLOSED (B-002)
  # ===========================================================================
  #
  # A tab's × does not activate the tab. The prompt's Save used to write the
  # ACTIVE buffer and then close the clicked one unsaved: the clicked file's
  # edits were lost and another file was rewritten. Both buffers are dirty
  # here, so a save of the wrong one shows on disk. The Save button is
  # clicked with the mouse, which also covers B-003 (a click delivered twice
  # reached the handler a second time after the prompt had gone).

  defp open_dirty_file(name, original, edit) do
    path = tmp_file_path(name)
    File.write!(path, original)
    :ok = FileOpener.open_file(path)
    {:ok, _} = SemanticHelpers.wait_for_tab(name, 3000)
    Process.sleep(300)
    Probes.send_keys("end", [])
    Process.sleep(50)
    type_text(edit)
    {path, SemanticHelpers.get_selected_tab_id()}
  end

  defp open_buffer_paths do
    state = :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state
    Enum.map(state.buffers, & &1.path)
  end

  spex "UnsavedClosePrompt - Save on an inactive tab's × saves that tab, not the active one",
    description: "The prompt's Save writes the buffer being closed and only then closes it",
    tags: [:unsaved_close_prompt, :save, :tab_button, :regression] do
    scenario "close a dirty background tab by its ×, click Save" do
      given_ "two dirty file-backed tabs, the second one active", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        force_close_all_but_one()

        {path_a, tab_a} = open_dirty_file("background_tab.txt", "alpha original", " alpha edit")
        {path_b, _tab_b} = open_dirty_file("active_tab.txt", "beta original", " beta edit")

        {:ok,
         Map.merge(context, %{
           path_a: path_a,
           tab_a: tab_a,
           path_b: path_b,
           root_pid: Process.whereis(Quillex.RootScene)
         })}
      end

      when_ "we click the background tab's × and then the Save button", context do
        Probes.click_element("tab_bar_close_#{context.tab_a}")
        Process.sleep(400)
        # Quoted, as only the prompt's sentence draws it: the tab bar shows the
        # bare name from the moment the file opened (QA B-368).
        assert Query.text_visible?(~s("background_tab.txt")),
               "the prompt should name the clicked tab"

        Probes.click_element("unsaved_prompt_btn_save")
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the clicked tab's file holds its edit and the tab is gone", context do
        assert File.read!(context.path_a) == "alpha original alpha edit"
        refute context.path_a in open_buffer_paths()
        {:ok, context}
      end

      then_ "the active tab was not written and is still open", context do
        assert File.read!(context.path_b) == "beta original"
        assert context.path_b in open_buffer_paths()
        assert Process.whereis(Quillex.RootScene) == context.root_pid
        {:ok, context}
      end

      then_ "cleanup", context do
        force_close_all_but_one()
        File.rm(context.path_a)
        File.rm(context.path_b)
        {:ok, context}
      end
    end
  end

  spex "UnsavedClosePrompt - Save that fails keeps the buffer open",
    description: "A read-only file's failed write must not close the only copy of the edits",
    tags: [:unsaved_close_prompt, :save, :readonly, :regression] do
    scenario "Ctrl+W on an edited read-only file, click Save" do
      given_ "an edited read-only file", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        force_close_all_but_one()
        File.rm(tmp_file_path("readonly_close.txt"))
        {path, _tab} = open_dirty_file("readonly_close.txt", "locked", " edit")
        File.chmod!(path, 0o444)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "we press Ctrl+W and click Save", context do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)
        # The then_ below describes the given's own state, so it proves nothing
        # unless the prompt really opened and the save really failed (QA B-368).
        assert Query.text_visible?("Unsaved Changes"), "Ctrl+W should ask before closing"
        Probes.click_element("unsaved_prompt_btn_save")
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the file is unchanged and the buffer is still open with its edit", context do
        assert Query.text_visible?("Save failed: permission denied"),
               "the Save click should have tried, and failed, to write"

        assert File.read!(context.path) == "locked"
        assert context.path in open_buffer_paths()
        assert active_lines() == ["locked edit"]
        {:ok, context}
      end

      then_ "cleanup", context do
        File.chmod!(context.path, 0o644)
        force_close_all_but_one()
        File.rm(context.path)
        {:ok, context}
      end
    end
  end

  spex "UnsavedClosePrompt - Save on an untitled buffer opens Save As and keeps it",
    description: "An untitled buffer must not vanish under the Save As picker",
    tags: [:unsaved_close_prompt, :save, :untitled, :regression] do
    scenario "Ctrl+W on an edited untitled buffer, click Save" do
      given_ "an edited untitled buffer beside a clean one", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        force_close_all_but_one()
        Probes.send_keys("n", [:ctrl])
        Process.sleep(400)
        type_text("only copy")
        {:ok, Map.put(context, :count, SemanticHelpers.get_tab_count())}
      end

      when_ "we press Ctrl+W and click Save", context do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)
        Probes.click_element("unsaved_prompt_btn_save")
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the Save As picker is open and the buffer is still there", context do
        state = :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state
        assert state.show_file_picker
        assert SemanticHelpers.get_tab_count() == context.count
        assert active_lines() == ["only copy"]
        {:ok, context}
      end

      then_ "cleanup", context do
        Probes.send_keys("escape", [])
        Process.sleep(300)
        force_close_all_but_one()
        {:ok, context}
      end
    end
  end

  # ===========================================================================
  # Ctrl+D and Shift+D are not Discard (QA B-009)
  # ===========================================================================

  spex "UnsavedClosePrompt - no letter key discards",
    description:
      "Ctrl+D (Sublime's add-next-occurrence) and Shift+D used to fire the " <>
        "dialog's destructive button, closing the buffer unsaved (B-009); so " <>
        "did a bare d, so a word typed straight after Ctrl+W threw the " <>
        "buffer away (B-013)",
    tags: [:unsaved_close_prompt, :discard, :qa] do
    scenario "Ctrl+D and Shift+D, pressed as real keys, leave the dialog up" do
      given_ "a dirty buffer beside another tab, with the close prompt open", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        Probes.send_keys("n", [:ctrl])
        Process.sleep(400)
        type_text("keep me")
        count = SemanticHelpers.get_tab_count()
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)
        assert Query.text_visible?("Unsaved Changes")
        {:ok, Map.put(context, :count, count)}
      end

      when_ "we press Ctrl+D", context do
        RealKeys.letter("d", [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the prompt is still up and the buffer untouched", context do
        assert Query.text_visible?("Unsaved Changes"),
               "Ctrl+D must not answer the prompt"

        assert SemanticHelpers.get_tab_count() == context.count
        assert active_lines() == ["keep me"]
        {:ok, context}
      end

      when_ "we press Shift+D", context do
        RealKeys.letter("d", [:shift])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the prompt is still up and no D was typed", context do
        assert Query.text_visible?("Unsaved Changes"),
               "Shift+D must not answer the prompt"

        assert SemanticHelpers.get_tab_count() == context.count
        assert active_lines() == ["keep me"]
        {:ok, context}
      end

      when_ "we type the word dog, as if Ctrl+W had been a slip", context do
        for letter <- ["d", "o", "g"], do: RealKeys.letter(letter, [])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the prompt is still up, the buffer kept, and nothing was typed", context do
        assert Query.text_visible?("Unsaved Changes"),
               "a bare d must not answer the prompt (B-013)"

        assert SemanticHelpers.get_tab_count() == context.count
        assert active_lines() == ["keep me"]
        {:ok, context}
      end

      then_ "cleanup", context do
        Probes.send_keys("escape", [])
        Process.sleep(300)
        force_close_all_but_one()
        {:ok, context}
      end
    end
  end

  # ===========================================================================
  # A button click answers the prompt only (QA B-097, B-038's sibling)
  # ===========================================================================

  spex "UnsavedClosePrompt - clicking a button does not click the document under it",
    description:
      "The editor hears every click in the window; the Cancel button sits " <>
        "over the document, below its last line, so the click also moved the caret",
    tags: [:unsaved_close_prompt, :mouse, :qa] do
    scenario "Ctrl+W on a dirty two-line buffer, click Cancel" do
      given_ "a dirty two-line buffer beside another tab, caret at the start", context do
        Probes.send_keys("escape", [])
        Process.sleep(200)
        Probes.send_keys("n", [:ctrl])
        Process.sleep(400)
        type_text("one")
        Probes.send_keys("enter", [])
        type_text("two")
        Probes.send_keys("home", [:ctrl])
        Process.sleep(300)
        assert active_cursor() == {1, 1}
        {:ok, Map.put(context, :count, SemanticHelpers.get_tab_count())}
      end

      when_ "we press Ctrl+W and click the prompt's Cancel", context do
        Probes.send_keys("w", [:ctrl])
        Process.sleep(400)
        assert Query.text_visible?("Unsaved Changes")
        Probes.click_element("unsaved_prompt_btn_cancel")
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the prompt is gone, the buffer kept, and the caret has not moved", context do
        refute Query.text_visible?("Unsaved Changes")
        assert SemanticHelpers.get_tab_count() == context.count
        assert active_lines() == ["one", "two"]

        assert active_cursor() == {1, 1},
               "the Cancel click reached the document: caret at #{inspect(active_cursor())}"

        {:ok, context}
      end

      then_ "cleanup", context do
        force_close_all_but_one()
        {:ok, context}
      end
    end
  end

  defp active_cursor do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active_buf())
    snapshot.cursor
  end

  defp wait_for_active_lines(expected, deadline \\ System.monotonic_time(:millisecond) + 1_500) do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active_buf())

    cond do
      snapshot.lines == expected ->
        snapshot.lines

      System.monotonic_time(:millisecond) >= deadline ->
        snapshot.lines

      true ->
        Process.sleep(50)
        wait_for_active_lines(expected, deadline)
    end
  end
end
