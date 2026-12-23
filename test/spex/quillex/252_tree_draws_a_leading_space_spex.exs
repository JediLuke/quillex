defmodule Quillex.TreeDrawsALeadingSpaceSpex do
  @moduledoc """
  QA B-337: a file name's leading space was not drawn in the tree, so
  ` notes.txt` looked exactly like `notes.txt` (Scenic draws leading spaces
  zero-width; TextField already shifts its text instead). The tree row now
  starts such a name one space to the right. By mouse: View ▸ File Navigator.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector}

  @bare "0b337#{rem(System.os_time(:microsecond), 1_000_000_000)}.txt"
  # Sorts before every other name, so both rows are on screen.
  @spaced " " <> @bare

  defp path(name), do: Path.join(File.cwd!(), name)

  # Every drawn text that is the name, with or without its space.
  defp drawn_names do
    ScriptInspector.extract_rendered_text_with_positions()
    |> Enum.filter(fn {text, _} -> String.trim_leading(text, " ") == @bare end)
  end

  defp wait_until(fun, attempts \\ 30) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    AppReset.reset_project_root!()
    for name <- [@spaced, @bare], do: File.write!(path(name), "x\n")

    on_exit(fn ->
      for name <- [@spaced, @bare], do: File.rm(path(name))
      RealKeys.key(:key_esc)
      AppReset.reset_layout!()
      AppReset.reset!()
    end)

    :ok
  end

  spex "The tree draws a name's leading space",
    tags: [:file_tree, :unicode_names, :mouse, :regression] do
    scenario "` name` beside `name`" do
      when_ "the tree is opened by mouse", context do
        Probes.click_element("icon_menu_view")
        Process.sleep(300)
        Probes.click_element("icon_menu_view_file_nav")
        Process.sleep(800)
        RealKeys.key(:key_esc)
        {:ok, context}
      end

      then_ "the spaced name starts a space to the right of the bare one", context do
        assert wait_until(fn -> length(drawn_names()) == 2 end),
               "setup: both names were not drawn: #{inspect(drawn_names())}"

        # Both rows sit at one depth, so their names start at one x in their
        # row; a drawn leading space puts one of the two a space further in.
        [left, right] = drawn_names() |> Enum.map(fn {_, {x, _}} -> x end) |> Enum.sort()

        assert right - left >= 5,
               "the leading space is not drawn: both names start at x #{left} (#{inspect(drawn_names())})"

        {:ok, context}
      end
    end
  end
end
