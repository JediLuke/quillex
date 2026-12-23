defmodule Quillex.Buffer.Process do
  @moduledoc """
  The buffer GenServer. Runs under the Buffer supervision tree (not the GUI).

  User input is ignored here — the GUI component converts input to actions and
  sends them via `handle_call/handle_cast({:action, ...})`. Buffer state changes
  are broadcast over PubSub so the GUI can re-render.
  """
  use GenServer
  require Logger

  def fetch_buf(%{uuid: uuid} = buf_ref) when is_binary(uuid) do
    Quillex.Buffer.BufferManager.call_buffer(buf_ref, :get_state)
  end

  def start_link(%Quillex.Structs.BufState{} = buf) do
    buf_tag = {buf.uuid, __MODULE__}
    via_tuple = {:via, Registry, {Quillex.BufferRegistry, buf_tag}}
    GenServer.start_link(__MODULE__, buf, name: via_tuple)
  end

  def init(%Quillex.Structs.BufState{} = buf) do
    # Each buffer process IS a RadixCache store: it registers a retained
    # Scenic.PubSub source and publishes its full BufState after every reduce.
    Scenic.PubSub.register(Quillex.RadixCache.Sources.buffer(buf.uuid))
    Scenic.PubSub.publish(Quillex.RadixCache.Sources.buffer(buf.uuid), without_history(buf))
    {:ok, buf}
  end

  def handle_call(:get_state, _from, state) do
    {:reply, {:ok, without_history(state)}, state}
  end

  # The cleanliness check and replacement share this process turn. A watcher
  # must not fetch "clean", race a keystroke, and then overwrite that edit.
  def handle_call({:reload_from_disk_if_clean, _lines, _ending}, _from, %{dirty?: true} = state) do
    {:reply, {:error, :dirty}, state}
  end

  def handle_call({:reload_from_disk_if_clean, lines, ending}, _from, state)
      when is_list(lines) do
    case apply_actions(state, [{:reload_from_disk, lines}, {:set_line_ending, ending}]) do
      {:ok, new_state} -> {:reply, {:ok, new_state}, new_state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:action, actions}, _from, state) when is_list(actions) do
    if read_only_violation?(state, actions) do
      {:reply, {:error, :read_only}, state}
    else
      case apply_actions(state, actions) do
        {:ok, new_state} -> {:reply, {:ok, new_state}, new_state}
        {:error, reason} -> {:reply, {:error, reason}, state}
      end
    end
  end

  def handle_call({:action, a}, from, state) when is_tuple(a) or is_atom(a) do
    handle_call({:action, [a]}, from, state)
  end

  # Handle async action casts from TextField (store_backed mode)
  def handle_cast({:action, actions}, state) when is_list(actions) do
    if read_only_violation?(state, actions) do
      Logger.warning("Rejected content mutation for read-only buffer #{state.uuid}")
      {:noreply, state}
    else
      case apply_actions(state, actions) do
        {:ok, new_state} ->
          {:noreply, new_state}

        {:error, reason} ->
          Logger.warning("Rejected buffer actions #{inspect(actions)}: #{inspect(reason)}")
          {:noreply, state}
      end
    end
  end

  def handle_cast({:action, a}, state) when is_tuple(a) or is_atom(a) do
    handle_cast({:action, [a]}, state)
  end

  # Clipboard shell-outs leave port-closed messages behind
  def handle_info({_port, :closed}, state) do
    {:noreply, state}
  end

  # The single reduce-and-broadcast path shared by call and cast entry points.
  defp apply_actions(state, actions) do
    result =
      Enum.reduce_while(actions, {:ok, state}, fn action, {:ok, state_acc} ->
        try do
          case apply_effect_boundary(state_acc, action) do
            %Quillex.Structs.BufState{} = new_state -> {:cont, {:ok, new_state}}
            :ignore -> {:halt, {:error, {:invalid_action, action, "unsupported action"}}}
            other -> {:halt, {:error, {:invalid_action_result, action, other}}}
          end
        rescue
          error in FunctionClauseError ->
            {:halt, {:error, {:invalid_action, action, Exception.message(error)}}}

          error ->
            {:halt, {:error, {:action_failed, action, Exception.message(error)}}}
        end
      end)

    with {:ok, new_state} <- result do
      # Whatever changed the text — typing, undo, a reload from disk, a
      # project-wide replace — the active search must describe the text as
      # it is now. Stale positions drew highlights on lines that no longer
      # held the match (or held nothing at all).
      new_state = Quillex.Buffer.Core.Search.resync(new_state, state)

      # Edge-cast display metadata to the buffer-list store only on transition,
      # so the tab bar's Refs stay fresh without per-keystroke list publishes
      if new_state.dirty? != state.dirty? or new_state.name != state.name or
           new_state.source != state.source or
           new_state.external_change != state.external_change do
        Quillex.Buffer.BufferManager.update_buffer_meta(new_state.uuid, %{
          dirty?: new_state.dirty?,
          name: new_state.name,
          path: source_path(new_state.source),
          external_change: new_state.external_change
        })
      end

      Scenic.PubSub.publish(
        Quillex.RadixCache.Sources.buffer(new_state.uuid),
        without_history(new_state)
      )

      {:ok, new_state}
    end
  end

  defp source_path(%{filepath: path}) when is_binary(path), do: path
  defp source_path(_source), do: nil

  # Clipboard access is an effect and therefore belongs at the process shell,
  # never in the pure editing reducer. Effectful commands are translated into
  # ordinary document actions only after their side effect succeeds.
  defp apply_effect_boundary(%{selection: nil} = state, {:copy, :selection}), do: state
  defp apply_effect_boundary(%{selection: nil} = state, {:cut, :selection}), do: state

  defp apply_effect_boundary(state, {:copy, :selection}) do
    text = selected_text(state)

    if copy_to_clipboard(text) == :ok do
      action_feedback("Copied #{feedback_preview(text)}")
    end

    state
  end

  defp apply_effect_boundary(state, {:cut, :selection}) do
    case state |> selected_text() |> Quillex.Buffer.ClipboardAdapter.copy_result() do
      :ok ->
        action_feedback("Cut #{state |> selected_text() |> feedback_preview()}")
        Quillex.Buffer.Process.Reducer.process(state, {:delete, :selection})

      {:error, reason} ->
        clipboard_failed(:cut, reason)
        state
    end
  end

  defp apply_effect_boundary(state, {:yank, :line, :under_cursor}) do
    state.data |> Enum.at(state.cursor.line - 1, "") |> copy_to_clipboard()
    state
  end

  defp apply_effect_boundary(state, {:paste, :at_cursor}) do
    case Quillex.Buffer.ClipboardAdapter.paste_result() do
      "" ->
        # Nothing to paste is not an edit. It used to insert "", which marked
        # a saved file unsaved and said "Pasted ''" (QA B-071).
        action_feedback("Nothing to paste: the clipboard is empty")
        state

      text when is_binary(text) ->
        action_feedback("Pasted #{feedback_preview(text)}")
        Quillex.Buffer.Process.Reducer.process(state, {:insert, text, :at_cursor})

      {:error, reason} ->
        clipboard_failed(:paste, reason)
        state
    end
  end

  defp apply_effect_boundary(state, {:paste, :line, :at_cursor}) do
    case Quillex.Buffer.ClipboardAdapter.paste_result() do
      text when is_binary(text) ->
        action_feedback("Pasted line #{feedback_preview(text)}")

        Quillex.Buffer.Process.Reducer.process(
          state,
          {:insert, :line, text, :below_cursor_line}
        )

      {:error, reason} ->
        clipboard_failed(:paste, reason)
        state
    end
  end

  # The Tab key over a selection spanning lines indents them (QA B-063).
  # Only the key arrives as this bare insert: a pasted tab comes through
  # {:paste, :at_cursor} above and replaces the selection, as a paste does.
  defp apply_effect_boundary(
         %{selection: %{start: {l1, _}, end: {l2, _}}} = state,
         {:insert, "\t", :at_cursor}
       )
       when l1 != l2 do
    Quillex.Buffer.Process.Reducer.process(state, {:indent, :selection})
  end

  defp apply_effect_boundary(state, action) do
    new_state = Quillex.Buffer.Process.Reducer.process(state, action)

    case action do
      :undo when new_state != state -> action_feedback("Applied undo")
      :redo when new_state != state -> action_feedback("Applied redo")
      _ -> :ok
    end

    new_state
  end

  defp copy_to_clipboard(text) do
    case Quillex.Buffer.ClipboardAdapter.copy_result(text) do
      :ok -> :ok
      {:error, reason} -> clipboard_failed(:copy, reason)
    end
  end

  defp clipboard_failed(operation, reason) do
    label = operation |> Atom.to_string() |> String.capitalize()
    Quillex.RadixCache.ViewStore.show_status("#{label} failed: #{reason}", :error)
    :error
  end

  defp action_feedback(message), do: Quillex.RadixCache.ViewStore.show_action_feedback(message)

  defp feedback_preview(text) do
    preview =
      text
      |> String.replace(~r/\s+/, " ")
      |> String.slice(0, 40)

    suffix = if String.length(text) > 40, do: "…", else: ""
    "'#{preview}#{suffix}'"
  end

  defp selected_text(state), do: Quillex.Buffer.Core.Selection.selected_text(state)

  # The undo and redo stacks hold up to 100 copies of the document, and
  # nothing outside this process reads them. Message passing and ETS keep
  # no sharing, so publishing them copied every one on each keystroke
  # (QA [T9-S4]).
  defp without_history(buf), do: %{buf | undo_stack: [], redo_stack: []}

  defp read_only_violation?(%{read_only?: false}, _actions), do: false

  defp read_only_violation?(%{read_only?: true}, actions) do
    Enum.any?(actions, &mutating_action?/1)
  end

  defp mutating_action?({action, _})
       when action in [:delete, :newline, :indent, :unindent, :set_data, :cut],
       do: true

  defp mutating_action?({action, _, _})
       when action in [:insert, :replace, :replace_all, :replace_matches],
       do: true

  defp mutating_action?({:insert, _, _, _}), do: true
  defp mutating_action?({:replace_matches, _, _, _}), do: true
  defp mutating_action?({:replace_lines, _, _, _, _}), do: true
  defp mutating_action?({:paste, _}), do: true
  defp mutating_action?({:paste, _, _}), do: true
  defp mutating_action?(:delete_line), do: true
  defp mutating_action?(:empty_buffer), do: true
  defp mutating_action?(:undo), do: true
  defp mutating_action?(:redo), do: true
  defp mutating_action?(_), do: false
end
