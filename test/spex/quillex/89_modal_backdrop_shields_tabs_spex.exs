defmodule Quillex.ModalBackdropShieldsTabsSpex do
  @moduledoc """
  A modal's backdrop takes the click: the tab drawn under it does not.

  Before, the tab bar heard every click in the window, under any modal. A
  click on the Open picker's dimmed backdrop over a tab cancelled the picker
  AND switched to that tab (QA B-047); a click on a tab behind the file
  tree's Delete prompt switched tabs while the prompt stayed up (QA B-041).
  The File/Edit/View/Help icons did the same: a click on one behind a modal
  opened its menu under the scrim (QA B-041).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.SemanticHelpers

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  defp wait_until(fun, attempts \\ 20)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  # Two buffers, the second active, picked by a real click on its tab.
  defp two_tabs_second_active do
    {:ok, _} = Quillex.Buffer.new(%{name: "behind.txt", data: ["behind"]})
    {:ok, _} = Quillex.Buffer.new(%{name: "front.txt", data: ["front"]})
    {:ok, _} = SemanticHelpers.wait_for_tab("front.txt")
    {:ok, _} = SemanticHelpers.click_tab_by_label("front.txt")
    {:ok, _} = SemanticHelpers.wait_for_tab_selected("front.txt")
  end

  spex "A modal's backdrop shields the tab bar",
    description: "Clicking a dimmed backdrop over a tab never switches to that tab",
    tags: [:tabs, :modal, :file_picker, :regression] do
    scenario "The Open picker's backdrop is clicked over a background tab" do
      given_ "two tabs, front.txt active, and File ▸ Open showing the picker", context do
        two_tabs_second_active()

        Probes.click_element("icon_menu_file")
        Process.sleep(300)
        Probes.click_element("icon_menu_file_open")
        assert wait_until(fn -> Query.text_visible?("Cancel") end), "the picker did not open"
        {:ok, context}
      end

      when_ "we click the backdrop where the behind.txt tab shows through", context do
        # The tab's centre; the backdrop is drawn over it.
        {:ok, _} = SemanticHelpers.click_tab_by_label("behind.txt")
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the picker is gone and front.txt is still the active tab", context do
        assert wait_until(fn -> not Query.text_visible?("Cancel") end),
               "the backdrop click should cancel the picker"

        selected = SemanticHelpers.get_selected_tab_label()

        assert selected == "front.txt",
               "the click under the backdrop switched tabs: active is #{inspect(selected)}"

        {:ok, context}
      end
    end

    scenario "The Open picker's backdrop is clicked over the File icon" do
      given_ "File ▸ Open showing the picker", context do
        Probes.click_element("icon_menu_file")
        Process.sleep(300)
        Probes.click_element("icon_menu_file_open")
        assert wait_until(fn -> Query.text_visible?("Cancel") end), "the picker did not open"
        refute Query.text_visible?("New Buffer"), "the File menu should have closed"
        {:ok, context}
      end

      when_ "we click the backdrop where the File icon shows through", context do
        Probes.click_element("icon_menu_file")
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the picker is gone and the File menu did not open under it", context do
        assert wait_until(fn -> not Query.text_visible?("Cancel") end),
               "the backdrop click should cancel the picker"

        refute Query.text_visible?("New Buffer"),
               "the click under the backdrop opened the File menu"

        {:ok, context}
      end
    end

    # B-122: a status message appearing or clearing redrew the top bar's
    # icons and cursor label ABOVE the open picker's backdrop, so a click on
    # the File icon opened the File menu over the picker.
    scenario "A status message clears while the Open picker is up" do
      given_ "an undo's status message, then File ▸ Open, then the message clears", context do
        {:ok, buf} = Quillex.Buffer.new(%{name: "status89.txt", data: ["status"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        %{x: fx, y: fy} = SemanticHelpers.get_buffer_frame()
        Probes.click(trunc(fx + 120), trunc(fy + 16))
        Process.sleep(200)
        Probes.send_text("x")
        Process.sleep(300)
        Probes.send_keys("z", [:ctrl])
        assert wait_until(fn -> Query.text_visible?("Applied undo") end), "no status message"

        Probes.click_element("icon_menu_file")
        Process.sleep(300)
        Probes.click_element("icon_menu_file_open")
        assert wait_until(fn -> Query.text_visible?("Cancel") end), "the picker did not open"

        assert wait_until(fn -> not Query.text_visible?("Applied undo") end, 120),
               "the status message never cleared"

        Process.sleep(500)
        {:ok, context}
      end

      when_ "we click the backdrop where the File icon shows through", context do
        Probes.click_element("icon_menu_file")
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the picker is gone and the File menu did not open over it", context do
        refute Query.text_visible?("New Buffer"),
               "the File icon was above the picker's backdrop: its menu opened"

        assert wait_until(fn -> not Query.text_visible?("Cancel") end),
               "the backdrop click should cancel the picker"

        {:ok, context}
      end
    end
  end
end
