defmodule Quillex.SettingsFile do
  @moduledoc """
  The saved defaults: the settings Quillex starts with.

  ## Why it is explicit

  Most editors write your preferences back to disk the moment you change one.
  That is convenient right up until it isn't: you widen the tabs to read
  somebody else's file, turn line numbers off to take a screenshot, try a
  theme you end up disliking — and every one of those follows you into the
  next session, because nobody asked.

  So Quillex separates the two things that get conflated. Changing a setting
  changes THIS session and nothing else. **File → Save Settings as Default**
  is a deliberate act: it takes the settings you are looking at right now and
  makes them the ones every future session starts with. Nothing is written
  until you ask for it, and what gets written is exactly what is on screen.

  Read on boot, written on request. That is the whole contract.

  ## Where

  Wherever `Quillex.ConfigDir` says, which is the ordinary place for the
  platform: `~/.config/quillex` on Linux, `~/Library/Application Support`
  on macOS, `%APPDATA%` on Windows.

  ## What is saved

  The editor and appearance settings from `ViewStore` — the things the View
  menu changes, and from `VcsStore` how files are compared and listed, with the
  branches that were compared and the repository they are of.
  Layout that is really "where I was" rather than "how I like
  it" (which files were open, sidebar visibility, dialog flags) is not saved:
  session restore is a different feature, deliberately not part of 1.0.
  """

  require Logger

  # Only these. A key added to the view state does not become a saved setting
  # by accident — it has to be named here, so what persists stays a decision.
  @persisted [
    :show_line_numbers,
    :show_matching_brace,
    :highlight_current_line,
    :highlight_current_column,
    :highlight_matching_words,
    :word_wrap,
    :auto_indent,
    :tab_width,
    :text_size,
    :fold_level,
    :show_menu_shortcuts,
    :show_action_feedback,
    :syntax_highlighting,
    :search_results_view,
    :primary_modifier,
    :theme,
    :chrome_zoom,
    :file_nav_width,
    :diff_split,
    :vcs_algorithm,
    :vcs_whitespace,
    :vcs_ignore_blank_lines,
    :vcs_intraline,
    :vcs_collapse_unchanged,
    :vcs_change_marks,
    :vcs_show_files_as,
    :vcs_filter_files,
    :vcs_show_commit,
    :vcs_sort,
    :vcs_include_untracked,
    :vcs_showing,
    :vcs_branches,
    :vcs_show_unmodified,
    :vcs_review_checklist
  ]

  # The version control settings that are one of a few names.
  @choices %{
    vcs_algorithm: Quillex.Diff.Options.algorithms(),
    vcs_whitespace: Quillex.Diff.Options.whitespace_choices(),
    # Not `vcs_changes_view`, as it was when a list was the default: everybody
    # who saved anything has that, whether they chose it or not.
    vcs_show_files_as: [:list, :tree],
    vcs_sort: [:path, :name, :status, :most_changed],
    vcs_showing: [:uncommitted, :branches]
  }

  @doc "The settings file's path, whether or not it exists."
  def path do
    Quillex.ConfigDir.file("settings.json")
  end

  @doc "Which settings are saved. The About/dialog text reads this rather than repeating it."
  def persisted_keys, do: @persisted

  @doc """
  The saved settings, or an empty map when there are none.

  This is a boundary — the file is outside the program and a person may well
  have edited it — so a missing, unreadable or malformed file means "no saved
  settings" rather than a crash. A file that IS readable but holds a key we do
  not recognise loses that key and keeps the rest.
  """
  def load do
    with {:ok, body} <- File.read(path()),
         {:ok, raw} <- Jason.decode(body) do
      decode(raw)
    else
      {:error, :enoent} ->
        %{}

      {:error, reason} ->
        Logger.warning("Ignoring #{path()}: #{inspect(reason)}")
        %{}
    end
  end

  @doc """
  Write these settings as the defaults. Returns `{:ok, path}` or `{:error, reason}`.

  Called only from the menu action, never as a side effect of changing a
  setting.
  """
  def save(view) when is_map(view) do
    body =
      view
      |> Map.take(@persisted)
      |> encode()
      |> Jason.encode!(pretty: true)

    file = path()

    with :ok <- File.mkdir_p(Path.dirname(file)),
         :ok <- File.write(file, body <> "\n") do
      {:ok, file}
    end
  end

  @doc "Whether saved defaults exist."
  def exists?, do: File.exists?(path())

  # The theme is the one setting that is an atom rather than a number, string
  # or boolean, and JSON has no atoms. It round-trips through the palette's own
  # list of themes, so a hand-edited file naming a theme that no longer exists
  # is dropped instead of creating an atom for a theme nobody can render.
  defp encode(settings) do
    settings
    |> encode_atom(:theme)
    |> encode_atom(:search_results_view)
    |> encode_atom(:primary_modifier)
    |> encode_branches()
    |> then(&Enum.reduce(Map.keys(@choices), &1, fn key, all -> encode_atom(all, key) end))
  end

  # The working copy is no name, so it is no text either: it is left out.
  defp encode_branches(%{vcs_branches: branches} = settings) do
    named = for {side, name} when is_binary(name) <- branches, into: %{}, do: {side, name}
    %{settings | vcs_branches: Map.put(named, :mode, Atom.to_string(branches.mode))}
  end

  defp encode_branches(settings), do: settings

  defp encode_atom(settings, key) do
    case settings do
      %{^key => value} when is_atom(value) -> Map.put(settings, key, Atom.to_string(value))
      _ -> settings
    end
  end

  defp decode(raw) when is_map(raw) do
    known = Enum.map(@persisted, &{Atom.to_string(&1), &1}) |> Map.new()

    raw
    |> Enum.flat_map(fn {key, value} ->
      case Map.fetch(known, key) do
        {:ok, :theme} -> theme_pair(value)
        {:ok, :search_results_view} -> results_view_pair(value)
        {:ok, :primary_modifier} -> modifier_pair(value)
        {:ok, :vcs_branches} -> branches_pair(value)
        {:ok, key} when is_map_key(@choices, key) -> choice_pair(key, value)
        {:ok, atom} -> if valid?(atom, value), do: [{atom, value}], else: []
        :error -> []
      end
    end)
    |> Map.new()
  end

  defp decode(_not_a_map), do: %{}

  # What the View menu can set each value to. A hand-edited value outside that
  # is dropped like an unknown key: loaded as is, `"yes"` for Word Wrap
  # crashed the store at the first toggle, and `"four"` tab stops crashed the
  # View menu every time it opened (QA B-328).
  @ranges %{
    tab_width: 2..12,
    text_size: 12..72,
    fold_level: 1..5,
    chrome_zoom: 50..400,
    file_nav_width: 160..800,
    diff_split: 100..900
  }

  defp valid?(key, value) when is_map_key(@ranges, key),
    do: is_integer(value) and value in Map.fetch!(@ranges, key)

  defp valid?(_key, value), do: is_boolean(value)

  defp theme_pair(name) when is_binary(name) do
    case Enum.find(Quillex.GUI.Palette.themes(), fn {id, _label} -> Atom.to_string(id) == name end) do
      {id, _label} -> [{:theme, id}]
      nil -> []
    end
  end

  defp theme_pair(_), do: []

  # Named rather than freely converted: a hand-edited file naming a view that
  # does not exist should lose that key, not mint an atom for it.
  defp results_view_pair("tree"), do: [search_results_view: :tree]
  defp results_view_pair("list"), do: [search_results_view: :list]
  defp results_view_pair(_), do: []

  defp choice_pair(key, name) do
    for choice <- Map.fetch!(@choices, key), Atom.to_string(choice) == name, do: {key, choice}
  end

  defp branches_pair(%{"root" => root, "mode" => mode} = saved)
       when is_binary(root) and mode in ["since_branching", "direct"] do
    base = saved["base"]
    target = Map.get(saved, "target", :working_copy)

    if (is_binary(base) or base == nil) and (is_binary(target) or target == :working_copy),
      do: [
        vcs_branches: %{
          root: root,
          base: base,
          target: target,
          mode: if(mode == "direct", do: :direct, else: :since_branching)
        }
      ],
      else: []
  end

  defp branches_pair(_), do: []

  defp modifier_pair("ctrl"), do: [primary_modifier: :ctrl]
  defp modifier_pair("meta"), do: [primary_modifier: :meta]
  defp modifier_pair(_), do: []
end
