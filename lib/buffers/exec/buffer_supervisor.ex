defmodule Quillex.BufferSupervisor do
  use DynamicSupervisor

  #   # TODO check if `id` is unique, we could try to use `name` first but should fail if its taken!
  #   # filename also a good id
  #   # TODO check `id` is unique here!

  # start a new buffer from a file
  def start_new_buffer_process(%{filepath: filepath} = args) when is_binary(filepath) do
    # Check if file exists before attempting to read it
    case File.exists?(filepath) do
      true ->
        case Quillex.Files.TextFile.read(filepath) do
          {:ok, file_content} ->
            {lines, ending} = Quillex.Files.TextFile.split(file_content)

            buf =
              Quillex.Structs.BufState.new(
                Map.merge(args, %{
                  data: lines,
                  line_ending: ending,
                  name: Path.basename(filepath),
                  source: %{filepath: filepath}
                })
              )

            do_start_buffer(buf)

          {:error, reason} ->
            {:error, {:failed_to_read_file, reason}}
        end

      false ->
        {:error, :file_not_found}
    end
  end

  def start_new_buffer_process(args) do
    # TODO this could be better (not validated input) but it's ok for now
    buf = Quillex.Structs.BufState.new(args)
    do_start_buffer(buf)
  end

  def start_link(init_arg) do
    DynamicSupervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
  end

  def init(_init_arg) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  def do_start_buffer(%Quillex.Structs.BufState{} = buf) do
    {:ok, _pid} = DynamicSupervisor.start_child(__MODULE__, {Quillex.Buffer.Process, buf})
    buf_ref = Quillex.Buffer.Ref.generate(buf)

    {:ok, buf_ref}
  end

  @doc """
  Stop a buffer that was started here with `do_start_buffer/1` and never given
  to `BufferManager`, which closes the ones it lists itself.
  """
  @spec stop_buffer(String.t()) :: :ok
  def stop_buffer(uuid) when is_binary(uuid) do
    [{pid, _meta}] =
      Registry.lookup(Quillex.BufferRegistry, {uuid, Quillex.Buffer.Process})

    :ok = DynamicSupervisor.terminate_child(__MODULE__, pid)
  end
end
