  # QA B-378 — append inside Quillex.SideNav.RenameEditingTest (before its final `end`).
  describe "bringing the renamed row's label into view (QA B-378)" do
    alias ScenicWidgets.SideNav.Item

    # A short name and one wider than the 250 px pane, scrolled `offset_x` right.
    defp tree_scrolled(offset_x, tree \\ nil) do
      wide = String.duplicate("w", 120)

      tree =
        tree ||
          [
            %Item{id: "/p/short.txt", title: "short.txt", type: :page},
            %Item{id: "/p/#{wide}", title: wide, type: :page}
          ]

      state = State.new(%{frame: Widgex.Frame.new(pin: {0, 0}, size: {250, 600}), tree: tree})
      %{state | scroll: Widgex.Scroll.ScrollReducer.scroll_to(state.scroll, offset_x, 0)}
    end

    test "a label scrolled off the pane's left edge is scrolled back in" do
      state = tree_scrolled(10_000)
      assert state.scroll.offset_x > 300, "setup: the tree did not scroll sideways"
      assert Reducer.show_rename_label(state, "/p/short.txt").scroll.offset_x == 0
    end

    test "a label already in view leaves the tree where it is" do
      state = tree_scrolled(0)
      assert Reducer.show_rename_label(state, "/p/short.txt").scroll == state.scroll
    end

    test "a row nested past half the pane is brought to where a top-level name sits" do
      # d1/d2/…/d12/leaf.txt, every folder open: the leaf's label starts past 125 px.
      leaf = %Item{id: "/p/leaf.txt", title: "leaf.txt", type: :page}

      tree =
        Enum.reduce(12..1//-1, [leaf], fn n, children ->
          [%Item{id: "/p/d#{n}", title: "d#{n}", type: :group, expanded: true, children: children}]
        end)

      state = tree_scrolled(0, tree)
      %{depth: 12} = state.item_bounds["/p/leaf.txt"]
      shown = Reducer.show_rename_label(state, "/p/leaf.txt")
      assert shown.scroll.offset_x == min(12 * state.theme.indent, state.scroll.content_width - state.scroll.viewport_width)
      assert shown.scroll.offset_x > 0
    end
  end
