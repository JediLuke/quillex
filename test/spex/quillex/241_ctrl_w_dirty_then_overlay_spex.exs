defmodule Quillex.CtrlWDirtyThenOverlaySpex do
  @moduledoc """
  Ctrl+W on a tab with unsaved changes raises the Unsaved Changes prompt.
  A shortcut pressed right behind it, before the prompt has taken the
  keyboard, must not open the find bar or the project search over the
  prompt. It did: Ctrl+F drew the find bar above the scrim and typing went
  into it, and Ctrl+Shift+F hid the prompt altogether while it still waited
  for an answer (QA B-323).
  """
  use SexySpex
  @moduletag timeout: 60_000

  alias ScenicMcp.{Probes, Query}
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp active_lines do
    {:ok, buf} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    buf.lines
  end

  # The find bar's "n/m" match count: drawn only while the bar is open.
  defp find_bar_count do
    Enum.find(ScriptInspector.extract_rendered_text(), &Regex.match?(~r/^\d+\/\d+$/, &1))
  end

  defp dirty_tab do
    AppReset.reset!()
    {:ok, _} = Quillex.Buffer.new(%{})
    assert wait_until(fn -> length(Quillex.Buffer.list()) == 2 end)
    Process.sleep(500)
    Probes.send_text("abc")
    assert wait_until(fn -> active_lines() == ["abc"] end)
    %{uuid: uuid} = Quillex.Buffer.active()
    uuid
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "A shortcut right behind Ctrl+W on a dirty tab",
    description: "Ctrl+W and Ctrl+F (or Ctrl+Shift+F) in one burst",
    tags: [:tabs, :close_prompt, :search, :keyboard, :regression] do
    scenario "Ctrl+F does not open the find bar over the prompt" do
      given_ "a tab with unsaved text", context do
        {:ok, Map.put(context, :uuid, dirty_tab())}
      end

      when_ "Ctrl+W, then Ctrl+F at once, then a letter", context do
        RealKeys.taps(:key_w, 1, [:ctrl])
        RealKeys.taps(:key_f, 1, [:ctrl])
        Process.sleep(800)
        Probes.send_text("b")
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the prompt is up, and no find bar took the letter", context do
        assert Query.text_visible?("Unsaved Changes"), "the Unsaved Changes prompt is not drawn"

        assert find_bar_count() == nil,
               "the find bar opened over the prompt (count #{inspect(find_bar_count())})"

        {:ok, context}
      end

      then_ "Esc cancels the prompt and the tab keeps its text", context do
        RealKeys.key(:key_esc)
        assert wait_until(fn -> not Query.text_visible?("Unsaved Changes") end)
        assert context.uuid in Enum.map(Quillex.Buffer.list(), & &1.uuid)
        assert active_lines() == ["abc"]
        {:ok, context}
      end
    end

    scenario "Ctrl+Shift+F does not hide the prompt behind the project search" do
      given_ "a tab with unsaved text", context do
        {:ok, Map.put(context, :uuid, dirty_tab())}
      end

      when_ "Ctrl+W, then Ctrl+Shift+F at once", context do
        RealKeys.taps(:key_w, 1, [:ctrl])
        RealKeys.taps(:key_f, 1, [:ctrl, :shift])
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the prompt is still drawn, and the project search is not open", context do
        assert Query.text_visible?("Unsaved Changes"),
               "the prompt is waiting for an answer but is not drawn"

        refute Query.text_visible?("SEARCH"), "the project search opened over the prompt"
        {:ok, context}
      end

      then_ "Esc cancels the prompt and the tab keeps its text", context do
        RealKeys.key(:key_esc)
        assert wait_until(fn -> not Query.text_visible?("Unsaved Changes") end)
        assert context.uuid in Enum.map(Quillex.Buffer.list(), & &1.uuid)
        assert active_lines() == ["abc"]
        {:ok, context}
      end
    end
  end
end
