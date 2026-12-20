# DRAFT for test/spex/quillex/152_preview_edit_race_spex.exs (shift 20261017-025501).
# NOT run: written while the full spex run held the app. Before trusting it, run it on the
# UNFIXED code: it must go red ("LICENSE was closed…"). If the no-gap burst never loses the
# edit, B-167 is not reachable at input speed: say so in the entry instead of keeping this.
defmodule Quillex.PreviewEditRaceSpex do
  @moduledoc """
  A preview tab that has been typed into is kept when the next quick open
  takes the slot, however soon after the typing that comes (QA B-167). The
  slot used to decide from the root scene's cached copy of the buffer, which
  learns that the buffer is dirty one message hop after the keystroke.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias ScenicMcp.Tools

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

  defp open_paths, do: Enum.map(Quillex.Buffer.list(), & &1.path)

  defp active_path do
    case Quillex.Buffer.active() do
      nil -> nil
      ref -> ref.path
    end
  end

  defp quick_open(letters) do
    RealKeys.letter("p", [:ctrl])
    Process.sleep(400)

    letters
    |> String.graphemes()
    |> Enum.each(fn ch ->
      RealKeys.letter(ch, [])
      Process.sleep(30)
    end)

    Process.sleep(400)
    RealKeys.key(:key_enter)
    Process.sleep(600)
  end

  # One keystroke into the document, then Ctrl+P, a name and Enter, sent
  # back to back with no gaps: the events a fast typist's keyboard queues.
  defp type_then_quick_open(letters) do
    typed = [{:key, {:key_z, 1, []}}, {:codepoint, {"z", []}}, {:key, {:key_z, 0, []}}]

    ctrl_p = [
      {:key, {:key_leftctrl, 1, []}},
      {:key, {:key_p, 1, [:ctrl]}},
      {:key, {:key_p, 0, [:ctrl]}},
      {:key, {:key_leftctrl, 0, [:ctrl]}}
    ]

    name = letters |> String.graphemes() |> Enum.map(&{:codepoint, {&1, []}})
    enter = [{:key, {:key_enter, 1, []}}, {:key, {:key_enter, 0, []}}]

    Enum.each(typed ++ ctrl_p ++ name ++ enter, &({:ok, :sent} = Tools.send_input(&1)))
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "A preview typed into, then replaced at once",
    description: "Ctrl+P LICENSE (the preview), type z and Ctrl+P README with no pause: LICENSE stays",
    tags: [:tabs, :preview_tab, :search_filename, :keyboard, :race] do
    scenario "the edited preview survives the next quick open" do
      given_ "LICENSE open in the preview slot", context do
        license = Path.join(File.cwd!(), "LICENSE")
        readme = Path.join(File.cwd!(), "README.md")

        on_exit(fn ->
          for buf <- Quillex.Buffer.list(), buf.path in [license, readme] do
            Quillex.Buffer.close(buf, :discard)
          end
        end)

        quick_open("license")
        assert wait_until(fn -> active_path() == license end)
        {:ok, Map.merge(context, %{license: license, readme: readme})}
      end

      when_ "z is typed and Ctrl+P README follows with no gaps", context do
        type_then_quick_open("readme")
        assert wait_until(fn -> active_path() == context.readme end)
        {:ok, context}
      end

      then_ "LICENSE is still open, dirty, with the z in it", context do
        assert context.license in open_paths(),
               "LICENSE was closed by the next quick open, and the typed z with it: #{inspect(open_paths())}"

        ref = Enum.find(Quillex.Buffer.list(), &(&1.path == context.license))
        {:ok, snapshot} = Quillex.Buffer.fetch(ref)
        assert snapshot.ref.dirty?
        assert String.starts_with?(hd(snapshot.lines), "z")
        {:ok, context}
      end
    end
  end
end
