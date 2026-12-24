defmodule Quillex.Commands do
  @moduledoc """
  Single registry for user-visible commands, shortcuts, menus, and help text.

  One entry buys three things: the menu row, the shortcut printed beside it,
  and the line in Help → Keyboard Shortcuts. Registering a command is therefore
  the whole of "can a user find this without being told?" — the question item 8
  of the 1.0 roadmap asks of every feature.

  `menu:` says which menu a command belongs in, or `nil` for the ones that are
  keyboard-only *by nature*. Cursor movement is the clear case: nobody reaches
  for a menu to move one word left, and thirteen rows of it would bury the
  commands people do reach for. Those still appear in the shortcut reference —
  which is the point. A binding absent from this file is invisible: not in a
  menu, not in the reference, discoverable only by guessing.

  `section:` groups the reference; `shortcut_lines/0` prints those headings.
  """

  @commands [
    %{
      id: :new,
      label: "New Buffer",
      shortcut: "Mod+N",
      menu: :file,
      description: "Create a new unsaved text buffer."
    },
    %{
      id: :open,
      label: "Open File…",
      shortcut: "Mod+O",
      menu: :file,
      description: "Choose a text file to open in a new tab."
    },
    %{
      id: :save,
      label: "Save",
      shortcut: "Mod+S",
      menu: :file,
      description: "Write the active buffer to its current file."
    },
    %{
      id: :save_as,
      label: "Save As…",
      shortcut: "Mod+Shift+S",
      menu: :file,
      description: "Write the active buffer to a new file path."
    },
    %{
      id: :close,
      label: "Close Buffer",
      shortcut: "Mod+W",
      menu: :file,
      description: "Close the active tab, prompting if it has unsaved changes."
    },
    %{
      id: :undo,
      label: "Undo",
      shortcut: "Mod+Z",
      menu: :edit,
      description: "Undo the most recent editing action."
    },
    %{
      id: :redo,
      label: "Redo",
      shortcut: "Mod+Shift+Z",
      # Further bindings, listed on their own lines in the shortcut reference.
      also: ["Mod+Y"],
      menu: :edit,
      description: "Reapply the most recently undone action."
    },
    %{
      id: :cut,
      label: "Cut",
      shortcut: "Mod+X",
      menu: :edit,
      description: "Remove the selection and copy it to the clipboard."
    },
    %{
      id: :copy,
      label: "Copy",
      shortcut: "Mod+C",
      menu: :edit,
      description: "Copy the selected text to the clipboard."
    },
    %{
      id: :paste,
      label: "Paste",
      shortcut: "Mod+V",
      menu: :edit,
      description: "Insert clipboard text at the cursor."
    },
    %{
      id: :select_all,
      label: "Select All",
      shortcut: "Mod+A",
      menu: :edit,
      description: "Select the entire contents of the active buffer."
    },
    %{
      id: :delete_line,
      label: "Delete Line",
      shortcut: "Mod+D",
      menu: :edit,
      description: "Remove the line the cursor is on."
    },
    %{
      id: :find,
      label: "Find",
      shortcut: "Mod+F",
      menu: :edit,
      description: "Search within the active buffer."
    },
    %{
      id: :find_replace,
      label: "Find & Replace",
      shortcut: "Mod+H",
      menu: :edit,
      description: "Search for text and replace matching occurrences."
    },
    %{
      id: :find_in_project,
      label: "Find in Project",
      shortcut: "Mod+Shift+F",
      menu: :edit,
      description: "Search every file under the project root; results open in the sidebar."
    },
    %{
      id: :replace_in_project,
      label: "Replace in Project",
      shortcut: "Mod+Shift+H",
      menu: :edit,
      description: "Search the project and replace every match across its files."
    },
    %{
      id: :find_next,
      label: "Find Next",
      shortcut: "F3",
      menu: :edit,
      description: "Move to the next search match."
    },
    %{
      id: :replace_all,
      label: "Replace All",
      shortcut: "Mod+Alt+Enter",
      menu: nil,
      section: "Finding",
      description: "In the find bar's replace row: replace every match."
    },
    %{
      id: :search_filename,
      label: "Search Filename…",
      shortcut: "Mod+P",
      menu: :edit,
      description: "Find a file by name and open it."
    },
    %{
      id: :goto_line,
      label: "Go to Line…",
      shortcut: "Mod+G",
      menu: :edit,
      section: "Moving around",
      description: "Jump the cursor to a line number."
    },
    %{
      id: :toggle_fold,
      section: "Folding",
      label: "Toggle Fold",
      shortcut: "Mod+Alt+[",
      menu: :view,
      description: "Fold or unfold the code block containing the cursor."
    },
    %{
      id: :unfold_all,
      section: "Folding",
      label: "Unfold All",
      shortcut: "Mod+Alt+]",
      menu: :view,
      description: "Expand every folded code block in the active buffer."
    },
    # ── Version Control ─────────────────────────────────────────────────────
    #
    # Only the first is live outside the mode.
    %{
      id: :vcs_compare,
      label: "Compare Changes",
      shortcut: "Mod+Shift+G",
      menu: :vcs,
      description: "List the files that differ from another version, or go back to editing."
    },
    %{
      id: :vcs_next_change,
      label: "Next Change",
      shortcut: "Alt+Down",
      menu: :vcs,
      description: "Move to the next change in the file."
    },
    %{
      id: :vcs_previous_change,
      label: "Previous Change",
      shortcut: "Alt+Up",
      menu: :vcs,
      description: "Move to the previous change in the file."
    },
    %{
      id: :vcs_next_file,
      label: "Next Changed File",
      shortcut: "Alt+PageDown",
      menu: :vcs,
      description: "Open the next file in the list of changes."
    },
    %{
      id: :vcs_previous_file,
      label: "Previous Changed File",
      shortcut: "Alt+PageUp",
      menu: :vcs,
      description: "Open the previous file in the list of changes."
    },
    # V as in viewed.
    %{
      id: :vcs_reviewed,
      label: "Reviewed",
      shortcut: "Mod+Alt+V",
      menu: :vcs,
      description:
        "Tick the file on show as reviewed. The tick goes by itself when the file changes."
    },
    %{
      id: :vcs_next_unreviewed,
      label: "Next Unreviewed File",
      shortcut: "Mod+Alt+N",
      menu: :vcs,
      description: "Open the next file that is not ticked, or has changed since it was."
    },
    %{
      id: :vcs_blame,
      label: "Blame",
      shortcut: "Mod+Alt+B",
      menu: :vcs,
      description: "Show who last changed each line, beside the text the caret is in."
    },
    # O as in open, P as in previous.
    %{
      id: :vcs_open_commit,
      label: "Show This Line's Commit",
      shortcut: "Mod+Alt+O",
      menu: :vcs,
      description:
        "With Blame on, compare the commit the caret's line is from with the one before."
    },
    %{
      id: :vcs_blame_before,
      label: "Blame Before This Commit",
      shortcut: "Mod+Alt+P",
      menu: :vcs,
      description: "Show that commit, and blame the text as it was before it."
    },
    %{
      id: :vcs_back,
      label: "Back From Commit",
      shortcut: nil,
      menu: :vcs,
      description: "Compare what was compared before the commit was shown."
    },
    %{
      id: :vcs_bisect,
      label: "Bisect…",
      shortcut: nil,
      menu: :vcs,
      description:
        "Find the commit that broke something, in a copy of the repository beside it: " <>
          "your files stay as they are."
    },
    %{
      id: :vcs_bisect_good,
      label: "Good: It Works Here",
      shortcut: "Mod+Alt+G",
      menu: :vcs,
      description: "Of the commit a bisect is at: it is not broken yet."
    },
    %{
      id: :vcs_bisect_bad,
      label: "Bad: It Is Broken Here",
      shortcut: "Mod+Alt+X",
      menu: :vcs,
      description: "Of the commit a bisect is at: it is broken already."
    },
    %{
      id: :vcs_bisect_skip,
      label: "Skip This Commit",
      shortcut: "Mod+Alt+J",
      menu: :vcs,
      description: "Of the commit a bisect is at: it cannot be judged."
    },
    %{
      id: :vcs_bisect_undo,
      label: "Undo Last Answer",
      shortcut: "Mod+Alt+Z",
      menu: :vcs,
      description: "Take back the last answer in a bisect."
    },
    %{
      id: :vcs_revert_change,
      label: "Revert This Change",
      shortcut: "Mod+Alt+R",
      menu: :vcs,
      description: "Put the base's text back for the change the caret is in. Undo takes it back."
    },
    # Alt with a letter types a character on a Mac, and Mod with one is taken; so
    # these are beside Revert, with both. Not D for Discard: on a Mac that hides
    # the Dock.
    %{
      id: :vcs_stage,
      label: "Stage Change",
      shortcut: "Mod+Alt+S",
      menu: :vcs,
      description: "Stage the change the caret is in, or the selected lines, for the next commit."
    },
    %{
      id: :vcs_unstage,
      label: "Unstage Change",
      shortcut: "Mod+Alt+U",
      menu: :vcs,
      description:
        "Take the change the caret is in, or the selected lines, out of what is staged."
    },
    %{
      id: :vcs_discard,
      label: "Discard Change…",
      shortcut: "Mod+Alt+K",
      menu: :vcs,
      description: "Put back what was there before the change the caret is in. It asks first."
    },
    %{
      id: :vcs_undo_discard,
      label: "Undo Discard",
      shortcut: nil,
      menu: :vcs,
      description: "Put back what the last discard took away."
    },
    %{
      id: :vcs_commit,
      label: "Commit…",
      shortcut: "Mod+Alt+C",
      menu: :vcs,
      description: "Go to the message for the next commit, in the comparison with HEAD."
    },
    %{
      id: :vcs_other_side,
      label: "Other Side",
      shortcut: "F6",
      menu: :vcs,
      description: "Move between the two sides of the comparison."
    },
    %{
      id: :vcs_refresh,
      label: "Refresh",
      shortcut: "F5",
      menu: :vcs,
      description: "Compare again now."
    },
    %{
      id: :shortcuts,
      label: "Keyboard Shortcuts",
      shortcut: nil,
      menu: :help,
      description: "Show the complete keyboard shortcut reference."
    },

    # ── Keyboard-only, by nature ────────────────────────────────────────────
    #
    # Movement and indentation. These have no menu row on purpose — nobody
    # opens a menu to move one word left — but they were invisible before,
    # because a binding that is not registered here appears nowhere at all.
    %{
      id: :word_left,
      label: "Move to Previous Word",
      shortcut: "Mod+Left",
      menu: nil,
      section: "Moving around",
      description: "Move the cursor to the start of the previous word."
    },
    %{
      id: :word_right,
      label: "Move to Next Word",
      shortcut: "Mod+Right",
      menu: nil,
      section: "Moving around",
      description: "Move the cursor to the start of the next word."
    },
    %{
      id: :line_start,
      label: "Start of Line",
      shortcut: "Home",
      menu: nil,
      section: "Moving around",
      description: "Move the cursor to the first column of the current line."
    },
    %{
      id: :line_end,
      label: "End of Line",
      shortcut: "End",
      menu: nil,
      section: "Moving around",
      description: "Move the cursor past the last character of the current line."
    },
    %{
      id: :doc_start,
      label: "Start of Document",
      shortcut: "Mod+Home",
      menu: nil,
      section: "Moving around",
      description: "Move the cursor to the very beginning of the buffer."
    },
    %{
      id: :doc_end,
      label: "End of Document",
      shortcut: "Mod+End",
      menu: nil,
      section: "Moving around",
      description: "Move the cursor to the very end of the buffer."
    },
    %{
      id: :page_up,
      label: "Page Up",
      shortcut: "PageUp",
      menu: nil,
      section: "Moving around",
      description: "Move the cursor up by one screenful."
    },
    %{
      id: :page_down,
      label: "Page Down",
      shortcut: "PageDown",
      menu: nil,
      section: "Moving around",
      description: "Move the cursor down by one screenful."
    },
    %{
      id: :extend_selection,
      label: "Extend Selection",
      shortcut: "Shift+Move",
      menu: nil,
      section: "Selecting",
      description:
        "Hold Shift while moving the cursor — arrows, Home, End, and the " <>
          "document start/end shortcuts — to select as you go."
    },
    %{
      id: :delete_prev_word,
      label: "Delete Previous Word",
      shortcut: "Mod+Backspace",
      menu: nil,
      section: "Editing",
      description: "Remove the word before the cursor."
    },
    %{
      id: :delete_next_word,
      label: "Delete Next Word",
      shortcut: "Mod+Delete",
      menu: nil,
      section: "Editing",
      description: "Remove the word after the cursor."
    },
    %{
      id: :indent,
      label: "Indent",
      shortcut: "Tab",
      menu: nil,
      section: "Editing",
      description: "Insert one indentation unit at the cursor."
    },
    %{
      id: :unindent,
      label: "Unindent",
      shortcut: "Shift+Tab",
      menu: nil,
      section: "Editing",
      description: "Remove one indentation unit from the start of the line."
    },
    %{
      id: :zoom_in,
      label: "Zoom In",
      shortcut: "Mod++",
      menu: nil,
      section: "Interface",
      description: "Scale the application chrome up, leaving the editor text alone."
    },
    %{
      id: :zoom_out,
      label: "Zoom Out",
      shortcut: "Mod+-",
      menu: nil,
      section: "Interface",
      description: "Scale the application chrome down, leaving the editor text alone."
    },
    %{
      id: :zoom_reset,
      label: "Reset Zoom",
      shortcut: "Mod+0",
      menu: nil,
      section: "Interface",
      description: "Return the application chrome to its normal size."
    },
    %{
      id: :dismiss,
      label: "Dismiss",
      shortcut: "Escape",
      menu: nil,
      section: "Interface",
      description: "Close the find bar, a dialog, or an open menu."
    }
  ]

  def all, do: @commands

  def fetch!(id) do
    Enum.find(@commands, &(&1.id == id)) ||
      raise ArgumentError, "unknown command #{inspect(id)}"
  end

  @doc """
  The row as it appears in a menu, with its shortcut spelled for this keyboard.

  The shortcut is rendered here rather than stored rendered, so that changing
  the modifier setting changes every menu at once — see `Quillex.Shortcuts`.
  """
  def menu_label(id) do
    command = fetch!(id)

    case Quillex.Shortcuts.render(command.shortcut) do
      nil -> command.label
      shortcut -> "#{command.label} (#{shortcut})"
    end
  end

  @doc "A command's shortcut, spelled for this keyboard. `nil` if it has none."
  def shortcut(id), do: fetch!(id) |> Map.fetch!(:shortcut) |> Quillex.Shortcuts.render()

  @sections [
    "File",
    "Editing",
    "Finding",
    "Moving around",
    "Selecting",
    "Folding",
    "Version Control",
    "Interface"
  ]

  @doc """
  The reference shown by Help → Keyboard Shortcuts, grouped under headings.

  Commands with no `section:` are grouped by the menu they live in, so the
  reference reads in the same order as the menu bar and a user can find a
  shortcut where they would look for the command.
  """
  def shortcut_lines do
    @commands
    |> Enum.reject(&is_nil(&1.shortcut))
    |> Enum.group_by(&section/1)
    |> Enum.sort_by(fn {section, _} -> Enum.find_index(@sections, &(&1 == section)) end)
    |> Enum.flat_map(fn {section, commands} ->
      [section] ++
        Enum.flat_map(commands, fn command ->
          for shortcut <- [command.shortcut | Map.get(command, :also, [])] do
            "  #{String.pad_trailing(Quillex.Shortcuts.render(shortcut), 16)}#{command.label}"
          end
        end)
    end)
  end

  @doc "The reference's section headings, in the order they are printed."
  def sections, do: @sections

  defp section(%{section: section}) when is_binary(section), do: section
  defp section(%{menu: :file}), do: "File"

  defp section(%{menu: :edit, id: id})
       when id in [
              :find,
              :find_replace,
              :find_next,
              :find_in_project,
              :replace_in_project,
              :search_filename
            ],
       do: "Finding"

  defp section(%{menu: :edit}), do: "Editing"
  defp section(%{menu: :view}), do: "Interface"
  defp section(%{menu: :vcs}), do: "Version Control"
  defp section(_command), do: "Interface"
end
