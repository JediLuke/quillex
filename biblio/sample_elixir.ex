defmodule Quillex.Sample.Elixir do
  @moduledoc """
  Sample Elixir for exercising Quillex highlighting and folding.

  This one is worth comparing against the others: Elixir and Erlang use
  Makeup's *dedicated* lexers, while Python, Lua, Java, C, JS, JSON, shell
  and Lisp all come from syntect. The two families classify tokens a bit
  differently, and this is the file where `@moduledoc` and `@doc` should
  come out as the `:doc` class rather than plain `:string`.

  Contains an em dash — and an ellipsis … deliberately. Makeup emits an
  `:error` token with a bare codepoint for characters it cannot lex, and
  that used to crash the whole lexing task, silently killing highlighting
  for the entire document. Prose in moduledocs is full of them.
  """

  @max_depth 12
  @golden_ratio 1.618_033_988_749
  @hex_mask 0xDEADBEEF
  @binary_flags 0b1010_1010
  @octal_perms 0o755

  @typedoc "A node in a very ordinary tree."
  @type node_t :: %__MODULE__{
          name: String.t(),
          weight: number(),
          children: [node_t()]
        }

  defstruct name: "", weight: 0, children: []

  @doc """
  Walk the tree depth-first, calling `visitor` with the depth and node.

  ## Examples

      iex> tree = Quillex.Sample.Elixir.demo_tree()
      iex> Quillex.Sample.Elixir.total_weight(tree)
      10.5

  """
  @spec walk(node_t(), (non_neg_integer(), node_t() -> any()), non_neg_integer()) :: :ok
  def walk(node, visitor, depth \\ 0)

  def walk(%__MODULE__{} = node, visitor, depth) when depth < @max_depth do
    visitor.(depth, node)

    Enum.each(node.children, fn child ->
      walk(child, visitor, depth + 1)
    end)
  end

  def walk(%__MODULE__{}, _visitor, _depth), do: :ok

  @doc "Sum every weight in the tree."
  @spec total_weight(node_t()) :: number()
  def total_weight(%__MODULE__{} = root) do
    {:ok, agent} = Agent.start_link(fn -> 0 end)

    try do
      walk(root, fn _depth, node ->
        Agent.update(agent, &(&1 + node.weight))
      end)

      Agent.get(agent, & &1)
    after
      Agent.stop(agent)
    end
  end

  @doc "Render the tree as an indented table."
  @spec summarise(node_t()) :: String.t()
  def summarise(%__MODULE__{} = root) do
    root
    |> collect_rows()
    |> Enum.map_join("\n", fn {depth, name, weight} ->
      indent = String.duplicate("  ", depth)
      scaled = Float.round(weight * @golden_ratio, 4)
      "#{indent}#{String.pad_trailing(name, 12)} #{:erlang.float_to_binary(scaled, decimals: 4)}"
    end)
  end

  defp collect_rows(root) do
    {:ok, agent} = Agent.start_link(fn -> [] end)

    walk(root, fn depth, node ->
      Agent.update(agent, &[{depth, node.name, node.weight * 1.0} | &1])
    end)

    rows = agent |> Agent.get(& &1) |> Enum.reverse()
    Agent.stop(agent)
    rows
  end

  @doc "A `case` with several branches, because `case` folds nicely."
  def classify(item) do
    case item do
      nil ->
        {:empty, nil}

      n when is_integer(n) and n > 0 ->
        {:positive, n * 2}

      n when is_integer(n) ->
        {:non_positive, n}

      s when is_binary(s) ->
        cond do
          s == "" -> {:empty, nil}
          byte_size(s) > 255 -> {:too_long, byte_size(s)}
          true -> {:string, String.trim(s)}
        end

      list when is_list(list) ->
        {:list, length(list)}

      _other ->
        {:unsupported, item}
    end
  end

  @doc false
  def demo_tree do
    %__MODULE__{
      name: "root",
      weight: 1,
      children: [
        %__MODULE__{
          name: "branch",
          weight: 2.5,
          children: [
            %__MODULE__{name: "leaf-a", weight: 3},
            %__MODULE__{name: "leaf-b", weight: 4}
          ]
        }
      ]
    }
  end

  @doc false
  def demo do
    tree = demo_tree()

    IO.puts(summarise(tree))
    IO.puts("total weight: #{total_weight(tree)}")
    IO.puts("mask=#{@hex_mask} flags=#{@binary_flags} perms=#{@octal_perms}")
    IO.inspect(classify("a string"), label: "classify")

    ~w(alpha beta gamma)a
    |> Enum.with_index(1)
    |> Enum.each(fn {atom, index} -> IO.puts("#{index}. #{atom}") end)
  end
end
