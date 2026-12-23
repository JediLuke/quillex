defmodule Quillex.UnreadableFolderSaysWhySpex do
  @moduledoc """
  Opening a folder the user may not read says why it shows nothing.

  QA B-233: a mode-000 folder was drawn exactly like an empty one, and a
  click on it said nothing, where a click on a FIFO or a dangling link says
  "Cannot open …" (B-108). An empty folder that CAN be read stays silent.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.{AppReset, RealKeys, ScriptInspector, SemanticProbe}

  @locked "b233_locked_dir"
  @empty "b233_empty_dir"
  @message "Cannot open b233_locked_dir: permission denied"

  defp wait_until(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, attempts - 1)
    end
  end

  # A row's name is registered as :"item_text_<abs path>" while it is drawn.
  defp shown?(path), do: :"item_text_#{path}" in SemanticProbe.ids(~r/item_text_/).index

  defp cannot_open_shown? do
    Enum.any?(ScriptInspector.extract_rendered_text(), &String.starts_with?(&1, "Cannot open"))
  end

  defp toggle_file_nav do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(800)
    # A toggle row leaves the View menu open: it would eat the next click.
    RealKeys.key(:key_esc)
    Process.sleep(300)
  end

  defp remove_dirs(locked, empty) do
    File.chmod(locked, 0o755)
    File.rm_rf(locked)
    File.rm_rf(empty)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)

    locked = Path.join(File.cwd!(), @locked)
    empty = Path.join(File.cwd!(), @empty)
    remove_dirs(locked, empty)
    :ok = File.mkdir(locked)
    :ok = File.write(Path.join(locked, "secret.txt"), "not listable\n")
    :ok = File.chmod(locked, 0o000)
    :ok = File.mkdir(empty)
    on_exit(fn -> remove_dirs(locked, empty) end)

    # After the folders exist, so the tree the reset builds shows them.
    AppReset.reset!()

    {:ok, locked: locked, empty: empty}
  end

  spex "a click on an unreadable folder says why it shows nothing",
    description: "open the tree, click a mode-000 folder, then an empty one",
    tags: [:file_tree, :mouse] do
    scenario "click b233_empty_dir, then b233_locked_dir, in the tree" do
      given_ "the file tree open, showing both folders", context do
        toggle_file_nav()

        assert wait_until(fn -> shown?(context.locked) and shown?(context.empty) end),
               "setup: the tree never showed #{@locked} and #{@empty}"

        {:ok, context}
      end

      when_ "the readable empty folder's row is clicked", context do
        Probes.click_element("item_text_#{context.empty}")
        Process.sleep(600)
        {:ok, Map.put(context, :empty_said?, cannot_open_shown?())}
      end

      and_ "the unreadable folder's row is clicked", context do
        Probes.click_element("item_text_#{context.locked}")
        Process.sleep(500)
        {:ok, context}
      end

      then_ "only the unreadable folder gets a message, and it says why", context do
        said? = wait_until(fn -> @message in ScriptInspector.extract_rendered_text() end)
        shown = ScriptInspector.extract_rendered_text()

        toggle_file_nav()
        AppReset.reset!()

        refute context.empty_said?, "a click on a readable empty folder said it cannot open"
        assert said?, "the click on an unreadable folder said nothing: #{inspect(shown)}"
        {:ok, context}
      end
    end
  end
end
