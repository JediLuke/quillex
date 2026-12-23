defmodule Quillex.FindBarPassesSaveAndGotoSpex do
  @moduledoc """
  Phase 144: Ctrl+S and Ctrl+G still work while the find bar has the keyboard.

  The bar's fields are TextFields, which turn Ctrl+S and Ctrl+G into
  `:save_requested` / `:goto_line_requested` events for their parent: the
  bar. The bar dropped both, so with the find bar focused Ctrl+S saved
  nothing and Ctrl+G opened nothing (QA B-155). Sublime saves the file and
  opens Go to Line from its find panel.
  """
  use SexySpex

  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  setup_all do
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    Process.sleep(2000)
    AppReset.reset!()
    :ok
  end

  spex "Ctrl+S and Ctrl+G typed in the find bar act on the document",
    tags: [:phase_144, :search, :save, :keyboard] do
    scenario "Ctrl+S in the find bar saves the file" do
      given_ "an edited file with the find bar open and focused", context do
        path = Path.join(System.tmp_dir!(), "quillex_b155.txt")
        File.write!(path, "alpha\n")
        :ok = Quillex.TestHelpers.FileOpener.open_file(path)
        Process.sleep(1000)

        RealKeys.letter("q", [])
        RealKeys.letter("f", [:ctrl])
        Process.sleep(600)

        {:ok, snapshot} = Quillex.Buffer.fetch(buffer_ref(path))

        assert snapshot.lines == ["qalpha", ""],
               "the edit did not land: #{inspect(snapshot.lines)}"

        assert snapshot.ref.dirty?
        {:ok, Map.put(context, :path, path)}
      end

      when_ "Ctrl+S is pressed", context do
        RealKeys.letter("s", [:ctrl])
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the file on disk has the edit and the buffer is clean", context do
        assert File.read!(context.path) == "qalpha\n", "Ctrl+S in the find bar saved nothing"
        {:ok, snapshot} = Quillex.Buffer.fetch(buffer_ref(context.path))
        refute snapshot.ref.dirty?
        {:ok, context}
      end
    end

    scenario "Ctrl+G in the find bar opens Go to Line" do
      given_ "the find bar is open and focused", context do
        RealKeys.key(:key_esc)
        Process.sleep(300)
        RealKeys.letter("f", [:ctrl])
        Process.sleep(600)
        refute "Go to Line" in ScriptInspector.extract_rendered_text()
        {:ok, context}
      end

      when_ "Ctrl+G is pressed", context do
        RealKeys.letter("g", [:ctrl])
        {:ok, context}
      end

      then_ "the Go to Line box is shown", context do
        assert wait_until(fn -> "Go to Line" in ScriptInspector.extract_rendered_text() end),
               "Ctrl+G in the find bar opened nothing"

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end

  defp buffer_ref(path) do
    name = Path.basename(path)
    Enum.find(Quillex.Buffer.list(), &(&1.name == name))
  end

  defp wait_until(fun, tries \\ 20) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, tries - 1)
    end
  end
end
