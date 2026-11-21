defmodule Quillex.CloseLastTabSpex do
  @moduledoc """
  Ctrl+W on the only tab, when it holds a file, closes it onto a fresh
  empty buffer, as Close All Tabs does. It used to do nothing at all: the
  editor always keeps one buffer, and refused to close the last one, so a
  lone file could not be closed by Ctrl+W, and contrib's TabBar never
  reported a click on the last tab's × at all (QA B-091).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.FileOpener
  alias Quillex.TestHelpers.RealKeys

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

  defp open_paths, do: Enum.map(Quillex.Buffer.list(), & &1.path)

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    :ok
  end

  spex "Closing the last tab",
    description: "LICENSE is the only tab; Ctrl+W closes it onto an empty buffer",
    tags: [:tabs, :close, :keyboard] do
    scenario "Ctrl+W on the only tab, a clean file" do
      given_ "LICENSE open as the only tab", context do
        license = Path.join(File.cwd!(), "LICENSE")
        :ok = FileOpener.open_file(license)
        assert wait_until(fn -> license in open_paths() end)

        for buf <- Quillex.Buffer.list(), buf.path != license do
          Quillex.Buffer.close(buf, :discard)
        end

        assert wait_until(fn -> open_paths() == [license] end),
               "could not get LICENSE alone: #{inspect(open_paths())}"

        Process.sleep(300)
        {:ok, Map.put(context, :license, license)}
      end

      when_ "Ctrl+W is pressed", context do
        RealKeys.letter("w", [:ctrl])
        {:ok, context}
      end

      then_ "LICENSE is closed and one empty buffer is left", context do
        assert wait_until(fn -> open_paths() == [nil] end),
               "Ctrl+W on the last tab did not close it: #{inspect(open_paths())}"

        [only] = Quillex.Buffer.list()
        {:ok, snapshot} = Quillex.Buffer.fetch(only)
        assert snapshot.lines == [""]
        refute only.dirty?
        {:ok, context}
      end
    end

    scenario "the × of the only tab, a clean file" do
      given_ "LICENSE open as the only tab", context do
        license = Path.join(File.cwd!(), "LICENSE")
        :ok = FileOpener.open_file(license)
        assert wait_until(fn -> license in open_paths() end)

        for buf <- Quillex.Buffer.list(), buf.path != license do
          Quillex.Buffer.close(buf, :discard)
        end

        assert wait_until(fn -> open_paths() == [license] end)
        [ref] = Quillex.Buffer.list()
        Process.sleep(300)
        {:ok, Map.merge(context, %{license: license, ref: ref})}
      end

      when_ "its × is clicked", context do
        Probes.click_element("tab_bar_close_" <> context.ref.uuid)
        {:ok, context}
      end

      then_ "LICENSE is closed and one empty buffer is left", context do
        assert wait_until(fn -> open_paths() == [nil] end),
               "the × of the last tab did not close it: #{inspect(open_paths())}"

        {:ok, context}
      end
    end

    scenario "Close Without Saving on the only tab, a dirty untitled one" do
      given_ "one buffer, called untitled, with typing in it", context do
        others = Quillex.Buffer.list()
        {:ok, ref} = Quillex.Buffer.new(%{name: "untitled"})
        :ok = Quillex.Buffer.activate(ref)
        Enum.each(others, &Quillex.Buffer.close(&1, :discard))
        assert wait_until(fn -> Enum.map(Quillex.Buffer.list(), & &1.uuid) == [ref.uuid] end)
        Process.sleep(300)

        RealKeys.letter("z", [])
        assert wait_until(fn -> Enum.all?(Quillex.Buffer.list(), & &1.dirty?) end)
        {:ok, context}
      end

      when_ "Ctrl+W, then Close Without Saving", context do
        RealKeys.letter("w", [:ctrl])
        Process.sleep(500)
        Probes.click_element("unsaved_prompt_btn_discard")
        {:ok, context}
      end

      then_ "one clean, empty buffer is left, called untitled", context do
        assert wait_until(fn ->
                 match?([%{path: nil, dirty?: false}], Quillex.Buffer.list())
               end),
               "the dirty last tab was not replaced: #{inspect(Quillex.Buffer.list())}"

        assert [%{name: "untitled"}] = Quillex.Buffer.list()
        {:ok, context}
      end
    end
  end
end
