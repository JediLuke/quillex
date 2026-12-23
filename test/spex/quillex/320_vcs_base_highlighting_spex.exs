defmodule Quillex.VcsBaseHighlightingSpex do
  @moduledoc """
  A line that is the same on both sides looks the same on both sides: the base
  has its syntax highlighted by the same rules as the working copy.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.ViewStore
  alias Quillex.TestHelpers.ScratchRepo

  @code """
  defmodule Greeter do
    @moduledoc "Says hello."

    # To whom?
    def hello(name) do
      "Hello, " <> name
    end

    def count, do: 42
  end
  """

  setup_all do
    scratch = start!()
    ScratchRepo.commit_files(scratch, %{"lib/greeter.ex" => @code}, "Greeter")

    # Three lines further down, and one of them changed.
    now = "# One\n# Two\n# Three\n" <> String.replace(@code, "42", "43")
    ScratchRepo.write(scratch, "lib/greeter.ex", now)
    ScratchRepo.write(scratch, "plain.txt", "not a language\n")
    {:ok, scratch: scratch}
  end

  # The faces and colours a line is drawn in, left to right.
  defp look(id, line) do
    texts =
      for %{module: Scenic.Primitive.Text, transforms: %{translate: {x, y}}} = p <-
            Map.values(:sys.get_state(child_pid(id)).assigns.graph.primitives),
          do: {x, y, p.data, p.styles[:font], p.styles[:fill]}

    # The row is the one its number stands on.
    [{gutter, y, _, _, _}] = Enum.filter(texts, &(elem(&1, 2) == "#{line}"))
    Enum.sort(for {x, ^y, text, font, fill} <- texts, x > gutter, do: {x, text, font, fill})
  end

  spex "The base is highlighted" do
    scenario "an Elixir file" do
      given_ "a comparison with the last commit", context do
        enter!()
        Quillex.RadixCache.VcsStore.set_base("HEAD")
        settle()
        show!("lib/greeter.ex")
        {:ok, context}
      end

      then_ "every line that did not change has the same spans on both sides", context do
        assert wait_until(fn -> is_map(working().highlights) and is_map(base().highlights) end),
               "the base has no highlighting: #{inspect(base().highlights)}"

        for {_text, line} <- @code |> String.split("\n") |> Enum.with_index(1), line != 9 do
          assert {line, base().highlights[line]} == {line, working().highlights[line + 3]}
        end

        {:ok, context}
      end

      then_ "and is drawn in the same faces and colours", context do
        settle()
        runs = look(:base_pane, 5)
        assert length(runs) > 1, inspect(runs)
        assert runs == look(:buffer_pane, 8)
        {:ok, context}
      end

      then_ "turned off, both sides are plain", context do
        ViewStore.toggle_syntax_highlighting()
        assert wait_until(fn -> base().highlight_styles == %{} end)
        settle()
        assert length(look(:base_pane, 5)) == length(look(:buffer_pane, 8))
        ViewStore.toggle_syntax_highlighting()
        assert wait_until(fn -> base().highlight_styles == working().highlight_styles end)
        assert map_size(base().highlight_styles) > 0
        settle()
        {:ok, context}
      end
    end

    scenario "going to another file" do
      then_ "text is plain, and the first file's colours are not on it", context do
        show!("plain.txt")
        assert base().highlights == nil
        assert working().highlights == nil
        show!("lib/greeter.ex")
        assert wait_until(fn -> is_map(base().highlights) end)
        {:ok, context}
      end
    end
  end
end
