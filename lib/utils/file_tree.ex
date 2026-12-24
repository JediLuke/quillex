defmodule Quillex.Utils.FileTree do
  @moduledoc """
  Converts a filesystem directory into a SideNav.Item tree structure.

  Used for the file explorer sidebar in Quillex.
  """

  alias ScenicWidgets.SideNav.Item

  # Directories to hide
  @hidden_dirs ~w(.git _build deps node_modules .elixir_ls .lexical)

  @doc """
  Build a file tree from a directory path.

  Returns a list of SideNav.Item structs representing the directory structure.
  Files are sorted alphabetically with directories first.
  """
  def build(path) when is_binary(path) do
    if File.dir?(path) do
      build_tree(path, MapSet.new([dir_identity(path)]))
    else
      []
    end
  end

  @doc "A deterministic structural signature of entries visible in the navigator."
  def signature(path) when is_binary(path) do
    if File.dir?(path) do
      path
      |> visible_paths(path, MapSet.new([dir_identity(path)]))
      |> Enum.sort()
      |> :erlang.phash2()
    else
      :missing
    end
  end

  defp visible_paths(path, root, ancestors) do
    case File.ls(path) do
      {:ok, entries} ->
        entries
        |> Enum.filter(&shown?(&1, kind(path, &1)))
        |> Enum.flat_map(fn entry ->
          full_path = Path.join(path, entry)
          relative = Path.relative_to(full_path, root)

          cond do
            not File.dir?(full_path) ->
              [{:file, relative}]

            MapSet.member?(ancestors, dir_identity(full_path)) ->
              [{:directory, relative}]

            true ->
              ancestors = MapSet.put(ancestors, dir_identity(full_path))
              [{:directory, relative} | visible_paths(full_path, root, ancestors)]
          end
        end)

      {:error, reason} ->
        [{:unreadable, Path.relative_to(path, root), reason}]
    end
  end

  defp build_tree(path, ancestors) do
    for {entry, _kind} <- entries(path), do: build_item(Path.join(path, entry), entry, ancestors)
  end

  @typedoc "Something in a folder, by its name there."
  @type entry :: {name :: String.t(), :folder | :file}

  @doc "What the navigator shows directly in a folder, in its order."
  @spec entries(Path.t()) :: [entry()]
  def entries(path) do
    entries =
      for name <- list_entries(path),
          kind = kind(path, name),
          shown?(name, kind),
          do: {name, kind}

    Enum.sort_by(entries, &place/1)
  end

  @doc "Where an entry is in its folder: folders first, then by name whatever its case."
  @spec place(entry()) :: term()
  def place({name, kind}), do: {kind != :folder, String.downcase(name), name}

  @doc "The paths below `path` of every file the navigator shows. Walks all of it."
  @spec files(Path.t()) :: [String.t()]
  def files(path) do
    for {:file, relative} <- visible_paths(path, path, MapSet.new([dir_identity(path)])),
        do: relative
  end

  defp kind(folder, name),
    do: if(folder |> Path.join(name) |> File.dir?(), do: :folder, else: :file)

  # A directory the user may not read (mode 000, a root-owned folder,
  # `lost+found`) is a normal thing to find in a project, not a bug: it is
  # shown with no children, as `visible_paths/3` already records it. Raising
  # here crash-looped the root scene, which renders the tree, until the app died.
  defp list_entries(path) do
    case File.ls(path) do
      {:ok, entries} -> entries
      {:error, _reason} -> []
    end
  end

  defp build_item(path, name, ancestors) do
    if File.dir?(path) do
      children = walk_unless_ancestor(path, ancestors)

      %Item{
        id: path,
        title: name,
        type: :group,
        url: nil,
        children: children,
        expanded: false
      }
    else
      %Item{
        id: path,
        title: name,
        type: :page,
        url: path,
        children: [],
        expanded: false
      }
    end
  end

  # `File.dir?` follows links, so a link back to an ancestor (`up -> ..`) was
  # walked until Linux's 40-link limit: the project 41 times over, rebuilt by
  # the 500 ms poll (QA B-101). A directory already on the path from the root
  # is listed, not walked into again; a link to anywhere else still is.
  defp walk_unless_ancestor(path, ancestors) do
    identity = dir_identity(path)

    if MapSet.member?(ancestors, identity),
      do: [],
      else: build_tree(path, MapSet.put(ancestors, identity))
  end

  # File.stat, not File.stat!: the folder was there when `File.dir?` looked,
  # but another program may delete it before this call (a build or a test run
  # churning `tmp/`, a branch switch). Raising here crashed the root scene,
  # which renders the tree, and the navigator's poll (QA B-331). A folder that
  # is gone gets an identity of its own; listing it then finds nothing.
  defp dir_identity(path) do
    case File.stat(path) do
      {:ok, %File.Stat{major_device: device, inode: inode}} -> {device, inode}
      {:error, reason} -> {:gone, path, reason}
    end
  end

  @doc "Does the navigator show something of this name?"
  @spec shown?(name :: String.t(), :folder | :file) :: boolean()
  def shown?(entry, kind) do
    cond do
      # Hide dotfiles except specific ones
      String.starts_with?(entry, ".") and entry not in [".gitignore", ".tool-versions"] ->
        false

      # Hide specific directories
      kind == :folder and entry in @hidden_dirs ->
        false

      # Everything else is shown. There is deliberately no extension whitelist:
      # opening a file is gated on its content (see Quillex.Files.TextFile),
      # not its name, so the navigator should not second-guess that.
      true ->
        true
    end
  end

  @doc """
  Get the working directory for the file tree.
  Uses the current working directory by default.
  """
  def default_path do
    File.cwd!()
  end
end
