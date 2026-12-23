defmodule Quillex.QuickOpenKeepsOpenTabSpex do
  @moduledoc """
  Ctrl+P (and a project search result) opens into the reusable preview
  tab, which the next one replaces. A file that is ALREADY open in an
  ordinary tab must only be switched to: it used to take the preview slot,
  so the next Ctrl+P closed a tab the user had opened themselves (QA B-088).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.FileOpener
  alias Quillex.TestHelpers.RealKeys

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

  # Ctrl+P, part of the name (lower-case letters), Enter: the keys a
  # person presses.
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

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Quick open of a file that is already open",
    description: "Open LICENSE in a tab, Ctrl+P LICENSE, then Ctrl+P README: LICENSE stays open",
    tags: [:tabs, :preview_tab, :search_filename, :keyboard] do
    scenario "the already-open tab survives the next quick open" do
      given_ "LICENSE open in an ordinary tab", context do
        license = Path.join(File.cwd!(), "LICENSE")
        readme = Path.join(File.cwd!(), "README.md")
        :ok = FileOpener.open_file(license)
        assert wait_until(fn -> active_path() == license end)

        on_exit(fn ->
          for buf <- Quillex.Buffer.list(), buf.path in [license, readme] do
            Quillex.Buffer.close(buf, :discard)
          end
        end)

        {:ok, Map.merge(context, %{license: license, readme: readme})}
      end

      when_ "Ctrl+P opens LICENSE (already open), then Ctrl+P opens README.md", context do
        quick_open("license")
        assert wait_until(fn -> active_path() == context.license end)

        quick_open("readme")

        assert wait_until(fn -> active_path() == context.readme end),
               "Ctrl+P readme did not open README.md; active is #{inspect(active_path())}"

        {:ok, context}
      end

      then_ "the LICENSE tab is still open", context do
        assert context.license in open_paths(),
               "the LICENSE tab was closed by the next quick open: #{inspect(open_paths())}"

        {:ok, context}
      end
    end
  end
end
