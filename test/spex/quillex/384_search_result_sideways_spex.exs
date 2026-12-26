defmodule Quillex.SearchResultSidewaysSpex do
  @moduledoc """
  A result deep in a long line shows the part the match is in. Shift and the wheel over
  it moves the line in its row, back to its start and on to its end, and the list stays
  where it is; when the pointer goes elsewhere the row shows its match again.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.AppReset
  alias ScenicMcp.Probes
  alias ScenicWidgets.SearchPane.State

  @long Enum.map_join(1..80, " ", &"word#{&1}") <> " needle at the far end of it"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    root =
      Path.join(System.tmp_dir!(), "quillex_sideways_#{System.unique_integer([:positive])}")

    File.mkdir_p!(root)
    short = for n <- 1..60, do: "a needle of #{n}"
    File.write!(Path.join(root, "a.txt"), Enum.join([@long, "  " <> @long | short], "\n"))

    on_exit(fn ->
      Quillex.RadixCache.ViewStore.set_file_nav_path(File.cwd!())
      AppReset.reset!()
    end)

    {:ok, root: root}
  end

  defp pane do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))

    case Scenic.Scene.child(root, :project_search_pane) do
      {:ok, [pid | _]} -> :sys.get_state(pid, 30_000)
      _none -> nil
    end
  end

  defp wait_until(fun, attempts \\ 100)
  defp wait_until(_fun, 0), do: false
  defp wait_until(fun, left), do: fun.() || (Process.sleep(50) && wait_until(fun, left - 1))

  # The text of a line's row, without its number, as it is drawn.
  defp drawn(line) do
    number = "#{line}  "

    Scenic.Graph.reduce(pane().assigns.graph, nil, fn
      %{module: Scenic.Primitive.Text, data: text}, found ->
        if String.starts_with?(text, number),
          do: String.replace_prefix(text, number, ""),
          else: found

      _other, found ->
        found
    end)
  end

  defp over(line) do
    state = pane().assigns.state
    row = Enum.find(State.visible_rows(state), &(&1.kind == :match and &1.line == line))
    {x, y} = state.frame.pin.point

    {x + 60, y + State.header_height(state) - state.scroll.offset_y + row.y + row.height / 2}
  end

  defp send_input(input) do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    Scenic.ViewPort.Input.send(viewport, input)
  end

  defp shift(action),
    do: send_input({:key, {:key_leftshift, action, if(action == 1, do: [:shift], else: [])}})

  defp wheel(at, dx, dy), do: send_input({:cursor_scroll, {{dx, dy}, at}})

  defp picture(name) do
    if folder = System.get_env("VCS_PICTURES") do
      Process.sleep(300)
      {_, 0} = System.cmd("xwd", ["-root", "-silent", "-out", "#{folder}/384_#{name}.xwd"])
    end
  end

  spex "A search result's line is read sideways" do
    scenario "a match at the end of a long line" do
      given_ "a search that finds one", context do
        Quillex.RadixCache.ViewStore.set_file_nav_path(context.root)
        Process.sleep(400)
        Probes.send_keys("f", [:ctrl, :shift])
        assert wait_until(fn -> pane() != nil end)
        Probes.click_element("search_pane_clear")
        Process.sleep(200)
        Probes.send_text("needle")
        assert wait_until(fn -> match?({:done, 62, _, _}, pane().assigns.state.model.status) end)
        assert wait_until(fn -> drawn(1) end) =~ "needle"
        refute drawn(1) =~ "word1 "
        {:ok, Map.merge(context, %{resting: drawn(1), at: over(1)})}
      end

      when_ "Shift is held and the wheel turned back over it", context do
        {x, y} = context.at
        Probes.send_mouse_move(x, y)
        picture("resting")
        shift(1)
        wheel(context.at, 0, 1)
        assert wait_until(fn -> drawn(1) != context.resting end)
        for _ <- 1..150, do: wheel(context.at, 0, 1)
        {:ok, context}
      end

      then_ "its start is there, and nothing else has moved", context do
        assert wait_until(fn -> String.starts_with?(drawn(1), "word1 word2") end)
        picture("start")
        assert String.ends_with?(drawn(1), "…")
        assert pane().assigns.state.scroll.offset_y == 0
        assert drawn(2) =~ "needle"
        {:ok, context}
      end

      then_ "the other way it goes on to its end", context do
        for _ <- 1..200, do: wheel(context.at, 0, -1)
        assert wait_until(fn -> String.ends_with?(drawn(1), "far end of it") end)
        shift(0)
        # A wheel that turns sideways needs no Shift.
        for _ <- 1..200, do: wheel(context.at, 1, 0)
        assert wait_until(fn -> String.starts_with?(drawn(1), "word1 word2") end)
        {:ok, context}
      end

      then_ "on another row it shows its match again, and that one can be read", context do
        {x, y} = over(2)
        Probes.send_mouse_move(x, y)
        assert wait_until(fn -> drawn(1) == context.resting end)
        shift(1)
        for _ <- 1..150, do: wheel({x, y}, 0, 1)
        assert wait_until(fn -> String.starts_with?(drawn(2), "word1 word2") end)
        shift(0)
        {:ok, context}
      end

      then_ "off the pane nothing is moved or lit; and the wheel alone goes down the list",
            context do
        Probes.send_mouse_move(1_500, 700)
        assert wait_until(fn -> drawn(2) =~ "needle" end)
        assert pane().assigns.state.hovered == nil
        {x, y} = context.at
        Probes.send_mouse_move(x, y)
        for _ <- 1..5, do: wheel(context.at, 0, -1)
        assert wait_until(fn -> pane().assigns.state.scroll.offset_y > 0 end)
        {:ok, context}
      end

      then_ "a click on a row that was moved still opens its match", context do
        for _ <- 1..10, do: wheel(context.at, 0, 1)
        assert wait_until(fn -> pane().assigns.state.scroll.offset_y == 0 end)
        shift(1)
        for _ <- 1..150, do: wheel(context.at, 0, 1)
        shift(0)
        assert wait_until(fn -> String.starts_with?(drawn(1), "word1 word2") end)
        {x, y} = context.at
        Probes.click(x, y)

        assert wait_until(fn ->
                 buf = :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state.active_buf
                 buf != nil and buf.name =~ "a.txt"
               end)

        {:ok, context}
      end
    end
  end
end
