defmodule Quillex.ReplaceWithAPastedLineBreakSpex do
  @moduledoc """
  A line break pasted into the find bar's replacement is a line break in the
  document (QA B-072).

  It went INSIDE one line of the buffer: Replace All of `zz` with a pasted
  `a⏎b` left two lines whose text held a `\\n`, drawn on top of each other,
  with the caret and Up/Down off, and a CRLF file saved a bare LF in the
  middle. Keyboard all the way: Ctrl+H, the query, Tab, Ctrl+V,
  Ctrl+Alt+Enter, Esc, Ctrl+S; the buffer and the bytes on disk are checked.
  One Replace (Enter) had its own splice and the same fault (QA B-272).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  # The test environment's clipboard is this file (config/test.exs).
  @clipboard "/tmp/quillex_test_clipboard"

  defp buffer_for(path) do
    Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))
  end

  defp lines(path) do
    {:ok, %{lines: lines}} = Quillex.Buffer.fetch(buffer_for(path))
    lines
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

  # Opens a fresh CRLF file holding zz twice, and its replace bar on zz.
  defp open_replace_bar do
    path =
      Path.join(
        System.tmp_dir!(),
        "quillex_b072_spex_#{System.os_time(:microsecond)}.txt"
      )

    File.write!(path, "one zz two\r\nthree zz\r\n")
    :ok = Quillex.TestHelpers.FileOpener.open_file(path)

    on_exit(fn ->
      case buffer_for(path) do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

      File.rm(path)
    end)

    assert wait_until(fn -> Path.basename(path) in SemanticHelpers.get_tab_labels() end),
           "the file never got a tab"

    Process.sleep(300)
    RealKeys.letter("h", [:ctrl])
    Process.sleep(400)
    RealKeys.letter("z", [])
    RealKeys.letter("z", [])
    Process.sleep(300)
    path
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "A pasted line break in the replacement starts a new line",
    description: "Replace All with a two-line replacement keeps one line per line, CRLF kept",
    tags: [:search, :replace, :clipboard, :keyboard, :crlf, :regression] do
    scenario "Replace All in a CRLF file with a pasted a⏎b" do
      given_ "a CRLF file with zz twice, its replace bar searching zz", context do
        {:ok, Map.put(context, :path, open_replace_bar())}
      end

      when_ "a⏎b is pasted as the replacement and Ctrl+Alt+Enter pressed", context do
        File.write!(@clipboard, "a\nb")
        RealKeys.key(:key_tab)
        Process.sleep(300)
        RealKeys.letter("v", [:ctrl])
        Process.sleep(300)
        RealKeys.chord(:key_enter, [:ctrl, :alt])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "each break is a new line of the document", context do
        expected = ["one a", "b two", "three a", "b", ""]

        assert wait_until(fn -> lines(context.path) == expected end),
               "the replacement went in as: #{inspect(lines(context.path))}"

        {:ok, context}
      end

      when_ "the find bar is closed and the file saved", context do
        RealKeys.key(:key_esc)
        Process.sleep(300)
        RealKeys.letter("s", [:ctrl])
        {:ok, context}
      end

      then_ "every line on disk ends CRLF, the new ones too", context do
        expected = "one a\r\nb two\r\nthree a\r\nb\r\n"

        assert wait_until(fn -> File.read!(context.path) == expected end),
               "saved as: #{inspect(File.read!(context.path))}"

        {:ok, context}
      end
    end

    scenario "One Replace (Enter) with a pasted a⏎b" do
      given_ "the same file and replace bar", context do
        {:ok, Map.put(context, :path, open_replace_bar())}
      end

      when_ "a⏎b is pasted as the replacement and Enter pressed once", context do
        File.write!(@clipboard, "a\r\nb")
        RealKeys.key(:key_tab)
        Process.sleep(300)
        RealKeys.letter("v", [:ctrl])
        Process.sleep(300)
        RealKeys.key(:key_enter)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the first match is two lines, the second untouched", context do
        expected = ["one a", "b two", "three zz", ""]

        assert wait_until(fn -> lines(context.path) == expected end),
               "the replacement went in as: #{inspect(lines(context.path))}"

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
