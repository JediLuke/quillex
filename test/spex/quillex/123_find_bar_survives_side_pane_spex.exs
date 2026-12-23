defmodule Quillex.FindBarSurvivesSidePaneSpex do
  @moduledoc """
  Opening the side pane leaves the find bar as it was.

  Opening View ▸ File Navigator moves the document pane, and the find bar is
  drawn again on top of it. It came back empty-handed: the replacement being
  typed was gone, and the keyboard was with the query, its text selected, so
  the next key overwrote the search (QA B-035). Sublime keeps both.
  """
  use SexySpex
  @moduletag timeout: 300_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys
  alias Quillex.TestHelpers.SemanticHelpers

  defp buffer_for(path) do
    Enum.find(Quillex.Buffer.list(), &(&1.path == Path.expand(path)))
  end

  defp lines(path) do
    {:ok, %{lines: lines}} = Quillex.Buffer.fetch(buffer_for(path))
    lines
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

  # A fresh file holding "abc abc abc", its replace bar open, "b" typed as
  # the query (Ctrl+H opens on the query field).
  defp open_replace_bar do
    path =
      Path.join(
        System.tmp_dir!(),
        "quillex_find_bar_side_pane_spex_#{System.unique_integer([:positive])}.txt"
      )

    File.write!(path, "abc abc abc")
    :ok = Quillex.TestHelpers.FileOpener.open_file(path)

    on_exit(fn ->
      case buffer_for(path) do
        nil -> :ok
        ref -> Quillex.Buffer.close(ref, :discard)
      end

      File.rm(path)
    end)

    assert wait_until(fn -> Path.basename(path) in SemanticHelpers.get_tab_labels() end),
           "the file never got a tab"

    Process.sleep(300)
    RealKeys.letter("h", [:ctrl])
    Process.sleep(400)
    RealKeys.letter("b", [])
    Process.sleep(300)
    path
  end

  # The mouse route: View ▸ File Navigator. A tick box leaves the View menu
  # open; Esc closes the menu, not the find bar under it.
  defp toggle_file_nav_by_menu do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(900)
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  # Leaves the app as the scenario found it: navigator shut, bar closed.
  defp tidy_up do
    toggle_file_nav_by_menu()
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "the find bar keeps what was typed in it when the side pane opens",
    description: "View ▸ File Navigator with the replace bar open: nothing typed is lost",
    tags: [:search, :replace, :side_pane, :mouse] do
    scenario "Typing the replacement" do
      given_ "a replace bar searching for b, with x typed as the replacement", context do
        path = open_replace_bar()
        RealKeys.key(:key_tab)
        Process.sleep(300)
        RealKeys.letter("x", [])
        Process.sleep(300)
        {:ok, Map.put(context, :path, path)}
      end

      when_ "the navigator is opened from the View menu, then y typed and Replace All pressed",
            context do
        toggle_file_nav_by_menu()
        RealKeys.letter("y", [])
        Process.sleep(300)
        RealKeys.chord(:key_enter, [:ctrl, :alt])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "every b became xy: the replacement and its field survived", context do
        assert wait_until(fn -> lines(context.path) == ["axyc axyc axyc"] end),
               "the replacement was lost: #{inspect(lines(context.path))}"

        tidy_up()
        {:ok, context}
      end
    end

    scenario "Typing the query" do
      given_ "a replace bar with b typed as the query", context do
        {:ok, Map.put(context, :path, open_replace_bar())}
      end

      when_ "the navigator is opened, then c typed, and bc replaced with Z", context do
        toggle_file_nav_by_menu()
        RealKeys.letter("c", [])
        Process.sleep(300)
        RealKeys.key(:key_tab)
        Process.sleep(300)
        RealKeys.letter("z", [:shift])
        Process.sleep(300)
        RealKeys.chord(:key_enter, [:ctrl, :alt])
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the query read bc: c went after the b, not over it", context do
        assert wait_until(fn -> lines(context.path) == ["aZ aZ aZ"] end),
               "the query was overwritten: #{inspect(lines(context.path))}"

        tidy_up()
        {:ok, context}
      end
    end
  end
end
