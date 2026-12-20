defmodule Quillex.DirectoryOnlyExcludeKeepsFileSpex do
  @moduledoc """
  A directory-only exclude rule skips the folder, not a file of that name
  (QA B-276).

  gitignore, the dialect the exclude list and `.gitignore` both claim: "if
  there is a separator at the end of the pattern then the pattern will only
  match directories". The trailing `/` was trimmed before matching, so
  `build/` also hid a FILE named `build`: a build script beside an ignored
  build folder was never searched, nor replaced. The rule goes into the
  exclude list in the spex's own config; the query is typed into the pane.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # A run-time token: the project searched is the whole working directory,
  # spex sources and old logs included (STATE: unique_integer repeats).
  @token "b276#{rem(System.os_time(:microsecond), 1_000_000_000)}"

  # The documented place (`Quillex.ConfigDir`: $XDG_CONFIG_HOME/quillex).
  defp list_path,
    do: Path.join([System.fetch_env!("XDG_CONFIG_HOME"), "quillex", "search_excludes"])

  defp file_path, do: Path.join(File.cwd!(), "#{@token}build")
  defp dir_path, do: Path.join(File.cwd!(), "#{@token}dir")

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()

    File.write!(file_path(), "in a FILE t#{@token}\n")
    File.mkdir_p!(Path.join(dir_path(), "#{@token}build"))
    File.write!(Path.join([dir_path(), "#{@token}build", "inside.txt"]), "in a DIR t#{@token}\n")

    on_exit(fn ->
      File.rm(file_path())
      File.rm_rf(dir_path())

      if File.exists?(list_path()) do
        kept =
          list_path() |> File.read!() |> String.replace("#{@token}build/\n", "")

        File.write!(list_path(), kept)
      end

      AppReset.reset!()
    end)

    :ok
  end

  defp wait_until(fun, attempts \\ 50)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(200)
      wait_until(fun, attempts - 1)
    end
  end

  spex "A folder rule in the exclude list keeps a file of the same name searchable",
    description: "`<name>/` hides the folder <name> and its files, not the file <name>",
    tags: [:project_search, :excludes, :regression] do
    scenario "a file and a folder share a name; the list says `name/`" do
      given_ "the exclude list holds a directory-only rule for that name", context do
        RealKeys.letter("f", [:ctrl, :shift])
        assert wait_until(fn -> Query.text_visible?("SEARCH") end), "the pane did not open"
        Process.sleep(300)

        # A search writes the list if it is missing.
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("qqzz")
        assert wait_until(fn -> File.exists?(list_path()) end), "no exclude list was written"
        File.write!(list_path(), "#{@token}build/\n", [:append])
        {:ok, context}
      end

      when_ "the token both files hold is searched for", context do
        RealKeys.letter("a", [:ctrl])
        Probes.send_text("t#{@token}")
        {:ok, context}
      end

      then_ "the file is found, the folder's file is not", context do
        assert wait_until(fn -> Query.text_visible?("in a FILE t#{@token}") end),
               "the FILE named like the folder rule was not searched: #{Query.rendered_text()}"

        assert wait_until(fn -> not Query.text_visible?("searching") end)

        refute Query.text_visible?("in a DIR t#{@token}"),
               "a file inside the excluded folder was searched"

        {:ok, context}
      end
    end
  end
end
