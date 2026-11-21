defmodule Quillex.FilePickerOneClickOnePressSpex do
  @moduledoc """
  One click in the Open / Save As picker is one click (QA B-065).

  The picker's backdrop takes `:cursor_button` itself and the picker also
  requested it, so every press arrived twice and any single click on a row
  was a double-click: one click on a file in Save As opened that file and
  dropped the save, and a double-click on a folder entered it and then
  opened whatever file landed under the pointer inside it.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # Sorts before every other folder, so it is row 0; `inside.txt` is the
  # only entry inside it, so it is row 0 there.
  @dir "000_b065_dir"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    dir = Path.join(File.cwd!(), @dir)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "inside.txt"), "inside\n")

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
  # the modal's top, in 30 px rows (scenic-widget-contrib FilePicker).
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

  defp picker_up?, do: Query.text_visible?("Cancel")

  spex "File picker: one click is one click",
    description: "A click selects a row, a double-click opens it, in both modes",
    tags: [:files, :file_picker, :mouse, :qa] do
    scenario "Save As: a click on a file only selects it" do
      given_ "an edited untitled buffer and the Save As picker", context do
        RealKeys.letter("n", [:ctrl])
        Process.sleep(300)
        Probes.send_text("unsaved")
        Process.sleep(200)
        before = names()
        RealKeys.letter("s", [:ctrl, :shift])
        assert wait_until(&picker_up?/0), "Save As did not open"
        Process.sleep(600)
        {:ok, Map.put(context, :before, before)}
      end

      when_ "we click the folder once", context do
        click_row_0()
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the picker has not entered it", context do
        refute Query.text_visible?(Path.join(File.cwd!(), @dir)),
               "one click entered the folder"

        {:ok, context}
      end

      when_ "we double-click it, then click the file inside once", context do
        Process.sleep(500)
        double_click_row_0()

        assert wait_until(fn -> Query.text_visible?(Path.join(File.cwd!(), @dir)) end),
               "a double-click did not enter the folder"

        Process.sleep(500)
        click_row_0()
        Process.sleep(600)
        {:ok, context}
      end

      then_ "nothing opened: Save As is still up for the same buffers", context do
        assert names() == context.before, "a click opened: #{inspect(names())}"
        assert picker_up?(), "the Save As picker went away"
        {:ok, context}
      end

      then_ "cleanup", context do
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end

    scenario "Open: a double-click on a folder enters it and opens nothing" do
      given_ "the Open picker", context do
        Process.sleep(500)
        before = names()
        RealKeys.letter("o", [:ctrl])
        assert wait_until(&picker_up?/0), "Open did not open"
        Process.sleep(600)
        {:ok, Map.put(context, :before, before)}
      end

      when_ "we double-click the folder", context do
        double_click_row_0()
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the picker shows the folder and no file was opened", context do
        assert names() == context.before, "the double-click opened: #{inspect(names())}"
        assert picker_up?()
        assert Query.text_visible?(Path.join(File.cwd!(), @dir))
        {:ok, context}
      end

      when_ "we double-click the file inside", context do
        Process.sleep(500)
        double_click_row_0()
        {:ok, context}
      end

      then_ "it opens", context do
        assert wait_until(fn -> "inside.txt" in names() end), "the file did not open"
        {:ok, context}
      end
    end
  end
end
