defmodule Quillex.UserCommandTest do
  @moduledoc "A command line of the user's: its output as it comes, its end, and its being stopped."
  use ExUnit.Case, async: true

  alias Quillex.TestHelpers.ScratchRepo
  alias Quillex.UserCommand

  setup do
    folder = ScratchRepo.folder!()
    on_exit(fn -> ScratchRepo.cleanup(folder) end)
    {:ok, folder: folder}
  end

  defp run(folder, command, env \\ %{}) do
    test = self()

    status =
      UserCommand.run(folder, command,
        env: env,
        output: &send(test, {:output, &1}),
        started: & &1
      )

    {status, heard("")}
  end

  defp heard(text) do
    receive do
      {:output, chunk} -> heard(text <> chunk)
    after
      0 -> text
    end
  end

  defp gone?(file, tries \\ 200) do
    pid = file |> File.read!() |> String.trim()
    {_, status} = System.cmd("kill", ["-0", pid], stderr_to_stdout: true)

    cond do
      status != 0 -> true
      tries == 0 -> false
      true -> Process.sleep(10) && gone?(file, tries - 1)
    end
  end

  test "it is run by the shell, in the folder, and says how it ended", c do
    assert run(c.folder, "pwd; echo wrong >&2; exit 3") == {3, c.folder <> "\nwrong\n"}
    assert run(c.folder, "true && test 1 = 1") == {0, ""}
    assert {127, said} = run(c.folder, "there-is-no-such-command")
    assert said =~ "not found"
    # A signal, as the shell tells of it.
    assert {status, _} = run(c.folder, "sh -c 'kill -9 $$'; exit $?")
    assert status == 137
  end

  test "it reads nothing, and is given what it is told", c do
    assert run(c.folder, "cat; echo $QUILLEX_PROJECT", %{"QUILLEX_PROJECT" => "/a b"}) ==
             {0, "/a b\n"}
  end

  test "output comes while it is still running", c do
    test = self()
    command = "echo first; while [ ! -e go ]; do sleep 0.02; done; echo second"

    task =
      Task.async(fn ->
        UserCommand.run(c.folder, command,
          env: %{},
          output: &send(test, {:output, &1}),
          started: &send(test, {:started, &1})
        )
      end)

    assert_receive {:output, "first\n"}, 2_000
    File.write!(Path.join(c.folder, "go"), "")
    assert Task.await(task) == 0
    assert_receive {:output, "second\n"}
  end

  test "when whoever asked goes, so does it and all it started", c do
    command = "sh -c 'echo $$ > child; sleep 600' & echo $$ > parent; echo up; wait"
    test = self()

    {:ok, asked} =
      Task.start(fn ->
        UserCommand.run(c.folder, command,
          env: %{},
          output: &send(test, {:output, &1}),
          started: &send(test, {:started, &1})
        )
      end)

    assert_receive {:output, "up\n"}, 2_000
    child = Path.join(c.folder, "child")
    assert Enum.any?(1..200, fn _ -> File.exists?(child) or !Process.sleep(10) end)
    Process.exit(asked, :kill)
    # Whoever has to know when it is over can.
    assert_receive {:started, runner}
    ref = Process.monitor(runner)
    assert_receive {:DOWN, ^ref, _, _, _}, 3_000
    assert gone?(child)
    assert gone?(Path.join(c.folder, "parent"))
  end

  test "what the editor was started with as a packaged program is not passed on" do
    env = %{
      "RELEASE_ROOT" => "/opt/quillex",
      "RELEASE_NAME" => "quillex",
      "BINDIR" => "/opt/quillex/erts/bin",
      "ROOTDIR" => "/opt/quillex",
      "HOME" => "/home/me",
      "PATH" => "/opt/quillex/erts/bin:/opt/quillex/bin:/usr/bin"
    }

    changes = Map.new(UserCommand.clean(env))
    assert changes["PATH"] == "/usr/bin"
    for name <- ~w(RELEASE_ROOT RELEASE_NAME BINDIR ROOTDIR), do: assert(changes[name] == false)
    refute Map.has_key?(changes, "HOME")
    assert UserCommand.clean(%{"PATH" => "/usr/bin", "HOME" => "/home/me"}) == []
  end
end
