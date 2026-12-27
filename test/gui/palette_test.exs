defmodule Quillex.GUI.PaletteTest do
  use ExUnit.Case, async: true

  alias Quillex.GUI.Palette

  @derivations [
    :text_field_colors,
    :tab_bar_theme,
    :icon_menu_theme,
    :side_nav_theme,
    :search_pane_theme,
    :row_pane_theme,
    :search_bar_theme,
    :dialog_theme
  ]

  test "there are exactly six themes, and the default is one of them" do
    assert length(Palette.themes()) == 6
    assert Palette.default() in Palette.ids()
  end

  test "Typewriter is the light inverse of High Contrast" do
    palette = Palette.get(:typewriter)
    assert palette.editor_bg == {255, 255, 255}
    assert palette.editor_fg == {0, 0, 0}
    assert palette.dropdown_bg == {255, 255, 255}
    assert palette.dropdown_fg == {0, 0, 0}
  end

  # A palette missing one token would not fail until the surface that reads it
  # happened to be drawn — a sidebar nobody opened, a status strip nobody
  # triggered. Deriving every component theme for every palette finds it here.
  test "every palette can drive every surface" do
    for id <- Palette.ids(), derivation <- @derivations do
      theme = apply(Palette, derivation, [Palette.get(id)])

      assert map_size(theme) > 0

      for {key, value} <- theme do
        assert value != nil, "#{id}.#{derivation} left #{key} unset"
      end
    end
  end

  test "every palette answers for every status severity and handle state" do
    for id <- Palette.ids() do
      palette = Palette.get(id)

      for severity <- [:info, :warning, :error] do
        assert is_tuple(Palette.status_color(palette, severity))
      end

      for handle_state <- [:idle, :hovered, :dragging] do
        assert {_fill, _stroke, _arrow} = Palette.handle_colors(palette, handle_state)
      end
    end
  end

  test "the default palette is the purple Quillex shipped with" do
    palette = Palette.get(Palette.default())
    assert palette.editor_bg == {123, 104, 238}
    assert palette.editor_fg == :white
  end

  test "an unknown theme id falls back to the default rather than crashing" do
    assert Palette.get(:no_such_theme) == Palette.get(Palette.default())
    refute Palette.known?(:no_such_theme)
  end

  test "every theme has a label" do
    for id <- Palette.ids(), do: assert(is_binary(Palette.label(id)))
  end

  @diff_tokens [:diff_added, :diff_removed, :diff_changed, :diff_staged, :diff_conflict]

  @line_tokens [
    :diff_added_bg,
    :diff_removed_bg,
    :diff_changed_bg,
    :diff_staged_bg,
    :diff_added_strong,
    :diff_removed_strong,
    :diff_changed_old,
    :diff_changed_new,
    :diff_staged_strong
  ]

  test "every theme has its own backgrounds for changed lines, and the text on them can be read" do
    for id <- Palette.ids(), token <- @line_tokens do
      palette = Palette.get(id)
      colour = Map.fetch!(palette, token)
      assert contrast(colour, rgb(palette.editor_fg)) >= 3.0, "#{id} #{token}"
      assert colour != palette.editor_bg
    end

    for id <- Palette.ids() -- [:high_contrast],
        token <- @line_tokens,
        do: refute(Palette.get(id)[token] == Palette.get(:high_contrast)[token])
  end

  test "the changed words of a line stand out from the rest of it" do
    for id <- Palette.ids(),
        side <- [:old, :new],
        kind <- [:added, :removed, :changed, :staged] do
      %{bg: bg, strong: strong} = Palette.decoration_styles(Palette.get(id), side)[kind]
      # Solarized Light's own text is dim: three shades it can be read on lie close.
      least = Map.get(%{high_contrast: 1.9, solarized_light: 1.17}, id, 1.2)
      assert contrast(bg, strong) >= least, "#{id} #{kind}: #{contrast(bg, strong)}"
    end
  end

  test "in an edited line, what went is darker than the line and what came is lighter" do
    for id <- Palette.ids() do
      p = Palette.get(id)
      %{bg: bg, strong: old} = Palette.decoration_styles(p, :old).changed
      %{bg: ^bg, strong: new} = Palette.decoration_styles(p, :new).changed
      assert luminance(old) < luminance(bg), "#{id} old"
      assert luminance(new) > luminance(bg), "#{id} new"
    end
  end

  test "what is staged is like nothing else there is behind a line, nor beside it" do
    for id <- Palette.ids() do
      p = Palette.get(id)
      selection = over(p.selection, rgb(p.editor_bg))

      for other <- [p.diff_added_bg, p.diff_removed_bg, p.diff_changed_bg, p.editor_bg, selection] do
        apart = apart(p.diff_staged_bg, rgb(other))
        assert apart >= 18, "#{id} #{inspect(other)}: #{apart}"
      end

      # A selection of staged lines can still be seen.
      assert apart(over(p.selection, p.diff_staged_bg), p.diff_staged_bg) >= 15, "#{id} selected"

      for other <- [p.diff_added, p.diff_removed, p.diff_changed, p.diff_conflict],
          do: assert(apart(p.diff_staged, other) >= 20, "#{id} beside")
    end
  end

  test "a blank row that is only there to level the panes does not look like a blank line" do
    for id <- Palette.ids() do
      palette = Palette.get(id)
      assert contrast(palette.diff_filler, palette.editor_bg) >= 1.2, "#{id} filler"
      assert contrast(palette.diff_mark, palette.editor_bg) >= 4.0, "#{id} mark"
    end
  end

  test "a comparison's styles name every kind of line" do
    styles = Palette.decoration_styles(Palette.get(:alchemical_dark), :new)

    assert Enum.sort(Map.keys(styles)) ==
             [:added, :changed, :collapsed_bg, :collapsed_text, :filler_bg, :mark, :removed] ++
               [:staged]
  end

  test "the row that stands for hidden lines can be read, and is not one of them" do
    for id <- Palette.ids() do
      palette = Palette.get(id)
      %{collapsed_bg: bg, collapsed_text: text} = Palette.decoration_styles(palette, :new)
      assert contrast(text, bg) >= 4.5, "#{id} text: #{contrast(text, bg)}"
      assert contrast(bg, palette.editor_bg) >= 1.2, "#{id}: #{contrast(bg, palette.editor_bg)}"
      assert bg != palette.diff_filler
    end
  end

  # Typewriter is made from High Contrast, whose tokens it would inherit in
  # silence: bright letters on white paper. Reading them against the pane they
  # are drawn on catches that as well as a missing one.
  test "every theme has its own colours for changes, and they can be read in the sidebar" do
    for id <- Palette.ids(), token <- @diff_tokens do
      palette = Palette.get(id)
      colour = Map.fetch!(palette, token)
      assert {_r, _g, _b} = colour

      assert contrast(colour, palette.pane_bg) >= 4.5,
             "#{id} #{token}: #{contrast(colour, palette.pane_bg)} on the pane"

      assert contrast(colour, palette.pane_active_bg) >= 3.0,
             "#{id} #{token}: #{contrast(colour, palette.pane_active_bg)} on the selected row"
    end
  end

  test "the current choice of an open select can be read in every theme" do
    for id <- Palette.ids() do
      theme = Palette.icon_menu_theme(Palette.get(id))
      assert theme.button_background != theme.dropdown_bg
      assert contrast(theme.item_text_color, theme.button_background) >= 4.0, "#{id}"
    end
  end

  test "a row's button under the pointer stands out from the row, selected too" do
    for id <- Palette.ids() do
      theme = Palette.row_pane_theme(Palette.get(id))

      for under <- [:row_selected, :row_hover, :button_background] do
        distance = apart(theme.menu_row_hover, theme[under])
        assert distance >= 15, "#{id}: #{distance} from #{under}"
      end

      assert contrast(theme.menu_row_hover_text, theme.menu_row_hover) >= 3.0, "#{id}"
    end
  end

  # How far apart two colours look: the distance in CIELAB, where 2 can just be seen.
  defp apart(a, b) do
    Enum.zip_with(lab(a), lab(b), &((&1 - &2) ** 2)) |> Enum.sum() |> :math.sqrt()
  end

  defp lab({r, g, b}) do
    [r, g, b] = Enum.map([r, g, b], &linear/1)
    x = f((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047)
    y = f(0.2126 * r + 0.7152 * g + 0.0722 * b)
    z = f((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883)
    [116 * y - 16, 500 * (x - y), 200 * (y - z)]
  end

  defp f(t), do: if(t > 0.008856, do: t ** (1 / 3), else: 7.787 * t + 16 / 116)

  defp over({r, g, b, alpha}, {r2, g2, b2}) do
    [r, g, b] =
      for {top, under} <- [{r, r2}, {g, g2}, {b, b2}],
          do: round((top * alpha + under * (255 - alpha)) / 255)

    {r, g, b}
  end

  # WCAG 2's contrast ratio.
  defp contrast(a, b) do
    [dark, light] = Enum.sort([luminance(a), luminance(b)])
    (light + 0.05) / (dark + 0.05)
  end

  defp rgb(:white), do: {255, 255, 255}
  defp rgb({_r, _g, _b} = colour), do: colour

  defp luminance({r, g, b}) do
    [r, g, b] = Enum.map([r, g, b], &linear/1)
    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  defp linear(channel) do
    c = channel / 255
    if c <= 0.03928, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
  end
end
