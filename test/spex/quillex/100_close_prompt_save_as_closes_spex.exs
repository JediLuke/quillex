defmodule Quillex.ClosePromptSaveAsClosesSpex do
  @moduledoc """
  Save on the Unsaved Changes prompt of an untitled buffer closes it once
  the Save As has written the file, as Sublime does (QA Q-001's answer).

  Save on that prompt opens the Save As picker for an untitled buffer
  (it has nowhere to write yet). The buffer used to stay open after the
  picker wrote it, so the close the user asked for never happened. It must
  still stay open when the picker is cancelled, and a later, ordinary Save
  As must not close it: the close belongs to that one prompt only.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  @closed_name "close_prompt_saved.txt"
  @kept_name "close_prompt_kept.txt"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      AppReset.reset!()
      File.rm(Path.join(File.cwd!(), @closed_name))
      File.rm(Path.join(File.cwd!(), @kept_name))
    end)

    :ok
  end

  defp wait_until(fun, attempts \\ 30)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  # One clean, empty buffer and, beside it, a new untitled one holding
  # `text`, made with the real Ctrl+N and typed into.
  defp clean_buffer_and_edited_untitled!(text) do
    {:ok, keep} = Quillex.Buffer.new()

    for ref <- Quillex.Buffer.list(),
        ref.uuid != keep.uuid,
        do: :ok = Quillex.Buffer.close(ref, :discard)

    Process.sleep(300)
    RealKeys.letter("n", [:ctrl])
    assert wait_until(fn -> length(Quillex.Buffer.list()) == 2 end), "Ctrl+N made no buffer"
    Process.sleep(300)
    Probes.send_text(text)
    assert wait_until(fn -> edited_lines(keep) == [text] end), "the text did not reach the buffer"
    keep
  end

  # The lines of the one buffer that is not `keep`.
  defp edited_lines(keep) do
    [ref] = Enum.reject(Quillex.Buffer.list(), &(&1.uuid == keep.uuid))
    {:ok, buf} = Quillex.Buffer.fetch(ref)
    buf.lines
  end

  defp save_as_named(name) do
    assert wait_until(fn -> Query.text_visible?("Cancel") end), "Save As did not open"
    # The picker is up before its filename field has the keyboard.
    Process.sleep(600)
    RealKeys.letter("a", [:ctrl])
    Probes.send_text(name)
    Process.sleep(200)
    Probes.send_keys("enter", [])
  end

  spex "Close prompt Save on an untitled buffer closes it after Save As",
    description: "Ctrl+W, Save, a name: the file is written and the tab goes",
    tags: [:unsaved_close_prompt, :save_as, :untitled, :qa] do
    scenario "Ctrl+W on an edited untitled buffer, click Save, name it" do
      given_ "a clean buffer and an edited untitled one", context do
        keep = clean_buffer_and_edited_untitled!("only copy")
        {:ok, Map.put(context, :keep, keep)}
      end

      when_ "we press Ctrl+W, click Save and save it under a new name", context do
        RealKeys.letter("w", [:ctrl])
        assert wait_until(fn -> Query.text_visible?("Unsaved Changes") end)
        Probes.click_element("unsaved_prompt_btn_save")
        save_as_named(@closed_name)
        {:ok, context}
      end

      then_ "the file holds the text and only the clean buffer is left", context do
        path = Path.join(File.cwd!(), @closed_name)
        assert wait_until(fn -> File.exists?(path) end), "Save As wrote nothing"
        assert File.read!(path) == "only copy"

        assert wait_until(fn ->
                 Enum.map(Quillex.Buffer.list(), & &1.uuid) == [context.keep.uuid]
               end),
               "still open: #{inspect(Enum.map(Quillex.Buffer.list(), & &1.name))}"

        {:ok, context}
      end
    end

    scenario "Esc on the picker keeps the buffer, and a later Save As does not close it" do
      given_ "a clean buffer and an edited untitled one", context do
        keep = clean_buffer_and_edited_untitled!("still here")
        {:ok, Map.put(context, :keep, keep)}
      end

      when_ "we press Ctrl+W, Enter (Save), then Esc on the picker", context do
        RealKeys.letter("w", [:ctrl])
        assert wait_until(fn -> Query.text_visible?("Unsaved Changes") end)
        Probes.send_keys("enter", [])
        assert wait_until(fn -> Query.text_visible?("Cancel") end), "Save As did not open"
        Process.sleep(600)
        Probes.send_keys("escape", [])
        {:ok, context}
      end

      then_ "both buffers are still open, the edited one unchanged", context do
        assert wait_until(fn -> not Query.text_visible?("Cancel") end), "the picker stayed up"
        assert length(Quillex.Buffer.list()) == 2
        assert edited_lines(context.keep) == ["still here"]
        {:ok, context}
      end

      when_ "we then Save As with Ctrl+Shift+S", context do
        RealKeys.letter("s", [:ctrl, :shift])
        save_as_named(@kept_name)
        {:ok, context}
      end

      then_ "the file is written and the buffer stays open under its name", context do
        path = Path.join(File.cwd!(), @kept_name)
        assert wait_until(fn -> File.exists?(path) end), "Save As wrote nothing"
        assert File.read!(path) == "still here"
        Process.sleep(500)

        assert Enum.map(Quillex.Buffer.list(), & &1.name) |> Enum.sort() ==
                 Enum.sort([context.keep.name, @kept_name])

        {:ok, context}
      end
    end
  end
end
