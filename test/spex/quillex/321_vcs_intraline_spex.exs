defmodule Quillex.VcsIntralineSpex do
  @moduledoc """
  What changed inside a line: the words that differ are marked on both sides,
  and keep up with typing. The menu's "Highlight Changes Within Lines" turns it
  off and on without comparing again.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.GUI.Palette
  alias Quillex.RadixCache.VcsStore
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  setup_all do
    scratch = start!()

    ScratchRepo.commit_files(
      scratch,
      %{"greet.txt" => "one\nsay hello to the world\nthree\nnothing like it\n"},
      "Greeting"
    )

    ScratchRepo.write(
      scratch,
      "greet.txt",
      "one\nsay goodbye to the world\nthree\n(((%%% 12345 ++ QRS\n"
    )

    on_exit(fn -> VcsStore.set_option(:intraline, true) end)
    {:ok, scratch: scratch}
  end

  # What the stronger marks of a pane are filled with.
  defp shades(id) do
    for %{
          id: {:decoration_range, _, _, _},
          styles: %{fill: {:color, {:color_rgba, {r, g, b, 255}}}}
        } <-
          Map.values(:sys.get_state(child_pid(id)).assigns.graph.primitives),
        uniq: true,
        do: {r, g, b}
  end

  # The words under a pane's stronger marks, and whether that is what is drawn.
  defp marked(pane, id) do
    drawn =
      for %{id: {:decoration_range, line, _, _}} <-
            Map.values(:sys.get_state(child_pid(id)).assigns.graph.primitives),
          uniq: true,
          do: line

    words =
      for {line, spans} <- pane.decorations.ranges, {from, to, kind} <- spans do
        {line, pane.lines |> Enum.at(line - 1) |> String.slice(from, to - from), kind}
      end

    assert Enum.sort(drawn) == Enum.sort(Map.keys(pane.decorations.ranges))
    words
  end

  spex "The words that changed" do
    scenario "one word of a line" do
      given_ "a comparison with the last commit", context do
        enter!()
        VcsStore.set_base("HEAD")
        settle()
        show!("greet.txt")
        {:ok, context}
      end

      then_ "that word is marked on both sides, and a rewritten line is not", context do
        assert marked(base(), :base_pane) == [{2, "hello", :changed}]
        assert marked(working(), :buffer_pane) == [{2, "goodbye", :changed}]
        {:ok, context}
      end

      then_ "it is darker than its line where it went, and lighter where it came", context do
        palette = Palette.get(root_state().theme)
        assert shades(:base_pane) == [palette.diff_changed_old]
        assert shades(:buffer_pane) == [palette.diff_changed_new]
        {:ok, context}
      end

      then_ "typing moves the marks, and the root scene hears nothing of it", context do
        ref = root_state().active_buf
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {2, 5}})
        assert wait_until(fn -> working().cursor == {2, 5} end)
        # The first key makes the document dirty, which a tab does show.
        Probes.send_text("x")

        assert wait_until(fn ->
                 marked(working(), :buffer_pane) == [{2, "xgoodbye", :changed}]
               end)

        messages =
          root_hears(fn ->
            Probes.send_text("y")

            assert wait_until(fn ->
                     marked(working(), :buffer_pane) == [{2, "xygoodbye", :changed}]
                   end)
          end)

        assert messages == [], inspect(messages, limit: 5)
        {:ok, context}
      end

      then_ "a word that is only added is marked where it is, and nowhere else", context do
        ref = root_state().active_buf
        {:ok, _} = Quillex.Buffer.dispatch(ref, {:set_cursor, {3, 6}})
        assert wait_until(fn -> working().cursor == {3, 6} end)
        Probes.send_text(" more")

        assert wait_until(fn ->
                 {3, " more", :changed} in marked(working(), :buffer_pane)
               end)

        refute Enum.any?(marked(base(), :base_pane), &match?({3, _, _}, &1))
        {:ok, context}
      end
    end

    scenario "the option" do
      then_ "off, the lines are still marked, and no words are", context do
        open_menu()
        Probes.click_element("icon_menu_vcs_vcs_intraline")
        assert wait_until(fn -> working().decorations.ranges == %{} end)
        assert base().decorations.ranges == %{}
        assert working().decorations.marks[2] == "~"
        Probes.click_element("icon_menu_vcs_vcs_intraline")
        assert wait_until(fn -> marked(base(), :base_pane) != [] end)
        Probes.send_keys("escape", [])
        settle()
        {:ok, context}
      end
    end
  end
end
