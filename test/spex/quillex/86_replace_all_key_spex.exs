defmodule Quillex.ReplaceAllKeySpex do
  @moduledoc """
  The find bar's Replace All has a keyboard route: Ctrl+Alt+Enter.

  Replace All was mouse-only: Tab cycles the two fields, Enter in the
  replacement replaces one match, and Ctrl+Alt+Enter, the key Sublime and
  VS Code use, did nothing (QA B-034). It now works from either field while
  the replace row is open, with the main Enter or the keypad's.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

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

  # Opens a fresh file holding "abc abc abc" and its replace bar, query "b".
  defp open_replace_bar do
    path =
      Path.join(
        System.tmp_dir!(),
        "quillex_replace_all_key_spex_#{System.unique_integer([:positive])}.txt"
      )

    File.write!(path, "abc abc abc")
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
    RealKeys.letter("b", [])
    Process.sleep(300)
    path
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Ctrl+Alt+Enter is Replace All in the find bar",
    description: "Replace All without the mouse, from either field",
    tags: [:search, :replace, :keyboard] do
    scenario "From the replacement field, with the main Enter" do
      given_ "a replace bar searching for b, with x typed as the replacement", context do
        path = open_replace_bar()
        RealKeys.key(:key_tab)
        Process.sleep(300)
        RealKeys.letter("x", [])
        Process.sleep(300)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "the user presses Ctrl+Alt+Enter", context do
        RealKeys.chord(:key_enter, [:ctrl, :alt])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "every match is replaced, once", context do
        assert wait_until(fn -> lines(context.path) == ["axc axc axc"] end),
               "Replace All did not run: #{inspect(lines(context.path))}"

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end

    scenario "From the query field, with the keypad's Enter" do
      given_ "a replace bar with x typed as the replacement, the query focused again",
             context do
        path = open_replace_bar()
        RealKeys.key(:key_tab)
        Process.sleep(300)
        RealKeys.letter("x", [])
        Process.sleep(300)
        RealKeys.key(:key_tab)
        Process.sleep(300)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "the user presses Ctrl+Alt+Keypad Enter", context do
        RealKeys.chord(:key_kpenter, [:ctrl, :alt])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "every match is replaced", context do
        assert wait_until(fn -> lines(context.path) == ["axc axc axc"] end),
               "Replace All did not run: #{inspect(lines(context.path))}"

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
