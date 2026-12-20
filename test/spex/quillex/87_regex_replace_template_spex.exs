defmodule Quillex.RegexReplaceTemplateSpex do
  @moduledoc """
  With Regex on, the find bar's replacement is a template.

  `$1` and `\\1` stand for a capture group, `$0` for the whole match and `$$`
  for a literal `$`, as in Sublime Text. They were written in literally:
  `(\\w)=(\\d)` replaced with `$2:$1` gave `$2:$1, $2:$1` (QA Q-009). With
  Regex off the replacement stays literal.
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
        "quillex_regex_replace_spex_#{System.unique_integer([:positive])}.txt"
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

  # Query (over whatever Ctrl+H seeded), then Tab to the replacement;
  # symbols go in as codepoints.
  defp fill(query, replacement) do
    RealKeys.letter("a", [:ctrl])
    Process.sleep(200)
    Probes.send_text(query)
    Process.sleep(300)
    RealKeys.key(:key_tab)
    Process.sleep(300)
    Probes.send_text(replacement)
    Process.sleep(300)
  end

  defp replace_all do
    RealKeys.chord(:key_enter, [:ctrl, :alt])
    Process.sleep(500)
  end

  defp close_bar do
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Regex replacement templates in the find bar",
    description: "$n, \\n, $0 and $$ with Regex on; literal with it off",
    tags: [:search, :replace, :regex] do
    scenario "Regex on: groups swap, $0 is the match, $$ is a dollar" do
      given_ "a file 'a=1, b=2' and the replace bar with Regex switched on", context do
        path = open_replace_bar("a=1, b=2")
        Probes.click_element("regex_toggle")
        Process.sleep(500)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "the user replaces (\\w)=(\\d) with $2\\1[$0]$$ everywhere", context do
        fill("(\\w)=(\\d)", "$2\\1[$0]$$")
        replace_all()
        {:ok, context}
      end

      then_ "each match is rewritten from its own captures", context do
        assert wait_until(fn -> lines(context.path) == ["1a[a=1]$, 2b[b=2]$"] end),
               "got #{inspect(lines(context.path))}"

        # Leave Regex off for the spex that follow: the option outlives the bar.
        Probes.click_element("regex_toggle")
        Process.sleep(400)
        close_bar()
        {:ok, context}
      end
    end

    # QA B-178: a lazy pattern matches nothing first at each place, and its
    # real match there is only found on the retry. Replace All did nothing
    # (each `x` failed to re-match) and said nothing.
    scenario "Regex on: a pattern that prefers an empty match replaces its real matches too" do
      given_ "a file 'axxb' and the replace bar with Regex switched on", context do
        path = open_replace_bar("axxb")
        Probes.click_element("regex_toggle")
        Process.sleep(500)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "the user replaces x*? with - everywhere", context do
        fill("x*?", "-")
        replace_all()
        {:ok, context}
      end

      then_ "every match is replaced, the x's and the empty ones, as Regex.replace does",
            context do
        assert wait_until(fn -> lines(context.path) == ["-a-----b-"] end),
               "got #{inspect(lines(context.path))}"

        Probes.click_element("regex_toggle")
        Process.sleep(400)
        close_bar()
        {:ok, context}
      end
    end

    scenario "Regex off: the replacement is literal" do
      given_ "a file 'a=1' and the replace bar, Regex off", context do
        {:ok, Map.put(context, :path, open_replace_bar("a=1"))}
      end

      when_ "the user replaces a=1 with $0\\1$$ everywhere", context do
        fill("a=1", "$0\\1$$")
        replace_all()
        {:ok, context}
      end

      then_ "the text goes in exactly as typed", context do
        assert wait_until(fn -> lines(context.path) == ["$0\\1$$"] end),
               "got #{inspect(lines(context.path))}"

        close_bar()
        {:ok, context}
      end
    end

    # QA B-045: the query field spanned the toggles, so a click on Regex also
    # clicked the query: the seeded, selected word lost its selection and the
    # typed pattern was appended to it.
    scenario "a toggle click keeps the seeded query selected" do
      given_ "a file 'a=1, b=2' and the replace bar seeded with the word under the caret",
             context do
        {:ok, Map.put(context, :path, open_replace_bar("a=1, b=2"))}
      end

      when_ "the user clicks Regex, types a pattern over the seed, and replaces all", context do
        Probes.click_element("regex_toggle")
        Process.sleep(500)
        Probes.send_text("(\\w)=(\\d)")
        Process.sleep(300)
        RealKeys.key(:key_tab)
        Process.sleep(300)
        Probes.send_text("$2:$1")
        Process.sleep(300)
        replace_all()
        {:ok, context}
      end

      then_ "the typed pattern replaced the seed, so every pair is swapped", context do
        assert wait_until(fn -> lines(context.path) == ["1:a, 2:b"] end),
               "got #{inspect(lines(context.path))}"

        Probes.click_element("regex_toggle")
        Process.sleep(400)
        close_bar()
        {:ok, context}
      end
    end
  end
end
