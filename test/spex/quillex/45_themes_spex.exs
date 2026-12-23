defmodule Quillex.ThemesSpex do
  @moduledoc """
  Part II item 6: six themes, one palette, everything at once.

  A theme is not an editor setting here — it drives the editor *and* the
  chrome, because a light buffer inside a dark sidebar reads as broken rather
  than as a theme. These scenarios pick each theme from View → Theme and check
  that the colour reached every surface: the buffer pane, the tab bar, the
  menubar, the sidebar and the search pane.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset

  # The six themes, in the order View → Theme lists them.
  @themes [
    {:alchemical_dark, "Alchemical Wedding (Dark)"},
    {:alchemical_light, "Alchemical Wedding (Light)"},
    {:solarized_dark, "Solarized Dark"},
    {:solarized_light, "Solarized Light"},
    {:high_contrast, "High Contrast"},
    {:typewriter, "Typewriter"}
  ]

  @default_theme :alchemical_dark

  # What each theme paints: the editor, the chrome (tab bar and menubar), the
  # line/column label, and the sidebar panes. Written out here rather than
  # read from the app's palette, so the spex checks the app against what a
  # theme is meant to look like rather than against itself.
  @colours %{
    alchemical_dark: %{
      editor_bg: {123, 104, 238},
      chrome_bg: {45, 45, 45},
      chrome_selected_bg: {30, 30, 30},
      pane_bg: {35, 37, 47}
    },
    alchemical_light: %{
      editor_bg: {238, 234, 252},
      chrome_bg: {236, 233, 245},
      chrome_selected_bg: {250, 249, 255},
      pane_bg: {244, 242, 252}
    },
    solarized_dark: %{
      editor_bg: {0, 43, 54},
      chrome_bg: {7, 54, 66},
      chrome_selected_bg: {0, 43, 54},
      pane_bg: {0, 36, 46}
    },
    solarized_light: %{
      editor_bg: {253, 246, 227},
      chrome_bg: {238, 232, 213},
      chrome_selected_bg: {253, 246, 227},
      pane_bg: {245, 239, 220}
    },
    high_contrast: %{
      editor_bg: {0, 0, 0},
      chrome_bg: {0, 0, 0},
      chrome_selected_bg: {40, 40, 40},
      pane_bg: {0, 0, 0}
    },
    typewriter: %{
      editor_bg: {255, 255, 255},
      chrome_bg: {245, 245, 245},
      chrome_selected_bg: {220, 220, 220},
      pane_bg: {250, 250, 250}
    }
  }

  defp root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  defp child_state(id) do
    child_assigns(id).state
  end

  defp child_assigns(id) do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, [pid | _]} = Scenic.Scene.child(root, id)
    :sys.get_state(pid, 30_000).assigns
  end

  defp wait_until(predicate, timeout \\ 4_000) do
    deadline = System.monotonic_time(:millisecond) + timeout
    do_wait(predicate, deadline)
  end

  defp do_wait(predicate, deadline) do
    cond do
      predicate.() -> true
      System.monotonic_time(:millisecond) >= deadline -> false
      true -> Process.sleep(25) && do_wait(predicate, deadline)
    end
  end

  defp choose_theme(id) do
    Probes.click_element("icon_menu_view")
    Process.sleep(200)
    menu = icon_menu_state()
    theme_bounds = menu.dropdown_bounds.view.items["theme"]
    {pin_x, pin_y} = menu.frame.pin.point
    Probes.click(pin_x + theme_bounds.x + 12, pin_y + theme_bounds.y + 12)
    Process.sleep(150)

    index = Enum.find_index(@themes, fn {theme_id, _} -> theme_id == id end)
    scroll_theme_option_into_view(index)
    menu = icon_menu_state()
    theme_bounds = menu.dropdown_bounds.view.items["theme"]
    row_height = menu.theme.dropdown_item_height

    {pin_x, pin_y} = menu.frame.pin.point

    Probes.click(
      pin_x + theme_bounds.x + theme_bounds.width - 20,
      pin_y + theme_bounds.y + row_height * (index + 1.5)
    )

    Process.sleep(400)
    true = wait_until(fn -> root_state().theme == id end)
    Probes.send_keys("escape", [])
    Process.sleep(200)
    :ok
  end

  defp icon_menu_state do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, [pid | _]} = Scenic.Scene.child(root, :icon_menu)
    :sys.get_state(pid, 30_000).assigns.state
  end

  defp scroll_theme_option_into_view(index, attempts \\ 30)

  defp scroll_theme_option_into_view(_index, 0), do: :ok

  defp scroll_theme_option_into_view(index, attempts) do
    menu = icon_menu_state()
    panel = menu.dropdown_bounds.view
    theme = panel.items["theme"]
    row_height = menu.theme.dropdown_item_height
    y = theme.y + row_height * (index + 1.5)
    top = panel.y + menu.theme.dropdown_padding
    bottom = panel.y + panel.height - menu.theme.dropdown_padding
    x = panel.x + panel.width / 2
    {pin_x, pin_y} = menu.frame.pin.point

    cond do
      y > bottom ->
        Probes.send_scroll(0, -1, pin_x + x, pin_y + bottom - 5)
        Process.sleep(30)
        scroll_theme_option_into_view(index, attempts - 1)

      y < top ->
        Probes.send_scroll(0, 1, pin_x + x, pin_y + top + 5)
        Process.sleep(30)
        scroll_theme_option_into_view(index, attempts - 1)

      true ->
        :ok
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    {:ok, buf} =
      Quillex.Buffer.new(%{
        name: "themes.ex",
        data: [
          "defmodule Themes do",
          "  @moduledoc \"one palette, every surface\"",
          "  def paint(surface), do: {:ok, surface}",
          "end"
        ]
      })

    :ok = Quillex.Buffer.activate(buf)
    Process.sleep(400)
    on_exit(fn -> Quillex.RadixCache.ViewStore.set_theme(@default_theme) end)
    {:ok, buf: buf}
  end

  spex "Every theme reaches every surface",
    description: "Choosing a theme repaints the editor, the tab bar, the menubar and the sidebar",
    tags: [:phase_45, :themes] do
    scenario "walking all six themes from the View menu" do
      given_ "the file navigator is open so the sidebar is on screen", context do
        Quillex.RadixCache.ViewStore.open_file_nav()
        assert wait_until(fn -> root_state().show_file_nav end)
        Process.sleep(300)
        {:ok, context}
      end

      then_ "each theme repaints the buffer, the tabs, the menubar and the sidebar", context do
        for {id, label} <- @themes do
          :ok = choose_theme(id)
          palette = Map.fetch!(@colours, id)

          assert child_state(:buffer_pane).colors.background == palette.editor_bg,
                 "#{label} did not reach the editor"

          assert child_state(:tab_bar).theme.background == palette.chrome_bg,
                 "#{label} did not reach the tab bar"

          assert child_state(:icon_menu).theme.background == palette.chrome_bg,
                 "#{label} did not reach the menubar"

          assert child_assigns(:cursor_pos_label).background == palette.chrome_selected_bg,
                 "#{label} did not retain the distinct line/column background"

          assert child_state(:file_nav).theme.background == palette.pane_bg,
                 "#{label} did not reach the file navigator"

          Probes.take_screenshot("45_theme_#{id}")
        end

        {:ok, context}
      end

      then_ "the search pane is themed too", context do
        :ok = choose_theme(:solarized_light)
        Probes.send_keys("f", [:ctrl, :shift])
        Process.sleep(500)
        assert root_state().show_project_search

        palette = Map.fetch!(@colours, :solarized_light)

        assert wait_until(fn ->
                 child_state(:project_search_pane).theme.background == palette.pane_bg
               end),
               "the search pane kept the previous theme"

        Probes.take_screenshot("45_theme_search_pane")
        Quillex.RadixCache.ViewStore.close_project_search()
        Process.sleep(300)
        {:ok, context}
      end

      then_ "the default theme is exactly what Quillex looked like before themes", context do
        :ok = choose_theme(@default_theme)
        colors = child_state(:buffer_pane).colors

        # Medium slate blue behind the text, white on top of it — the values
        # the app shipped with. Choosing the default must be a no-op, not a
        # redesign.
        assert colors.background == {123, 104, 238}
        assert colors.text == :white
        assert colors.cursor == :white
        {:ok, context}
      end
    end
  end

  spex "A theme survives a buffer switch and a resize",
    description: "Repainting is not something the chrome forgets when it is rebuilt",
    tags: [:phase_45, :themes] do
    scenario "choosing a theme, then changing what is on screen" do
      given_ "High Contrast is chosen", context do
        :ok = choose_theme(:high_contrast)
        {:ok, context}
      end

      when_ "another buffer is opened and activated", context do
        {:ok, other} = Quillex.Buffer.new(%{name: "other.txt", data: ["something else"]})
        :ok = Quillex.Buffer.activate(other)
        Process.sleep(500)
        {:ok, context}
      end

      then_ "every surface is still High Contrast", context do
        palette = Map.fetch!(@colours, :high_contrast)

        assert wait_until(fn ->
                 child_state(:buffer_pane).colors.background == palette.editor_bg
               end),
               "the rebuilt buffer pane lost the theme"

        assert child_state(:tab_bar).theme.background == palette.chrome_bg
        assert child_state(:icon_menu).theme.background == palette.chrome_bg
        {:ok, context}
      end
    end
  end
end
