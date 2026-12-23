defmodule Quillex.SaveAsReplacePromptSpex do
  @moduledoc """
  Save As onto another file that already exists asks "Replace it?" first.

  Before, typing an existing file's name into the Save As box and pressing
  Enter overwrote it at once: no prompt, no message (QA B-021). The user's
  answer (Q-006): ask with Replace / Cancel; Esc is Cancel; Cancel goes back
  to the picker with the typed name kept; no prompt for the buffer's own
  file. Enter takes the prompt's default, Cancel (Q-002).

  The picker starts in the working directory and its box takes a bare name,
  so the target is made there and removed afterwards.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  @target "save_as_replace_target.txt"

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp active_buf do
    {:ok, buf} = Quillex.Buffer.fetch(root_state().active_buf)
    buf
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

    on_exit(fn ->
      File.rm(Path.join(File.cwd!(), @target))
      AppReset.reset!()
    end)

    :ok
  end

  spex "Save As onto an existing file asks before replacing it",
    description: "Replace? with Cancel/Esc back to the picker, Replace writes",
    tags: [:files, :save_as, :data_loss, :regression] do
    scenario "Save As an untitled buffer onto an existing file" do
      given_ "an untitled buffer with text and an existing file in the picker's folder",
             context do
        path = Path.join(File.cwd!(), @target)
        File.write!(path, "original\n")

        # A fresh untitled buffer: earlier files can leave a file buffer active.
        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active_buf().ref.path == nil and active_buf().lines == [""] end)

        Enum.each(~w(s e c r e t), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active_buf().lines == ["secret"] end)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "we press Ctrl+Shift+S, type the existing file's name and press Enter",
            context do
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> root_state().show_file_picker end)
        Process.sleep(600)
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text(@target)
        Process.sleep(200)
        Probes.send_keys("enter", [])
        {:ok, context}
      end

      then_ "Replace? is asked and nothing is written yet", context do
        assert wait_until(fn -> root_state().show_save_replace_prompt end),
               "no Replace? prompt: the picker saved straight over the file"

        assert File.read!(context.path) == "original\n"
        assert active_buf().ref.path == nil
        {:ok, context}
      end

      when_ "Esc answers the prompt", context do
        Probes.send_keys("escape", [])
        {:ok, context}
      end

      then_ "the picker is back, still holding the typed name", context do
        assert wait_until(fn ->
                 not root_state().show_save_replace_prompt and root_state().show_file_picker
               end),
               "Esc did not return to the picker"

        Process.sleep(400)
        assert File.read!(context.path) == "original\n"

        # The name is kept: Enter alone asks about the same file again.
        Probes.send_keys("enter", [])

        assert wait_until(fn -> root_state().show_save_replace_prompt end),
               "Enter in the returned picker did not ask about #{@target} again"

        assert File.read!(context.path) == "original\n"
        {:ok, context}
      end

      when_ "Enter answers the prompt: its default is Cancel (Q-002)", context do
        Process.sleep(300)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the picker is back again and the file untouched", context do
        assert wait_until(fn ->
                 not root_state().show_save_replace_prompt and root_state().show_file_picker
               end),
               "Enter on the Replace? prompt did not cancel it"

        Process.sleep(400)
        assert File.read!(context.path) == "original\n"

        Probes.send_keys("enter", [])

        assert wait_until(fn -> root_state().show_save_replace_prompt end),
               "Enter in the returned picker did not ask about #{@target} again"

        {:ok, context}
      end

      when_ "Replace is clicked", context do
        Process.sleep(300)
        Probes.click_element("save_replace_prompt_btn_discard")
        {:ok, context}
      end

      then_ "the file is written and the tab takes its name", context do
        assert wait_until(fn -> File.read!(context.path) == "secret" end),
               "Replace did not write: #{inspect(File.read!(context.path))}"

        assert wait_until(fn -> active_buf().ref.path == context.path end)
        refute root_state().show_save_replace_prompt
        {:ok, context}
      end

      when_ "Save As is used again onto the buffer's own file", context do
        RealKeys.letter("x", [])
        assert wait_until(fn -> active_buf().lines == ["secretx"] end)
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> root_state().show_file_picker end)
        Process.sleep(600)
        Probes.send_keys("enter", [])
        {:ok, context}
      end

      then_ "it just saves: no prompt for its own file", context do
        assert wait_until(fn -> File.read!(context.path) == "secretx" end),
               "own-file Save As did not save; prompt shown? #{root_state().show_save_replace_prompt}"

        refute root_state().show_save_replace_prompt
        {:ok, context}
      end
    end
  end
end
