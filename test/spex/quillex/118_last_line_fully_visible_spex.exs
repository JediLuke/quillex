defmodule Quillex.LastLineFullyVisibleSpex do
  @moduledoc """
  The line being typed on at the end of a file is drawn whole.

  Following the caret down stopped once the row's baseline reached the
  bottom of the view, so after Ctrl+End the last line was cut by the
  window's edge: its descenders and the caret's foot were hidden, and the
  scroll range still had half a line left below (QA B-114).
  """
  use SexySpex

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  @line_count 100

  defp buffer_for(path) do
    Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))
  end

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

  # The view shows the end of the document: nothing of it is left below.
  defp at_bottom? do
    case SemanticHelpers.get_scroll_info() do
      %{offset_y: oy, viewport_height: vh, content_height: ch} -> oy + vh >= ch
      _ -> false
    end
  end

  defp scroll_report, do: inspect(SemanticHelpers.get_scroll_info())

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "The last line is drawn whole",
    description: "Ctrl+End and typing on the last line of a file longer than the view",
    tags: [:keyboard, :typing, :scroll] do
    scenario "Ctrl+End, then typing, scrolls to the very bottom" do
      given_ "a file longer than the view, caret in it", context do
        path =
          Path.join(
            System.tmp_dir!(),
            "quillex_last_line_#{System.unique_integer([:positive])}.txt"
          )

        File.write!(path, Enum.map(1..@line_count, &"line #{&1}: gjpqy\n"))
        :ok = Quillex.TestHelpers.FileOpener.open_file(path)

        on_exit(fn ->
          case buffer_for(path) do
            nil -> :ok
            ref -> Quillex.Buffer.close(ref, :discard)
          end

          File.rm(path)
        end)

        assert wait_until(fn -> Path.basename(path) in SemanticHelpers.get_tab_labels() end),
               "the file never got a tab"

        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 120), trunc(fy + 16))
        Process.sleep(500)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "Ctrl+End is pressed", context do
        RealKeys.chord(:key_end, [:ctrl])

        assert wait_until(fn -> snapshot(context.path).cursor == {@line_count + 1, 1} end),
               "caret at #{inspect(snapshot(context.path).cursor)}"

        {:ok, context}
      end

      then_ "the view reaches the end of the document", context do
        assert wait_until(&at_bottom?/0),
               "the last line is cut by the bottom edge: scroll #{scroll_report()}"

        {:ok, context}
      end

      when_ "letters with descenders are typed on the last line", context do
        ~w(g j p q y) |> Enum.each(&RealKeys.letter(&1, []))

        assert wait_until(fn -> List.last(snapshot(context.path).lines) == "gjpqy" end),
               "last line is #{inspect(List.last(snapshot(context.path).lines))}"

        {:ok, context}
      end

      then_ "the line being typed on is still drawn whole", context do
        assert wait_until(fn ->
                 SemanticHelpers.get_cursor_position() == {@line_count + 1, 6} and at_bottom?()
               end),
               "caret #{inspect(SemanticHelpers.get_cursor_position())}, scroll #{scroll_report()}"

        {:ok, context}
      end
    end
  end
end
