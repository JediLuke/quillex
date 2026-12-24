defmodule Quillex.VcsReviewPicturesSpex do
  @moduledoc """
  Pictures of reviewing, to be looked at, in the default theme and High
  Contrast. What can be asserted is that nobody needs the colours.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{VcsStore, ViewStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  @themes [:alchemical_dark, :high_contrast]

  setup_all do
    {:ok, scratch: start!()}
  end

  defp in_themes(name) do
    for theme <- @themes do
      ViewStore.set_theme(theme)
      assert wait_until(fn -> root_state().theme == theme end)
      settle()
      # As in spex 317: nothing says when the window has shown the last frame.
      Process.sleep(500)
      Probes.take_screenshot("359_#{name}_#{theme}")
    end
  end

  spex "What reviewing looks like" do
    scenario "ticks" do
      then_ "ticked, changed since, and neither", context do
        enter!()

        for path <- ["lib/calc.ex", "lib/vcs/added.ex", "notes.txt"],
            do: click_name("row_pane_check_#{path}")

        assert wait_until(fn -> map_size(VcsStore.get_state().reviews) == 3 end)
        ScratchRepo.write(context.scratch, "lib/vcs/added.ex", "defmodule Other do\nend\n")
        assert wait_until(fn -> row("lib/vcs/added.ex").check == :mixed end)
        show!("lib/vcs/added.ex")
        in_themes("ticks")
        open_menu()
        in_themes("menu")
        Probes.send_keys("escape", [])
        settle()
        {:ok, context}
      end
    end
  end
end
