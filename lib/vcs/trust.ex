defmodule Quillex.VCS.Trust do
  @moduledoc """
  The repositories the user has said Quillex may write to: one folder a line in
  the configuration folder. The question is put before the first write to each.
  """

  alias Quillex.ConfigDir

  def file, do: ConfigDir.file("trusted_repositories")

  @spec trusted?(Path.t()) :: boolean()
  def trusted?(root) when is_binary(root) do
    case File.read(file()) do
      {:ok, content} -> line(root) in String.split(content, "\n")
      {:error, :enoent} -> false
    end
  end

  @spec trust(Path.t()) :: :ok
  def trust(root) when is_binary(root) do
    File.mkdir_p!(ConfigDir.path())
    if not trusted?(root), do: File.write!(file(), [line(root), ?\n], [:append])
    :ok
  end

  # A folder's name may hold a newline.
  defp line(root), do: String.replace(root, ["\\", "\n"], &%{"\\" => "\\\\", "\n" => "\\n"}[&1])
end
