defmodule Quillex.VCS.ContainmentTest do
  use ExUnit.Case, async: true

  @exec "lib/vcs/git/exec.ex"

  # Everything a module could start git with, as opposed to talk about it.
  defp starts_git?(source) do
    source =~ ~r/"git"|~c"git"|'git'|:git_executable/ or source =~ ~r/find_executable\(\s*"git/
  end

  test "only Git.Exec names the git executable" do
    offenders = for file <- Path.wildcard("lib/**/*.ex"), starts_git?(File.read!(file)), do: file

    assert offenders == [@exec]
  end

  test "nothing in the version control or diff code starts a process but Git.Exec" do
    files = Path.wildcard("lib/{vcs,diff}/**/*.ex") ++ Path.wildcard("lib/gui/radix_cache/*.ex")

    offenders =
      for file <- files, File.read!(file) =~ ~r/Port\.open|System\.(cmd|shell)|:os\.cmd/, do: file

    assert offenders == [@exec]
  end

  test "a command line of the user's is run by one module, for one caller" do
    naming = fn text ->
      for file <- Path.wildcard("lib/**/*.ex"), File.read!(file) =~ text, do: file
    end

    assert naming.(~r/UserCommand\.run\(/) == ["lib/gui/radix_cache/bisect_store.ex"]
    assert naming.(~r/find_executable\("sh"\)/) == ["lib/utils/user_command.ex", @exec]
  end

  test "git's vocabulary stays under Quillex.VCS.Git and the engine that uses it" do
    allowed = Path.wildcard("lib/vcs/git/*.ex") ++ ["lib/vcs/git.ex", "lib/vcs/vcs.ex"]
    # The engine, and the boundary declaration that exports the call counter.
    others = ["lib/diff/engine/git_no_index.ex", "lib/quillex.ex"]

    offenders =
      for file <- Path.wildcard("lib/**/*.ex"),
          file not in (others ++ allowed),
          File.read!(file) =~ ~r/VCS\.Git\b/,
          do: file

    assert offenders == []
  end
end
