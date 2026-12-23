defmodule Quillex.GUI.VcsMenuTest do
  # What each state of the comparison does to the Version Control menu.
  use ExUnit.Case, async: true

  alias Quillex.RadixCache.VcsStore
  alias Quillex.RootScene.{Renderizer, State}

  defp items(vcs) do
    state = %State{vcs: Map.merge(VcsStore.initial(), vcs), file_nav_path: "/some/folder"}
    Map.new(Renderizer.vcs_menu(state).items, &{&1.id, &1})
  end

  defp comparison(changes), do: Map.merge(VcsStore.initial().comparison, changes)

  test "off, it can be turned on, and only that and the options work" do
    items = items(%{})
    refute items["vcs_compare"].checked?
    refute items["vcs_mode"].enabled?
    refute items["vcs_refresh"].enabled?
    refute Map.has_key?(items, "vcs_base")
    refute Map.has_key?(items, "vcs_no_repository")
  end

  test "on, it names the base and the comparison can be changed" do
    items = items(%{active?: true, repo: %{}, comparison: comparison(%{base: "main"})})
    assert items["vcs_compare"].checked?
    assert items["vcs_mode"].enabled?
    assert items["vcs_refresh"].enabled?
    assert items["vcs_base"].label == "Base  main ▸"
    assert items["vcs_base"].enabled?
  end

  test "with no repository it says so, and there is nothing to choose between" do
    items = items(%{active?: true, availability: :no_repository})
    assert items["vcs_no_repository"].label == "No repository found at /some/folder"
    refute items["vcs_mode"].enabled?
  end

  test "with no common ancestor only the direct comparison is left" do
    note = {:no_common_ancestor, "main"}

    items =
      items(%{active?: true, repo: %{}, comparison: comparison(%{base: "main", note: note})})

    refute items["vcs_mode"].enabled?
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
