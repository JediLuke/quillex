  # QA B-260: a search match the wrap breaks is lit on each row it covers,
  # the space swallowed at the break hanging off the first row.
  test "a search match broken by the wrap is painted on both of its rows" do
    cols = row_columns()
    lead = String.duplicate("a", cols - 6)

    state =
      wrapped_state(lead <> " foo bar baz")
      |> Map.merge(%{search_matches: [{1, cols - 4, "foo bar"}], search_current_index: 0})

    assert Renderer.display_row_text(state, 1) == lead <> " foo"
    assert Renderer.display_row_text(state, 2) == "bar baz"

    graph = Renderer.initial_render(Graph.build(), state)
    space = State.string_width(state, " ")

    assert [%{data: {w1, _}} = first] = Graph.get(graph, {:search_match, 0})
    {x1, _} = Scenic.Primitive.get_transform(first, :translate)
    row_end = 10 + State.string_width(state, lead <> " foo")
    assert_in_delta x1 + w1, row_end + space, 0.01

    row_two = Graph.get(graph, {:search_match, 0, 1})
    assert row_two != [], "nothing is lit on row 2, where `bar` is drawn"
    [%{data: {w2, _}} = second] = row_two
    {x2, _} = Scenic.Primitive.get_transform(second, :translate)
    assert x2 == 10
    assert_in_delta w2, State.string_width(state, "bar"), 0.01
  end
