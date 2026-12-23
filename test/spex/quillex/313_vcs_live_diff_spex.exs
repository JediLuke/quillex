defmodule Quillex.VcsLiveDiffSpex do
  @moduledoc """
  The comparison follows the typing, on both sides, and the scene that holds
  the two panes has no part in it.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias ScenicMcp.Probes

  setup_all do
    {:ok, scratch: start!()}
  end

  defp at(line, col) do
    {:ok, _} = Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {line, col}})
    assert wait_until(fn -> working().cursor == {line, col} end)
    settle()
  end

  # Every message the root scene is sent while `fun` runs.
  defp root_hears(fun) do
    root = Process.whereis(Quillex.RootScene)
    :erlang.trace(root, true, [:receive])
    fun.()
    settle()
    :erlang.trace(root, false, [:receive])
    :erlang.trace_delivered(root)
    assert_receive {:trace_delivered, ^root, _}
    heard([])
  end

  defp heard(acc) do
    receive do
      {:trace, _pid, :receive, message} -> heard([message | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  # The driver tells every scene about input it asked for, and this process
  # asks for state; neither has to do with the comparison.
  defp about_the_document(messages) do
    Enum.reject(messages, fn
      {:"$gen_cast", {:user_input, _}} -> true
      {:"$gen_cast", {:_input, _, _, _}} -> true
      {:"$gen_cast", {:_input, _, _}} -> true
      {:system, _from, _request} -> true
      {:"$gen_call", _from, _request} -> true
      message -> not (inspect(message) =~ ~r/radix_diff|radix_pane|radix_decor|text_changed/)
    end)
  end

  spex "A live comparison" do
    scenario "typing" do
      given_ "a changed file side by side", context do
        enter!()
        show!("lib/calc.ex")
        at(90, 1)
        {:ok, context}
      end

      then_ "a new line is an addition, and the base makes room for it", context do
        fill = base().decorations.fill
        height = caret_height(working())
        started = System.monotonic_time(:millisecond)
        Probes.send_text("new")
        Probes.send_keys("enter", [])

        assert wait_until(fn -> base().decorations.fill == Map.put(fill, 90, 1) end),
               inspect(base().decorations.fill)

        took = System.monotonic_time(:millisecond) - started
        assert took < 500 + 100, "took #{took} ms"
        assert working().decorations.marks[90] == "+"
        settle()
        assert level?()
        assert_in_delta caret_height(working()), height + working().font.size, 1
        {:ok, context}
      end

      then_ "undo takes both away", context do
        # However the editor groups them, the undos end at the text as it was.
        undone? =
          Enum.any?(1..5, fn _ ->
            Probes.send_keys("z", ["ctrl"])
            settle()

            Enum.at(working().lines, 89) == "line 90" and
              Enum.at(working().lines, 90) == "line 91"
          end)

        assert undone?, inspect(Enum.slice(working().lines, 88, 4))

        assert wait_until(fn -> base().decorations.fill == %{101 => 1} end),
               inspect(base().decorations.fill)

        assert wait_until(fn -> working().decorations.marks == %{100 => "~", 101 => "+"} end),
               inspect(working().decorations.marks)

        {:ok, context}
      end

      then_ "an edited line is changed on both sides", context do
        at(50, 1)
        Probes.send_text("x")
        assert wait_until(fn -> base().decorations.marks[50] == "~" end)
        assert working().decorations.marks[50] == "~"
        settle()
        assert says(:working_header) =~ "change 1 of 2"
        Probes.send_keys("z", ["ctrl"])
        assert wait_until(fn -> not is_map_key(base().decorations.marks, 50) end)
        {:ok, context}
      end

      then_ "the root scene heard nothing of it", context do
        at(60, 1)

        messages =
          root_hears(fn ->
            Probes.send_text("typed")
            assert wait_until(fn -> base().decorations.marks[60] == "~" end)
          end)

        assert about_the_document(messages) == []
        Probes.send_keys("z", ["ctrl"])
        settle()
        {:ok, context}
      end
    end

    scenario "lines that come and go above the view" do
      then_ "the blank rows that face them do not move the caret, and the panes stay level",
            context do
        at(150, 1)
        height = caret_height(working())
        ref = root_state().active_buf

        # Lines 10 to 14 are deleted, and the caret put back on its line.
        {:ok, _} =
          Quillex.Buffer.dispatch(ref, [
            {:set_cursor, {10, 1}},
            :delete_line,
            :delete_line,
            :delete_line,
            :delete_line,
            :delete_line,
            {:set_cursor, {145, 1}}
          ])

        assert wait_until(fn -> working().decorations.fill == %{10 => 5} end),
               inspect(working().decorations)

        settle()
        assert level?()
        assert working().cursor == {145, 1}
        # Five rows up, as in any editor when five lines above it go. The five
        # blank rows that then come in their place are above it and move the
        # view along, so that the line being typed on does not jump.
        assert_in_delta caret_height(working()), height - 5 * working().font.size, 1
        {:ok, context}
      end
    end

    scenario "back to what it was" do
      then_ "with the base's text there is nothing marked, and the header says so", context do
        ref = root_state().active_buf
        text = Enum.join(base().lines, "\n")
        {:ok, _} = Quillex.Buffer.dispatch(ref, [:select_all, {:insert, text, :at_cursor}])
        assert wait_until(fn -> says(:working_header) =~ "No differences" end)
        settle()
        assert working().decorations.marks == %{}
        assert base().decorations.fill == %{}
        assert level?()
        {:ok, context}
      end
    end
  end
end
