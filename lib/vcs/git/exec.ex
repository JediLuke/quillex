defmodule Quillex.VCS.Git.Exec do
  @moduledoc """
  The one place Quillex runs git.

  Every call goes through a port in a task of its own, with arguments as a
  list, stderr kept apart from stdout, a timeout, and an environment and
  configuration under which neither the user's settings nor the repository's
  can change what the output means or start a program of their choosing.

  A port cannot keep stderr separate, so git is started as the constant script
  `exec "$@" 2>"$0"`: the shell only ever parses that text, and everything else
  reaches it as arguments.

  ## Cancelling

  There is nothing to call. The task watches the process that asked, and when
  that process goes (a store shutting down the task whose answer it no longer
  wants) it signals git's whole process group and removes the temporary files.
  Closing the port alone would leave git running to completion.

  See `docs/version-control/ARCHITECTURE.md`, section 8.
  """

  alias Quillex.VCS.Error

  @type result :: %{status: non_neg_integer(), stdout: binary(), stderr: binary()}
  @typedoc """
    * `:kind` - a `:read` (the default) never takes a lock; a `:write` may
    * `:timeout` - in milliseconds
    * `:inputs` - files for git to read, name to content. They are written to
      the private folder, and `{:input, name}` among the arguments stands for
      where: a port cannot close stdin, so a git reading it would never finish
    * `:hooks` - `:user` for the one command that is the user's own act, a
      commit: the repository's hooks run, in the user's own locale
  """
  @type opts :: [
          kind: :read | :write,
          timeout: pos_integer(),
          inputs: %{String.t() => iodata()},
          hooks: :none | :user
        ]
  @type argument :: binary() | {:input, String.t()}

  @minimum_version {2, 31}
  @default_timeout_ms 2_000
  # How long a git told to stop is given before it is killed outright.
  @stop_grace_ms 500

  @script ~s(exec "$@" 2>"$0")

  @flags [
    "--no-pager",
    "--literal-pathspecs",
    "-c",
    "core.quotePath=false",
    "-c",
    "color.ui=false",
    "-c",
    "core.fsmonitor=false",
    "-c",
    "core.safecrlf=false"
  ]

  # The editor's own commands fire none.
  @no_hooks ["-c", "core.hooksPath=/dev/null"]

  @environment [
    {~c"GIT_TERMINAL_PROMPT", ~c"0"},
    {~c"GIT_PAGER", ~c"cat"},
    {~c"GIT_EDITOR", ~c"false"},
    {~c"GIT_EXTERNAL_DIFF", false},
    {~c"GIT_DIR", false},
    {~c"GIT_WORK_TREE", false},
    {~c"GIT_INDEX_FILE", false}
  ]

  @doc "Run git in `dir`. Any exit status but 0 is an error, in git's own words."
  @spec run(Path.t(), [argument()], opts()) :: {:ok, binary()} | {:error, Error.t()}
  def run(dir, args, opts \\ []) do
    case run_status(dir, args, opts) do
      {:ok, %{status: 0, stdout: stdout}} -> {:ok, stdout}
      {:ok, result} -> {:error, failure(result)}
      {:error, %Error{}} = error -> error
    end
  end

  @doc """
  Run git in `dir` and return whatever it exited with, for the commands whose
  exit status is an answer. An error here means git did not finish.
  """
  @spec run_status(Path.t(), [argument()], opts()) :: {:ok, result()} | {:error, Error.t()}
  def run_status(dir, args, opts \\ []) do
    if opts[:kind] == :write, do: assert_writable!(dir)

    if File.dir?(dir),
      do: execute({:folder, dir}, args, opts),
      else: {:error, %Error{kind: :failed, message: "No such folder: #{printable(dir)}"}}
  end

  @doc """
  Raises for a folder that is not to be written to. Where the application's
  `:vcs_writes_only_in` names a prefix, as it does in the tests, that is every
  folder but those directly in the temporary directory with such a name, and the
  folders directly in one of those: a copy for bisecting is one.
  """
  @spec assert_writable!(Path.t()) :: :ok
  def assert_writable!(dir) do
    case Application.get_env(:quillex, :vcs_writes_only_in) do
      nil ->
        :ok

      prefix ->
        scratch? = &(String.starts_with?(Path.basename(&1), prefix) and in_temporary_folder?(&1))

        if scratch?.(dir) or scratch?.(Path.dirname(dir)),
          do: :ok,
          else: raise(ArgumentError, "not a scratch repository: #{inspect(dir)}")
    end
  end

  # The same folder, whatever links lead to it.
  defp in_temporary_folder?(dir) do
    identity = fn path -> path |> File.stat!() |> Map.take([:inode, :major_device]) end
    identity.(Path.dirname(dir)) == identity.(System.tmp_dir!())
  end

  @doc """
  Run git over `files` (name to content), written to a private folder that is
  its working directory and is gone when this returns.
  """
  @spec run_on_files(%{String.t() => iodata()}, [binary()], opts()) ::
          {:ok, result()} | {:error, Error.t()}
  def run_on_files(files, args, opts \\ []) when is_map(files),
    do: execute({:files, files}, args, opts)

  @doc "The error a finished command amounts to: git's first line, and all it said."
  @spec failure(result()) :: Error.t()
  def failure(%{status: status, stderr: stderr}) do
    case printable(stderr) do
      "" ->
        %Error{kind: :failed, message: "git exited with status #{status} and no message"}

      detail ->
        [message | _] = String.split(detail, "\n", parts: 2)
        %Error{kind: kind(message, detail), message: message, detail: detail}
    end
  end

  @doc """
  `:ok` when git is installed and new enough. Asked once: the answer for an
  installed git is remembered.
  """
  @spec check_version() :: :ok | {:error, Error.t()}
  def check_version do
    key = {__MODULE__, :version_checked, executable()}

    if :persistent_term.get(key, false) do
      :ok
    else
      with {:ok, %{status: 0, stdout: stdout}} <- run_on_files(%{}, ["version"]),
           :ok <- supported(stdout) do
        :persistent_term.put(key, true)
      else
        {:ok, result} -> {:error, failure(result)}
        {:error, %Error{}} = error -> error
      end
    end
  end

  @doc "How many times git has been started since the editor was."
  @spec call_count() :: non_neg_integer()
  def call_count, do: :counters.get(counter(), 1)

  # ── The task that owns the port ──

  defp execute(where, args, opts) do
    case executable() do
      nil ->
        {:error,
         %Error{
           kind: :not_installed,
           message: "Quillex needs git #{minimum()} or newer; none found"
         }}

      git ->
        caller = self()
        timeout = Keyword.get(opts, :timeout, @default_timeout_ms)
        hooks = Keyword.get(opts, :hooks, :none)

        environment =
          @environment ++ kind_environment(Keyword.get(opts, :kind, :read)) ++ locale(hooks)

        flags = if hooks == :user, do: @flags, else: @flags ++ @no_hooks
        run = %{git: git, flags: flags, args: args, inputs: Keyword.get(opts, :inputs, %{})}

        # Not linked: it has to outlive a cancelled caller for as long as it
        # takes to stop git and clear up.
        Quillex.VCS.TaskSupervisor
        |> Task.Supervisor.async_nolink(fn ->
          own_port(caller, run, where, environment, timeout)
        end)
        |> Task.await(:infinity)
    end
  end

  defp own_port(caller, run, where, environment, timeout) do
    # So that the supervisor stopping us is a message, handled like a cancel.
    Process.flag(:trap_exit, true)
    caller_ref = Process.monitor(caller)
    Process.send_after(self(), :timeout, timeout)
    private = private_folder!()

    try do
      # The stderr file is outside the folder git is given, so nothing in it
      # is mistaken for input.
      stderr_file = Path.join(private, "stderr")
      {cwd, extra_environment} = working_folder(where, private)
      args = Enum.map(run.args, &argument(&1, run.inputs, private))

      port =
        Port.open({:spawn_executable, System.find_executable("sh")}, [
          :binary,
          :exit_status,
          :hide,
          args: ["-c", @script, stderr_file, run.git] ++ run.flags ++ args,
          cd: cwd,
          env: environment ++ extra_environment
        ])

      :counters.add(counter(), 1, 1)

      case collect(port, os_pid(port), caller_ref, []) do
        {:exited, status, stdout} ->
          {:ok, %{status: status, stdout: stdout, stderr: File.read!(stderr_file)}}

        :timeout ->
          {:error, %Error{kind: :timeout, message: "git gave no answer in #{timeout} ms"}}

        :cancelled ->
          :cancelled
      end
    after
      File.rm_rf!(private)
    end
  end

  defp argument({:input, name}, inputs, private) do
    path = Path.join(private, "input-" <> name)
    File.write!(path, Map.fetch!(inputs, name))
    path
  end

  defp argument(argument, _inputs, _private), do: argument

  defp working_folder({:folder, dir}, _private), do: {dir, []}

  defp working_folder({:files, files}, private) do
    folder = Path.join(private, "files")
    File.mkdir!(folder)
    Enum.each(files, fn {name, content} -> File.write!(Path.join(folder, name), content) end)
    # A temporary directory inside somebody's repository must not lend these
    # files that repository's attributes and line-ending rules.
    {folder, [{~c"GIT_CEILING_DIRECTORIES", String.to_charlist(private)}]}
  end

  defp collect(port, os_pid, caller_ref, chunks) do
    receive do
      {^port, {:data, chunk}} ->
        collect(port, os_pid, caller_ref, [chunk | chunks])

      {^port, {:exit_status, status}} ->
        {:exited, status, chunks |> Enum.reverse() |> IO.iodata_to_binary()}

      :timeout ->
        stop(port, os_pid)
        :timeout

      {:DOWN, ^caller_ref, :process, _pid, _reason} ->
        stop(port, os_pid)
        :cancelled

      {:EXIT, from, _reason} when is_pid(from) ->
        stop(port, os_pid)
        :cancelled
    end
  end

  # The port's child leads its own process group, so the negative pid reaches
  # git and anything git started.
  defp stop(_port, :exited), do: :ok

  defp stop(port, os_pid) do
    signal("-TERM", os_pid)

    receive do
      {^port, {:exit_status, _status}} -> :ok
    after
      @stop_grace_ms -> signal("-KILL", os_pid)
    end
  end

  # The status is not looked at: a git that finished first is already gone.
  defp signal(name, os_pid),
    do: System.cmd("kill", [name, "--", "-#{os_pid}"], stderr_to_stdout: true)

  # A quick git can be finished, and its port closed, before we ask.
  defp os_pid(port) do
    case Port.info(port, :os_pid) do
      {:os_pid, os_pid} -> os_pid
      nil -> :exited
    end
  end

  # The name is random and creating it must succeed, so nobody can have put
  # one there first; the content of open files passes through here.
  defp private_folder! do
    name = "quillex-#{System.pid()}-#{Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)}"
    path = Path.join(System.tmp_dir!(), name)
    File.mkdir!(path)
    File.chmod!(path, 0o700)
    path
  end

  # ── Settings, version, errors ──

  # A read never takes a lock, so it can never get in the way of an agent's git.
  defp kind_environment(:read), do: [{~c"GIT_OPTIONAL_LOCKS", ~c"0"}]
  defp kind_environment(:write), do: []

  defp executable,
    do: System.find_executable(Application.get_env(:quillex, :git_executable, "git"))

  defp supported(output) do
    [found, major, minor] = Regex.run(~r/(\d+)\.(\d+)[^\s]*/, output)

    if {String.to_integer(major), String.to_integer(minor)} >= @minimum_version do
      :ok
    else
      {:error,
       %Error{
         kind: :too_old,
         message: "Quillex needs git #{minimum()} or newer (found: #{found})"
       }}
    end
  end

  defp minimum do
    {major, minor} = @minimum_version
    "#{major}.#{minor}"
  end

  # What a repository's hooks print, and how they read file names, is the
  # user's affair; what the editor reads has to be in one language.
  defp locale(:user), do: []
  defp locale(:none), do: [{~c"LC_ALL", ~c"C"}, {~c"LANGUAGE", false}]

  # Matched under LC_ALL=C, and only to say WHICH failure it was. The name of
  # the lock is the same in every language.
  defp kind(message, detail) do
    cond do
      message =~ ~r/index\.lock|^fatal: .*\.lock'/ ->
        :locked

      detail =~ ~r/^error: .*: patch does not apply$/m ->
        :stale_patch

      message =~
          ~r/bad revision|bad object|ambiguous argument|[Nn]ot a valid object name|invalid object name/ ->
        :bad_revision

      true ->
        :failed
    end
  end

  defp printable(bytes), do: bytes |> String.replace_invalid() |> String.trim()

  defp counter do
    case :persistent_term.get({__MODULE__, :calls}, nil) do
      nil ->
        counter = :counters.new(1, [])
        :persistent_term.put({__MODULE__, :calls}, counter)
        counter

      counter ->
        counter
    end
  end
end
