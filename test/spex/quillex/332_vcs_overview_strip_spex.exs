defmodule Quillex.VcsOverviewStripSpex do
  @moduledoc """
  The strip at the right edge of a comparison: where in the whole file its
  changes are and of what kind, and a click to go there. It follows the typing
  by itself, and is on screen only beside two sides.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.GUI.Palette
  alias Quillex.RadixCache.{DiffStore, VcsStore, ViewStore}
  alias Quillex.RootScene.Renderizer
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  # 1000 lines: 100 is another one, three come after 500, 800 to 819 are gone.
  setup_all do
    scratch = start!()
    lines = Enum.map(1..1000, &"line #{&1}")
    ScratchRepo.commit_files(scratch, %{"long.txt" => Enum.join(lines, "\n")}, "Long")

    now =
      Enum.flat_map(1..1000, fn
        100 -> ["line one hundred"]
        500 -> ["line 500", "a", "b", "c"]
        n when n in 800..819 -> []
        n -> ["line #{n}"]
      end)

    ScratchRepo.write(scratch, "long.txt", Enum.join(now, "\n"))
    {:ok, scratch: scratch}
  end

  defp overview, do: DiffStore.overview()
  defp marks, do: Enum.map(overview().marks, &{&1.row, &1.rows, &1.kind, &1.value})

  defp ticks do
    {:ok, [pid]} = Scenic.Scene.child(root_scene(), :overview)
    :sys.get_state(pid).assigns.ticks
  end

  defp strip?,
    do: Scenic.Scene.child(root_scene(), :overview) not in [{:ok, []}, {:error, :not_found}]

  defp frame(id), do: Map.fetch!(Renderizer.editor_layout(root_state()), id)

  defp click_at(row) do
    %{pin: %{x: x, y: y}, size: size} = frame(:overview)
    Probes.click(x + size.width / 2, y + (row - 0.5) / overview().rows * size.height)
  end

  spex "The overview strip" do
    scenario "where the changes are" do
      given_ "a long file side by side", context do
        enter!()
        VcsStore.set_base("HEAD")
        settle()
        show!("long.txt")
        {:ok, context}
      end

      then_ "each has a mark, by its kind, in the rows of both sides", context do
        assert overview().rows == 1003

        assert marks() == [
                 {100, 1, :changed, 100},
                 {501, 3, :added, 501},
                 {803, 20, :removed, 803}
               ]

        assert Enum.map(ticks(), & &1.kind) == [:changed, :added, :removed]
        {:ok, context}
      end

      then_ "it stands at the edge, beside the scrollbar and not over it", context do
        strip = frame(:overview)
        pane = frame(:buffer_pane)
        assert strip.pin.x == pane.pin.x + pane.size.width
        assert strip.pin.x + strip.size.width == root_state().frame.size.width
        assert {strip.pin.y, strip.size.height} == {pane.pin.y, pane.size.height}
        assert working().frame.size.width == pane.size.width
        {:ok, context}
      end

      then_ "its colours are the theme's", context do
        for theme <- [:high_contrast, :alchemical_dark] do
          ViewStore.set_theme(theme)
          assert wait_until(fn -> root_state().theme == theme end)
          settle()
          {:ok, [pid]} = Scenic.Scene.child(root_scene(), :overview)
          assert :sys.get_state(pid).assigns.colors == Palette.overview_colors(Palette.get(theme))
          # For the eye.
          Process.sleep(500)
          Probes.take_screenshot("332_overview_#{theme}")
        end

        {:ok, context}
      end
    end

    scenario "going there" do
      then_ "a click on a mark goes to it, in the middle of both sides", context do
        click_at(803)
        assert wait_until(fn -> working().cursor == {803, 1} end), inspect(working().cursor)
        settle()
        assert level?()
        assert_in_delta caret_height(working()), working().frame.size.height / 2, 60
        assert working().focused
        assert says(:working_header) =~ "change 3 of 3"
        {:ok, context}
      end

      then_ "between two it goes to the nearer, from the base side too", context do
        Probes.send_keys("f6", [])
        assert wait_until(fn -> base().focused end)
        click_at(480)
        assert wait_until(fn -> working().cursor == {501, 1} end), inspect(working().cursor)
        settle()
        assert working().focused
        assert level?()
        {:ok, context}
      end
    end

    scenario "while the user types" do
      then_ "it follows, and the root scene hears nothing", context do
        {:ok, _} = Quillex.Buffer.dispatch(root_state().active_buf, {:set_cursor, {300, 1}})
        assert wait_until(fn -> working().cursor == {300, 1} end)
        # The first key makes the document dirty, which its tab shows.
        Probes.send_text("x")
        assert wait_until(fn -> {300, 1, :changed, 300} in marks() end), inspect(marks())

        messages =
          root_hears(fn ->
            Probes.send_keys("enter", [])
            assert wait_until(fn -> overview().rows == 1004 end)
            assert wait_until(fn -> length(ticks()) == 4 end)
          end)

        assert messages == [], inspect(messages, limit: 5)
        {:ok, context}
      end

      then_ "a letter that changes nothing in it is not published", context do
        # This one does: the line it is typed on was the base's until now.
        Probes.send_text("w")
        assert wait_until(fn -> {300, 2, :changed, 300} in marks() end), inspect(marks())
        settle()
        source = DiffStore.source(:overview)
        Scenic.PubSub.subscribe(source)
        assert_receive {{Scenic.PubSub, :data}, {^source, _, _}}, 1_000
        Probes.send_text("yz")
        assert wait_until(fn -> Enum.at(working().lines, 300) =~ "wyz" end)
        settle()
        refute_received {{Scenic.PubSub, :data}, {^source, _, _}}
        Scenic.PubSub.unsubscribe(source)
        {:ok, context}
      end

      then_ "with unchanged lines collapsed it is of the rows that are left", context do
        VcsStore.set_option(:collapse_unchanged, true)
        assert wait_until(fn -> overview().rows < 100 end)
        settle()
        assert overview().rows == rows_of(working())

        for {row, _rows, _kind, line} <- marks(),
            do: assert(display_row(working(), line) in [row, row + 20])

        VcsStore.set_option(:collapse_unchanged, false)
        settle()
        {:ok, context}
      end
    end

    scenario "a file that does not fill the window" do
      then_ "has its marks beside its lines, whatever the size of the text", context do
        VcsStore.set_base("main")
        settle()
        show!("lib/vcs/added.ex")
        assert [%{bottom: bottom, kind: :added}] = ticks()
        assert hd(ticks()).top == 0
        # Two lines; what follows the last newline is not a third.
        assert bottom == 2 * working().font.size

        size = root_state().text_size
        ViewStore.set_text_size(size + 6)
        assert wait_until(fn -> hd(ticks()).bottom > bottom end)
        settle()
        assert hd(ticks()).bottom == 2 * working().font.size
        ViewStore.set_text_size(size)
        settle()
        {:ok, context}
      end
    end

    scenario "where there is nothing to give an overview of" do
      then_ "it is not there", context do
        assert strip?()
        click_row("logo.bin")
        assert wait_until(fn -> match?({:message, _}, root_state().compare) end)
        settle()
        refute strip?()
        leave!()
        refute strip?()
        assert frame(:overview) == nil
        assert frame(:buffer_pane).size.width == root_state().frame.size.width
        assert overview() == nil
        {:ok, context}
      end
    end
  end
end
