defmodule Quillex.ClosingTreeReturnsKeyboardSpex do
  @moduledoc """
  Closing the file navigator while it holds the keyboard gives the keyboard
  back to the document.

  Before, clicking a row in the tree and then unticking View ▸ File Navigator
  left the keyboard with the tree that was no longer on screen: every key typed
  afterwards went nowhere until the document was clicked (QA B-046). The same
  leak made later spex fail when they ran after one that clicked the tree.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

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

  defp only_buffer do
    [ref] = Quillex.Buffer.list()
    {:ok, buf} = Quillex.Buffer.fetch(ref)
    buf
  end

  # The tree's root is the working directory. One of its directories that the
  # tree shows (it hides ignored ones), with a name long enough not to turn up
  # elsewhere on screen and short enough not to be clipped, is the row we
  # click and the text we look for. (The semantic index keeps a row's id after
  # the navigator closes, so ids can't say whether it is open.)
  defp shown_directory do
    cwd = File.cwd!()
    rendered = Query.rendered_text()

    cwd
    |> File.ls!()
    # Hidden directories have no row, but `.git` is on screen inside `.gitignore`.
    |> Enum.reject(&String.starts_with?(&1, "."))
    |> Enum.filter(&(File.dir?(Path.join(cwd, &1)) and String.length(&1) in 4..14))
    |> Enum.sort()
    |> Enum.find(&String.contains?(rendered, &1))
  end

  defp toggle_file_nav_by_menu do
    Probes.click_element("icon_menu_view")
    Process.sleep(300)
    Probes.click_element("icon_menu_view_file_nav")
    Process.sleep(600)
    # A tick box leaves the View menu open; Esc closes it.
    Probes.send_keys("escape", [])
    Process.sleep(300)
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "Closing the file navigator returns the keyboard to the document",
    description: "Click a tree row, untick View ▸ File Navigator, type: the text lands",
    tags: [:file_nav, :focus, :regression] do
    scenario "The tree held the keyboard when it was closed from the View menu" do
      given_ "one empty buffer and the navigator open with a row clicked", context do
        assert only_buffer().lines == [""]

        toggle_file_nav_by_menu()
        assert wait_until(fn -> shown_directory() != nil end), "the navigator did not open"
        dir = shown_directory()

        # A row click hands the keyboard to the tree. A directory row, because
        # clicking a file's row opens it in a second buffer.
        Probes.click_element("item_text_" <> Path.join(File.cwd!(), dir))
        Process.sleep(400)
        assert only_buffer().lines == [""], "the row click changed the document"
        {:ok, Map.put(context, :dir, dir)}
      end

      when_ "we untick View ▸ File Navigator with the mouse and type", context do
        toggle_file_nav_by_menu()

        assert wait_until(fn -> not Query.text_visible?(context.dir) end),
               "the navigator did not close"

        Enum.each(~w(a b c), &RealKeys.letter(&1, []))
        {:ok, context}
      end

      then_ "the text is in the document", context do
        assert wait_until(fn -> only_buffer().lines == ["abc"] end),
               "typing went nowhere: #{inspect(only_buffer().lines)}"

        {:ok, context}
      end
    end
  end
end
