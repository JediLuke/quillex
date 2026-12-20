defmodule Quillex.TestHelpers.ScriptInspector do
  @moduledoc """
  Helper functions for inspecting the Scenic script table to extract rendered content.

  These functions provide true end-to-end testing by examining what actually gets
  rendered to the screen, rather than just checking internal buffer state.
  """

  @doc """
  Extract all text content from the script table that is currently being rendered.
  Returns a list of text strings found in the rendering scripts, sorted by visual position.
  """
  def extract_rendered_text do
    case get_script_table() do
      script_entries when is_list(script_entries) ->
        # Extract text with position information
        text_with_positions =
          script_entries
          |> Enum.flat_map(&extract_text_with_position_from_entry/1)

        # Sort by Y position (vertical), then X position (horizontal)
        text_with_positions
        |> Enum.sort_by(fn {_text, {x, y}} -> {y, x} end)
        |> Enum.map(fn {text, _pos} -> text end)
        |> Enum.uniq()

      _ ->
        []
    end
  end

  @doc """
  Like `extract_rendered_text/0`, but each text with the `{x, y}` it is drawn
  at in its script. For checks on WHERE text is drawn: the editor draws a
  line's leading indent as an x offset, not as spaces in the text.
  """
  def extract_rendered_text_with_positions do
    get_script_table()
    |> Enum.flat_map(&extract_text_with_position_from_entry/1)
    |> Enum.sort_by(fn {_text, {x, y}} -> {y, x} end)
  end

  @doc """
  Every text the window draws, in the order it is PAINTED: a later text is
  drawn over an earlier one where they overlap. Walks the root script into
  each child script it draws, as the renderer does. For checks on what is on
  top: a menu must be painted after the panel it drops over.
  """
  def extract_rendered_text_in_paint_order do
    scripts = Map.new(get_script_table(), fn {id, ops, _owner} -> {id, ops} end)
    texts_in_paint_order(scripts, "_root_")
  end

  defp texts_in_paint_order(scripts, id) do
    scripts
    |> Map.fetch!(id)
    |> Enum.flat_map(fn
      {:script, child} -> texts_in_paint_order(scripts, child)
      {:draw_text, text, _spacing} when is_binary(text) -> [text]
      {:draw_text, text} when is_binary(text) -> [text]
      _op -> []
    end)
  end

  @doc """
  The texts framed by a keyboard focus ring: each text drawn just before a
  2 px stroked rectangle in the same script. The file tree draws its ring
  after the row's name, so this names the row the keyboard is on.
  """
  def extract_focus_ringed_texts do
    get_script_table()
    |> Enum.flat_map(fn {_id, ops, _owner} -> ringed_texts(ops, nil, nil, []) end)
  end

  defp ringed_texts([], _text, _width, acc), do: Enum.reverse(acc)

  defp ringed_texts([op | ops], text, width, acc) do
    case op do
      {:draw_text, t, _spacing} when is_binary(t) ->
        ringed_texts(ops, t, width, acc)

      {:draw_text, t} when is_binary(t) ->
        ringed_texts(ops, t, width, acc)

      {:stroke_width, w} ->
        ringed_texts(ops, text, w, acc)

      {:draw_rect, {_w, _h, kind}}
      when kind in [:stroke, :fill_stroke] and width == 2 and text != nil ->
        ringed_texts(ops, nil, width, [text | acc])

      _ ->
        ringed_texts(ops, text, width, acc)
    end
  end

  @doc """
  Each drawn text with the colour of the last opaque filled rectangle drawn
  before it (since the previous text) in the same script: a list row's
  background band. `nil` when no such rectangle came between.
  """
  def extract_text_backdrops do
    get_script_table()
    |> Enum.flat_map(fn {_id, ops, _owner} -> text_backdrops(ops, nil, [], nil, []) end)
  end

  # `fill` is the current fill colour; `saved` the fills pushed with the
  # draw state, so a colour set inside a pushed state ends at its pop.
  defp text_backdrops([], _fill, _saved, _backdrop, acc), do: Enum.reverse(acc)

  defp text_backdrops([op | ops], fill, saved, backdrop, acc) do
    case op do
      {:fill_color, {:color_rgba, rgba}} ->
        text_backdrops(ops, rgba, saved, backdrop, acc)

      :push_state ->
        text_backdrops(ops, fill, [fill | saved], backdrop, acc)

      :pop_state ->
        [restored | rest] = saved
        text_backdrops(ops, restored, rest, backdrop, acc)

      :pop_push_state ->
        [restored | _] = saved
        text_backdrops(ops, restored, saved, backdrop, acc)

      {:draw_rect, {_w, _h, kind}} when kind in [:fill, :fill_stroke] and elem(fill, 3) > 0 ->
        text_backdrops(ops, fill, saved, fill, acc)

      {:draw_text, t, _spacing} when is_binary(t) ->
        text_backdrops(ops, fill, saved, nil, [{t, backdrop} | acc])

      {:draw_text, t} when is_binary(t) ->
        text_backdrops(ops, fill, saved, nil, [{t, backdrop} | acc])

      _ ->
        text_backdrops(ops, fill, saved, backdrop, acc)
    end
  end

  @doc """
  Each drawn text as `{text, x, rects}`: `x` is the text's own translate, and
  `rects` the filled rectangles drawn since the previous text, each as
  `{x, w, h}` with ITS own translate. Both are local to the group they share,
  so a band drawn under part of a text can be placed against it (QA B-372).
  """
  def extract_text_rects do
    get_script_table()
    |> Enum.flat_map(fn {_id, ops, _owner} -> text_rects(ops, 0, [], [], []) end)
  end

  defp text_rects([], _x, _saved, _rects, acc), do: Enum.reverse(acc)

  defp text_rects([op | ops], x, saved, rects, acc) do
    case op do
      {:translate, {tx, _ty}} ->
        text_rects(ops, tx, saved, rects, acc)

      :push_state ->
        text_rects(ops, x, [x | saved], rects, acc)

      :pop_state ->
        [restored | rest] = saved
        text_rects(ops, restored, rest, rects, acc)

      :pop_push_state ->
        [restored | _] = saved
        text_rects(ops, restored, saved, rects, acc)

      {:draw_rect, {w, h, kind}} when kind in [:fill, :fill_stroke] ->
        text_rects(ops, x, saved, [{x, w, h} | rects], acc)

      {:draw_text, t, _spacing} when is_binary(t) ->
        text_rects(ops, x, saved, [], [{t, x, Enum.reverse(rects)} | acc])

      {:draw_text, t} when is_binary(t) ->
        text_rects(ops, x, saved, [], [{t, x, Enum.reverse(rects)} | acc])

      _ ->
        text_rects(ops, x, saved, rects, acc)
    end
  end

  @doc """
  The fill colour of every filled rounded rectangle drawn with this size and
  radius, in draw order: a pill or a bubble's current state colour.
  """
  def extract_rrect_fills({w, h, r}) do
    get_script_table()
    |> Enum.flat_map(fn {_id, ops, _owner} -> rrect_fills(ops, {w, h, r}, nil, [], []) end)
  end

  defp rrect_fills([], _size, _fill, _saved, acc), do: Enum.reverse(acc)

  defp rrect_fills([op | ops], size, fill, saved, acc) do
    case op do
      {:fill_color, {:color_rgba, rgba}} ->
        rrect_fills(ops, size, rgba, saved, acc)

      :push_state ->
        rrect_fills(ops, size, fill, [fill | saved], acc)

      :pop_state ->
        [restored | rest] = saved
        rrect_fills(ops, size, restored, rest, acc)

      :pop_push_state ->
        [restored | _] = saved
        rrect_fills(ops, size, restored, saved, acc)

      {:draw_rrect, {w, h, r, kind}} when {w, h, r} == size and kind in [:fill, :fill_stroke] ->
        rrect_fills(ops, size, fill, saved, [fill | acc])

      _ ->
        rrect_fills(ops, size, fill, saved, acc)
    end
  end

  # Helper function to get script table using the new ScenicMcp.Tools API
  defp get_script_table do
    case ScenicMcp.Tools.viewport_state() do
      {:ok, %{script_table: script_table}} when script_table != nil ->
        :ets.tab2list(script_table)

      _ ->
        []
    end
  end

  @doc """
  Check if any rendered user content contains the specified string.
  This filters out GUI elements and only looks at actual user content.
  """
  def rendered_text_contains?(text) when is_binary(text) do
    extract_user_content()
    |> Enum.any?(fn rendered_text ->
      String.contains?(rendered_text, text)
    end)
  end

  @doc """
  Check if the rendered output appears to be empty (no user content).
  This filters out GUI elements and only looks for actual user-typed content.
  """
  def rendered_text_empty? do
    user_content = extract_user_content()

    user_content == [] or
      Enum.all?(user_content, fn text ->
        String.trim(text) == ""
      end)
  end

  @doc """
  Extract only user-typed content, filtering out GUI elements.
  """
  def extract_user_content do
    extract_rendered_text()
    |> Enum.reject(&is_gui_element?/1)
  end

  # Filter out common GUI elements that aren't user content
  defp is_gui_element?(text) when is_binary(text) do
    gui_patterns = [
      # Button/menu text
      "Help",
      "About",
      "Options",
      "Buffers",
      # Common symbols
      "[+]",
      "{ }",
      "[=]",
      "(o)",
      "<*>",
      ">_",
      "Y",
      # Single characters that are likely UI elements
      "1",
      "2",
      "3",
      "4",
      "5",
      "6",
      "7",
      "8",
      "9",
      "0",
      # Scenic script identifiers
      "_main_",
      "_root_"
    ]

    # Check for exact matches with GUI patterns
    exact_match = text in gui_patterns

    # Check for font hashes (long alphanumeric strings that look like hashes)
    # Font hashes typically have mixed case, numbers, and underscores/hyphens
    # Must have numbers or special chars to be a hash
    font_hash =
      String.length(text) > 30 and
        String.match?(text, ~r/^[A-Za-z0-9_-]+$/) and
        (String.contains?(text, "_") or String.contains?(text, "-") or
           String.match?(text, ~r/[0-9]/))

    # Check for script IDs (UUIDs or similar)
    # More specific pattern: must have multiple segments separated by hyphens
    # and look like a UUID or hash (all alphanumeric except hyphens)
    script_id =
      String.contains?(text, "-") and
        String.length(text) > 10 and
        String.match?(text, ~r/^[A-Za-z0-9_-]+$/) and
        length(String.split(text, "-")) >= 3

    # Check for underscore-prefixed identifiers (Scenic internal names)
    internal_id = String.starts_with?(text, "_") and String.ends_with?(text, "_")

    # Don't filter out all single characters - only those in gui_patterns
    # This allows legitimate single-character user input like 'A', 'B', etc.

    exact_match or font_hash or script_id or internal_id
  end

  defp is_gui_element?(_), do: false

  # These functions are no longer used - we now use position-based extraction
  # Keeping them commented for reference if needed later

  # # Private helper to extract text from a single script table entry
  # defp extract_text_from_script_entry({_id, script_data, _pid}) when is_list(script_data) do
  #   ...removed for brevity...
  # end

  # Private helper to extract text with position from a single script table entry
  defp extract_text_with_position_from_entry({_id, script_data, _pid})
       when is_list(script_data) do
    extract_text_with_position_from_operations(script_data)
  end

  defp extract_text_with_position_from_entry({{_id, script_data}, _pid})
       when is_list(script_data) do
    extract_text_with_position_from_operations(script_data)
  end

  defp extract_text_with_position_from_entry({_id, script_data}) when is_list(script_data) do
    extract_text_with_position_from_operations(script_data)
  end

  defp extract_text_with_position_from_entry(_entry) do
    []
  end

  # Extract text with position from a list of operations
  defp extract_text_with_position_from_operations(operations) do
    # Track current transform position as we process operations
    {texts, _} =
      operations
      |> Enum.reduce({[], {0, 0}}, fn op, {acc, current_pos} ->
        case op do
          # Update position when we see a translate operation
          {:translate, {x, y}} ->
            {acc, {x, y}}

          # Extract text at current position
          {:draw_text, text, _spacing} when is_binary(text) ->
            {[{text, current_pos} | acc], current_pos}

          {:draw_text, text} when is_binary(text) ->
            {[{text, current_pos} | acc], current_pos}

          {:text, text} when is_binary(text) ->
            {[{text, current_pos} | acc], current_pos}

          # Skip other operations
          _ ->
            {acc, current_pos}
        end
      end)

    Enum.reverse(texts)
  end

  @doc """
  Debug function to inspect the raw script table structure.
  Useful for understanding what's in the script table during development.
  """
  def debug_script_table do
    script_table = get_script_table()

    IO.puts("\n=== SCRIPT TABLE DEBUG ===")
    IO.puts("Number of entries: #{length(script_table)}")

    script_table
    |> Enum.with_index()
    |> Enum.each(fn {entry, index} ->
      case entry do
        {id, script, _pid} ->
          IO.puts("\n--- Entry #{index} (ID: #{inspect(id)}) ---")
          IO.inspect(script, limit: 50, pretty: true)

        {{id, script}, _pid} ->
          IO.puts("\n--- Entry #{index} (ID: #{inspect(id)}) ---")
          IO.inspect(script, limit: 50, pretty: true)

        {id, script} ->
          IO.puts("\n--- Entry #{index} (ID: #{inspect(id)}) ---")
          IO.inspect(script, limit: 50, pretty: true)

        other ->
          IO.puts("\n--- Entry #{index} (Unknown format) ---")
          IO.inspect(other, limit: 10, pretty: true)
      end
    end)

    IO.puts("\n=== EXTRACTED TEXT ===")
    extracted_text = extract_rendered_text()
    IO.inspect(extracted_text, label: "All rendered text")

    user_content = extract_user_content()
    IO.inspect(user_content, label: "User content (filtered)")

    gui_elements = extracted_text -- user_content
    IO.inspect(gui_elements, label: "GUI elements (filtered out)")

    script_table
  end

  @doc """
  Get all rendered text as a single string, joining lines with newlines.
  This maintains the visual layout of the text as it appears on screen.
  Filters out GUI elements and line numbers.
  """
  def get_rendered_text_string do
    extract_user_content()
    |> Enum.join("\n")
  end

  @doc """
  Get all rendered text as a single string, joining lines with spaces.
  Useful when you want to search for text that might wrap across lines.
  Filters out GUI elements and line numbers.
  """
  def get_rendered_text_flat do
    extract_user_content()
    |> Enum.join(" ")
  end
end
