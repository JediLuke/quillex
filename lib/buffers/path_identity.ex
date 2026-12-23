defmodule Quillex.Buffer.PathIdentity do
  @moduledoc false

  @spec canonical(String.t()) :: String.t()
  def canonical(path) when is_binary(path) do
    expanded = Path.expand(path)

    # A relative link target is relative to the link's directory, not the
    # cwd (QA B-085: `links/x -> ../notes.txt` opened an empty buffer).
    case :file.read_link_all(String.to_charlist(expanded)) do
      {:ok, resolved} -> resolved |> List.to_string() |> Path.expand(Path.dirname(expanded))
      {:error, _reason} -> expanded
    end
  end

  # Whether two paths name one file. `canonical/1` resolves only the LAST
  # component, so a symlinked DIRECTORY on the way (`links/nested_link/x.txt`
  # beside `nested/x.txt`) opened a second buffer, and saving one then the
  # other silently dropped the first save (QA B-089). Buffer paths stay as
  # opened: the tree and its rename/delete repointing compare those.
  @spec same_file?(String.t(), String.t()) :: boolean()
  def same_file?(a, b) when is_binary(a) and is_binary(b) do
    a == b or physical(a) == physical(b)
  end

  @doc """
  The path below `root`, whichever links lead to either, or `:outside`. The
  file itself is not resolved: a link in the folder is a file of the folder.
  """
  @spec below(String.t(), String.t()) :: {:ok, String.t()} | :outside
  def below(path, root) when is_binary(path) and is_binary(root) do
    folder = physical(root)
    path = path |> Path.dirname() |> physical() |> Path.join(Path.basename(path))

    case Path.relative_to(path, folder) do
      ^path -> :outside
      relative -> {:ok, relative}
    end
  end

  # Every symlink on the way resolved, a link at a time (40 at most, so a
  # loop ends). A part that does not exist yet is kept as written.
  defp physical(path) do
    [root | parts] = path |> Path.expand() |> Path.split()
    walk(parts, root, 40)
  end

  defp walk([], resolved, _budget), do: resolved

  defp walk([part | rest], resolved, budget) do
    candidate = Path.join(resolved, part)

    case :file.read_link_all(String.to_charlist(candidate)) do
      {:ok, target} when budget > 0 ->
        [root | parts] = target |> List.to_string() |> Path.expand(resolved) |> Path.split()
        walk(parts ++ rest, root, budget - 1)

      _not_a_link ->
        walk(rest, candidate, budget)
    end
  end
end
