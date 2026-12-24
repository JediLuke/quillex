defmodule Quillex.UserCommand do
  @moduledoc """
  Runs a command line the user has typed, as a terminal in that folder would, and
  the only place that does. What it does is the user's affair: it is shown in full
  and agreed to before it comes here.

  It is given to `sh`, reads an empty input, and what it prints, errors included,
  is handed on as it comes.

  ## Cancelling

  As with git (`Quillex.VCS.Git.Exec`), there is nothing to call: when the process
  that asked goes, the command is told to stop, and so is all that it started.
  """

  # How long one told to stop is given before it is killed outright.
  @stop_grace_ms 1_000

  @doc """
  Run `command` in `folder` and return its exit status, however long it takes.

    * `:env` - variables to give it, beside the user's own
    * `:output` - called with each piece of what it prints, by another process
    * `:started` - called with that process, by itself, before the command is run.
      It ends when the command has: for whoever cancels, and has to know when
  """
  @spec run(Path.t(), String.t(),
          env: %{String.t() => String.t()},
          output: (binary() -> term()),
          started: (pid() -> term())
        ) :: non_neg_integer()
  def run(folder, command, opts) when is_binary(command) do
    caller = self()
    env = Keyword.fetch!(opts, :env)
    output = Keyword.fetch!(opts, :output)
    started = Keyword.fetch!(opts, :started)

    # Not linked: it has to outlive a cancelled caller for as long as stopping takes.
    Quillex.VCS.TaskSupervisor
    |> Task.Supervisor.async_nolink(fn ->
      started.(self())
      own_port(caller, folder, command, env, output)
    end)
    |> Task.await(:infinity)
  end

  defp own_port(caller, folder, command, env, output) do
    # So that the editor quitting is a message, handled like a cancel.
    Process.flag(:trap_exit, true)
    caller_ref = Process.monitor(caller)

    port =
      Port.open({:spawn_executable, System.find_executable("sh")}, [
        :binary,
        :exit_status,
        :hide,
        :stderr_to_stdout,
        args: ["-c", ~s(exec sh -c "$0" </dev/null), command],
        cd: folder,
        env:
          for(
            {name, value} <- clean(System.get_env()) ++ Map.to_list(env),
            do: {to_charlist(name), value && to_charlist(value)}
          )
      ])

    listen(port, os_pid(port), caller_ref, output)
  end

  defp listen(port, os_pid, caller_ref, output) do
    receive do
      {^port, {:data, chunk}} ->
        output.(chunk)
        listen(port, os_pid, caller_ref, output)

      {^port, {:exit_status, status}} ->
        status

      {:DOWN, ^caller_ref, :process, _pid, _reason} ->
        stop(port, os_pid)

      {:EXIT, from, _reason} when is_pid(from) ->
        stop(port, os_pid)
    end
  end

  # The port's child leads its own process group: the negative number is all of it.
  defp stop(_port, :exited), do: :stopped

  defp stop(port, os_pid) do
    signal("-TERM", os_pid)

    receive do
      {^port, {:exit_status, _status}} -> :ok
    after
      @stop_grace_ms -> :ok
    end

    # Also when the shell went at once: what it started may be slower to go.
    signal("-KILL", os_pid)
    :stopped
  end

  # The status is not looked at: there may be nothing left to stop.
  defp signal(name, os_pid),
    do: System.cmd("kill", [name, "--", "-#{os_pid}"], stderr_to_stdout: true)

  defp os_pid(port) do
    case Port.info(port, :os_pid) do
      {:os_pid, os_pid} -> os_pid
      nil -> :exited
    end
  end

  @doc """
  What has to be different in `env` for the command to find the user's programs and
  not the ones this editor was packaged with (its Erlang, in a release): a list of
  names with a value, or false for one that is taken out.
  """
  @spec clean(%{String.t() => String.t()}) :: [{String.t(), String.t() | false}]
  def clean(%{"RELEASE_ROOT" => root, "PATH" => path} = env) do
    names =
      for {name, _value} <- env,
          String.starts_with?(name, "RELEASE_") or name in ~w(BINDIR ROOTDIR EMU PROGNAME),
          do: {name, false}

    own = for dir <- String.split(path, ":"), not String.starts_with?(dir, root), do: dir
    [{"PATH", Enum.join(own, ":")} | names]
  end

  def clean(_not_packaged), do: []
end
