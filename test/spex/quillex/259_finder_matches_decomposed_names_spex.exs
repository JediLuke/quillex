defmodule Quillex.FinderMatchesDecomposedNamesSpex do
  @moduledoc """
  QA B-346: Ctrl+P compared the typed query with a file's name byte for
  byte, so a name stored DECOMPOSED (`e` + U+0301, as macOS writes names)
  was not found by the composed `é` a keyboard types, though the two are
  drawn identically. Both sides are now compared composed.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  @prefix "0b346#{rem(System.os_time(:microsecond), 1_000_000_000)}"
  @nfd_name String.normalize(@prefix <> "café_d.txt", :nfd)
  @nfc_name String.normalize(@prefix <> "café_c.txt", :nfc)

  defp path(name), do: Path.join(File.cwd!(), name)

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
    File.write!(path(@nfd_name), "decomposed\n")
    File.write!(path(@nfc_name), "composed\n")

    on_exit(fn ->
      RealKeys.key(:key_esc)
      File.rm(path(@nfd_name))
      File.rm(path(@nfc_name))
      AppReset.reset!()
    end)

    :ok
  end

  spex "Ctrl+P finds a decomposed name by its typed, composed spelling",
    tags: [:file_finder, :unicode_names, :keyboard, :regression] do
    scenario "`café` typed into Ctrl+P, one file named decomposed, one composed" do
      given_ "the finder open", context do
        RealKeys.letter("p", [:ctrl])

        assert wait_until(fn ->
                 ScriptInspector.rendered_text_contains?("Search files by name")
               end),
               "Ctrl+P did not open the finder"

        {:ok, context}
      end

      when_ "the name is typed with a composed é", context do
        Probes.send_text(String.normalize(@prefix <> "café", :nfc))
        {:ok, context}
      end

      then_ "both files are listed", context do
        drawn = fn -> ScriptInspector.extract_rendered_text() end

        assert wait_until(fn -> @nfc_name in drawn.() end),
               "setup: the composed name is not listed"

        assert wait_until(fn -> @nfd_name in drawn.() end),
               "the decomposed name is not listed: " <>
                 inspect(Enum.filter(drawn.(), &String.contains?(&1, @prefix)))

        {:ok, context}
      end
    end
  end
end
