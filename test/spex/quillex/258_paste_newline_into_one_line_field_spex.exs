defmodule Quillex.PasteNewlineIntoOneLineFieldSpex do
  @moduledoc """
  QA B-345: a paste holding a newline into a one-line field (the Save As name
  box, the find bar) split the field into lines drawn on top of each other,
  with the caret on the hidden second line. The field now keeps the paste on
  its one line, the newline drawn as `␊` (as B-344 does for a name that
  holds one).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  # The same file-backed clipboard 30_clipboard_spex uses.
  @clipboard_file "/tmp/quillex_test_clipboard"

  defp drawn, do: ScriptInspector.extract_rendered_text()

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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      RealKeys.key(:key_esc)
      Process.sleep(100)
      RealKeys.key(:key_esc)
      AppReset.reset!()
    end)

    :ok
  end

  spex "A pasted newline keeps a one-line field on one line",
    tags: [:clipboard, :save_as, :search, :text_field, :keyboard, :regression] do
    scenario "Ctrl+V of `s345⏎zv` into the Save As name box, then a key typed" do
      given_ "Save As open on an untitled buffer", context do
        RealKeys.letter("n", [:ctrl])
        Probes.send_text("hi")
        RealKeys.letter("s", [:ctrl, :shift])

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?("File name:") end),
               "Ctrl+Shift+S did not open Save As"

        Process.sleep(400)
        {:ok, context}
      end

      when_ "a two-line text is pasted and X typed", context do
        File.write!(@clipboard_file, "s345\nzv")
        RealKeys.letter("v", [:ctrl])
        Process.sleep(200)
        Probes.send_text("X")
        {:ok, context}
      end

      then_ "the box draws one line, the X after the paste", context do
        assert wait_until(fn -> "s345␊zvX" in drawn() end),
               "the paste is not one line: " <>
                 inspect(Enum.filter(drawn(), &String.contains?(&1, ["s345", "zv"])))

        refute "s345" in drawn(), "the paste's first line is drawn on its own"

        RealKeys.key(:key_esc)

        assert wait_until(fn -> not ScriptInspector.rendered_text_contains?("File name:") end)
        {:ok, context}
      end
    end

    scenario "Ctrl+V of `q345⏎zv` into the find bar" do
      given_ "the find bar open with its query selected", context do
        RealKeys.letter("f", [:ctrl])
        Process.sleep(400)
        RealKeys.letter("a", [:ctrl])
        {:ok, context}
      end

      when_ "a two-line text is pasted", context do
        File.write!(@clipboard_file, "q345\nzv")
        RealKeys.letter("v", [:ctrl])
        {:ok, context}
      end

      then_ "the query is drawn on one line", context do
        assert wait_until(fn -> "q345␊zv" in drawn() end),
               "the paste is not one line: " <>
                 inspect(Enum.filter(drawn(), &String.contains?(&1, ["q345", "zv"])))

        refute "q345" in drawn(), "the paste's first line is drawn on its own"
        {:ok, context}
      end
    end
  end
end
