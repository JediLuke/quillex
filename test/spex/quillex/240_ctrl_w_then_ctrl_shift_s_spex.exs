defmodule Quillex.CtrlWThenCtrlShiftSSpex do
  @moduledoc """
  Ctrl+Shift+S pressed right after Ctrl+W, before the editor has caught up
  with the close, must not open a Save As for the tab that has just closed.
  It did: the dialog was bound to the closed tab, and its Save onto a name
  that already existed crashed the editor's root scene (QA B-321).
  """
  use SexySpex
  @moduletag timeout: 60_000

  alias ScenicMcp.{Probes, Query}
  alias Quillex.TestHelpers.{AppReset, RealKeys}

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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "Ctrl+Shift+S right after Ctrl+W",
    description: "Ctrl+W and Ctrl+Shift+S in one burst",
    tags: [:tabs, :save_as, :keyboard, :regression] do
    scenario "no Save As opens for the tab that closed" do
      given_ "two clean tabs, the new one active", context do
        {:ok, _} = Quillex.Buffer.new(%{})
        assert wait_until(fn -> length(Quillex.Buffer.list()) == 2 end)
        Process.sleep(500)
        %{uuid: uuid} = Quillex.Buffer.active()
        {:ok, Map.put(context, :uuid, uuid)}
      end

      when_ "Ctrl+W, then Ctrl+Shift+S before the tab bar has redrawn", context do
        RealKeys.taps(:key_w, 1, [:ctrl])
        RealKeys.taps(:key_s, 1, [:ctrl, :shift])
        {:ok, context}
      end

      then_ "the tab closed, and no Save As is open for it", context do
        assert wait_until(fn ->
                 context.uuid not in Enum.map(Quillex.Buffer.list(), & &1.uuid)
               end),
               "Ctrl+W did not close the active tab"

        # The editor may have caught up between the two chords. The one that
        # opens then is for the tab that is left, as it should be.
        if wait_until(fn -> Query.text_visible?("File name:") end, 15) do
          %{save_as_buf: %{uuid: saving}} =
            :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

          assert saving != context.uuid, "a Save As opened for the tab Ctrl+W had just closed"
          Probes.send_keys("escape", [])
          assert wait_until(fn -> not Query.text_visible?("File name:") end)
        end

        {:ok, context}
      end

      then_ "typing goes into the tab that is left", context do
        Probes.send_text("ok")

        assert wait_until(fn -> active_lines() == ["ok"] end),
               "typed text did not reach the remaining tab: #{inspect(active_lines())}"

        {:ok, context}
      end
    end
  end
end
