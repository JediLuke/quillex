defmodule Quillex.RadixCache.Sources do
  @moduledoc """
  The single place RadixCache Scenic.PubSub source ids are minted.

  Scenic.PubSub sources must be atoms. Per-buffer sources are derived from the
  buffer uuid — one for each buffer opened, and one for each base document a
  comparison shows — so dynamic atom creation is safe here.
  """

  @doc "Buffer-list store source: `%{buffers: [Ref], active_buf: Ref | nil}`"
  def buffers, do: :radix_buffers

  @doc "UI chrome store source (ViewStore state map)"
  def view, do: :radix_view

  @doc "Project-wide search: query, scope, results (`Quillex.RadixCache.ProjectSearchStore`)."
  def project_search, do: :radix_project_search

  @doc "Token spans for a pane's document (`Quillex.RadixCache.HighlightStore`)."
  def highlights(pane_id \\ :main)
  def highlights(:main), do: :radix_highlights
  def highlights(pane_id) when is_atom(pane_id), do: :"radix_highlights_#{pane_id}"

  @doc "Version control: the comparison and its changed files (`Quillex.RadixCache.VcsStore`)."
  def vcs, do: :radix_vcs

  @doc "The file on show as a diff (`Quillex.RadixCache.DiffStore`)."
  def diff, do: :radix_diff

  @doc "The part of `diff/0` that decides the layout: it is silent while the user types."
  def diff_shown, do: :radix_diff_shown

  @doc "How a pane's lines are decorated while a diff is on show; nil when none is."
  def decorations(pane_id) when is_atom(pane_id), do: :"radix_decor_#{pane_id}"

  @doc "Who last changed a pane's lines (`Quillex.RadixCache.BlameStore`); nil when not asked."
  def annotations(pane_id) when is_atom(pane_id), do: :"radix_annotations_#{pane_id}"

  @doc "The search for the commit that broke something (`Quillex.RadixCache.BisectStore`)."
  def bisect, do: :radix_bisect

  @doc "Every file there is, for the list of changes to be in (`Quillex.RadixCache.TreeStore`)."
  def tree, do: :radix_tree

  @doc "Where in the whole file on show its changes are; nil when no diff is on show."
  def overview, do: :radix_diff_overview

  @doc "Per-buffer store source: the full BufState snapshot for one buffer"
  def buffer(uuid) when is_binary(uuid), do: :"radix_buf_#{uuid}"

  @doc "Per-pane source: what a pane's text surface displays (see PaneStore)"
  def pane(pane_id) when is_atom(pane_id), do: :"radix_pane_#{pane_id}"
end
