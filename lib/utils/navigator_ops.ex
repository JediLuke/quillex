defmodule Quillex.Files.NavigatorOps do
  @moduledoc """
  Guarded filesystem operations used by the file navigator.

  Operations validate the complete request before touching disk. Moves reject
  missing sources, non-directory targets, destination collisions (including two
  selected entries that share a name), self-moves, and moving a directory into
  one of its descendants. After a successful move, open buffers beneath the
  moved paths are repointed through the public buffer dispatch boundary so
  document watching and future saves follow the file.

  Deletion is intentionally a separate call: UI callers must obtain explicit
  confirmation before invoking it.
  """

  alias Quillex.Buffer

  @type move_result :: {:ok, [{binary(), binary()}]} | {:error, term()}

  @doc "Rename one file or directory within its current parent directory."
  @spec rename(binary(), binary()) :: {:ok, {binary(), binary()}} | {:error, term()}
  def rename(path, new_name) when is_binary(path) and is_binary(new_name) do
    source = Path.expand(path)
    name = String.trim(new_name)
    destination = Path.join(Path.dirname(source), name)

    with :ok <- validate_sources([source]),
         :ok <- validate_name(name),
         :ok <- validate_rename_destination(source, destination),
         :ok <- perform_rename(source, destination) do
      repoint_open_buffers([{source, destination}])
      {:ok, {source, destination}}
    end
  end

  @doc "Move every selected path into an existing directory."
  @spec move([binary()], binary()) :: move_result()
  def move(paths, target_directory) when is_list(paths) and is_binary(target_directory) do
    sources = paths |> Enum.uniq() |> Enum.map(&Path.expand/1)
    target = Path.expand(target_directory)

    with :ok <- validate_target(target),
         :ok <- validate_sources(sources),
         moves <- Enum.map(sources, &{&1, Path.join(target, Path.basename(&1))}),
         :ok <- validate_moves(moves, target),
         :ok <- perform_moves(moves) do
      repoint_open_buffers(moves)
      {:ok, moves}
    end
  end

  @doc "Delete selected paths recursively. The caller must confirm first."
  @spec delete([binary()]) :: {:ok, [binary()]} | {:error, term()}
  def delete(paths) when is_list(paths) do
    paths = paths |> Enum.uniq() |> Enum.map(&Path.expand/1)

    with :ok <- validate_sources(paths),
         :ok <- perform_deletes(paths) do
      {:ok, paths}
    end
  end

  defp validate_target(target) do
    if File.dir?(target), do: :ok, else: {:error, {:invalid_target, target}}
  end

  defp validate_sources([]), do: {:error, :empty_selection}

  defp validate_sources(sources) do
    case Enum.find(sources, &(not present?(&1))) do
      nil -> :ok
      path -> {:error, {:missing_source, path}}
    end
  end

  # Whether there is an entry at `path`, a link included. File.exists?
  # follows a link, so a dangling link or a link loop "did not exist": it
  # could not be deleted or renamed, and a rename onto it replaced it (QA B-107).
  defp present?(path), do: match?({:ok, _}, File.lstat(path))

  defp validate_name(""), do: {:error, :empty_name}
  defp validate_name("."), do: {:error, :invalid_name}
  defp validate_name(".."), do: {:error, :invalid_name}

  defp validate_name(name) do
    if Path.basename(name) == name and not String.contains?(name, ["/", "\\", <<0>>]),
      do: :ok,
      else: {:error, :invalid_name}
  end

  defp validate_rename_destination(source, source), do: {:error, :unchanged_name}

  defp validate_rename_destination(_source, destination) do
    if present?(destination),
      do: {:error, {:destination_exists, destination}},
      else: :ok
  end

  defp perform_rename(source, destination) do
    case File.rename(source, destination) do
      :ok -> :ok
      {:error, reason} -> {:error, {:rename_failed, source, destination, reason}}
    end
  end

  defp validate_moves(moves, target) do
    cond do
      Enum.any?(moves, fn {source, _destination} -> source == target end) ->
        {:error, :move_into_self}

      source =
          Enum.find_value(moves, fn {source, _destination} ->
            if File.dir?(source) and descendant?(target, source), do: source
          end) ->
        {:error, {:move_into_descendant, source, target}}

      destination =
          Enum.find_value(moves, fn {source, destination} ->
            if source != destination and present?(destination), do: destination
          end) ->
        {:error, {:destination_exists, destination}}

      destination = duplicate_destination(moves) ->
        {:error, {:duplicate_destination, destination}}

      Enum.any?(moves, fn {source, destination} -> source == destination end) ->
        {:error, :already_in_target}

      true ->
        :ok
    end
  end

  # Two selected entries with one name (twins/left/a.txt, twins/right/a.txt)
  # map to the same destination; the second rename would replace the first.
  defp duplicate_destination(moves) do
    destinations = Enum.map(moves, fn {_source, destination} -> destination end)
    List.first(destinations -- Enum.uniq(destinations))
  end

  defp descendant?(candidate, directory) do
    relative = Path.relative_to(candidate, directory)
    relative != candidate and relative != "." and not String.starts_with?(relative, "..")
  end

  defp perform_moves(moves) do
    Enum.reduce_while(moves, {:ok, []}, fn {source, destination} = move, {:ok, completed} ->
      case File.rename(source, destination) do
        :ok ->
          {:cont, {:ok, [move | completed]}}

        {:error, reason} ->
          rollback_moves(completed)
          {:halt, {:error, {:move_failed, source, destination, reason}}}
      end
    end)
    |> case do
      {:ok, _completed} -> :ok
      error -> error
    end
  end

  defp rollback_moves(completed) do
    Enum.each(completed, fn {source, destination} -> File.rename(destination, source) end)
  end

  # QA B-303: File.rm_rf removes every child it can before it meets one the OS
  # refuses, so first check every folder the delete must unlink from: a
  # refused delete then removes nothing.
  defp perform_deletes(paths) do
    case Enum.find_value(paths, &refused_delete/1) do
      nil -> remove_all(paths)
      refused -> {:error, {:delete_failed, refused, :eacces}}
    end
  end

  defp refused_delete(path) do
    cond do
      not writable_dir?(Path.dirname(path)) -> path
      # rm_rf cannot touch anything inside a folder it cannot list: the
      # folder alone is at stake, removed if empty, refused whole if not.
      match?({:error, _}, File.ls(path)) -> nil
      true -> refused_inside(path)
    end
  end

  # An empty folder goes whatever its own mode; a non-empty one needs to be
  # readable and writable to be emptied.
  defp refused_inside(path) do
    case File.lstat(path) do
      {:ok, %File.Stat{type: :directory, access: access}} ->
        case File.ls(path) do
          {:ok, []} ->
            nil

          {:ok, names} when access == :read_write ->
            Enum.find_value(names, &refused_inside(Path.join(path, &1)))

          _read_only_or_unlistable ->
            path
        end

      {:ok, %File.Stat{}} ->
        nil

      {:error, :enoent} ->
        nil
    end
  end

  defp writable_dir?(dir), do: match?({:ok, %File.Stat{access: :read_write}}, File.stat(dir))

  defp remove_all(paths) do
    Enum.reduce_while(paths, :ok, fn path, :ok ->
      case File.rm_rf(path) do
        {:ok, _removed} ->
          {:cont, :ok}

        {:error, reason, failed_path} ->
          {:halt, {:error, {:delete_failed, failed_path, refusal(reason, failed_path)}}}
      end
    end)
  end

  # QA B-304: rm_rf cannot list an unreadable folder, so it tries rmdir, which
  # fails ENOTEMPTY, reported as :eexist ("file already exists").
  defp refusal(:eexist, path) do
    if match?({:error, :eacces}, File.ls(path)), do: :eacces, else: :eexist
  end

  defp refusal(reason, _path), do: reason

  defp repoint_open_buffers(moves) do
    Enum.each(Buffer.list(), fn ref ->
      if is_binary(ref.path) do
        case moved_path(ref.path, moves) do
          nil -> :ok
          new_path -> Buffer.dispatch(ref, {:set_file_path, new_path})
        end
      end
    end)
  end

  defp moved_path(path, moves) do
    expanded = Path.expand(path)

    Enum.find_value(moves, fn {source, destination} ->
      cond do
        expanded == source ->
          destination

        File.dir?(destination) and descendant?(expanded, source) ->
          Path.join(destination, Path.relative_to(expanded, source))

        true ->
          nil
      end
    end)
  end
end
