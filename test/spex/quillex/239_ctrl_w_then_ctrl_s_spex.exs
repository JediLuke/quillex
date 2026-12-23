defmodule Quillex.CtrlWThenCtrlSSpex do
  @moduledoc """
  Ctrl+S pressed right after Ctrl+W, before the editor has caught up with
  the close, must not report a failed save. The save named the tab that had
  just closed and said "Save failed: unknown POSIX error: not_found" in red
  (QA B-320).
  """
  use SexySpex
  @moduletag timeout: 60_000

  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys}

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "Ctrl+S right after Ctrl+W",
    description: "Ctrl+W and Ctrl+S in one burst",
    tags: [:tabs, :save, :keyboard, :regression] do
    scenario "the save does not fail on the tab that closed" do
      given_ "two clean tabs, the new one active", context do
        {:ok, _} = Quillex.Buffer.new(%{})
        assert wait_until(fn -> length(Quillex.Buffer.list()) == 2 end)
        Process.sleep(500)
        %{uuid: uuid} = Quillex.Buffer.active()
        {:ok, Map.put(context, :uuid, uuid)}
      end

      when_ "Ctrl+W, then Ctrl+S before the tab bar has redrawn", context do
        RealKeys.taps(:key_w, 1, [:ctrl])
        RealKeys.taps(:key_s, 1, [:ctrl])
        {:ok, context}
      end

      then_ "the tab closed, and no save failure is shown", context do
        assert wait_until(fn ->
                 context.uuid not in Enum.map(Quillex.Buffer.list(), & &1.uuid)
               end),
               "Ctrl+W did not close the active tab"

        refute wait_until(fn -> Query.text_visible?("Save failed") end, 20),
               "a save failure was shown: Ctrl+S saved the tab Ctrl+W had just closed"

        {:ok, context}
      end
    end
  end
end
