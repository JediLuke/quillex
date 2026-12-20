defmodule Quillex.Files.TextFile do
  @moduledoc """
  Safe disk boundary for content that will enter Quillex's text model.

  Scenic text primitives and Quillex's cursor/column operations require valid
  UTF-8. Executables and many other binary formats also contain NUL bytes that
  are not meaningful editor text. Rejecting both here prevents arbitrary file
  bytes from reaching string algorithms, font measurement, or the renderer.
  """

  @spec read(Path.t()) ::
          {:ok, binary()} | {:error, File.posix() | :binary_file | :not_regular_file}
  def read(path) when is_binary(path) do
    with :ok <- readable_kind(path),
         {:ok, content} <- File.read(path),
         :ok <- validate(content) do
      {:ok, content}
    end
  end

  @doc """
  Write file content, refusing a FIFO, socket or device that has taken the
  path: opening one to write waits for a reader that never comes, holding the
  node's file server, so the editor hangs (QA B-236). A regular file, or
  nothing there yet, is written as `File.write/2` would.
  """
  @spec write(Path.t(), iodata()) :: :ok | {:error, File.posix() | :not_regular_file}
  def write(path, content) when is_binary(path) do
    with :ok <- readable_kind(path), do: File.write(path, content)
  end

  # A FIFO, socket or device never reaches end of file: File.read waits on it
  # forever, holding the node's file server, so every later open and save
  # hangs behind it (QA B-105). Writing to one waits the same way (B-236).
  defp readable_kind(path) do
    case File.stat(path) do
      {:ok, %File.Stat{type: type}} when type in [:device, :other] -> {:error, :not_regular_file}
      # A regular file, a directory, or nothing there: File.read says which.
      _ -> :ok
    end
  end

  @doc """
  Split file content into editor lines, and say which line ending it uses.

  The ending is the file's FIRST one: `:crlf` if it is `\\r\\n`, else `:lf`
  (also for a file with no line break). Every `\\r\\n` and `\\n` ends a line,
  so the buffer never holds the `\\r` of a line ending as text; a lone `\\r`
  stays a character. A mixed-ending file therefore comes back from `join/2`
  with the detected ending on every line.
  """
  @spec split(binary()) :: {[String.t()], :lf | :crlf}
  def split(content) when is_binary(content) do
    ending =
      case :binary.match(content, "\n") do
        {pos, 1} when pos > 0 and binary_part(content, pos - 1, 1) == "\r" -> :crlf
        _ -> :lf
      end

    {String.split(content, ["\r\n", "\n"]), ending}
  end

  @doc "Join editor lines back into file content with the given line ending."
  @spec join([String.t()], :lf | :crlf) :: binary()
  def join(lines, :lf) when is_list(lines), do: Enum.join(lines, "\n")
  def join(lines, :crlf) when is_list(lines), do: Enum.join(lines, "\r\n")

  @doc """
  Why `read/1` refused a file, in a user's words: "file is not UTF-8 text",
  "permission denied", not `:binary_file` or `:eacces` (QA B-153).
  """
  @spec describe_error(atom()) :: String.t()
  def describe_error(:binary_file), do: "file is not UTF-8 text"
  def describe_error(:not_regular_file), do: "not a regular file"
  # The C library's "illegal operation on a directory" is not a user's words (QA B-244).
  def describe_error(:eisdir), do: "that is a folder, not a file"
  # As the file tree words it, not "too many levels of symbolic links" (QA B-350).
  def describe_error(:eloop), do: "its links go round in a loop"

  def describe_error(reason) when is_atom(reason),
    do: List.to_string(:file.format_error(reason))

  @spec validate(binary()) :: :ok | {:error, :binary_file}
  def validate(content) when is_binary(content) do
    if String.valid?(content) and :binary.match(content, <<0>>) == :nomatch,
      do: :ok,
      else: {:error, :binary_file}
  end
end
