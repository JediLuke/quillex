defmodule Quillex.ProjectSearchMatchesDecomposedNamesSpex do
  @moduledoc """
  QA B-347, B-346's sibling: the project search pane's "Files matching by
  name" group ran the query over each name byte for byte, so a name stored
  DECOMPOSED (`e` + U+0301, as macOS writes names) was missing for the
  composed `é` a keyboard types, though Ctrl+P lists it. Both sides are now
  compared composed.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  # The clock, not `unique_integer`: that restarts small in every VM.
  defp prefix, do: "0b347#{:persistent_term.get({__MODULE__, :n})}"
  defp nfd_name, do: String.normalize(prefix() <> "café_d.txt", :nfd)
  defp nfc_name, do: String.normalize(prefix() <> "café_c.txt", :nfc)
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

  # A name row is drawn `N  name`: its index in the group, then the name.
  defp name_row_drawn?(name) do
    Enum.any?(ScriptInspector.extract_rendered_text(), &String.ends_with?(&1, "  " <> name))
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :persistent_term.put({__MODULE__, :n}, rem(System.os_time(:microsecond), 1_000_000_000))
    File.write!(path(nfd_name()), "decomposed\n")
    File.write!(path(nfc_name()), "composed\n")

    on_exit(fn ->
      RealKeys.key(:key_esc)
      File.rm(path(nfd_name()))
      File.rm(path(nfc_name()))
      AppReset.reset!()
    end)

    :ok
  end

  spex "Project search lists a decomposed name for its typed, composed spelling",
    tags: [:project_search, :unicode_names, :keyboard, :regression] do
    scenario "`café` typed into the pane, one file named decomposed, one composed" do
      given_ "the project search pane open", context do
        RealKeys.letter("f", [:ctrl, :shift])

        assert wait_until(fn -> ScriptInspector.rendered_text_contains?("SEARCH") end),
               "Ctrl+Shift+F did not open the pane"

        Process.sleep(300)
        {:ok, context}
      end

      when_ "the name is typed with a composed é", context do
        RealKeys.letter("a", [:ctrl])
        Probes.send_text(String.normalize(prefix() <> "café", :nfc))
        {:ok, context}
      end

      then_ "both files are listed by name", context do
        # The project is the whole working directory: give it time.
        assert wait_until(fn -> name_row_drawn?(nfc_name()) end, 150),
               "setup: the composed name is not listed"

        assert wait_until(fn -> name_row_drawn?(nfd_name()) end),
               "the decomposed name is not listed: " <>
                 inspect(
                   Enum.filter(
                     ScriptInspector.extract_rendered_text(),
                     &String.contains?(&1, prefix())
                   )
                 )

        {:ok, context}
      end
    end
  end
end
