defmodule Quillex.GUI.BisectCommandModelTest do
  use ExUnit.Case, async: true

  alias Quillex.GUI.BisectCommandModel, as: Model

  defp ids(side, last, filter, mix?),
    do: Enum.map(Model.build(%{Model.new(side, last) | filter: filter}, mix?: mix?).rows, & &1.id)

  test "what was typed comes first, and is what Enter takes" do
    assert ids(:command, nil, "", false) == []
    assert ids(:command, nil, " make test ", false) == [{:typed, "make test"}]
    assert ids(:command, "make test", "", true) == [suggested: "make test", suggested: "mix test"]
    assert ids(:command, nil, "mix", true) == [typed: "mix", suggested: "mix test"]
    # The same thing is not there twice.
    assert ids(:command, "mix test", "", true) == [suggested: "mix test"]
    assert ids(:command, nil, "mix test", true) == [typed: "mix test"]
  end

  test "nothing has to be prepared" do
    assert ids(:prepare, nil, "", false) == [:nothing]
    assert ids(:prepare, "", "", true) == [{:suggested, "mix deps.get && mix compile"}, :nothing]
    assert Model.command(:nothing) == ""
    assert Model.command({:typed, "a b"}) == "a b"
  end

  test "both are shown in full before they are run" do
    command = String.duplicate("long ", 60) <> "end"
    {_title, message} = Model.consent(command, "make deps", "/tmp/copy")
    assert message =~ command
    assert message =~ "make deps\n\nand then"
    assert message =~ "/tmp/copy"
    {_title, message} = Model.consent("make", "", "/tmp/copy")
    refute message =~ "and then"
  end
end
