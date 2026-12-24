defmodule Quillex.GUI.VcsMenuTest do
  # What each state of the comparison does to the Version Control menu.
  use ExUnit.Case, async: true

  alias Quillex.RadixCache.VcsStore
  alias Quillex.RootScene.{Renderizer, State}

  defp items(vcs) do
    state = %State{vcs: Map.merge(VcsStore.initial(), vcs), file_nav_path: "/some/folder"}
    Map.new(Renderizer.vcs_menu(state).items, &{&1.id, &1})
  end

  test "the first row is the switch for all of it, whatever else there is to say" do
    for vcs <- [%{}, %{active?: true, availability: :no_repository}] do
      state = %State{vcs: Map.merge(VcsStore.initial(), vcs), file_nav_path: "/some/folder"}
      assert %{id: "vcs_compare", label: "Show File Diffs"} = hd(Renderizer.vcs_menu(state).items)
    end

    refute items(%{})["vcs_compare"].checked?
    refute items(%{})["vcs_refresh"].enabled?
    refute Map.has_key?(items(%{}), "vcs_no_repository")
    on = items(%{active?: true, repo: %{}})
    assert on["vcs_compare"].checked?
    assert on["vcs_refresh"].enabled?
  end

  test "what is chosen in the list itself is not in the menu too" do
    items = items(%{active?: true, repo: %{}, showing: :branches})

    for id <- ~w(vcs_base vcs_target vcs_mode vcs_swap_sides vcs_changes_view),
        do: refute(Map.has_key?(items, id))
  end

  test "with no repository it says so" do
    items = items(%{active?: true, availability: :no_repository})
    assert items["vcs_no_repository"].label == "No repository found at /some/folder"
  end

  @checklist ~w(vcs_reviewed vcs_next_unreviewed vcs_hide_reviewed)

  test "the rows of the review checklist are there with it, and not without" do
    off = items(%{active?: true, repo: %{}})
    refute off["vcs_review_checklist"].checked?
    for id <- @checklist, do: refute(Map.has_key?(off, id))

    view = %{VcsStore.initial().view | checklist?: true}
    on = items(%{active?: true, repo: %{}, view: view})
    assert on["vcs_review_checklist"].checked?
    for id <- @checklist, do: assert(Map.has_key?(on, id))
  end

  describe "the rows of a bisect" do
    alias Quillex.RadixCache.BisectStore
    alias Quillex.VCS.Bisect

    @answers ~w(vcs_bisect_good vcs_bisect_bad vcs_bisect_skip vcs_bisect_undo)

    defp bisect_items(bisect, vcs \\ %{}) do
      on = %{active?: true, repo: %{}, capabilities: MapSet.new([:bisect])}

      state = %State{
        vcs: VcsStore.initial() |> Map.merge(on) |> Map.merge(vcs),
        bisect: Map.merge(BisectStore.initial(), bisect),
        file_nav_path: "/some/folder"
      }

      Map.new(Renderizer.vcs_menu(state).items, &{&1.id, &1})
    end

    defp session(more \\ %{}),
      do:
        struct!(
          %Bisect{where: :copy, folder: "/x", commits: [], current: "a", answers: []},
          more
        )

    defp can(items), do: for(id <- @answers, items[id].enabled?, do: id)

    test "without one it can be begun, where the repository is one it can be done in" do
      items = bisect_items(%{})
      assert items["vcs_bisect"].enabled?
      for id <- @answers, do: refute(Map.has_key?(items, id))
      refute bisect_items(%{}, %{capabilities: MapSet.new()})["vcs_bisect"].enabled?
      refute bisect_items(%{}, %{active?: false})["vcs_bisect"].enabled?
    end

    test "in one there are the answers, but for what cannot be done now" do
      assert can(bisect_items(%{phase: :going, session: session()})) == Enum.take(@answers, 3)

      answered = session(%{answers: [{:good, "b"}]})
      assert can(bisect_items(%{phase: :going, session: answered})) == @answers
      running = %{phase: :going, session: answered, run: %{state: :running}}
      assert can(bisect_items(running)) == []
      assert can(bisect_items(%{phase: :going, session: answered, doing: :good})) == []

      found = session(%{answers: [{:good, "b"}], result: {:found, "a"}})
      assert can(bisect_items(%{phase: :going, session: found})) == ["vcs_bisect_undo"]
    end

    test "one that waits, or is a terminal's, is named and not answered" do
      for {phase, label} <- [offered: ~r/^Resume Bisect/, watching: ~r/Terminal/] do
        items = bisect_items(%{phase: phase, session: session()})
        assert items["vcs_bisect"].label =~ label
        for id <- @answers, do: refute(Map.has_key?(items, id))
      end
    end
  end

  test "every method and whitespace choice says what it does" do
    options = VcsStore.initial().options

    tips =
      for {option, row, values} <- [
            {:algorithm, "vcs_algorithm", [:patience, :histogram, :myers, :minimal]},
            {:whitespace, "vcs_whitespace", [:all, :eol, :amount, :ignore]}
          ],
          value <- values,
          do: items(%{options: Map.put(options, option, value)})[row].tooltip

    assert Enum.all?(tips, &is_binary/1)
    assert length(Enum.uniq(tips)) == 8
  end
end
