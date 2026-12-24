defmodule Quillex.VcsCoveredDocumentSpex do
  @moduledoc """
  A deleted or a binary file on show lies over the document in the editor. What
  the top bar says is then not about that document, which nobody can see.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias ScenicMcp.Query

  setup_all do
    {:ok, scratch: start!()}
  end

  defp selected_tab, do: child_state(:tab_bar).selected_id

  defp says_where do
    root_scene()
    |> Scenic.Scene.child(:cursor_pos_label)
    |> then(fn {:ok, [pid]} -> :sys.get_state(pid).assigns.graph.primitives end)
    |> Map.values()
    |> Enum.find_value(&if(&1.module == Scenic.Primitive.Text, do: &1.data))
  end

  defp click_tab(uuid) do
    bar = child_state(:tab_bar)
    {x, y, _width, height} = ScenicWidgets.TabBar.State.get_tab_bounds(bar, uuid)
    {left, top} = bar.frame.pin.point
    ScenicMcp.Probes.click(left + x + 15, top + y + height / 2)
  end

  spex "What the top bar says while a file has no text to show" do
    scenario "a binary file" do
      given_ "a changed file in a tab, with its caret somewhere", context do
        enter_branches!()
        show!("lib/calc.ex")
        buf = root_state().active_buf
        {:ok, _} = Quillex.Buffer.dispatch(buf, {:set_cursor, {7, 3}})
        assert wait_until(fn -> says_where() == "Ln 7, Col 3" end)
        assert selected_tab() == buf.uuid
        {:ok, Map.put(context, :buf, buf)}
      end

      then_ "no tab is the one on show, and there is no line to name", context do
        click_row("logo.bin")
        assert wait_until(fn -> match?({:message, _}, root_state().compare) end)
        settle()
        assert selected_tab() == nil
        assert says_where() == ""
        refute Query.text_visible?("Ln 7")
        {:ok, context}
      end

      then_ "a click on that document's tab shows it again", context do
        click_tab(context.buf.uuid)
        assert wait_until(fn -> root_state().compare == :both end)
        await_split!("lib/calc.ex")
        assert selected_tab() == context.buf.uuid
        assert says_where() == "Ln 7, Col 3"
        {:ok, context}
      end
    end

    scenario "a deleted file" do
      given_ "the document in front", context do
        {:ok, Map.put(context, :buf, root_state().active_buf)}
      end

      then_ "the line named is the caret's in what is left of it", context do
        click_row("lib/gui/unused.ex")
        assert wait_until(fn -> root_state().compare == :base_only end)
        settle()
        assert selected_tab() == nil
        assert says_where() == "Ln 1, Col 1"
        {x, y} = point_in(:base_pane)
        ScenicMcp.Probes.click(x, y)
        ScenicMcp.Probes.send_keys("home", ["ctrl"])
        ScenicMcp.Probes.send_keys("down", [])
        assert wait_until(fn -> says_where() == "Ln 2, Col 1" end), says_where()
        {:ok, context}
      end

      then_ "leaving gives the tab bar and the line back", context do
        leave!()
        assert selected_tab() == context.buf.uuid
        assert says_where() == "Ln 7, Col 3"
        {:ok, context}
      end
    end
  end
end
