defmodule Quillex.VCS.Git.Patch do
  @moduledoc """
  A patch that takes one text to another, for `git apply --cached`.

  Git itself writes the hunks, from the two whole texts, so the counts, the
  context and the marks for a missing final newline are git's own. Only the
  header is written here: it says nothing of renames or modes, which belong to
  the whole of a file and would be applied along with one hunk of it.
  """

  alias Quillex.VCS.Git.Exec

  @doc """
  `from` is nil for a file the index does not have, which is then made with
  `mode`. The two texts must differ.
  """
  @spec build(binary(), binary() | nil, binary(), non_neg_integer()) ::
          {:ok, binary()} | {:error, Quillex.VCS.Error.t()}
  def build(path, from, to, mode) do
    args =
      ["-c", "core.attributesFile=/dev/null", "diff", "--no-index", "--text", "--no-color"] ++
        ["--no-ext-diff", "--no-textconv", "--no-relative", "-U3", "--inter-hunk-context=0"] ++
        ["--diff-algorithm=myers", "--", "from", "to"]

    case Exec.run_on_files(%{"from" => content(from), "to" => to}, args) do
      {:ok, %{status: 1, stderr: "", stdout: diff}} ->
        [_header, hunks] = :binary.split(diff, "\n@@ ")
        {:ok, IO.iodata_to_binary([header(path, from, mode), "@@ ", hunks])}

      {:ok, result} ->
        {:error, Exec.failure(result)}

      {:error, _error} = error ->
        error
    end
  end

  defp content(nil), do: ""
  defp content(text), do: text

  defp header(path, nil, mode) do
    ["diff --git ", quoted("a/", path), " ", quoted("b/", path), "\n"] ++
      ["new file mode ", Integer.to_string(mode, 8), "\n"] ++
      ["--- /dev/null\n", "+++ ", name("b/", path), "\n"]
  end

  defp header(path, _from, _mode) do
    ["diff --git ", quoted("a/", path), " ", quoted("b/", path), "\n"] ++
      ["--- ", name("a/", path), "\n", "+++ ", name("b/", path), "\n"]
  end

  # Git ends a name that has a space in it with a tab.
  defp name(side, path) do
    if :binary.match(path, " ") != :nomatch and not special?(path),
      do: [quoted(side, path), "\t"],
      else: quoted(side, path)
  end

  defp quoted(side, path),
    do: if(special?(path), do: [?", side, escape(path), ?"], else: [side, path])

  defp special?(path), do: path != escape(path)

  @doc "A path on one line of text, as git writes one in quotes."
  @spec escape(binary()) :: binary()
  def escape(path) do
    for <<byte <- path>>, into: "" do
      cond do
        byte in [?", ?\\] -> <<?\\, byte>>
        byte < 0x20 or byte == 0x7F -> "\\" <> octal(byte)
        true -> <<byte>>
      end
    end
  end

  defp octal(byte), do: byte |> Integer.to_string(8) |> String.pad_leading(3, "0")
end
