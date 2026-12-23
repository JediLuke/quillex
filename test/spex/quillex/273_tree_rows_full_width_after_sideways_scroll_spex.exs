defmodule Quillex.TreeRowsFullWidthAfterSidewaysScrollSpex do
  @moduledoc """
  QA B-377: a file tree row was exactly as wide as the pane, measured from the
  left edge of the tree's CONTENT. Once a long name had the tree scrolled
  sideways, every row's band and click target stopped that far short of the
  pane's right edge: a click in the blank right part of a row did nothing.
  Scrolled a whole pane width or more (a deep folder), no row could be clicked
  at all. A row now spans the whole width the tree scrolls over.

  By mouse: View ▸ File Navigator, a sideways wheel, a click on the row.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticHelpers, SemanticProbe}

  @token System.os_time(:microsecond)
  # Both sort before the rest of the project, so both rows are on screen.
  @short "000_b377_#{@token}_a.txt"
  @long "000_b377_#{@token}_" <> String.duplicate("w", 120) <> ".txt"

  defp path(name), do: Path.join(File.cwd!(), name)

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  defp centre(name) do
    case SemanticProbe.screen_centre("item_text_#{path(name)}") do
      {:ok, {x, y}} -> {x, y}
      _ -> nil
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    for name <- [@short, @long], do: File.write!(path(name), "#{name}\n")

    on_exit(fn ->
      for name <- [@short, @long], do: File.rm(path(name))
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "A tree row is clickable across the whole pane after a sideways scroll",
    tags: [:file_tree, :mouse, :regression] do
    scenario "a click in the blank right part of a row, scrolled sideways" do
      given_ "the tree is opened by mouse, holding a name wider than the pane", context do
        Probes.click_element("icon_menu_view")
        Process.sleep(300)
        Probes.click_element("icon_menu_view_file_nav")
        Process.sleep(800)
        RealKeys.key(:key_esc)

        assert wait_until(fn -> centre(@short) != nil and centre(@long) != nil end),
               "setup: the tree never drew both rows"

        {:ok, Map.put(context, :before, centre(@short))}
      end

      when_ "the wheel scrolls the tree sideways, all the way right", context do
        {x, y} = context.before
        Probes.send_scroll(-10_000, 0, x, y)
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the rows have moved left (the scroll happened)", context do
        {x0, _} = context.before

        assert wait_until(fn -> match?({x, _} when x < x0 - 50, centre(@short)) end),
               "setup: the sideways wheel did not scroll the tree: #{inspect(context.before)} → #{inspect(centre(@short))}"

        {:ok, context}
      end

      when_ "the short file's row is clicked near the pane's right edge", context do
        %{x: pane_right} = SemanticHelpers.get_buffer_frame()
        {_, y} = centre(@short)
        Probes.click(trunc(pane_right - 30), trunc(y))
        {:ok, context}
      end

      then_ "that file opens", context do
        assert wait_until(fn -> Quillex.Buffer.active().path == path(@short) end),
               "a click on the right part of the row did nothing: the active buffer is " <>
                 inspect(Quillex.Buffer.active().path)

        {:ok, context}
      end
    end
  end
end
