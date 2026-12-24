defmodule Quillex.VCS.Git.Blame do
  @moduledoc """
  `git blame`, and what its commits said.

  Always of a revision. Text that is in no commit, on disk or only in the editor,
  is laid over this by whoever has it: that is a diff of milliseconds, where git
  would go through the whole history again for each edit.
  """

  alias Quillex.VCS.{Blame, Error, Repo}
  alias Quillex.VCS.Blame.Commit
  alias Quillex.VCS.Git.Exec

  # A long history is read from its end to its beginning.
  @timeout_ms 30_000

  # Where a project lists its reformatting commits, by a custom git documents.
  @ignored ".git-blame-ignore-revs"

  # As many ids as fit in one command, with room to spare on every system.
  @at_once 500

  @doc "See `c:Quillex.VCS.blame/4`. `id` is a full commit id."
  def run(%Repo{root: root}, id, path, opts) do
    args =
      ["blame", "--porcelain", "--no-textconv"] ++
        if(Keyword.get(opts, :ignore_whitespace, false), do: ["-w"], else: []) ++
        if(Keyword.get(opts, :follow_moves, false), do: ["-M", "-C"], else: []) ++
        ignored(root) ++ [id, "--", path]

    with {:ok, output} <- Exec.run(root, args, timeout: @timeout_ms),
         {text, lines} = parse(output),
         {:ok, commits} <- commits(root, lines |> Enum.map(& &1.commit) |> Enum.uniq()),
         do: {:ok, %Blame{text: text, lines: lines, commits: commits}}
  end

  defp ignored(root) do
    file = Path.join(root, @ignored)
    if File.regular?(file), do: ["--ignore-revs-file", file], else: []
  end

  @doc "What decides a blame besides the revision, the path and the options."
  def fingerprint(%Repo{root: root}) do
    case File.stat(Path.join(root, @ignored), time: :posix) do
      {:ok, stat} -> {stat.mtime, stat.size, stat.inode}
      {:error, reason} -> reason
    end
  end

  # ── The output ──
  #
  # For each line of the file: its commit and its number there, whatever is to be
  # said about the commit the first time it comes up, and the text after a tab.
  # The name the file had is given when it is not the one last given for that
  # commit.

  defp parse(output) do
    {text, lines, _names} =
      output
      |> :binary.split("\n", [:global])
      |> entries({[], [], %{}})

    {Enum.reverse(text), Enum.reverse(lines)}
  end

  defp entries([""], acc), do: acc
  defp entries([], acc), do: acc

  defp entries([header | rest], {text, lines, names}) do
    [id, number | _] = :binary.split(header, " ", [:global])
    {name, [<<"\t", content::binary>> | rest]} = about(rest, names[id])
    line = %{commit: id, path: name, line: String.to_integer(number)}
    entries(rest, {[without_ending(content) | text], [line | lines], Map.put(names, id, name)})
  end

  defp about([<<"\t", _::binary>> | _] = rest, name), do: {name, rest}
  defp about(["filename " <> name | rest], _before), do: about(rest, unquoted(name))
  defp about([_another | rest], name), do: about(rest, name)

  defp without_ending(content) do
    size = byte_size(content) - 1

    case content do
      <<line::binary-size(^size), "\r">> when size >= 0 -> line
      _ -> content
    end
  end

  # A name with a quote, a backslash or a control character in it is written as a
  # C string.
  defp unquoted(<<?", _::binary>> = name),
    do: name |> binary_part(1, byte_size(name) - 2) |> unescaped([]) |> IO.iodata_to_binary()

  defp unquoted(name), do: name

  @escapes %{
    ?a => 7,
    ?b => 8,
    ?t => 9,
    ?n => 10,
    ?v => 11,
    ?f => 12,
    ?r => 13,
    ?" => ?",
    ?\\ => ?\\
  }

  defp unescaped(<<>>, acc), do: Enum.reverse(acc)

  defp unescaped(<<?\\, digit, more::binary-size(2), rest::binary>>, acc) when digit in ?0..?3,
    do: unescaped(rest, [String.to_integer(<<digit>> <> more, 8) | acc])

  defp unescaped(<<?\\, letter, rest::binary>>, acc),
    do: unescaped(rest, [Map.fetch!(@escapes, letter) | acc])

  defp unescaped(<<byte, rest::binary>>, acc), do: unescaped(rest, [byte | acc])

  # ── What the commits said ──

  defp commits(root, ids) do
    ids
    |> Enum.chunk_every(@at_once)
    |> Enum.reduce_while({:ok, %{}}, fn some, {:ok, found} ->
      case messages(root, some) do
        {:ok, more} -> {:cont, {:ok, Map.merge(found, more)}}
        {:error, %Error{}} = error -> {:halt, error}
      end
    end)
  end

  defp messages(root, ids) do
    args =
      ["log", "--no-walk=unsorted", "-z", "--no-show-signature", "--no-color", "--no-patch"] ++
        ["--format=%H%x00%h%x00%an%x00%at%x00%s%x00%B"] ++ ids ++ ["--"]

    with {:ok, output} <- Exec.run(root, args, timeout: @timeout_ms) do
      {:ok,
       output
       |> binary_part(0, byte_size(output) - 1)
       |> :binary.split(<<0>>, [:global])
       |> Enum.chunk_every(6)
       |> Map.new(&commit/1)}
    end
  end

  defp commit([id, short, author, time, subject, message]) do
    {id,
     %Commit{
       id: id,
       short: short,
       author: String.replace_invalid(author),
       authored_at: time |> String.to_integer() |> DateTime.from_unix!(),
       subject: String.replace_invalid(subject),
       message: message |> String.replace_invalid() |> String.trim_trailing()
     }}
  end
end
