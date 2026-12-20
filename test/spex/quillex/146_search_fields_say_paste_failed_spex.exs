defmodule Quillex.SearchFieldsSayPasteFailedSpex do
  @moduledoc """
  Phase 146: a paste the search fields refuse says so, as the document does.

  Bytes on the clipboard that are not UTF-8 are refused (QA B-073), and in
  the document Ctrl+V says "Paste failed: the clipboard does not hold UTF-8
  text". In the find bar and the project search pane the same Ctrl+V did
  nothing and said nothing (QA B-074): their fields reported the refusal to
  the bar or the pane, which dropped it.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.{Probes, Query}
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  @words "Paste failed: the clipboard does not hold UTF-8 text"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Ctrl+V of bytes that are not UTF-8 into a search field says why nothing was pasted",
    tags: [:phase_146, :search, :project_search, :clipboard, :keyboard] do
    scenario "the find bar's query" do
      given_ "the find bar open and a clipboard holding invalid UTF-8", context do
        # The test environment's clipboard is this file (config/test.exs).
        File.write!("/tmp/quillex_test_clipboard", <<"caf", 0xE9, " ", 0xFF, 0xFE>>)
        RealKeys.letter("f", [:ctrl])
        Process.sleep(600)
        refute Query.text_visible?(@words)
        {:ok, context}
      end

      when_ "Ctrl+V is pressed", context do
        RealKeys.letter("v", [:ctrl])
        {:ok, context}
      end

      then_ "the status line says the paste failed, and why", context do
        assert wait_until(fn -> Query.text_visible?(@words) end),
               "the find bar refused the paste silently; text: " <>
                 inspect(Enum.filter(ScriptInspector.extract_rendered_text(), &(&1 =~ "failed")))

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end

    scenario "the project search pane's query" do
      given_ "the search pane open, its query focused, the last message gone", context do
        File.write!("/tmp/quillex_test_clipboard", <<"caf", 0xE9, " ", 0xFF, 0xFE>>)

        assert wait_until(fn -> not Query.text_visible?(@words) end),
               "setup: the find bar's message never cleared"

        RealKeys.letter("f", [:ctrl, :shift])
        Process.sleep(800)
        Probes.click_element("search_pane_field_query")
        Process.sleep(300)
        {:ok, context}
      end

      when_ "Ctrl+V is pressed", context do
        RealKeys.letter("v", [:ctrl])
        {:ok, context}
      end

      then_ "the status line says the paste failed, and why", context do
        assert wait_until(fn -> Query.text_visible?(@words) end),
               "the search pane refused the paste silently; text: " <>
                 inspect(Enum.filter(ScriptInspector.extract_rendered_text(), &(&1 =~ "failed")))

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end

  defp wait_until(fun, attempts \\ 120) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end
end
