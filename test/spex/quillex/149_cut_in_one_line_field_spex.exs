defmodule Quillex.CutInOneLineFieldSpex do
  @moduledoc """
  Ctrl+X in a one-line field changes what the field holds, for everyone
  reading it (QA B-159).

  A cut emptied the field on screen but told nobody: the find bar kept
  searching for the old query (`wo` shown, `world` highlighted), and the
  Save As picker's Save button wrote the name from before the cut.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      AppReset.reset!()
      Enum.each(~w(bcut bcutold), &File.rm(Path.join(File.cwd!(), &1)))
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

  defp active_buf do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot
  end

  defp type(text), do: text |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))

  defp cut_last(n) do
    Enum.each(1..n, fn _ -> RealKeys.shift(:key_left) end)
    RealKeys.letter("x", [:ctrl])
    Process.sleep(400)
  end

  spex "Ctrl+X in a one-line field reaches whoever reads the field",
    description: "A cut re-runs the find bar's search and renames the Save As target",
    tags: [:clipboard, :search, :save_as, :text_field, :qa] do
    scenario "Cut the end of the find bar's query" do
      given_ "a document `hello world wow` searched for `world`", context do
        assert wait_until(fn -> active_buf().lines == [""] end)
        type("hello")
        RealKeys.key(:key_space, " ")
        type("world")
        RealKeys.key(:key_space, " ")
        type("wow")
        assert wait_until(fn -> active_buf().lines == ["hello world wow"] end)
        RealKeys.letter("f", [:ctrl])
        Process.sleep(500)
        type("world")
        assert wait_until(fn -> active_buf().search.query == "world" end)
        {:ok, context}
      end

      when_ "we select `rld` with Shift+Left and press Ctrl+X", context do
        cut_last(3)
        {:ok, context}
      end

      then_ "the search is for `wo`: two matches, not the old `world`", context do
        assert wait_until(fn -> active_buf().search.query == "wo" end),
               "the cut did not reach the search: still #{inspect(active_buf().search)}"

        assert length(active_buf().search.matches) == 2
        RealKeys.key(:key_esc)
        {:ok, context}
      end
    end

    scenario "Cut the end of the Save As name, then click Save" do
      given_ "a new buffer's Save As picker with the name `bcutold` typed", context do
        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active_buf().ref.path == nil and active_buf().lines == [""] end)
        RealKeys.letter("k", [])
        assert wait_until(fn -> active_buf().lines == ["k"] end)
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("Cancel") end), "Save As did not open"
        Process.sleep(600)
        RealKeys.letter("a", [:ctrl])
        type("bcutold")
        Process.sleep(200)
        {:ok, context}
      end

      when_ "we cut `old` with Shift+Left and Ctrl+X, then click Save", context do
        cut_last(3)
        Probes.click_element("save_button")
        {:ok, context}
      end

      then_ "the file is saved as `bcut`, the name the box shows", context do
        assert wait_until(fn -> active_buf().ref.path != nil end), "nothing was saved"

        assert Path.basename(active_buf().ref.path) == "bcut",
               "saved as #{inspect(active_buf().ref.path)}, the name from before the cut"

        refute File.exists?(Path.join(File.cwd!(), "bcutold"))
        {:ok, context}
      end
    end
  end
end
