defmodule Quillex.SaveAsListClickKeepsKeyboardSpex do
  @moduledoc """
  A click in the Save As picker's file list leaves the keyboard with the
  file name box (QA B-117).

  The name box gave up focus on any click outside it, and in Save As it is
  the picker's only keyboard target. So after a click in the list (on a
  folder, or on the empty part of the list) nothing had the keyboard:
  typing a name, Enter and Escape all did nothing until the name box itself
  was clicked.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  # Sorts before every other entry, so it is row 0 of the picker's list.
  @dir "000_b117_dir"
  @target "bsavedname"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    File.mkdir_p!(Path.join(File.cwd!(), @dir))

    on_exit(fn ->
      AppReset.reset!()
      File.rm_rf(Path.join(File.cwd!(), @dir))
      File.rm(Path.join(File.cwd!(), @target))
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

  defp active_buf do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot
  end

  defp picker_up?, do: Query.text_visible?("Cancel")

  defp open_save_as do
    RealKeys.letter("s", [:ctrl, :shift])
    assert wait_until(&picker_up?/0), "Save As did not open"
    Process.sleep(600)
  end

  defp click_row_0 do
    {x, y} = row_0()
    Probes.click(x, y)
    Process.sleep(400)
  end

  spex "Save As: a click in the file list keeps the keyboard in the name box",
    description: "After a click on a folder row, typing names the file, Enter saves, Esc cancels",
    tags: [:files, :save_as, :file_picker, :mouse, :keyboard, :qa] do
    scenario "Click a folder in the list, then type a name and press Enter" do
      given_ "an untitled buffer with text, and the Save As picker", context do
        RealKeys.letter("n", [:ctrl])
        assert wait_until(fn -> active_buf().ref.path == nil and active_buf().lines == [""] end)
        Enum.each(~w(k e p t), &RealKeys.letter(&1, []))
        assert wait_until(fn -> active_buf().lines == ["kept"] end)
        open_save_as()
        {:ok, context}
      end

      when_ "we click the folder on the first row, then type the name and press Enter",
            context do
        click_row_0()
        assert picker_up?(), "a single click on a folder closed the picker"
        RealKeys.letter("a", [:ctrl])
        Process.sleep(50)
        @target |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))
        Process.sleep(200)
        RealKeys.key(:key_enter)
        {:ok, context}
      end

      then_ "the buffer is saved under the typed name", context do
        path = Path.join(File.cwd!(), @target)

        assert wait_until(fn -> File.exists?(path) end),
               "nothing saved: the keys after the list click went nowhere"

        assert File.read!(path) == "kept"
        assert wait_until(fn -> active_buf().ref.path == path end)
        {:ok, context}
      end
    end

    scenario "Click the list, then Escape closes the picker" do
      given_ "the Save As picker", context do
        open_save_as()
        {:ok, context}
      end

      when_ "we click the folder on the first row and press Escape", context do
        click_row_0()
        assert picker_up?(), "a single click on a folder closed the picker"
        RealKeys.key(:key_esc)
        {:ok, context}
      end

      then_ "the picker is gone", context do
        assert wait_until(fn -> not picker_up?() end),
               "Escape did nothing: the keyboard was lost after the list click"

        {:ok, context}
      end
    end
  end
end
