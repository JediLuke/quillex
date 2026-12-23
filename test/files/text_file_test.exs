defmodule Quillex.Files.TextFileTest do
  use ExUnit.Case, async: true

  alias Quillex.Files.TextFile

  @tag :tmp_dir
  test "accepts UTF-8 text", %{tmp_dir: root} do
    path = Path.join(root, "unicode.txt")
    File.write!(path, "hello, λ\n")

    assert TextFile.read(path) == {:ok, "hello, λ\n"}
  end

  @tag :tmp_dir
  test "rejects invalid UTF-8 and NUL-containing files", %{tmp_dir: root} do
    invalid = Path.join(root, "invalid.bin")
    nul = Path.join(root, "nul.bin")
    File.write!(invalid, <<0xFF, 0xFE, 0xFD>>)
    File.write!(nul, <<"valid", 0, "utf8">>)

    assert TextFile.read(invalid) == {:error, :binary_file}
    assert TextFile.read(nul) == {:error, :binary_file}
  end

  # QA B-105: reading a FIFO never ends (no writer), and it holds the node's
  # file server while it waits: opening one hung the root scene for good.
  @tag :tmp_dir
  test "refuses a FIFO instead of waiting on it forever", %{tmp_dir: root} do
    fifo = Path.join(root, "a_fifo")
    {_, 0} = System.cmd("mkfifo", [fifo])

    task = Task.async(fn -> TextFile.read(fifo) end)

    result =
      case Task.yield(task, 2_000) do
        {:ok, result} ->
          result

        nil ->
          # Stuck: a raw writer (no file server) lets the read end, so the
          # rest of the suite isn't wedged behind it.
          {:ok, writer} = :file.open(String.to_charlist(fifo), [:write, :raw])
          :ok = :file.close(writer)
          Task.await(task)
      end

    assert result == {:error, :not_regular_file}
  end

  # QA B-236: saving onto a FIFO (Save As onto one, or Ctrl+S after another
  # program put one at the open file's path) waited for a reader forever,
  # inside the root scene: the editor hung.
  @tag :tmp_dir
  test "write/2 refuses a FIFO instead of waiting for a reader", %{tmp_dir: root} do
    fifo = Path.join(root, "a_fifo")
    {_, 0} = System.cmd("mkfifo", [fifo])

    task = Task.async(fn -> TextFile.write(fifo, "saved\n") end)

    result =
      case Task.yield(task, 2_000) do
        {:ok, result} ->
          result

        nil ->
          # Stuck: a raw reader (no file server) lets the write end.
          {:ok, reader} = :file.open(String.to_charlist(fifo), [:read, :raw, :binary])
          Task.await(task)
          :ok = :file.close(reader)
          :stuck
      end

    assert result == {:error, :not_regular_file}
  end

  @tag :tmp_dir
  test "write/2 writes a regular file, new or existing", %{tmp_dir: root} do
    path = Path.join(root, "notes.txt")

    assert TextFile.write(path, "one\n") == :ok
    assert TextFile.write(path, "two\r\n") == :ok
    assert File.read!(path) == "two\r\n"
  end

  describe "split/1 and join/2" do
    test "pure LF and pure CRLF round-trip byte for byte, the \\r never in a line" do
      for {content, ending} <- [
            {"a\nb\n", :lf},
            {"a\r\n\r\nb", :crlf},
            {"", :lf},
            {"one line", :lf}
          ] do
        {lines, ^ending} = TextFile.split(content)
        refute Enum.any?(lines, &String.ends_with?(&1, "\r"))
        assert TextFile.join(lines, ending) == content
      end
    end

    test "the first line ending decides; a mixed file is normalised to it" do
      assert TextFile.split("a\r\nb\nc") == {["a", "b", "c"], :crlf}
      assert TextFile.split("a\nb\r\nc") == {["a", "b", "c"], :lf}
      assert TextFile.join(["a", "b", "c"], :crlf) == "a\r\nb\r\nc"
    end

    test "a lone \\r is text, not a line ending" do
      assert TextFile.split("a\rb\nc\r") == {["a\rb", "c\r"], :lf}
      assert TextFile.split("\r\n") == {["", ""], :crlf}
    end
  end

  # QA B-153: the disk watcher printed "Cannot read x: :binary_file".
  test "describe_error/1 words every reason read/1 can give" do
    assert TextFile.describe_error(:binary_file) == "file is not UTF-8 text"
    assert TextFile.describe_error(:not_regular_file) == "not a regular file"
    assert TextFile.describe_error(:eisdir) == "that is a folder, not a file"
    assert TextFile.describe_error(:eacces) == "permission denied"
    # As the file tree words it (QA B-350: the picker said "too many levels of symbolic links").
    assert TextFile.describe_error(:eloop) == "its links go round in a loop"
    assert TextFile.describe_error(:no_such_reason) =~ "no_such_reason"
  end
end
