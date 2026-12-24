defmodule Quillex.VcsBisectCommandSpex do
  @moduledoc """
  A command that answers in a bisect: asked for, shown in full and agreed to, run
  at each step with its output in a tab; cancelled; and one that cannot be run.
  """
  use SexySpex

  import Quillex.TestHelpers.VersionControl

  alias Quillex.RadixCache.{BisectStore, DiffStore, VcsStore}
  alias Quillex.TestHelpers.ScratchRepo
  alias ScenicMcp.Probes

  setup_all do
    start!()
    {scratch, ids} = bisect_fixture!()

    on_exit(fn ->
      VcsStore.leave()
      settle_bisect()
      ScratchRepo.cleanup(scratch)
    end)

    use_project(scratch.path)
    enter!()
    VcsStore.set_base("HEAD")
    settle()
    start_bisect!()
    {:ok, scratch: scratch, ids: ids}
  end

  # From the panel's button to the question whether to run it.
  defp ask_to_run(command) do
    click_name("bisect_pane_header_run")
    assert wait_until(fn -> match?(%{side: :command}, root_state().vcs_picker) end)
    settle()
    Probes.send_text(command)
    assert wait_until(fn -> root_state().vcs_picker.filter == command end)
    settle()
    Probes.send_keys("enter", [])
    assert wait_until(fn -> match?(%{side: :prepare}, root_state().vcs_picker) end)
    settle()
    Probes.send_keys("enter", [])
    assert wait_until(fn -> match?({:bisect_run, _, _}, prompt()) end)
    settle()
  end

  defp prompt, do: root_state().vcs_prompt && root_state().vcs_prompt.about

  defp allow do
    click_name("bisect_run_prompt_btn_discard")
    assert wait_until(fn -> root_state().vcs_prompt == nil end)
  end

  defp printed, do: Enum.join(working().lines, "\n")
  defp answers, do: BisectStore.get_state().session.answers

  spex "A command that answers in a bisect" do
    scenario "one that cannot be run" do
      then_ "is not run until it is agreed to", context do
        ask_to_run("no-such-program")
        assert prompt() == {:bisect_run, "no-such-program", ""}
        Probes.send_keys("escape", [])
        assert wait_until(fn -> root_state().vcs_prompt == nil end)
        settle_bisect()
        assert BisectStore.get_state().run == nil
        {:ok, context}
      end

      then_ "says so, and no commit is judged by it", context do
        ask_to_run("no-such-program")
        allow()

        assert wait_until(fn ->
                 match?(%{run: %{state: {:failed, _}}}, BisectStore.get_state())
               end)

        settle_bisect()
        assert answers() == []
        assert Enum.join(bisect_header(), "\n") =~ "could not be run"
        assert printed() =~ "no-such-program"
        {:ok, context}
      end
    end

    scenario "one that takes its time" do
      when_ "it is running", context do
        ask_to_run("echo at work; sleep 600")
        allow()
        assert wait_until(fn -> root_state().active_buf.name == "bisect output" end)
        assert wait_until(fn -> printed() =~ "at work" end)
        settle()
        {:ok, context}
      end

      then_ "what it prints is on show, and nobody can answer meanwhile", context do
        before = working().lines
        {x, y} = point_in(:buffer_pane)
        Probes.click(x, y)
        assert wait_until(fn -> root_state().keyboard_owner == :buffer end)
        Probes.send_text("typed")
        settle()
        assert working().lines == before
        said = Enum.join(bisect_header(), "\n")
        assert said =~ "Running"
        actions = Map.new(child_state(:bisect_pane).header.actions, &{&1.id, &1.enabled?})
        assert %{good: false, bad: false, undo: false, cancel_run: true} = actions
        Probes.send_keys("g", ["ctrl", "alt"])
        settle()
        assert answers() == []
        {:ok, context}
      end

      then_ "it can be cancelled, and the bisect is where it was", context do
        asked = in_question()
        click_name("bisect_pane_header_cancel_run")
        assert wait_until(fn -> BisectStore.get_state().run.state == :cancelled end)
        settle_bisect()
        assert in_question() == asked
        assert answers() == []
        assert printed() =~ "cancelled"
        {:ok, context}
      end
    end

    scenario "one that knows" do
      then_ "finds the commit by itself, and that is what is shown", context do
        ask_to_run("grep right answer.txt")
        allow()
        assert wait_until(fn -> BisectStore.get_state().session.result != nil end, 20_000)
        settle_bisect()
        assert BisectStore.get_state().session.result == {:found, context.ids["c11"]}
        assert Enum.join(bisect_header(), "\n") =~ "First bad commit"
        assert wait_until(fn -> VcsStore.get_state().comparison.right.subject == "c11" end)

        assert wait_until(fn ->
                 match?(%{path: "answer.txt", state: :ready}, DiffStore.get_state())
               end)

        settle()
        assert root_state().compare == :both
        assert working().lines |> hd() == "wrong"

        click_name("bisect_pane_header_output")
        assert wait_until(fn -> root_state().active_buf.name == "bisect output" end)
        settle()
        assert printed() =~ "c11 is the first bad commit"
        assert printed() =~ "exit status 1: bad"
        assert File.read!(ScratchRepo.path(context.scratch, "n.txt")) == "being edited\n"
        click_name("bisect_pane_header_stop")
        await_bisect!(:none)
        {:ok, context}
      end
    end
  end
end
