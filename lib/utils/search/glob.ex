defmodule Quillex.Search.Glob do
  @moduledoc """
  gitignore-style globs, for the search pane's exclude field.

  The pane offers one line of text — `**/deps/**`, `*.lock`, `test/**` — and
  both backends have to agree on what it means. ripgrep understands these
  patterns natively; the Elixir backend does not, so a pattern is compiled to
  a regular expression here and matched against the *root-relative* path.

  The dialect is the small one people actually type:

  - `**` matches any number of path segments, separators included
  - `*` matches anything within one segment
  - `?` matches one character within a segment
  - everything else is literal

  A pattern with no separator matches at any depth (`*.lock` hides
  `deps/foo/mix.lock`), which is the gitignore rule and the one people expect.
  A leading `/` is gitignore's anchor: `/build` is the root's `build` only.
  A malformed pattern is a boundary — the user is typing it — so `compile/1`
  returns `{:error, message}` rather than raising.
  """

  @doc "Split a whitespace/comma separated exclude field into patterns."
  def split(""), do: []

  def split(field) when is_binary(field),
    do: field |> String.split([",", " ", "\n"], trim: true)

  @doc """
  Compile one glob to a `Regex` anchored over a whole relative path.

  Returns `{:error, message}` for a pattern Erlang's regex engine rejects —
  which, with everything escaped here, means only a pattern so long it blows
  the compiler's limits.
  """
  def compile(pattern) when is_binary(pattern) do
    source =
      if anchored?(pattern),
        do: "^" <> translate(String.trim_leading(pattern, "/")) <> "$",
        else: "^(?:.*/)?" <> translate(pattern) <> "$"

    case Regex.compile(source) do
      {:ok, regex} -> {:ok, regex}
      {:error, {reason, _at}} -> {:error, to_string(reason)}
    end
  end

  @doc """
  Compile a list of patterns. Patterns that will not compile are dropped: the
  field is edited a character at a time, and a half-typed pattern must not take
  the search down with it.
  """
  def compile_list(patterns) when is_list(patterns) do
    Enum.flat_map(patterns, fn pattern ->
      case compile(pattern) do
        {:ok, regex} -> [regex]
        {:error, _message} -> []
      end
    end)
  end

  @doc """
  A pattern and everything under whatever it matches, as two patterns.

  The walk prunes a matching directory, but a path checked on its own (a file
  open in a tab) has to be caught by its contents pattern, and that pattern
  must float exactly as the original does: `build` is any `build` folder, so
  its contents are `**/build/**`, not the root-anchored `build/**` (QA B-268).
  """
  def and_contents(pattern) when is_binary(pattern) do
    if anchored?(pattern),
      do: [pattern, pattern <> "/**"],
      else: [pattern, "**/" <> pattern <> "/**"]
  end

  @doc """
  gitignore's `name/`: a directory and everything under it, but never a FILE
  of that name (QA B-276). Only the contents pattern is kept. It matches the
  directory itself too when that is named with a trailing slash, which is how
  `Quillex.Search.Backend.excluded?/5` asks about a directory.
  """
  def directory_only(pattern) when is_binary(pattern) do
    [_pattern, contents] = and_contents(pattern)
    [contents]
  end

  @doc "Split and compile a whole exclude field in one step."
  def compile_all(field) when is_binary(field), do: field |> split() |> compile_list()

  @doc "Does `relative_path` match any of the compiled globs?"
  def any_match?(_relative_path, []), do: false

  def any_match?(relative_path, regexes),
    do: Enum.any?(regexes, &Regex.match?(&1, relative_path))

  # gitignore: a separator at the start or in the middle anchors the pattern
  # to the root; one at the end only says "a directory" and is trimmed by the
  # callers before it gets here (they use `directory_only/1` for it).
  defp anchored?(pattern), do: String.contains?(pattern, "/")

  # `**` has to be consumed before `*`, so the walk is over graphemes rather
  # than a chain of String.replace/3 calls that would each see the previous
  # one's output.
  defp translate(pattern), do: translate(String.graphemes(pattern), [])

  defp translate([], acc), do: acc |> Enum.reverse() |> Enum.join()

  defp translate(["*", "*", "/" | rest], acc), do: translate(rest, ["(?:.*/)?" | acc])
  defp translate(["*", "*" | rest], acc), do: translate(rest, [".*" | acc])
  defp translate(["*" | rest], acc), do: translate(rest, ["[^/]*" | acc])
  defp translate(["?" | rest], acc), do: translate(rest, ["[^/]" | acc])
  defp translate([char | rest], acc), do: translate(rest, [Regex.escape(char) | acc])
end
