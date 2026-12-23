defmodule Quillex.ResetTurnsFindOptionsOffSpex do
  @moduledoc """
  The test reset turns the find bar's Match Case and Regex off.

  Both options outlive the bar, as in Sublime Text. They lived only in the
  root scene, so `AppReset` could not reach them: a spex that left Regex on
  made the next file's plain find match a pattern (QA Q-008; 51 → 53 once).
  They now live in the view store, and the reset goes through it.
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

  # Opens a fresh file holding `content` and its replace bar (Ctrl+H).
  defp open_replace_bar(content) do
    path =
      Path.join(
        System.tmp_dir!(),
        "quillex_reset_find_options_spex_#{System.unique_integer([:positive])}.txt"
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

    assert wait_until(fn -> Path.basename(path) in SemanticHelpers.get_tab_labels() end),
           "the file never got a tab"

    Process.sleep(300)
    RealKeys.letter("h", [:ctrl])
    Process.sleep(600)
    path
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "The test reset turns the find options off",
    description: "Regex left on by one spex does not reach the next",
    tags: [:search, :regex, :reset] do
    scenario "Regex on, the bar closed, then the reset" do
      given_ "Regex switched on in the replace bar, and the bar closed", context do
        open_replace_bar("x")
        Probes.click_element("regex_toggle")
        Process.sleep(500)
        RealKeys.key(:key_esc)
        Process.sleep(400)
        {:ok, context}
      end

      when_ "the editor is reset and a file 'abc a.c' is opened in the replace bar",
            context do
        AppReset.reset!()
        {:ok, Map.put(context, :path, open_replace_bar("abc a.c"))}
      end

      then_ "a.c replaced everywhere is the literal text, not a pattern", context do
        RealKeys.letter("a", [:ctrl])
        Process.sleep(200)
        Probes.send_text("a.c")
        Process.sleep(300)
        RealKeys.key(:key_tab)
        Process.sleep(300)
        Probes.send_text("X")
        Process.sleep(300)
        RealKeys.chord(:key_enter, [:ctrl, :alt])

        assert wait_until(fn -> lines(context.path) == ["abc X"] end),
               "Regex survived the reset: got #{inspect(lines(context.path))}"

        RealKeys.key(:key_esc)
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
