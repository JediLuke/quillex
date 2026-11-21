defmodule Quillex.CommandsTest do
  use ExUnit.Case, async: true

  test "menu labels and shortcuts are generated from one registry" do
    assert Quillex.Commands.menu_label(:undo) == "Undo (Ctrl+Z)"
    assert Quillex.Commands.menu_label(:redo) == "Redo (Ctrl+Shift+Z)"
    assert Enum.any?(Quillex.Commands.shortcut_lines(), &String.contains?(&1, "Toggle Fold"))
    # Redo has a second binding, listed on its own line (QA Q-007).
    assert "  #{String.pad_trailing("Ctrl+Y", 16)}Redo" in Quillex.Commands.shortcut_lines()
    # The find bar's Replace All has a key, and Help says so (QA B-034).
    assert "  #{String.pad_trailing("Ctrl+Alt+Enter", 16)}Replace All" in Quillex.Commands.shortcut_lines()
    assert Enum.uniq_by(Quillex.Commands.all(), & &1.id) == Quillex.Commands.all()
  end
end
