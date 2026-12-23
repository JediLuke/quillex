defmodule Quillex.Buffer.Core.Search do
  @moduledoc "Pure search, navigation, and replacement transitions."

  alias Quillex.Buffer.Core.{Navigation, Position}
  alias Quillex.Structs.BufState

  # Incremental search: the current match is the first one that ends after
  # the cursor — the one under it, when the query came from the word there,
  # or the next one down the document — and the cursor goes to it so the
  # view reveals it. Wraps to the first match when nothing follows. With a
  # selection it is read from the selection's START: a word selected left to
  # right has the cursor at its end, which skipped the word itself (QA B-375).
  def set(buf, query, opts \\ [])

  def set(%BufState{} = buf, query, opts) when is_binary(query) and query != "" do
    found = matches(buf.data, query, opts)
    {line, col} = search_from(buf)

    index =
      Enum.find_index(found, fn {l, c, text} -> {l, c + String.length(text)} > {line, col} end) ||
        0

    apply_matches(%{buf | search_query: query, search_opts: opts}, found, index)
  end

  def set(%BufState{} = buf, _, _opts),
    do: %{buf | search_query: nil, search_opts: [], search_matches: [], search_current_index: 0}

  @doc "Set a search while making an exact occurrence current."
  def set_at(%BufState{} = buf, query, opts, {line, col}) do
    found = matches(buf.data, query, opts)
    index = Enum.find_index(found, fn {l, c, _text} -> {l, c} == {line, col} end) || 0
    apply_matches(%{buf | search_query: query, search_opts: opts}, found, index)
  end

  @doc """
  Mark a query's matches, as `set/3` does, but leave the cursor where it is.

  For a search the user did not run in this buffer: an open find bar's query
  arriving with a tab switch. The current match is still the first one that
  ends after the cursor, so Find Next goes on from there.
  """
  def mark(%BufState{cursor: %{line: line, col: col}} = buf, query, opts)
      when is_binary(query) and query != "" do
    found = matches(buf.data, query, opts)

    %{
      buf
      | search_query: query,
        search_opts: opts,
        search_matches: found,
        search_current_index: index_at_cursor(found, line, col)
    }
  end

  # The first match that ends after the cursor, or the first of all.
  defp index_at_cursor(found, line, col) do
    Enum.find_index(found, fn {l, c, text} -> {l, c + String.length(text)} > {line, col} end) ||
      0
  end

  def clear(%BufState{} = buf), do: set(buf, nil)

  @doc """
  Recompute the matches after the text changed underneath an active search.

  Keeps the current-match index (clamped) and does NOT move the cursor —
  the user was editing, not navigating. When there were no matches to keep
  (an undone Replace All), the current one is found from the cursor, as
  `mark/3` does (QA B-361). A no-op when nothing relevant changed.
  """
  def resync(%BufState{search_query: nil} = buf, _previous), do: buf
  def resync(%BufState{data: data} = buf, %BufState{data: data}), do: buf

  def resync(%BufState{} = buf, _previous) do
    found = matches(buf.data, buf.search_query, buf.search_opts)

    index =
      cond do
        found == [] -> 0
        buf.search_matches == [] -> index_at_cursor(found, buf.cursor.line, buf.cursor.col)
        true -> min(buf.search_current_index, length(found) - 1)
      end

    %{buf | search_matches: found, search_current_index: index}
  end

  def next(%BufState{search_matches: []} = buf), do: buf

  # Next and previous start from the CURSOR, not from the last match visited:
  # after a click further down, F3 goes on down from there (QA B-133). From a
  # match the cursor sits on its start, so this steps one, and wraps. A
  # selected match (the query seeded from it) keeps the user's caret, so the
  # step is taken from the selection's edges instead (QA B-375).
  def next(%BufState{search_matches: found} = buf) do
    after_cursor =
      case selected_span(buf) do
        {_from, to} -> Enum.find_index(found, fn {l, c, _} -> {l, c} >= to end)
        nil -> Enum.find_index(found, fn {l, c, _} -> {l, c} > caret(buf) end)
      end

    move_to(buf, after_cursor || 0)
  end

  def previous(%BufState{search_matches: []} = buf), do: buf

  def previous(%BufState{search_matches: found} = buf) do
    at = search_from(buf)
    before_cursor = Enum.count(found, fn {l, c, _} -> {l, c} < at end)
    move_to(buf, if(before_cursor == 0, do: length(found) - 1, else: before_cursor - 1))
  end

  def replace(%BufState{search_matches: []} = buf, _replacement), do: buf

  def replace(%BufState{} = buf, replacement) when is_binary(replacement) do
    case Enum.at(buf.search_matches, buf.search_current_index) do
      {line, col, matched} = match ->
        text = replacer(buf.data, buf.search_query, buf.search_opts, replacement).(match)
        after_replacement = position_after(line, col, text)

        # The caret ends after the text just written, as typing over a
        # selection leaves it; where it stood before means nothing in the
        # rewritten line (QA B-375).
        replaced =
          Quillex.Buffer.Core.History.push(buf)
          |> replace_at(line, col, matched, text)
          |> drop_rewritten_selection()
          |> Navigation.move_cursor(after_replacement)

        # Land on the next match AFTER the text we just wrote. Keeping the same
        # index is wrong when the replacement itself still matches (a
        # case-insensitive "the" → "THE"): Enter would replace the same spot
        # forever. Wraps to the first match when nothing follows.
        found = matches(replaced.data, buf.search_query, buf.search_opts)
        next = Enum.find_index(found, fn {l, c, _} -> {l, c} >= after_replacement end) || 0
        apply_matches(replaced, found, next)

      nil ->
        buf
    end
  end

  def replace_all(%BufState{search_matches: []} = buf, _replacement), do: buf

  def replace_all(%BufState{} = buf, replacement) when is_binary(replacement) do
    text_for = replacer(buf.data, buf.search_query, buf.search_opts, replacement)

    # Every replacement text is worked out against the untouched lines before
    # any splice: a lookahead must see the original text after its match.
    replacements = Enum.map(buf.search_matches, &{&1, text_for.(&1)})
    pushed = Quillex.Buffer.Core.History.push(buf)
    updated = %{pushed | data: splice_lines(buf.data, replacements), dirty?: true}

    updated
    |> drop_rewritten_selection()
    |> refresh(buf.search_query, buf.search_opts, 0)
  end

  @doc """
  Replace exactly the given occurrences, and nothing else.

  `occurrences` are `{line, col, matched_text}` tuples — the same shape
  `matches/3` yields. This is the transition behind the search pane's per-match
  and per-file replace buttons, where "every match" is deliberately not what is
  wanted: matches the user dismissed must survive, and dismissal is what makes
  a project-wide Replace All reviewable rather than an act of faith.

  One history entry for the whole set, applied last-to-first so the earlier
  columns stay valid. `search` is the `{query, opts}` the occurrences were
  found with: with Regex on, `replacement` is a template (see `replacer/4`).
  """
  def replace_matches(buf, occurrences, replacement, search \\ {"", []})

  def replace_matches(%BufState{} = buf, [], _replacement, _search), do: buf

  def replace_matches(%BufState{} = buf, occurrences, replacement, {query, opts})
      when is_list(occurrences) and is_binary(replacement) do
    text_for = replacer(buf.data, query, opts, replacement)

    replacements = Enum.map(occurrences, &{&1, text_for.(&1)})
    pushed = Quillex.Buffer.Core.History.push(buf)

    %{pushed | data: splice_lines(buf.data, replacements), dirty?: true}
    |> drop_rewritten_selection()
    |> resync(buf)
  end

  @doc """
  `lines` with each `{{line, col, matched}, text}` replacement spliced in,
  in one pass over the document. A line's matches go in last-to-first, so
  its earlier columns stay valid. Walking and copying the list once per
  match made Replace All quadratic on a big file (QA B-110). An empty match
  and a real one can share a column (`x*?`); the real one goes in first, so
  the empty one's text lands before it, not on top of it (QA B-178).

  A line break in a replacement (a pasted one) starts a new line: one
  element of `lines` is one line, and a `\\n` inside one drew two lines on
  top of each other and saved a bare LF into a CRLF file (QA B-072).
  """
  def splice_lines(lines, replacements) do
    by_line = Enum.group_by(replacements, fn {{line, _col, _matched}, _text} -> line end)

    lines
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {text, line} ->
      case Map.get(by_line, line) do
        nil -> [text]
        line_replacements -> line_replacements |> splice_line(text) |> String.split("\n")
      end
    end)
  end

  defp splice_line(line_replacements, text) do
    line_replacements
    |> Enum.sort_by(fn {{_line, col, matched}, _text} -> {col, byte_size(matched)} end, :desc)
    |> Enum.reduce(text, fn {{_line, col, matched}, new_text}, acc ->
      before = String.slice(acc, 0, col - 1)
      after_match = String.slice(acc, (col - 1 + String.length(matched))..-1//1)
      before <> String.replace(new_text, ~r/\r\n|\r/, "\n") <> after_match
    end)
  end

  @doc """
  What replaces a match: a function of a `{line, col, matched}` match in
  `lines`.

  With Regex off that is `replacement` itself, character for character. With
  it on, `replacement` is a template, as in Sublime: `$n` and `\\n` (n a
  digit) stand for capture group n, `$0` for the whole match and `$$` for a
  literal `$`. A group that did not take part in the match, or does not
  exist, is empty.
  """
  def replacer(lines, query, opts, replacement) when is_binary(replacement) do
    if Keyword.get(opts, :regex, false) do
      {:ok, regex} = compile(query, opts)
      # A tuple: each match looks up its line in constant time (QA B-110).
      lines = List.to_tuple(lines)
      fn match -> expand(lines, match, regex, replacement) end
    else
      fn _match -> replacement end
    end
  end

  @doc """
  Whether the match `{line, col, matched}` is still in `lines` where it was
  found: the same text at the same place and, with Regex on, still a match of
  `query` there.

  A file another program changed after the search no longer has its matches
  at the stored columns; splicing them anyway cuts into the text (QA B-104).

  `lines` may be a tuple (`List.to_tuple/1`): a caller checking every match
  of a file looks each line up in constant time (QA B-249).
  """
  def found_at?(lines, match, query, opts) when is_list(lines),
    do: found_at?(List.to_tuple(lines), match, query, opts)

  def found_at?(lines, {line, col, matched} = match, query, opts) when is_tuple(lines) do
    case line <= tuple_size(lines) and elem(lines, line - 1) do
      false ->
        false

      text ->
        String.slice(text, col - 1, String.length(matched)) == matched and
          (not Keyword.get(opts, :regex, false) or regex_at?(text, match, query, opts))
    end
  end

  defp regex_at?(text, {_line, col, matched}, query, opts) do
    {:ok, regex} = compile(query, opts)
    at = byte_size(String.slice(text, 0, col - 1))
    length = byte_size(matched)

    match?([{^at, ^length} | _], run_at(regex, text, at, length))
  end

  # The captures come from running the regex AT the match, in its own line,
  # not over the matched text alone: a lookbehind or lookahead needs the text
  # around the match to match at all. It must find the very match the search
  # found there, or the lines are not the ones it was found in.
  defp expand(lines, {line, col, matched}, regex, template) do
    text = elem(lines, line - 1)
    at = byte_size(String.slice(text, 0, col - 1))
    length = byte_size(matched)

    [{^at, ^length} | _] = groups = run_at(regex, text, at, length)

    captures =
      Enum.map(groups, fn {start, n} ->
        if start < 0, do: "", else: binary_part(text, start, n)
      end)

    render(template, captures, [])
  end

  # The run at a match's own offset, which must find that match again. After an
  # empty match a scan retries the same offset with `notempty_atstart`, so a
  # pattern that prefers to match nothing (`x*?`, `|x`) yields its real matches
  # only on that retry; a plain run there finds the empty one again (QA B-178).
  # For a non-empty match a plain run would find, ruling out an empty match at
  # the start changes nothing.
  defp run_at(regex, text, at, 0),
    do: Regex.run(regex, text, offset: at, return: :index, capture: :all)

  defp run_at(regex, text, at, _length) do
    case :re.run(text, regex.re_pattern, [
           {:offset, at},
           :notempty_atstart,
           {:capture, :all, :index}
         ]) do
      {:match, groups} -> groups
      :nomatch -> nil
    end
  end

  # Byte by byte is safe: `$`, `\` and the digits are ASCII, and no byte of a
  # multibyte UTF-8 character is ever an ASCII byte.
  defp render("", _captures, acc), do: acc |> Enum.reverse() |> IO.iodata_to_binary()
  defp render("$$" <> rest, captures, acc), do: render(rest, captures, ["$" | acc])

  defp render(<<sigil, digit, rest::binary>>, captures, acc)
       when sigil in [?$, ?\\] and digit in ?0..?9,
       do: render(rest, captures, [Enum.at(captures, digit - ?0, "") | acc])

  defp render(<<byte, rest::binary>>, captures, acc), do: render(rest, captures, [byte | acc])

  @doc """
  Compile `query` into the regex a search will scan with.

  Options, both defaulting to `false` so the historical contract — literal,
  case-insensitive — is what you get for a bare query:

    * `:case_sensitive`
    * `:regex` — treat the query as a pattern instead of literal text

  Returns `{:error, message}` when the user's pattern will not compile. That is
  a boundary, not a bug: `foo(` is an ordinary thing to have typed halfway
  through writing `foo(bar)`, and it arrives here on every keystroke. Callers
  taking user input validate here and report the message; everything below
  assumes a query that compiles.
  """
  @spec compile(String.t(), keyword()) :: {:ok, Regex.t()} | {:error, String.t()}
  def compile(query, opts \\ []) when is_binary(query) do
    pattern = if Keyword.get(opts, :regex, false), do: query, else: Regex.escape(query)

    # Caseless matching on the ORIGINAL line, not on a downcased copy: for
    # some scripts downcasing changes the byte length, and positions found in
    # the copy would not line up with the text they are meant to describe.
    flags = if Keyword.get(opts, :case_sensitive, false), do: "u", else: "iu"

    case Regex.compile(pattern, flags) do
      {:ok, regex} ->
        {:ok, regex}

      # Regex.compile reports the reason as a CHARLIST, which string
      # interpolation refuses (String.Chars has no impl for lists) — building
      # the message the obvious way raises inside the error path itself.
      {:error, {reason, at}} ->
        {:error, "#{describe(reason)} (at position #{at})"}

      {:error, reason} ->
        {:error, describe(reason)}
    end
  end

  defp describe(reason) when is_list(reason), do: List.to_string(reason)
  defp describe(reason) when is_binary(reason), do: reason
  defp describe(reason), do: inspect(reason)

  @doc """
  Every occurrence of `query`, as `{line, col, matched_text}` with 1-based
  grapheme columns, in document order.

  Takes the same options as `compile/2`, and requires a query that compiles
  under them — validate user input with `compile/2` first.
  """
  def matches(lines, query, opts \\ []) when is_list(lines) and is_binary(query) do
    # A pattern that does not compile matches nothing, rather than raising.
    # Every keystroke runs a search, so a regex is INVALID for most of the
    # time it is being typed: "h(" is what "h(a|b)" looks like on the way in.
    # This is a boundary — the pattern is something a person is in the middle
    # of typing — not an internal invariant worth crashing over.
    case compile(query, opts) do
      {:ok, regex} -> matches_with(lines, regex)
      {:error, _reason} -> []
    end
  end

  @doc """
  `matches/3` against an already-compiled regex.

  For callers scanning many documents with one query — a project search walks
  thousands of files, and recompiling the pattern for each is pure waste.
  """
  def matches_with(lines, %Regex{} = regex) when is_list(lines) do
    lines
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {line, line_number} -> matches_in_line(line, regex, line_number) end)
  end

  # Through splice_lines/2, so a line break in the replacement starts a new
  # line here too (QA B-272).
  defp replace_at(buf, line, col, matched, replacement) do
    %{buf | data: splice_lines(buf.data, [{{line, col, matched}, replacement}]), dirty?: true}
  end

  # Where the text written at {line, col} ends, line breaks included.
  defp position_after(line, col, text) do
    case text |> String.replace(~r/\r\n|\r/, "\n") |> String.split("\n") do
      [single] -> {line, col + String.length(single)}
      segments -> {line + length(segments) - 1, String.length(List.last(segments)) + 1}
    end
  end

  defp refresh(buf, query, opts, desired_index) do
    found = matches(buf.data, query, opts)
    apply_matches(buf, found, desired_index)
  end

  defp apply_matches(buf, [], _desired_index),
    do: %{buf | search_matches: [], search_current_index: 0}

  defp apply_matches(buf, found, desired_index) do
    index = min(desired_index, length(found) - 1)
    move_to(%{buf | search_matches: found, search_current_index: index}, index)
  end

  defp move_to(%BufState{search_matches: found} = buf, index) do
    case Enum.at(found, index) do
      {line, col, text} ->
        buf = drop_selection_off(buf, {line, col}, {line, col + String.length(text)})

        # A kept selection IS the match: its caret stays at the end the user
        # left it on, so Shift+Right after Esc extends it (QA B-375).
        caret =
          case buf.selection do
            nil -> {line, col}
            %{end: selection_end} -> selection_end
          end

        buf
        |> Navigation.move_cursor(caret)
        |> Map.put(:search_current_index, index)

      nil ->
        buf
    end
  end

  defp caret(%BufState{cursor: c}), do: {c.line, c.col}

  # The selection's normalised `{from, to}`, nil when there is none (or it
  # is empty).
  defp selected_span(%BufState{selection: %{start: a, end: b}}) when a != b,
    do: Position.normalize(a, b)

  defp selected_span(%BufState{}), do: nil

  # Where a search starts looking: the selection's start, else the cursor.
  defp search_from(%BufState{} = buf) do
    case selected_span(buf) do
      {from, _to} -> from
      nil -> caret(buf)
    end
  end

  # A replace rewrote the text: a selection kept from before spans other
  # characters now (`foo` selected, replaced by `x`: the selection covers
  # `x b`), so the next key deleted text nobody selected. The caret is put
  # back inside its line, which can now end before it (QA B-374).
  defp drop_rewritten_selection(%BufState{cursor: c} = buf),
    do: Navigation.move_cursor(%{buf | selection: nil}, {c.line, c.col})

  # The caret goes to the match, so a selection made before it no longer has
  # the caret at its end: left in place, the next key replaced it, on a line
  # the view had scrolled away from (QA B-373). A selection that IS the match
  # (Ctrl+F seeded from the selected word) is the user's, and stays.
  defp drop_selection_off(%BufState{selection: nil} = buf, _from, _to), do: buf

  defp drop_selection_off(%BufState{selection: %{start: a, end: b}} = buf, from, to) do
    if Position.normalize(a, b) == {from, to}, do: buf, else: %{buf | selection: nil}
  end

  # The scan yields BYTE offsets; columns are graphemes. Convert incrementally,
  # counting only the text between consecutive matches — a byte offset used as
  # a column put every highlight after an em dash two characters to the right
  # (and would have made Replace splice the wrong characters out).
  defp matches_in_line(line, regex, line_number) do
    # A caseless unicode scan raises on invalid UTF-8; such a line holds no
    # text we could match anyway.
    scanned = if String.valid?(line), do: Regex.scan(regex, line, return: :index), else: []

    # Each scan entry is the whole match followed by one tuple per capture
    # group; a search highlights the whole match, so the groups are dropped.
    scanned
    |> Enum.map_reduce({0, 1}, fn [{byte_start, byte_len} | _groups], {prev_byte, prev_col} ->
      col = prev_col + String.length(binary_part(line, prev_byte, byte_start - prev_byte))
      {{line_number, col, binary_part(line, byte_start, byte_len)}, {byte_start, col}}
    end)
    |> elem(0)
  end
end
