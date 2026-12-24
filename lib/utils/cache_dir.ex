defmodule Quillex.CacheDir do
  @moduledoc """
  Where this editor keeps what it can make again: `$XDG_CACHE_HOME/quillex`, or
  else `~/.cache/quillex`, `~/Library/Caches/Quillex` on macOS and
  `%LOCALAPPDATA%\\Quillex\\Cache` on Windows. Nothing here is the user's own
  doing; that is in `Quillex.ConfigDir`.
  """

  @doc "The directory. Not created: the thing that writes a file makes it."
  def path do
    case {System.get_env("XDG_CACHE_HOME"), :os.type()} do
      {dir, _} when is_binary(dir) and dir != "" ->
        Path.join(dir, "quillex")

      {_unset, {:unix, :darwin}} ->
        Path.join([System.user_home!(), "Library", "Caches", "Quillex"])

      {_unset, {:win32, _}} ->
        Path.join([System.fetch_env!("LOCALAPPDATA"), "Quillex", "Cache"])

      _unset ->
        Path.join([System.user_home!(), ".cache", "quillex"])
    end
  end
end
