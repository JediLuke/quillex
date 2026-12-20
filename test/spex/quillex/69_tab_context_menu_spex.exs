defmodule Quillex.TabContextMenuSpex do
  @moduledoc """
  Right-click a tab → bulk close, driven through the real pointer.

  The popup is scene-owned primitives that RootScene draws and hit-tests
  itself, so almost nothing about it can be checked from a unit test: whether
  a right-click reaches the root scene at all, whether the popup takes the
  keyboard away from the document, whether a chosen row closes the right
  tabs, and whether the batch's "Unsaved Changes" prompts, one per unsaved
  tab, do what they say. Those are the claims here. The pure decisions
  underneath (which tabs each action targets, which of those are dirty,
  which row a click is on) are pinned in
  `test/gui/scenes/tab_context_menu_test.exs`.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.SemanticProbe
  alias Quillex.TestHelpers.Integration

  # Row geometry, mirrored from RootScene's @tab_ctx_* attributes. A drift
  # here shows up as a click landing on the wrong row, which is exactly the
  # failure this file exists to catch, so it is deliberately stated rather
  # than read back out of the scene.
  @row_height 28
  @pad 6

  setup_all do
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    Process.sleep(1_500)
    Quillex.TestHelpers.AppReset.reset!()
    Process.sleep(400)
    :ok
  end

  # ── driving the pointer ────────────────────────────────────────────────────

  # Probes has no right-click wrapper; the driver-level tool does, and it is
  # the same path Probes.click/2 takes.
  defp right_click(x, y) do
    {:ok, _} =
      ScenicMcp.Tools.handle_mouse_click(%{"x" => x, "y" => y, "button" => "right"})

    Process.sleep(350)
    :ok
  end

  defp tab_centre(%{uuid: uuid}) do
    %{entry: %{screen_bounds: b}} = SemanticProbe.dump("tab_bar_#{uuid}")
    {b.left + b.width / 2, b.top + b.height / 2}
  end

  defp right_click_tab(buf_ref) do
    {x, y} = tab_centre(buf_ref)
    right_click(x, y)
  end

  # The popup is drawn at the press point (clamped to the window), so the row
  # to click is derived from where RootScene actually put it.
  defp click_menu_row(index) do
    %{pos: {x, y}} = root_state().tab_context_menu
    Probes.click(x + 40, y + @pad + index * @row_height + div(@row_height, 2))
    Process.sleep(500)
    :ok
  end

  # ── observing ──────────────────────────────────────────────────────────────

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp menu_open?, do: Query.text_visible?("Close Tabs to the Right")

  # The prompt's question about one tab. The bare name is no evidence: the
  # tab strip draws it too.
  defp asks_about(name), do: ~s(Save changes to "#{name}")

  defp buffer_names, do: Enum.map(Quillex.Buffer.list(), & &1.name)

  defp active_name do
    case Quillex.Buffer.active_buf() do
      nil -> nil
      ref -> ref.name
    end
  end

  defp active_lines do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active_buf())
    snapshot.lines
  end

  # ── fixtures ───────────────────────────────────────────────────────────────

  # Exactly these tabs, in this left-to-right order, and nothing else.
  #
  # AppReset leaves the editor holding one empty "untitled" buffer — the
  # editor always shows one — so the reset alone is not a blank strip. The
  # leftover is closed AFTER the fixtures exist, because BufferManager
  # declines to close the last buffer.
  defp only_tabs(names) do
    Quillex.TestHelpers.AppReset.reset!()
    Process.sleep(300)
    leftovers = Quillex.Buffer.list()

    refs =
      Enum.map(names, fn name ->
        {:ok, ref} = Quillex.Buffer.new(%{name: name, data: [name]})
        Process.sleep(150)
        ref
      end)

    Enum.each(leftovers, &Quillex.Buffer.close(&1, :discard))
    Process.sleep(400)

    assert Enum.map(Quillex.Buffer.list(), & &1.name) == names,
           "fixture did not produce the tab strip it asked for"

    refs
  end

  defp four_tabs, do: only_tabs(~w(ctx-a.txt ctx-b.txt ctx-c.txt ctx-d.txt))

  defp dismiss_everything do
    Probes.send_keys("escape", [])
    Process.sleep(250)
    Probes.send_keys("escape", [])
    Process.sleep(250)
  end

  # ===========================================================================

  spex "The tab context menu opens on a tab and owns the keyboard",
    description: "Right-clicking a tab raises the bulk-close popup; Escape takes it away again",
    tags: [:tabs, :context_menu],
    fail_on_error_logs: false do
    scenario "Right-clicking a tab raises the bulk-close actions" do
      given_ "four tabs, with the editor demonstrably holding the keyboard", context do
        [a, b, c, d] = four_tabs()

        refute menu_open?(), "no context menu should be showing before the right-click"

        # Establish, before the popup exists, that the editor really is taking
        # keystrokes. Without this the "swallowed while open" scenario below
        # passes for the wrong reason — a pane that never had focus ignores
        # keys whether or not the menu is doing its job.
        Integration.ensure_editor_focused()
        assert Integration.editor_focused?()

        before = active_lines()
        Probes.send_text("y")
        Process.sleep(300)

        assert active_lines() != before,
               "the editor must be accepting keystrokes before this file proves it stops"

        {:ok, Map.merge(context, %{a: a, b: b, c: c, d: d})}
      end

      when_ "we right-click the second tab", context do
        right_click_tab(context.b)
        {:ok, context}
      end

      then_ "all three bulk-close actions are on screen", context do
        rendered = Query.rendered_text()

        for label <- ["Close Other Tabs", "Close Tabs to the Right", "Close All Tabs"] do
          assert String.contains?(rendered, label),
                 "expected #{inspect(label)} in the popup. Got: #{inspect(rendered)}"
        end

        {:ok, context}
      end

      then_ "the popup is anchored to the tab that was clicked", context do
        assert root_state().tab_context_menu.uuid == context.b.uuid,
               "the menu must act on the right-clicked tab, not the active one"

        {:ok, context}
      end
    end

    scenario "While it is open, the editor does not have the keyboard" do
      given_ "the popup is up over a document with known content", context do
        assert menu_open?()
        {:ok, Map.put(context, :lines_before, active_lines())}
      end

      then_ "the editor pane has been taken off the keyboard", context do
        refute Integration.editor_focused?(),
               "opening the menu must blur and gate the editor pane"

        {:ok, context}
      end

      when_ "we type a printable character", context do
        Probes.send_text("z")
        Process.sleep(300)
        {:ok, context}
      end

      then_ "the document is untouched", context do
        assert active_lines() == context.lines_before,
               "a keystroke under an open context menu must not edit the document"

        {:ok, context}
      end
    end

    scenario "Escape closes it, changing nothing" do
      when_ "we press Escape", context do
        Probes.send_keys("escape", [])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the popup is gone and every tab is still open", context do
        refute menu_open?(), "Escape must dismiss the context menu"
        assert length(buffer_names()) == 4, "Escape must not close anything"
        assert root_state().tab_context_menu == nil
        {:ok, context}
      end

      then_ "the editor has the keyboard back", context do
        assert Integration.editor_focused?(),
               "closing the menu must hand the keyboard back to the editor pane"

        before = active_lines()
        Probes.send_text("k")
        Process.sleep(300)

        assert active_lines() != before,
               "closing the menu must hand the keyboard back to the document"

        {:ok, context}
      end
    end
  end

  spex "Bulk closes act relative to the right-clicked tab",
    description: "Close Others / Close to the Right / Close All, and the active buffer after",
    tags: [:tabs, :context_menu],
    fail_on_error_logs: false do
    scenario "Close Tabs to the Right closes only the tabs after the clicked one" do
      given_ "four tabs", context do
        [a, b, c, d] = four_tabs()
        {:ok, Map.merge(context, %{a: a, b: b, c: c, d: d})}
      end

      when_ "we right-click the second tab and choose Close Tabs to the Right", context do
        right_click_tab(context.b)
        assert menu_open?()
        click_menu_row(1)
        {:ok, context}
      end

      then_ "only the two tabs to its left remain", context do
        assert buffer_names() == ["ctx-a.txt", "ctx-b.txt"]
        refute menu_open?(), "choosing an action must dismiss the popup"
        {:ok, context}
      end
    end

    scenario "Close Other Tabs leaves the clicked tab, and it is the active buffer" do
      given_ "four tabs with the LAST one active", context do
        [a, b, c, d] = four_tabs()
        assert active_name() == "ctx-d.txt"
        {:ok, Map.merge(context, %{a: a, b: b, c: c, d: d})}
      end

      when_ "we right-click a tab that is NOT the active one and choose Close Other Tabs",
            context do
        right_click_tab(context.b)
        assert menu_open?()
        click_menu_row(0)
        {:ok, context}
      end

      then_ "only that tab is left, and the editor is showing it", context do
        assert buffer_names() == ["ctx-b.txt"]

        assert active_name() == "ctx-b.txt",
               "closing the active tab must leave a sane active buffer, not nil"

        {:ok, context}
      end
    end

    scenario "Close All Tabs leaves one empty buffer, not the last tab" do
      given_ "four tabs", context do
        four_tabs()
        {:ok, context}
      end

      when_ "we right-click a tab and choose Close All Tabs", context do
        [_a, b | _] = Quillex.Buffer.list()
        right_click_tab(b)
        assert menu_open?()
        click_menu_row(2)
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the editor holds exactly one fresh untitled buffer", context do
        names = buffer_names()

        assert length(names) == 1,
               "Close All Tabs should end with one buffer, got #{inspect(names)}"

        refute String.starts_with?(hd(names), "ctx-"),
               "the surviving buffer must be a fresh one, not a leftover tab: #{inspect(names)}"

        assert active_lines() == [""], "the fresh buffer should be empty"
        {:ok, context}
      end
    end
  end

  # Q-001 (answered 2026-10-15): a batch asks about each unsaved tab in turn,
  # as Sublime does. Save / Discard settle that tab and the batch carries on;
  # Cancel stops it, leaving what already closed closed and the rest open.
  spex "A bulk close over unsaved work asks about each unsaved tab in turn",
    description:
      "One prompt per dirty tab, in tab order: Save and Discard carry on, Cancel stops",
    tags: [:tabs, :context_menu, :unsaved],
    fail_on_error_logs: false do
    scenario "Cancelling the first prompt closes nothing" do
      given_ "three tabs, two of them dirty", context do
        [a, b, c] = tabs_with_two_dirty()
        assert length(buffer_names()) == 3
        {:ok, Map.merge(context, %{a: a, b: b, c: c})}
      end

      when_ "we right-click the clean tab and choose Close Other Tabs", context do
        right_click_tab(context.a)
        assert menu_open?()
        click_menu_row(0)
        {:ok, context}
      end

      then_ "an Unsaved Changes prompt asks about the first dirty tab only", context do
        rendered = Query.rendered_text()

        assert String.contains?(rendered, "Unsaved Changes")
        assert String.contains?(rendered, asks_about("dirty-b.txt"))

        refute String.contains?(rendered, asks_about("dirty-c.txt")),
               "the prompt is about one tab; dirty-c.txt gets its own turn"

        assert length(buffer_names()) == 3,
               "nothing may close while the batch is still waiting on an answer"

        {:ok, context}
      end

      when_ "we cancel it", context do
        Probes.send_keys("escape", [])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "every tab is still open and no batch is left queued", context do
        refute Query.text_visible?("Unsaved Changes")
        assert length(buffer_names()) == 3, "Cancel must close nothing at all"

        assert root_state().pending_tab_context_close == [],
               "a cancelled batch must not stay queued in scene state"

        {:ok, context}
      end
    end

    scenario "Discarding each dirty tab in turn closes the whole batch" do
      given_ "three tabs, two of them dirty", context do
        [a, b, c] = tabs_with_two_dirty()
        {:ok, Map.merge(context, %{a: a, b: b, c: c})}
      end

      when_ "we right-click the clean tab, choose Close Other Tabs and discard", context do
        right_click_tab(context.a)
        assert menu_open?()
        click_menu_row(0)
        assert Query.text_visible?(asks_about("dirty-b.txt"))
        Probes.click_element("tab_context_close_prompt_btn_discard")
        Process.sleep(700)
        {:ok, context}
      end

      then_ "dirty-b.txt has closed and the prompt now asks about dirty-c.txt", context do
        assert Query.text_visible?(asks_about("dirty-c.txt"))
        assert buffer_names() == ["clean-a.txt", "dirty-c.txt"]
        {:ok, context}
      end

      when_ "we discard that one too", context do
        Probes.click_element("tab_context_close_prompt_btn_discard")
        Process.sleep(700)
        {:ok, context}
      end

      then_ "only the clicked tab is left", context do
        refute Query.text_visible?("Unsaved Changes")
        assert buffer_names() == ["clean-a.txt"]

        assert root_state().pending_tab_context_close == [],
               "the queue must be emptied by the answers, not left behind"

        {:ok, context}
      end

      then_ "cleanup", context do
        dismiss_everything()
        Quillex.TestHelpers.AppReset.reset!()
        {:ok, context}
      end
    end

    scenario "Close All: Save writes the file and carries on, Cancel stops the rest" do
      given_ "a clean tab, an edited file, then a dirty untitled tab", context do
        path = Path.join(System.tmp_dir!(), "ctx_batch_save.txt")
        File.write!(path, "on disk\n")
        [_clean, _dirty] = only_tabs(~w(clean-a.txt dirty-c.txt))
        :ok = Quillex.TestHelpers.FileOpener.open_file(path)
        Process.sleep(500)
        Probes.send_text("!")
        Process.sleep(300)

        [_, dirty_c, _file] = Quillex.Buffer.list()
        Quillex.Buffer.activate(dirty_c)
        Process.sleep(250)
        Probes.send_text("!")
        Process.sleep(300)

        assert buffer_names() == ["clean-a.txt", "dirty-c.txt", "ctx_batch_save.txt"]
        {:ok, Map.put(context, :path, path)}
      end

      when_ "we right-click the first tab and choose Close All Tabs", context do
        [a | _] = Quillex.Buffer.list()
        right_click_tab(a)
        assert menu_open?()
        click_menu_row(2)
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the clean tab has closed and the prompt asks about dirty-c.txt", context do
        assert Query.text_visible?(asks_about("dirty-c.txt"))
        assert buffer_names() == ["dirty-c.txt", "ctx_batch_save.txt"]
        {:ok, context}
      end

      when_ "we discard it, and Save the edited file at the next prompt", context do
        Probes.click_element("tab_context_close_prompt_btn_discard")
        Process.sleep(700)
        assert Query.text_visible?(asks_about("ctx_batch_save.txt"))
        Probes.click_element("tab_context_close_prompt_btn_save")
        Process.sleep(700)
        {:ok, context}
      end

      then_ "the edit is on disk and the editor is left with one fresh buffer", context do
        refute Query.text_visible?("Unsaved Changes")
        assert File.read!(context.path) == "!on disk\n"
        names = buffer_names()
        assert length(names) == 1, "Close All should end with one buffer, got #{inspect(names)}"
        refute hd(names) in ["clean-a.txt", "dirty-c.txt", "ctx_batch_save.txt"]
        {:ok, context}
      end

      then_ "cleanup", context do
        dismiss_everything()
        Quillex.TestHelpers.AppReset.reset!()
        File.rm(context.path)
        {:ok, context}
      end
    end

    scenario "Cancel part-way: the tabs already closed stay closed" do
      given_ "three tabs, two of them dirty", context do
        [a, b, c] = tabs_with_two_dirty()
        {:ok, Map.merge(context, %{a: a, b: b, c: c})}
      end

      when_ "we choose Close All Tabs, discard dirty-b.txt and cancel at dirty-c.txt", context do
        right_click_tab(context.a)
        assert menu_open?()
        click_menu_row(2)
        Process.sleep(400)
        assert Query.text_visible?(asks_about("dirty-b.txt"))
        Probes.click_element("tab_context_close_prompt_btn_discard")
        Process.sleep(700)
        assert Query.text_visible?(asks_about("dirty-c.txt"))
        Probes.click_element("tab_context_close_prompt_btn_cancel")
        Process.sleep(700)
        {:ok, context}
      end

      then_ "only dirty-c.txt is open, still dirty, and nothing is queued", context do
        refute Query.text_visible?("Unsaved Changes")
        assert buffer_names() == ["dirty-c.txt"]
        assert Enum.map(Quillex.Buffer.dirty_buffers(), & &1.name) == ["dirty-c.txt"]
        assert root_state().pending_tab_context_close == []
        {:ok, context}
      end

      then_ "cleanup", context do
        dismiss_everything()
        Quillex.TestHelpers.AppReset.reset!()
        {:ok, context}
      end
    end

    # Save on a tab with no file goes through Save As; the batch must wait
    # for the picker and pick up again once the file is written.
    scenario "Save on an untitled tab: Save As writes it, then the batch carries on" do
      given_ "three tabs, two of them dirty and never saved", context do
        [a, b, c] = tabs_with_two_dirty()
        path = Path.join(File.cwd!(), "ctx_batch_untitled.txt")
        File.rm(path)
        {:ok, Map.merge(context, %{a: a, b: b, c: c, path: path})}
      end

      when_ "we choose Close Other Tabs on the clean tab and Save dirty-b.txt", context do
        right_click_tab(context.a)
        assert menu_open?()
        click_menu_row(0)
        Process.sleep(400)
        assert Query.text_visible?(asks_about("dirty-b.txt"))
        Probes.click_element("tab_context_close_prompt_btn_save")
        Process.sleep(600)
        {:ok, context}
      end

      when_ "we name it in the Save As picker and press Enter", context do
        assert Query.text_visible?("File name:"), "Save As did not open"
        # The picker is up before its filename field has the keyboard.
        Process.sleep(600)
        Probes.send_keys("a", [:ctrl])
        Probes.send_text(Path.basename(context.path))
        Process.sleep(200)
        Probes.send_keys("enter", [])
        Process.sleep(900)
        {:ok, context}
      end

      then_ "the file is written, its tab closed, and the prompt asks about dirty-c.txt",
            context do
        assert File.read!(context.path) == "!dirty-b.txt"
        assert buffer_names() == ["clean-a.txt", "dirty-c.txt"]
        assert Query.text_visible?(asks_about("dirty-c.txt"))
        {:ok, context}
      end

      when_ "we discard that one", context do
        Probes.click_element("tab_context_close_prompt_btn_discard")
        Process.sleep(700)
        {:ok, context}
      end

      then_ "only the clean tab is left", context do
        refute Query.text_visible?("Unsaved Changes")
        assert buffer_names() == ["clean-a.txt"]
        {:ok, context}
      end

      then_ "cleanup", context do
        dismiss_everything()
        Quillex.TestHelpers.AppReset.reset!()
        File.rm(context.path)
        {:ok, context}
      end
    end
  end

  # B-004: a clean buffer whose file was deleted on disk is the only copy of
  # that text. Ctrl+W asks about it (spex 16, SPEX 7); a bulk close used to
  # count only dirty? and closed it without a word.
  spex "A bulk close counts a tab whose file was deleted on disk as unsaved",
    description: "Close Other Tabs must ask before dropping the only copy of a deleted file",
    tags: [:tabs, :context_menu, :unsaved, :regression],
    fail_on_error_logs: false do
    scenario "Close Other Tabs over a clean tab whose file vanished" do
      given_ "a clean tab whose file was then deleted, beside another tab", context do
        [a] = only_tabs(~w(clean-a.txt))
        path = Path.join(System.tmp_dir!(), "ctx_deleted_on_disk.txt")
        File.write!(path, "only copy")
        :ok = Quillex.TestHelpers.FileOpener.open_file(path)
        Process.sleep(500)
        File.rm!(path)
        assert wait_for_deleted("ctx_deleted_on_disk.txt"), "the poller never marked it deleted"
        {:ok, Map.merge(context, %{a: a, path: path})}
      end

      when_ "we right-click the other tab and choose Close Other Tabs", context do
        right_click_tab(context.a)
        assert menu_open?()
        click_menu_row(0)
        {:ok, context}
      end

      then_ "the Unsaved Changes prompt appears and nothing has closed", context do
        assert Query.text_visible?("Unsaved Changes")
        assert length(buffer_names()) == 2, "nothing may close before the answer"
        {:ok, context}
      end

      when_ "we cancel it", context do
        Probes.send_keys("escape", [])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the deleted file's buffer is still open", context do
        assert "ctx_deleted_on_disk.txt" in buffer_names()
        {:ok, context}
      end

      then_ "cleanup", context do
        dismiss_everything()
        Quillex.TestHelpers.AppReset.reset!()
        {:ok, context}
      end
    end
  end

  # The external-file poller runs every 500ms.
  defp wait_for_deleted(name, attempts \\ 30)
  defp wait_for_deleted(_name, 0), do: false

  defp wait_for_deleted(name, attempts) do
    if Enum.any?(Quillex.Buffer.list(), &(&1.name == name and &1.external_change == :deleted)) do
      true
    else
      Process.sleep(200)
      wait_for_deleted(name, attempts - 1)
    end
  end

  # One clean tab followed by two tabs made dirty through the editor, so the
  # dirty? flags are the real ones the close path reads back out of each
  # Buffer.Process.
  defp tabs_with_two_dirty do
    refs = only_tabs(~w(clean-a.txt dirty-b.txt dirty-c.txt))
    [_clean | dirty] = refs

    Enum.each(dirty, fn ref ->
      Quillex.Buffer.activate(ref)
      Process.sleep(250)
      Probes.send_text("!")
      Process.sleep(250)
    end)

    Process.sleep(300)
    assert Enum.map(Quillex.Buffer.dirty_buffers(), & &1.name) == ["dirty-b.txt", "dirty-c.txt"]
    refs
  end
end
