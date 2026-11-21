defmodule Quillex.FilePickerClicksStayInPickerSpex do
  @moduledoc """
  Clicks in the Open picker belong to the picker, not the document under it
  (QA B-007).

  The editor hears every click in the window and drops the ones the host
  says an overlay owns. The root scene hears them too, and on any press in
  the body of the window it cleared that "an overlay owns the pointer" flag
  and handed the editor the keyboard, picker or no picker. So the picker's
  first click unlatched the editor and its second click placed the caret:
  a file opened by double-click started with the caret on whatever line
  was under the row, and two clicks in the list moved the caret of the
  document behind the picker.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # Sorts before every other folder, so it is row 0; `long.txt` is the only
  # entry inside it, so it is row 0 there.
  @dir "000_b007_dir"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    dir = Path.join(File.cwd!(), @dir)
    File.mkdir_p!(dir)
    lines = Enum.map_join(1..40, "", fn n -> "line #{n}\n" end)
    File.write!(Path.join(dir, "long.txt"), lines)

    on_exit(fn ->
      AppReset.reset!()
      File.rm_rf(Path.join(File.cwd!(), @dir))
    end)

    :ok
  end

  defp wait_until(fun, attempts \\ 30)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  # The picker is 70% of the window, centred; its list starts 92 px below
  # the modal's top, in 30 px rows (scenic-widget-contrib FilePicker). Row 0
  # sits over line ~10 of the document behind it.
  defp row_0 do
    {:ok, %{size: {w, h}}} = Scenic.ViewPort.info(:main_viewport)
    {w * 0.15 + 60, h * 0.15 + 92 + 15}
  end

  defp click_row_0 do
    {x, y} = row_0()
    Probes.click(x, y)
  end

  defp double_click_row_0 do
    {x, y} = row_0()
    Probes.click(x, y)
    Probes.click(x, y)
  end

  defp names, do: Enum.map(Quillex.Buffer.list(), & &1.name) |> Enum.sort()

  defp active_cursor do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot.cursor
  end

  defp picker_up?, do: Query.text_visible?("Cancel")

  spex "File picker: clicks stay in the picker",
    description:
      "Neither a double-click that opens a file nor two clicks in the list move a caret",
    tags: [:files, :file_picker, :mouse, :qa] do
    scenario "A file opened by double-click starts with the caret at the top" do
      given_ "the Open picker", context do
        RealKeys.letter("o", [:ctrl])
        assert wait_until(&picker_up?/0), "Open did not open"
        Process.sleep(600)
        {:ok, context}
      end

      when_ "we double-click the folder, then the 40-line file inside it", context do
        double_click_row_0()

        assert wait_until(fn -> Query.text_visible?(Path.join(File.cwd!(), @dir)) end),
               "a double-click did not enter the folder"

        Process.sleep(600)
        double_click_row_0()
        assert wait_until(fn -> "long.txt" in names() end), "long.txt did not open"
        Process.sleep(800)
        {:ok, context}
      end

      then_ "long.txt is active with the caret on line 1, column 1", context do
        {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
        assert snapshot.ref.name == "long.txt", "active buffer is #{snapshot.ref.name}"

        assert snapshot.cursor == {1, 1},
               "the double-click reached the document: caret at #{inspect(snapshot.cursor)}"

        {:ok, context}
      end
    end

    scenario "Two clicks in the Open list, then Escape, leave the document's caret alone" do
      given_ "long.txt active with the caret at the top, and the Open picker", context do
        assert active_cursor() == {1, 1}, "setup: caret at #{inspect(active_cursor())}"
        Process.sleep(500)
        RealKeys.letter("o", [:ctrl])
        assert wait_until(&picker_up?/0), "Open did not open"
        Process.sleep(600)
        {:ok, context}
      end

      when_ "we click the first row, wait, click it again, and press Escape", context do
        click_row_0()
        # Well past the picker's 400 ms double-click window: two single clicks
        Process.sleep(800)
        click_row_0()
        Process.sleep(500)
        assert picker_up?(), "a single click closed the picker"
        Probes.send_keys("escape", [])
        assert wait_until(fn -> not picker_up?() end), "Escape did not close the picker"
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the caret of the document behind the picker has not moved", context do
        assert active_cursor() == {1, 1},
               "a click in the picker reached the document: caret at #{inspect(active_cursor())}"

        {:ok, context}
      end
    end
  end
end
