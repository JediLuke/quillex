defmodule Quillex.VCS.Git.ExecTest do
  # Not async: these swap the git executable, which is global.
  use ExUnit.Case, async: false

  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.VCS.Error
  alias Quillex.VCS.Git.Exec

  setup do
    folder = ScratchRepo.folder!()

    on_exit(fn ->
      Application.delete_env(:quillex, :git_executable)
      ScratchRepo.cleanup(folder)
    end)

    {:ok, folder: folder}
  end

  # Stands in for git: a script that does what the test needs.
  defp fake_git(folder, body) do
    path = Path.join(folder, "fake-git")
    File.write!(path, "#!/bin/sh\n" <> body)
    File.chmod!(path, 0o755)
    Application.put_env(:quillex, :git_executable, path)
  end

  defp leftovers, do: Path.wildcard(Path.join(System.tmp_dir!(), "quillex-#{System.pid()}-*"))

  defp eventually(check, tries \\ 200) do
    cond do
      check.() -> :ok
      tries == 0 -> flunk("never became true")
      true -> Process.sleep(10) && eventually(check, tries - 1)
    end
  end

  test "stdout is the answer, and stderr is not mixed into it", %{folder: folder} do
    fake_git(folder, "echo out; echo err >&2")
    assert Exec.run(folder, ["x"]) == {:ok, "out\n"}
  end

  test "a failure carries git's own first line, and all of it as detail", %{folder: folder} do
    assert {:error, %Error{kind: :failed} = error} = Exec.run(folder, ["status"])
    assert error.message =~ "fatal: not a git repository"

    fake_git(folder, "echo 'fatal: one' >&2; echo two >&2; exit 3")

    assert Exec.run(folder, []) ==
             {:error, %Error{kind: :failed, message: "fatal: one", detail: "fatal: one\ntwo"}}
  end

  test "arguments are passed as they are, bytes and shell characters included", %{folder: folder} do
    arguments = ["$(touch pwned); `id`", "a b", "new\nline", "-x", <<"lat", 0xE9>>]
    fake_git(folder, ~S(while [ "$1" != "--" ]; do shift; done; shift; printf '%s\0' "$@"))

    assert {:ok, output} = Exec.run(folder, ["--" | arguments])
    assert output == Enum.map_join(arguments, &(&1 <> <<0>>))
    refute File.exists?(Path.join(folder, "pwned"))
  end

  test "the environment and overrides are ours, whatever the user's are", %{folder: folder} do
    System.put_env("GIT_DIR", "/nowhere")
    System.put_env("GIT_EXTERNAL_DIFF", "/bin/false")
    on_exit(fn -> Enum.each(["GIT_DIR", "GIT_EXTERNAL_DIFF"], &System.delete_env/1) end)

    fake_git(folder, ~S(echo "$@"; env))
    {:ok, read} = Exec.run(folder, ["cmd"])

    for flag <- [
          "--no-pager",
          "--literal-pathspecs",
          "-c core.quotePath=false",
          "-c color.ui=false",
          "-c core.fsmonitor=false",
          "-c core.safecrlf=false",
          "-c core.hooksPath=/dev/null"
        ],
        do: assert(read =~ flag)

    for setting <- ["LC_ALL=C", "GIT_TERMINAL_PROMPT=0", "GIT_PAGER=cat", "GIT_EDITOR=false"],
        do: assert(read =~ setting)

    assert read =~ "GIT_OPTIONAL_LOCKS=0"
    refute read =~ "GIT_DIR"
    refute read =~ "GIT_EXTERNAL_DIFF"

    {:ok, write} = Exec.run(folder, ["cmd"], kind: :write)
    refute write =~ "GIT_OPTIONAL_LOCKS"
  end

  test "a git that takes too long is stopped, with everything it started", %{folder: folder} do
    pids = Path.join(folder, "pids")
    fake_git(folder, "sleep 600 & echo $! $$ > #{pids}; wait")

    assert {:error, %Error{kind: :timeout}} = Exec.run(folder, [], timeout: 200)

    for pid <- pids |> File.read!() |> String.split() do
      eventually(fn -> not running?(pid) end)
    end

    assert leftovers() == []
  end

  test "when the caller is shut down git stops and leaves nothing behind", %{folder: folder} do
    pids = Path.join(folder, "pids")
    fake_git(folder, "echo $$ > #{pids}; cat target; exec sleep 600")

    task =
      Task.Supervisor.async_nolink(Quillex.VCS.TaskSupervisor, fn ->
        Exec.run_on_files(%{"target" => "secret"}, [], timeout: 60_000)
      end)

    eventually(fn -> File.exists?(pids) and File.read!(pids) != "" end)
    assert [_private] = leftovers()
    [pid] = pids |> File.read!() |> String.split()

    Task.shutdown(task, :brutal_kill)

    eventually(fn -> not running?(pid) end)
    eventually(fn -> leftovers() == [] end)
  end

  test "input files are the working directory of git, readable by nobody else", %{folder: folder} do
    fake_git(folder, "cat one; ls; stat -c %a ..")

    assert {:ok, %{status: 0, stdout: "1one\ntwo\n700\n"}} =
             Exec.run_on_files(%{"one" => "1", "two" => "2"}, [])

    assert leftovers() == []
  end

  test "a missing folder is an error, not a crash", %{folder: folder} do
    assert {:error, %Error{message: "No such folder" <> _}} =
             Exec.run(Path.join(folder, "gone"), ["status"])
  end

  test "no git, and one that is too old, are told apart", %{folder: folder} do
    Application.put_env(:quillex, :git_executable, Path.join(folder, "nothing-here"))
    assert {:error, %Error{kind: :not_installed}} = Exec.check_version()

    fake_git(folder, "echo 'git version 2.30.9'")
    assert {:error, %Error{kind: :too_old, message: message}} = Exec.check_version()
    assert message == "Quillex needs git 2.31 or newer (found: 2.30.9)"

    fake_git(folder, "echo 'git version 3.0.1 (Apple Git-200)'")
    assert Exec.check_version() == :ok
  end

  test "every start is counted, and only starts", %{folder: folder} do
    fake_git(folder, "exit 0")
    before = Exec.call_count()
    Exec.run(folder, [])
    Exec.run(Path.join(folder, "gone"), [])
    assert Exec.call_count() == before + 1
  end

  # A finished child of the VM may linger as a zombie until it is reaped.
  defp running?(pid) do
    case File.read("/proc/#{pid}/stat") do
      {:ok, stat} -> not (stat =~ ~r/\) Z /)
      {:error, _gone} -> false
    end
  end
end
