defmodule Quillex.CrlfRoundTripSpex do
  @moduledoc """
  A CRLF file is edited as plain lines and saved back as CRLF.

  Quillex used to keep each line's `\\r` in the buffer as an invisible last
  character: End, or a click past the end of a line, put the caret after it,
  so a typed letter was saved as `one\\rZ\\n`, and a line made with Enter was
  saved LF-only (QA B-014). The line ending is now found on load (the file's
  first one), stripped from the lines, and written back on save, so pure CRLF
  and pure LF files survive an edit-and-undo-and-save byte for byte.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  defp buffer_for(path) do
    Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))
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

  # Writes `content` to a fresh temp file, opens it, and waits for its tab.
  defp open_fixture(content) do
    path =
      Path.join(
        System.tmp_dir!(),
        "quillex_crlf_spex_#{System.unique_integer([:positive])}.txt"
      )

    File.write!(path, content)
    :ok = Quillex.TestHelpers.FileOpener.open_file(path)

    on_exit(fn ->
      case buffer_for(path) do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

      File.rm(path)
    end)

    name = Path.basename(path)

    assert wait_until(fn -> name in SemanticHelpers.get_tab_labels() end),
           "the file never got a tab"

    Process.sleep(300)
    path
  end

  defp lines(path) do
    {:ok, %{lines: lines}} = Quillex.Buffer.fetch(buffer_for(path))
    lines
  end

  defp save_and_wait(path) do
    RealKeys.letter("s", [:ctrl])
    assert wait_until(fn -> not buffer_for(path).dirty? end), "Ctrl+S never saved"
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "CRLF files keep their line endings",
    description: "End, a click past the end and Enter all respect CRLF",
    tags: [:files, :save, :line_endings] do
    scenario "End, a letter, Enter and a new line in a CRLF file" do
      given_ "an open CRLF file", context do
        path = open_fixture("one\r\ntwo\r\n")

        assert lines(path) == ["one", "two", ""],
               "the buffer holds the line endings' \\r: #{inspect(lines(path))}"

        {:ok, Map.put(context, :path, path)}
      end

      when_ "the user goes to the end of line 1, types, adds a line and saves", context do
        RealKeys.chord(:key_home, [:ctrl])
        RealKeys.key(:key_end)
        RealKeys.letter("z", [:shift])
        RealKeys.key(:key_enter)
        RealKeys.letter("n", [])
        Process.sleep(300)
        save_and_wait(context.path)
        {:ok, context}
      end

      then_ "the letter sits before the line ending and every line ends CRLF", context do
        assert lines(context.path) == ["oneZ", "n", "two", ""]
        assert File.read!(context.path) == "oneZ\r\nn\r\ntwo\r\n"
        {:ok, context}
      end
    end

    scenario "A click past the end of a CRLF line" do
      given_ "an open CRLF file", context do
        {:ok, Map.put(context, :path, open_fixture("one\r\ntwo\r\n"))}
      end

      when_ "the user clicks far right of line 1, types and saves", context do
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 400), trunc(fy + 16))
        Process.sleep(300)
        RealKeys.letter("q", [])
        Process.sleep(300)
        save_and_wait(context.path)
        {:ok, context}
      end

      then_ "the letter landed before the line ending", context do
        assert File.read!(context.path) == "oneq\r\ntwo\r\n"
        {:ok, context}
      end
    end

    scenario "Pure CRLF and pure LF files round-trip byte for byte" do
      given_ "a CRLF file and an LF file, both without a final newline", context do
        crlf = "alpha\r\n\r\n  beta\tgamma\r\nlast"
        lf = "alpha\n\n  beta\tgamma\nlast"
        {:ok, Map.merge(context, %{crlf: crlf, lf: lf})}
      end

      when_ "each is opened, edited, saved, the edit taken back and saved again", context do
        for content <- [context.crlf, context.lf] do
          path = open_fixture(content)
          RealKeys.chord(:key_home, [:ctrl])
          RealKeys.key(:key_end)
          RealKeys.letter("x", [])
          Process.sleep(300)
          save_and_wait(path)
          RealKeys.key(:key_backspace)
          Process.sleep(300)
          save_and_wait(path)
          {content, File.read!(path)}
        end
        |> then(&{:ok, Map.put(context, :results, &1)})
      end

      then_ "both files hold exactly their original bytes", context do
        for {content, on_disk} <- context.results do
          assert on_disk == content, "#{inspect(content)} came back as #{inspect(on_disk)}"
        end

        {:ok, context}
      end
    end
  end
end
