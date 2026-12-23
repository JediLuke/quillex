defmodule Quillex.TabHoverClearsUnderAModalSpex do
  @moduledoc """
  A tab's hover band goes out when a modal opens over it from the keyboard.

  With the pointer resting on an inactive tab (lit), Ctrl+O opened the Open
  picker without moving the pointer, so the tab bar never heard the pointer
  leave and kept the tab lit under the backdrop (QA B-251). The menubar and
  the file tree are cleared there since B-225 and B-226.

  Real pointer moves and keys. Asserted on the band the screen draws behind
  each tab's label.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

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

  # The band drawn behind a tab's label.
  defp band(name) do
    ScriptInspector.extract_text_backdrops()
    |> Enum.find_value(fn {text, fill} -> if text == name, do: fill end)
  end

  # Lit = drawn in a different colour from another inactive tab's band. Both
  # bands must be found: a long name is cut short on its tab and not found,
  # and a nil compared with a colour passed as "lit" (QA full run 104).
  defp lit?(name, neighbour), do: compare_bands(name, neighbour, &(&1 != &2))
  defp unlit?(name, neighbour), do: compare_bands(name, neighbour, &(&1 == &2))

  defp compare_bands(name, neighbour, test) do
    case {band(name), band(neighbour)} do
      {nil, _} -> false
      {_, nil} -> false
      {a, b} -> test.(a, b)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      Probes.send_mouse_move(1000, 600)
      RealKeys.key(:key_esc)
      AppReset.reset!()
    end)

    :ok
  end

  spex "A tab's hover band clears under a keyboard-opened modal",
    description: "hover an inactive tab, Ctrl+O: the tab is not drawn lit under the picker",
    tags: [:tabs, :hover, :mouse, :regression] do
    scenario "hover an inactive tab, then Ctrl+O opens the Open picker over it" do
      given_ "three tabs and the pointer resting on an inactive one, lit", context do
        # Three of our own: AppReset keeps the first buffer WITH its path, and
        # an earlier spex can leave it a file whose long name is cut short.
        for _ <- 1..3 do
          RealKeys.letter("n", [:ctrl])
          Process.sleep(500)
        end

        active = Quillex.Buffer.active_buf().uuid

        [hovered, other | _] =
          Quillex.Buffer.list()
          |> Enum.reject(&(&1.uuid == active or is_binary(&1.path)))
          |> Enum.take(2)

        Probes.send_mouse_move(1000, 600)
        Process.sleep(300)
        {:ok, {x, y}} = SemanticProbe.screen_centre("tab_bar_#{hovered.uuid}")
        Probes.send_mouse_move(x - 10, y)
        Probes.send_mouse_move(x, y)

        assert wait_until(fn -> lit?(hovered.name, other.name) end),
               "setup: hovering the #{hovered.name} tab never lit it " <>
                 "(#{inspect(band(hovered.name))}, #{other.name} #{inspect(band(other.name))})"

        {:ok, Map.merge(context, %{hovered: hovered.name, other: other.name})}
      end

      when_ "Ctrl+O opens the Open picker without moving the pointer", context do
        RealKeys.letter("o", [:ctrl])
        Process.sleep(800)
        {:ok, context}
      end

      then_ "the tab is not lit under the picker", context do
        assert wait_until(fn -> unlit?(context.hovered, context.other) end),
               "the #{context.hovered} tab stayed lit under the Open picker " <>
                 "(#{inspect(band(context.hovered))}, #{context.other} #{inspect(band(context.other))})"

        RealKeys.key(:key_esc)
        {:ok, context}
      end
    end
  end
end
