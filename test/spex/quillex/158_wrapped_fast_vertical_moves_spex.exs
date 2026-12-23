defmodule Quillex.WrappedFastVerticalMovesSpex do
  @moduledoc """
  With word wrap on, every Up/Down press counts, however fast they come.

  Under wrap the editor works out "the row below" itself and tells the
  buffer an absolute position. It worked that out from where the buffer last
  said the caret was, so a second press made before the buffer answered the
  first sent the same position again, and the press was lost: Down ×5 on a
  big file stopped on line 3, and Shift+Down ×2 selected one line (QA B-184).
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  # Big enough that the buffer's answer to a move is slower than the next
  # key press.
  @line_count 100_000

  defp line(i), do: "row #{i}"

  defp buffer_for(path), do: Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))

  defp snapshot(path) do
    {:ok, snapshot} = Quillex.Buffer.fetch(buffer_for(path))
    snapshot
  end

  defp wait_until(fun, attempts \\ 50)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  # The pane draws a big file behind the buffer: wait until it has caught up
  # before the next burst, so each burst starts from a settled caret.
  defp settled(path) do
    assert wait_until(
             fn -> SemanticHelpers.get_cursor_position() == snapshot(path).cursor end,
             300
           ),
           "the pane never caught up with the buffer"
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    path =
      Path.join(System.tmp_dir!(), "quillex_wrap_fast_#{System.unique_integer([:positive])}.txt")

    File.write!(path, Enum.map(1..@line_count, &(line(&1) <> "\n")))
    :ok = Quillex.TestHelpers.FileOpener.open_file(path)

    assert wait_until(fn -> Path.basename(path) in SemanticHelpers.get_tab_labels() end),
           "the big file never got a tab"

    # AppReset turned wrap off; the View menu turns it on, as a user would.
    Probes.click_element("icon_menu_view")
    Process.sleep(200)
    Probes.click_element("icon_menu_view_word_wrap")
    Process.sleep(500)
    # The View menu stays open after a checkbox and holds the keyboard.
    RealKeys.key(:key_esc)
    %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
    Probes.click(trunc(fx + 120), trunc(fy + 16))
    Process.sleep(1_500)

    on_exit(fn ->
      case buffer_for(path) do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

      File.rm(path)
      # Wrap must not leak into the next spex (QA B-169).
      AppReset.reset!()
    end)

    {:ok, path: path}
  end

  spex "Fast Up/Down under word wrap",
    description: "Down ×5 and Shift+Down ×2 by key repeat, faster than the buffer answers",
    tags: [:keyboard, :word_wrap, :cursor, :scale] do
    scenario "five fast Downs move five rows" do
      given_ "the caret at the top of a big wrapped document", context do
        RealKeys.chord(:key_home, [:ctrl])
        assert wait_until(fn -> snapshot(context.path).cursor == {1, 1} end)
        settled(context.path)
        {:ok, context}
      end

      when_ "Down is held for one press and four repeats", context do
        RealKeys.hold(:key_down, 4)
        {:ok, context}
      end

      then_ "the caret is on line 6", context do
        assert wait_until(fn -> snapshot(context.path).cursor == {6, 1} end),
               "caret at #{inspect(snapshot(context.path).cursor)}, expected {6, 1}"

        settled(context.path)
        {:ok, context}
      end
    end

    scenario "two fast Shift+Downs select two lines" do
      given_ "the caret at the top of a big wrapped document", context do
        RealKeys.chord(:key_home, [:ctrl])
        assert wait_until(fn -> snapshot(context.path).cursor == {1, 1} end)
        settled(context.path)
        {:ok, context}
      end

      when_ "Shift+Down is held for one press and one repeat", context do
        RealKeys.hold(:key_down, 1, [:shift])
        {:ok, context}
      end

      then_ "lines 1 and 2 are selected", context do
        assert wait_until(fn ->
                 case snapshot(context.path).selection do
                   %{start: a, end: b} -> Enum.sort([a, b]) == [{1, 1}, {3, 1}]
                   nil -> false
                 end
               end),
               "selection is #{inspect(snapshot(context.path).selection)}"

        settled(context.path)
        {:ok, context}
      end
    end
  end
end
