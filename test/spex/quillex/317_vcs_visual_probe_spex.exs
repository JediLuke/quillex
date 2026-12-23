defmodule Quillex.VcsVisualProbeSpex do
  @moduledoc """
  Pictures of a comparison, to be looked at: added, removed and changed lines
  and the blank rows that face them, in three themes, and the base picker. What
  can be asserted is that nobody needs the colours: each line has its mark.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.ViewStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  @before """
  defmodule Greeter do
    @moduledoc "Says hello."

    def hello(name) do
      "Hello, " <> name
    end

    def shout(name) do
      name
      |> hello()
      |> String.upcase()
    end

    def unused(name) do
      IO.puts(name)
      :ok
    end

    def goodbye(name) do
      "Goodbye, " <> name
    end
  end
  """

  @now """
  defmodule Greeter do
    @moduledoc "Says hello."

    def hello(name, mark \\\\ "!") do
      "Hello, " <> name <> mark
    end

    def shout(name) do
      name
      |> hello()
      |> String.upcase()
    end

    def goodbye(name) do
      "Goodbye, " <> name
    end

    # Three lines and a blank one that are new.

    def wave(name) do
      name <> " waves"
    end
  end
  """

  setup_all do
    scratch = start!()
    ScratchRepo.commit_files(scratch, %{"lib/greeter.ex" => @before}, "Greeter")
    ScratchRepo.write(scratch, "lib/greeter.ex", @now)
    {:ok, scratch: scratch}
  end

  # The picture is of the last frame the window has shown, and nothing says when
  # that is this one: probes 98 and 99 wait in the same way.
  defp picture(name) do
    Process.sleep(500)
    Probes.take_screenshot(name)
  end

  spex "What a comparison looks like" do
    scenario "in three themes" do
      then_ "every changed line has a mark, and is pictured", context do
        enter!()
        Quillex.RadixCache.VcsStore.set_base("HEAD")
        settle()
        show!("lib/greeter.ex")
        marks = Map.values(working().decorations.marks) ++ Map.values(base().decorations.marks)
        assert Enum.sort(Enum.uniq(marks)) == Enum.sort(["+", "−", "~"])
        assert map_size(working().decorations.fill) > 0
        assert map_size(base().decorations.fill) > 0

        for theme <- [:alchemical_dark, :high_contrast, :typewriter] do
          ViewStore.set_theme(theme)
          assert wait_until(fn -> root_state().theme == theme end)
          settle()
          picture("317_split_#{theme}")
        end

        {:ok, context}
      end

      then_ "so is the picker, and a file that cannot be shown", context do
        ViewStore.set_theme(:alchemical_dark)
        assert wait_until(fn -> root_state().theme == :alchemical_dark end)
        Probes.click_element("row_pane_header_base")
        assert wait_until(fn -> child_state(:base_picker) != nil end)
        settle()
        picture("317_picker")
        Probes.send_keys("escape", [])
        assert wait_until(fn -> child_state(:base_picker) == nil end)
        Quillex.RadixCache.VcsStore.set_base("main")
        settle()
        click_row("logo.bin")
        assert wait_until(fn -> match?({:message, _}, root_state().compare) end)
        settle()
        picture("317_binary")
        click_row("lib/gui/unused.ex")
        assert wait_until(fn -> root_state().compare == :base_only end)
        settle()
        picture("317_deleted")
        {:ok, context}
      end
    end
  end
end
