defmodule Quillex.VcsReviewPicturesSpex do
  @moduledoc """
  Pictures of reviewing, to be looked at, in the default theme and High
  Contrast. What can be asserted is that nobody needs the colours.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{VcsStore, ViewStore}
  alias Quillex.RootScene.Renderizer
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
        enter_branches!()
        VcsStore.set_view(:checklist?, true)
        settle()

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

    scenario "blame" do
      given_ "a file by several hands, over some years", context do
        code = File.read!("lib/gui/radix_cache/pane_store.ex") |> String.split("\n")

        long =
          "Follow the pane that is asked for\n\nIt followed the active buffer, so the left\nside of a comparison showed whatever was opened last.\n\nCo-authored-by: Bob <bob@example.com>"

        for {who, days, lines, message} <- [
              {"Ann Archer", 900, 60, "Keep the pane's document in one place"},
              {"Bartholomew Longname", 200, 120, long},
              {"Chris", 12, 160, "Tell the pane when its buffer goes"},
              {"Ann Archer", 1, 200, "Say what each pane is for"}
            ] do
          text = code |> Enum.take(lines) |> Enum.map_intersperse("\n", & &1)
          text = if days == 12, do: String.replace("#{text}", "state", "store"), else: text
          ScratchRepo.commit_as(context.scratch, %{"pane.ex" => text}, message, who, days)
        end

        path = ScratchRepo.path(context.scratch, "pane.ex")

        File.write!(
          path,
          String.replace(File.read!(path), "use GenServer", "use GenServer\n  # mine")
        )

        VcsStore.set_base("HEAD")
        assert wait_until(fn -> VcsStore.get_state().staging != nil end)
        settle()
        show!("pane.ex")
        Probes.send_keys("b", ["ctrl", "alt"])
        assert wait_until(fn -> match?(%{runs: [_, _ | _]}, working().annotations) end)
        settle()
        {:ok, context}
      end

      then_ "beside a comparison, with what a commit said", context do
        in_themes("blame")
        %{pin: %{point: {x, y}}} = Renderizer.editor_layout(root_state()).buffer_pane

        {first, _, _} =
          Enum.find(working().annotations.runs, fn {_, _, key} ->
            working().annotations.notes[key].text =~ "Bartholom"
          end)

        size = working().font.size
        top = y + (display_row(working(), first) - 0.5) * size - working().scroll.offset_y
        Probes.send_mouse_move(x + 30, top)
        assert wait_until(fn -> working().annotation_tip != nil end)
        in_themes("blame_tip")
        open_menu()
        in_themes("blame_menu")
        Probes.send_keys("escape", [])
        settle()
        {:ok, context}
      end

      then_ "a commit, and what was before it", context do
        Scenic.Scene.put_child(root_scene(), :buffer_pane, {:go_to, {150, 1}})
        settle()
        Probes.send_keys("p", ["ctrl", "alt"])
        assert wait_until(fn -> VcsStore.get_state().back != nil end)
        await_split!("pane.ex")
        assert wait_until(fn -> base().annotations != nil end)
        Quillex.RadixCache.BlameStore.await_idle()
        settle()
        in_themes("blame_before")
        leave!()
        VcsStore.set_base(nil)
        {:ok, context}
      end
    end
  end
end
