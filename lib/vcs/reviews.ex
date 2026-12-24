defmodule Quillex.VCS.Reviews do
  @moduledoc """
  The changes the user has ticked as reviewed, kept in the configuration folder,
  one file for each repository. Nothing is written to the repository.

  A tick is for two contents: what the file was, and what it has become. So it
  lasts for as long as that is what there is to review, whatever it is compared
  as: it goes with a file from the working copy into the index and on into a
  commit, and it does not outlive a change to either side.

  What a file has become is named as git names contents (a SHA-1 blob id), also
  for a file on disk, which git has not hashed. In a repository that converts
  files on their way in (`core.autocrlf`, filters) or uses SHA-256, the two names
  differ, and a tick is lost when its file is staged.
  """

  import Bitwise

  alias Quillex.ConfigDir
  alias Quillex.VCS.{Change, Error}

  @typedoc "`{path, id of what it was} => {id of what it has become, when ticked}`"
  @type t :: %{{binary(), String.t()} => {String.t(), integer()}}

  @typedoc """
  `:changed` is reviewed once, and different since. What was never ticked is in
  no list.
  """
  @type state :: :reviewed | :changed

  # Far more than one review has; the oldest go first.
  @kept 5_000

  @doc "The file for the repository at `root`."
  @spec file(Path.t()) :: Path.t()
  def file(root) when is_binary(root) do
    name = :sha256 |> :crypto.hash(root) |> Base.encode16(case: :lower) |> binary_part(0, 32)
    ConfigDir.file(Path.join("reviews", name))
  end

  @doc "Can it be ticked? Not another repository, whose changes are its own."
  @spec tickable?(Change.t()) :: boolean()
  def tickable?(%Change{path: path} = change),
    do: not Change.submodule?(change) and not String.ends_with?(path, "/")

  @spec load(Path.t()) :: {:ok, t()} | {:error, Error.t()}
  def load(root) do
    case File.read(file(root)) do
      {:ok, content} -> parse(content, root)
      {:error, :enoent} -> {:ok, %{}}
      {:error, reason} -> failed("The review ticks cannot be read", root, reason)
    end
  end

  # The first line is for whoever opens the file.
  defp parse(content, root) do
    [_title | lines] = String.split(content, "\n", trim: true)

    Enum.reduce_while(lines, {:ok, %{}}, fn line, {:ok, reviews} ->
      with [old, new, at, path] <- String.split(line, " ", parts: 4),
           {at, ""} <- Integer.parse(at) do
        {:cont, {:ok, Map.put(reviews, {unescape(path), old}, {new, at})}}
      else
        _not_a_tick -> {:halt, failed("The review ticks cannot be read", root, line)}
      end
    end)
  end

  @doc "Tick `change`, or take the tick away, in the file of the repository at `root`."
  @spec mark(Path.t(), Change.t(), boolean(), disk? :: boolean()) :: :ok | {:error, Error.t()}
  def mark(root, %Change{} = change, reviewed?, disk?) do
    key = {change.path, old_id(change)}

    with {:ok, reviews} <- load(root) do
      if reviewed?,
        do: save(root, Map.put(reviews, key, {new_id(root, change, disk?), now()})),
        else: save(root, Map.delete(reviews, key))
    end
  end

  defp save(root, reviews) do
    lines =
      reviews
      |> Enum.sort_by(fn {{path, old}, {_new, at}} -> {-at, path, old} end)
      |> Enum.take(@kept)
      |> Enum.map(fn {{path, old}, {new, at}} ->
        [old, ?\s, new, ?\s, Integer.to_string(at), ?\s, escape(path), ?\n]
      end)

    path = file(root)
    # Renamed into place: a crash leaves the old file or the new one.
    unfinished = "#{path}.#{System.unique_integer([:positive])}.new"

    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(unfinished, ["Reviewed in ", escape(root), ?\n, lines]),
         :ok <- File.rename(unfinished, path) do
      :ok
    else
      {:error, reason} -> failed("The review tick was not saved", root, reason)
    end
  end

  defp now, do: System.os_time(:second)

  @doc """
  How each of `changes` stands, by its key; `disk?` says of one whether what it
  has become is the file on disk. Only files that were ticked are read.
  """
  @spec states(Path.t(), t(), [Change.t()], (Change.t() -> boolean())) :: %{
          {Change.area(), binary()} => state()
        }
  def states(root, reviews, changes, disk?) do
    for change <- changes,
        tickable?(change),
        {ticked, _at} <- List.wrap(reviews[{change.path, old_id(change)}]),
        into: %{} do
      same? = new_id(root, change, disk?.(change)) == ticked
      {Change.key(change), if(same?, do: :reviewed, else: :changed)}
    end
  end

  defp old_id(%Change{old_id: nil}), do: "none"
  defp old_id(%Change{old_id: id}), do: id

  # Whether a file can be run is a change to be reviewed like any other.
  defp new_id(_root, %Change{new_id: nil}, false), do: "gone"
  defp new_id(_root, %Change{} = change, false), do: named(change.new_id, change.new_mode)

  defp new_id(root, %Change{} = change, true) do
    path = Path.join(root, change.path)

    case File.lstat(path) do
      {:ok, %File.Stat{type: :symlink}} ->
        blob(File.read_link(path), change.new_mode)

      {:ok, %File.Stat{type: :regular, mode: mode}} ->
        blob(File.read(path), change.new_mode || mode)

      # Nothing, or nothing that has a content.
      _another ->
        "gone"
    end
  end

  # Gone, or shut, since it was looked at.
  defp blob({:error, _reason}, _mode), do: "gone"

  defp blob({:ok, content}, mode) do
    :sha
    |> :crypto.hash(["blob ", Integer.to_string(byte_size(content)), 0, content])
    |> Base.encode16(case: :lower)
    |> named(mode)
  end

  defp named(id, mode) when is_integer(mode) and (mode &&& 0o111) != 0, do: id <> "+x"
  defp named(id, _mode), do: id

  # A name can hold a newline, and be no text at all: it is kept as bytes.
  defp escape(path), do: String.replace(path, ["\\", "\n"], &%{"\\" => "\\\\", "\n" => "\\n"}[&1])

  defp unescape(path),
    do: String.replace(path, ["\\\\", "\\n"], &%{"\\\\" => "\\", "\\n" => "\n"}[&1])

  defp failed(what, root, reason) do
    why =
      if is_atom(reason),
        do: List.to_string(:file.format_error(reason)),
        else: "no tick: #{inspect(reason)}"

    {:error, %Error{kind: :failed, message: "#{what}: #{why}", detail: "#{file(root)}: #{why}"}}
  end
end
