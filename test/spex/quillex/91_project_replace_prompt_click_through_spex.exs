defmodule Quillex.ProjectReplacePromptClickThroughSpex do
  @moduledoc """
  Clicking a button on the project Replace All prompt does not also click
  the document under it.

  Before, the editor heard every click in the window: Cancel (or Replace
  All) on the prompt also put the caret where the button was, on the last
  line of the open document (QA B-050, a sibling of B-038).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.SemanticHelpers

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  defp wait_until(fun, attempts \\ 20)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  defp caret do
    ref = Enum.find(Quillex.Buffer.list(), &(&1.name == "caret.txt"))
    {:ok, buf} = Quillex.Buffer.fetch(ref)
    buf.cursor
  end

  spex "The project Replace All prompt keeps its clicks",
    description: "Cancel on the prompt leaves the document's caret where it was",
    tags: [:project_search, :dialogs, :mouse, :regression] do
    scenario "Cancel is clicked over the document" do
      given_ "a three-line document, caret at {1, 1}, and Replace in Project open", context do
        {:ok, _} = Quillex.Buffer.new(%{name: "caret.txt", data: ["one", "two", "three"]})
        {:ok, _} = SemanticHelpers.wait_for_tab("caret.txt")
        {:ok, _} = SemanticHelpers.click_tab_by_label("caret.txt")
        {:ok, _} = SemanticHelpers.wait_for_tab_selected("caret.txt")
        assert caret() == {1, 1}

        Probes.click_element("icon_menu_edit")
        Process.sleep(300)
        Probes.click_element("icon_menu_edit_replace_in_project")
        Process.sleep(600)
        {:ok, context}
      end

      when_ "we click Replace All, then the prompt's Cancel", context do
        Probes.click_element("search_pane_replace_all")

        assert wait_until(fn ->
                 Query.text_visible?("Replace All") and Query.text_visible?("Cancel")
               end),
               "the Replace All prompt did not open"

        Process.sleep(300)
        Probes.click_element("project_replace_prompt_btn_cancel")
        assert wait_until(fn -> not Query.text_visible?("Cancel") end), "the prompt did not close"
        Process.sleep(300)
        {:ok, context}
      end

      then_ "the caret has not moved", context do
        assert caret() == {1, 1},
               "the Cancel click reached the document: caret at #{inspect(caret())}"

        {:ok, context}
      end
    end
  end
end
