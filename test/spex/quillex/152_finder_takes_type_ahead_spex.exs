defmodule Quillex.FinderTakesTypeAheadSpex do
  @moduledoc """
  Keys typed straight after Ctrl+P go to the file finder, however big the
  project.

  QA B-171: the finder listed the project's files BEFORE it took the
  keyboard. On a project of ~30,000 files that walk takes a third of a
  second, and a name typed at an ordinary pace after Ctrl+P went into the
  DOCUMENT (6 of 7 letters at 80 ms a key): the buffer was edited and the
  finder got the last letter. Sublime's Goto Anything takes type-ahead.
  """
  use SexySpex
  @moduletag timeout: 180_000

  alias Quillex.TestHelpers.{AppReset, RealKeys}

  @tree "b171_big_tree"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    # A big project: 300 folders of 100 files under the finder's root.
    tree = Path.join(File.cwd!(), @tree)

    for d <- 1..300 do
      dir = Path.join(tree, "d#{d}")
      File.mkdir_p!(dir)
      for f <- 1..100, do: File.write!(Path.join(dir, "f#{f}.txt"), "x\n")
    end

    on_exit(fn -> File.rm_rf!(tree) end)
    :ok
  end

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp active, do: Quillex.Buffer.active()

  spex "Type-ahead after Ctrl+P lands in the finder on a big project",
    tags: [:phase_152, :keyboard, :file_finder] do
    scenario "a name typed at once after Ctrl+P searches, it does not edit" do
      given_ "an empty buffer with the keyboard, in a 30,000-file project", context do
        {:ok, _ref} = Quillex.Buffer.new(%{name: "type-ahead.txt", data: [""]})

        assert wait_until(fn -> match?(%{name: "type-ahead.txt"}, active()) end),
               "setup: the new buffer never became active"

        Process.sleep(400)
        {:ok, context}
      end

      when_ "Ctrl+P is pressed and \"mix\" typed at 80 ms a key", context do
        RealKeys.letter("p", [:ctrl])

        for l <- ["m", "i", "x"] do
          Process.sleep(80)
          RealKeys.letter(l, [])
        end

        Process.sleep(1_500)
        {:ok, context}
      end

      then_ "the document is untouched", context do
        {:ok, snapshot} = Quillex.Buffer.fetch(active())

        assert snapshot.lines == [""],
               "keys typed after Ctrl+P went into the document: #{inspect(snapshot.lines)}"

        {:ok, context}
      end

      then_ "and Enter opens the file the finder matched", context do
        RealKeys.key(:key_enter)

        assert wait_until(fn -> active().name =~ "mix" end),
               "the finder did not get \"mix\": the active buffer is #{inspect(active())}"

        {:ok, context}
      end
    end
  end
end
