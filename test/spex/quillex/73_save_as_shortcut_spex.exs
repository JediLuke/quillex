defmodule Quillex.SaveAsShortcutSpex do
  @moduledoc """
  Ctrl+Shift+S opens Save As, as the File menu says it does.

  The menu printed "Save As… Ctrl+Shift+S", but the shortcut strings in
  `Quillex.Commands` are labels only: the editor's TextField binds a bare
  Ctrl+S and nothing bound the shifted chord, so pressing it did nothing at
  all (QA B-018). The chord is sent the way a keyboard sends it.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp active_lines do
    {:ok, buf} = Quillex.Buffer.fetch(root_state().active_buf)
    buf.lines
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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Ctrl+Shift+S opens Save As",
    description: "The advertised Save As shortcut works from the editor",
    tags: [:files, :save, :keyboard] do
    scenario "Ctrl+Shift+S in an untitled buffer with text" do
      given_ "an untitled buffer holding some text", context do
        RealKeys.letter("k", [])
        RealKeys.letter("e", [])
        RealKeys.letter("e", [])
        RealKeys.letter("p", [])
        assert wait_until(fn -> active_lines() == ["keep"] end), "typing never reached the buffer"
        refute root_state().show_file_picker
        {:ok, context}
      end

      when_ "we press Ctrl+Shift+S", context do
        RealKeys.letter("s", [:ctrl, :shift])
        {:ok, context}
      end

      then_ "the Save As picker opens and the text is untouched", context do
        assert wait_until(fn -> root_state().show_file_picker end),
               "Ctrl+Shift+S did not open the Save As picker"

        assert active_lines() == ["keep"]
        {:ok, context}
      end

      then_ "Escape closes it again", context do
        # The flag flips before the picker has drawn and taken focus.
        Process.sleep(600)
        Probes.send_keys("escape", [])
        assert wait_until(fn -> not root_state().show_file_picker end)
        AppReset.reset!()
        {:ok, context}
      end
    end
  end
end
