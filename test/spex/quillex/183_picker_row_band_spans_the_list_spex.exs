defmodule Quillex.PickerRowBandSpansTheListSpex do
  @moduledoc """
  The Open picker's selected row is highlighted across the whole list.

  The band was a fixed 600 px rectangle, so in a 2000 px window it stopped
  about half way across the list and a long file name ran on past its end
  (QA B-218). Clicks were never affected: rows are hit by height.

  Real key events. Asserted on where the band is drawn.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Query
  alias Quillex.TestHelpers.{AppReset, RealKeys, SemanticProbe}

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

  defp bounds(id) do
    %{entry: %{screen_bounds: b}} = SemanticProbe.dump(id)
    b
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "The picker's selected row spans the list",
    description: "Ctrl+O: the first row's highlight reaches the list's scrollbar",
    tags: [:files, :open, :file_picker, :layout, :regression] do
    scenario "the band reaches the right edge of the list" do
      given_ "the Open picker", context do
        RealKeys.letter("o", [:ctrl])

        assert wait_until(fn -> Query.text_visible?("Project root") end),
               "the picker did not open"

        Process.sleep(500)
        {:ok, context}
      end

      then_ "the selected row's band ends where the list's scrollbar begins", context do
        band = bounds(:entry_bg_0)
        track = bounds({:scrollbar_y_track, :default})

        assert band.left + band.width >= track.left - 2,
               "the band ends at x #{band.left + band.width}, the list runs to #{track.left}"

        RealKeys.key(:key_esc)
        assert wait_until(fn -> not Query.text_visible?("Project root") end)
        {:ok, context}
      end
    end
  end
end
