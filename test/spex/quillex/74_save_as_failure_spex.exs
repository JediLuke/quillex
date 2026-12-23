defmodule Quillex.SaveAsFailureSpex do
  @moduledoc """
  A Save As that cannot write says so, and hands the keyboard back.

  Saving onto a read-only file fails with `:eacces`. Ctrl+S and the close
  prompt already report "Save failed: …", but Save As only logged a
  warning: the picker closed as if the save had worked, nothing was written,
  no message appeared, and the editor was left without focus, so the next
  keystrokes went nowhere (QA B-020).

  The picker starts in the working directory and its box takes a bare name,
  so the read-only target is made there and removed afterwards.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  @target "save_as_readonly_target.txt"

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp active_buf do
    {:ok, buf} = Quillex.Buffer.fetch(root_state().active_buf)
    buf
  end

  defp status_message, do: Quillex.RadixCache.ViewStore.get_state().status_message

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

    # A failed run must not leave a read-only file in the checkout.
    on_exit(fn ->
      path = Path.join(File.cwd!(), @target)
      File.chmod(path, 0o644)
      File.rm(path)
    end)

    :ok
  end

  spex "Save As onto a read-only file reports the failure",
    description: "A failed Save As is not silent and does not strand the keyboard",
    tags: [:files, :save_as, :readonly, :regression] do
    scenario "Save As an untitled buffer onto a mode-444 file" do
      given_ "an untitled buffer with text and a read-only file in the picker's folder",
             context do
        path = Path.join(File.cwd!(), @target)
        File.write!(path, "original\n")
        File.chmod!(path, 0o444)

        # An earlier spex's "Save failed" may still be on screen.
        Quillex.RadixCache.ViewStore.show_status("spex 74", :info)
        assert wait_until(fn -> status_message() == "spex 74" end)

        # A fresh untitled buffer: `AppReset.reset!` keeps whichever buffer an
        # earlier file left active, and after 90 that one has a path (QA B-210).
        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active_buf().ref.path == nil and active_buf().lines == [""] end)

        Enum.each(~w(s e c r e t), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active_buf().lines == ["secret"] end)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "we press Ctrl+Shift+S, type the read-only file's name and press Enter",
            context do
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> root_state().show_file_picker end)
        # The flag flips before the picker has drawn and taken focus.
        Process.sleep(600)
        Probes.send_keys("a", [:ctrl])
        Process.sleep(50)
        Probes.send_keys("backspace", [])
        Process.sleep(50)
        Probes.send_text(@target)
        Process.sleep(200)
        Probes.send_keys("enter", [])

        # The target exists, so Save As asks first (B-021); replacing it is
        # what fails.
        assert wait_until(fn -> root_state().show_save_replace_prompt end)
        Process.sleep(300)
        Probes.click_element("save_replace_prompt_btn_discard")
        {:ok, context}
      end

      then_ "the status bar says the save failed", context do
        assert wait_until(fn ->
                 msg = status_message()
                 # In words, not an Erlang atom (QA B-008: "Save failed: :eacces").
                 is_binary(msg) and msg =~ "Save failed: permission denied"
               end),
               "no failure message; status is #{inspect(status_message())}"

        {:ok, context}
      end

      then_ "nothing was written and the buffer keeps its edits", context do
        assert File.read!(context.path) == "original\n"
        buf = active_buf()
        assert buf.lines == ["secret"]
        assert buf.ref.dirty?
        assert buf.ref.path == nil
        {:ok, context}
      end

      then_ "the next keystroke still lands in the buffer", context do
        RealKeys.letter("x", [])

        assert wait_until(fn -> active_buf().lines == ["secretx"] end),
               "typing after the failed Save As went nowhere: #{inspect(active_buf().lines)}"

        {:ok, context}
      end

      then_ "cleanup", context do
        File.chmod!(context.path, 0o644)
        File.rm!(context.path)
        AppReset.reset!()
        {:ok, context}
      end
    end
  end
end
