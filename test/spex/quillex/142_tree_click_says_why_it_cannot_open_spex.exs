defmodule Quillex.TreeClickSaysWhyItCannotOpenSpex do
  @moduledoc """
  Clicking a tree entry that can't be opened says why.

  QA B-108: a click on a dangling link (or a FIFO, or a link loop) in the
  file tree did nothing at all, with no message, where File > Open says
  why it cannot open the file.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  @link "b108_dangling_link.txt"
  @message "Cannot open b108_dangling_link.txt: the file it links to does not exist"

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  # A row's name is registered as :"item_text_<abs path>" while it is drawn.
  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    # A toggle row leaves the View menu open: it would eat the next click.
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    link = Path.join(File.cwd!(), @link)
    File.rm(link)
    :ok = File.ln_s("b108_nowhere.txt", link)
    on_exit(fn -> File.rm(link) end)

    {:ok, link: link}
  end

  spex "a tree click on a dangling link says why it cannot open",
    description: "open the tree, click a link whose target is gone",
    tags: [:file_tree, :mouse] do
    scenario "click b108_dangling_link.txt in the tree" do
      given_ "the file tree open, showing the dangling link", context do
        toggle_file_nav()

        assert wait_until(fn -> shown?(context.link) end),
               "setup: the tree never showed #{@link}"

        {:ok, context}
      end

      when_ "the link's row is clicked", context do
        Probes.click_element("item_text_#{context.link}")
        Process.sleep(500)
        {:ok, context}
      end

      then_ "the status line says why it cannot be opened", context do
        said? = wait_until(fn -> @message in ScriptInspector.extract_rendered_text() end)
        shown = ScriptInspector.extract_rendered_text()

        toggle_file_nav()
        AppReset.reset!()

        assert said?, "the click on a dangling link said nothing: #{inspect(shown)}"
        {:ok, context}
      end
    end
  end
end
