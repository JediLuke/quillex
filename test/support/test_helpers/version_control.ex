defmodule Quillex.TestHelpers.VersionControl do
  @moduledoc """
  The shared vocabulary of the Version Control spex: a scratch repository with
  one change of each kind, the way into the mode and out of it, and what the
  list of changes shows.

  Nothing here waits by sleeping: each step waits for the state it causes.
  """

  alias Quillex.RadixCache.{BisectStore, DiffStore, TreeStore, VcsStore, ViewStore}
  alias Quillex.RootScene.Renderizer
  alias Quillex.TestHelpers.{AppReset, ScratchRepo}
  alias ScenicMcp.Probes

  @doc """
  The running editor, reset, with `fixture!/0`'s repository as its project, and the
  changes shown as a tree or as a list. Call it in `setup_all`: it cleans up after
  itself.
  """
  def start!(layout \\ :tree) when layout in [:tree, :list] do
    {:ok, _} = Application.ensure_all_started(:quillex)
    wait_until(fn -> Process.whereis(Quillex.RootScene) != nil end)
    AppReset.reset!()
    scratch = fixture!()
    use_project(scratch.path)
    VcsStore.set_view(:layout, layout)

    ExUnit.Callbacks.on_exit(fn ->
      AppReset.reset!()
      AppReset.reset_project_root!()
      VcsStore.set_option(:collapse_unchanged, false)

      for field <- [:layout, :sort, :collapsed, :opened],
          do: VcsStore.set_view(field, Map.fetch!(VcsStore.initial().view, field))

      for field <- [:checklist?, :hide_reviewed?, :show_unmodified?, :filter?, :commit?],
          do: VcsStore.set_view(field, false)

      VcsStore.show(:uncommitted)
      ScratchRepo.cleanup(scratch)
    end)

    scratch
  end

  def use_project(path) do
    ViewStore.set_file_nav_path(path)
    ViewStore.sync()
    wait_until(fn -> root_state().file_nav_path == path end)
  end

  @doc "`work` left `main`, and then: M, A, D, R, a binary, and an untracked file."
  def fixture! do
    scratch = ScratchRepo.create!()
    many = Enum.map_join(1..200, "\n", &"line #{&1}")
    nested = for i <- 10..89, into: %{}, do: {"docs/page_#{i}.md", "page #{i}\n"}

    ScratchRepo.commit_files(
      scratch,
      Map.merge(nested, %{
        "README.md" => "# Scratch\n",
        "lib/calc.ex" => many,
        "lib/gui/old_name.ex" => Enum.map_join(1..30, "\n", &"kept #{&1}"),
        "lib/gui/unused.ex" => "a\nb\nc\n",
        "logo.bin" => <<0, 1, 2, 3>>,
        "same.txt" => many
      }),
      "Where the branch starts"
    )

    ScratchRepo.branch(scratch, "work")
    ScratchRepo.rename(scratch, "lib/gui/old_name.ex", "lib/gui/new_name.ex")
    ScratchRepo.delete(scratch, "lib/gui/unused.ex")

    ScratchRepo.commit_files(
      scratch,
      %{
        "lib/calc.ex" => String.replace(many, "line 100\n", "line one hundred\nand one more\n"),
        "lib/vcs/added.ex" => "defmodule Added do\nend\n",
        "logo.bin" => <<0, 9, 9, 9, 9>>
      },
      "What the branch did"
    )

    ScratchRepo.write(scratch, "notes.txt", "not tracked\n")
  end

  @doc "Every row the fixture's list has, in order."
  def fixture_paths do
    ~w(lib/calc.ex lib/gui/new_name.ex lib/gui/unused.ex lib/vcs/added.ex logo.bin notes.txt)
  end

  # ── Doing ──

  def press_toggle, do: Probes.send_keys("g", ["ctrl", "shift"])

  def enter! do
    press_toggle()
    wait_until(fn -> changes_open?() and VcsStore.get_state().load != :loading end)
    settle()
  end

  def leave! do
    if VcsStore.get_state().active?, do: press_toggle()
    wait_until(fn -> not root_state().vcs.active? and root_state().side_mode != :changes end)
    settle()
  end

  def open_menu(menu \\ "vcs") do
    Probes.click_element("icon_menu_#{menu}")
    wait_until(fn -> child_state(:icon_menu).active_menu == String.to_existing_atom(menu) end)
  end

  @doc """
  As `enter!/0`, for the comparison of the branches: the working copy with where
  `work` left `main`.
  """
  def enter_branches! do
    enter!()
    VcsStore.show(:branches)
    settle()
  end

  @doc "Choose a file in the list, and wait for its two sides."
  def show!(path) do
    click_row(path)
    await_split!(path)
  end

  @doc "Wait until both sides of `path` are on screen, and nothing is on its way."
  def await_split!(path) do
    ready? = fn ->
      match?(%{path: ^path, state: :ready}, DiffStore.get_state()) and
        root_state().compare == :both and child_state(:base_pane) != nil
    end

    true = wait_until(ready?)
    settle()
    true = ready?.()
  end

  # Not `Probes.click_element/1`: it reads a name with a dot in it, such as
  # "row_pane_row_notes.txt", as Elixir code. What it does then is this.
  #
  # Where a file is listed as staged or not, `area` says which row; the one that
  # is not staged if nobody says.
  def click_row(path, area \\ nil), do: click_name("row_pane_row_#{row_name(path, area)}")

  @doc "The button of a row: `:stage`, `:unstage` or `:discard`."
  def click_action(action, path, area),
    do: click_name("row_pane_action_#{action}_#{row_name(path, area)}")

  @doc "The button over the change that starts at `line` of the right side."
  def click_section(action, line) do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)

    %{key: key} =
      Enum.find(
        section_buttons(),
        &(&1.value == line and action in Enum.map(&1.buttons, fn a -> a.id end))
      )

    {:ok, _point} = Scenic.ViewPort.Semantic.click_element(viewport, {:row_button, action, key})
    :ok
  end

  @doc "The changes in sight that have buttons over them, with those."
  def section_buttons, do: ScenicWidgets.TextField.RowButtons.placed(working())

  # ── Behind the gear of the list ──

  def open_settings do
    if not child_state(:changes_pane).settings_open?, do: click_name("row_pane_gear")
    true = wait_until(fn -> child_state(:changes_pane).settings_open? end)
    settle()
  end

  def close_settings do
    if child_state(:changes_pane).settings_open?, do: click_name("row_pane_gear")
    true = wait_until(fn -> not child_state(:changes_pane).settings_open? end)
    settle()
  end

  @doc """
  Press what is behind the gear, as "filter", or "layout_list" for one of two, and
  shut that again.
  """
  def setting(name) do
    open_settings()
    click_name("row_pane_setting_#{name}")
    settle()
    close_settings()
  end

  @doc "Have the field to filter the list with, or not."
  def filter_field(on?) do
    VcsStore.set_view(:filter?, on?)
    settle()
  end

  @doc "Have the box to commit from all the time, or not."
  def commit_section(on?) do
    VcsStore.set_view(:commit?, on?)
    settle()
  end

  defp row_name(path, nil),
    do: if(VcsStore.get_state().staging, do: "unstaged_#{path}", else: path)

  defp row_name(path, area), do: "#{area}_#{path}"

  def click_name(name) do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    id = String.to_existing_atom(name)
    {:ok, _point} = Scenic.ViewPort.Semantic.click_element(viewport, id)
    :ok
  end

  # ── Bisecting ──

  @doc """
  A repository of sixteen commits, c1 to c16, with a fault from c11 on: there
  `answer.txt` says "wrong". c1 has the tag v1. `n.txt` is being edited. Returns
  it, with the commits' ids by name.
  """
  def bisect_fixture! do
    scratch = ScratchRepo.create!()

    ids =
      for i <- 1..16, into: %{} do
        says = if i >= 11, do: "wrong\n", else: "right\n"

        files = %{
          "answer.txt" => says,
          "n.txt" => "#{i}\n",
          "lib/part_#{rem(i, 3)}.ex" => "#{i}\n"
        }

        id = ScratchRepo.commit_files(scratch, files, "c#{i}")
        if i == 1, do: ScratchRepo.git!(scratch, ["tag", "v1"])
        {"c#{i}", id}
      end

    ScratchRepo.write(scratch, "n.txt", "being edited\n")
    {scratch, ids}
  end

  @doc "Nothing of a bisect is being done or run, and what it did is on screen."
  def settle_bisect do
    for _ <- 1..2 do
      settle()
      BisectStore.await_idle(30_000)
    end

    settle()
    child_state(:bisect_pane)
    BisectStore.get_state()
  end

  @doc "Wait until the bisect is in this phase, and settle."
  def await_bisect!(phase) do
    true = wait_until(fn -> BisectStore.get_state().phase == phase end, 20_000)
    settle_bisect()
  end

  @doc "From the menu, between HEAD and v1, as the dialogs suggest."
  def start_bisect! do
    # Its log is kept when it is stopped: here, no longer than the run.
    ExUnit.after_suite(fn _result -> ScratchRepo.cleanup_bisects() end)
    Quillex.VCS.Trust.trust(scratch_root!())
    open_menu()
    click_name("icon_menu_vcs_vcs_bisect")

    for side <- [:bad, :good] do
      await_picker!(side)
      Probes.send_keys("enter", [])
    end

    await_bisect!(:going)
  end

  @doc "The dialog that asks for `side` is up, and has its rows."
  def await_picker!(side) do
    true =
      wait_until(fn ->
        match?(%{side: ^side}, root_state().vcs_picker) and
          match?(%{rows: rows} when rows != {}, child_state(:base_picker))
      end)

    settle()
    true
  end

  @doc "The list of changes has the room the layout gives it, and no more."
  def list_in_place? do
    settle()
    child_state(:changes_pane).frame == Renderizer.editor_layout(root_state()).side_pane
  end

  @doc "The subject of the commit in question."
  def in_question do
    %{session: %{current: id, commits: commits}} = BisectStore.get_state()
    Enum.find(commits, &(&1.revision.id == id)).revision.subject
  end

  @doc "What the bisect's panel says above its rows, a line each."
  def bisect_header, do: Enum.map(child_state(:bisect_pane).header.lines, & &1.text)

  # ── Staging and committing ──

  @doc """
  Compare with the last commit, in a repository that is known to be a scratch
  one and may be written to without being asked.
  """
  def start_staging! do
    Quillex.VCS.Trust.trust(scratch_root!())
    VcsStore.show(:uncommitted)
    true = wait_until(fn -> VcsStore.get_state().staging != nil end)
    settle()
  end

  @doc "The root of the repository in use. Raises unless it is a scratch one."
  def scratch_root! do
    %{repo: %{root: root}} = VcsStore.get_state()
    :ok = Quillex.VCS.Git.Exec.assert_writable!(root)
    root
  end

  @doc "The paths listed under `:staged` or `:unstaged`, with the folders of a tree."
  def listed(section) do
    row_ids()
    |> Enum.chunk_while(
      nil,
      fn
        {:section, name}, nil -> {:cont, {name, []}}
        {:section, name}, found -> {:cont, found, {name, []}}
        {:note, _what}, found -> {:cont, found}
        {_area, path}, {name, paths} -> {:cont, {name, [path | paths]}}
      end,
      &{:cont, &1, nil}
    )
    |> Enum.find_value([], fn
      {^section, paths} -> Enum.reverse(paths)
      _another -> nil
    end)
  end

  @doc "Every message sent so far has been dealt with, and drawn."
  def settle do
    VcsStore.await_idle()

    for _ <- 1..3 do
      VcsStore.sync()
      DiffStore.await_idle()
      TreeStore.await_idle()
      ViewStore.sync()
      # Opening or closing the sidebar replaces the editor's component; for a
      # moment the one found is still the old one, at the old width.
      true = wait_until(&editor_in_place?/0)

      for id <- [:changes_pane, :icon_menu, :base_pane, :buffer_pane],
          do: child_state(id)
    end

    drawn()
  end

  defp editor_in_place? do
    state = root_state()

    case child_state(:buffer_pane) do
      nil -> false
      pane -> pane.frame.size.width == Renderizer.editor_layout(state).buffer_pane.size.width
    end
  end

  # Input goes through the driver, and a spex without sleeps acts faster than
  # it draws: seconds behind, it times the next key press out. `busy` clears
  # when the last frame it was given is on the screen.
  defp drawn do
    {:ok, viewport} = Scenic.ViewPort.info(:main_viewport)
    %{driver_pids: [_ | _] = drivers} = :sys.get_state(viewport.pid)
    idle? = fn -> Enum.all?(drivers, &(not :sys.get_state(&1, 30_000).busy)) end
    true = wait_until(idle?, 30_000)
    :ok
  end

  # ── Seeing ──

  def root_state, do: :sys.get_state(Process.whereis(Quillex.RootScene)).assigns.state

  @doc "A child component's state, or nil when it is not on screen."
  def child_state(id) do
    with {:ok, [pid | _]} <- Scenic.Scene.child(root_scene(), id),
         do: :sys.get_state(pid, 30_000).assigns.state,
         else: (_ -> nil)
  end

  def child_pid(id) do
    {:ok, [pid]} = Scenic.Scene.child(root_scene(), id)
    pid
  end

  @doc "The working side of the comparison, or the editor as it is without one."
  def working, do: child_state(:buffer_pane)
  @doc "The base side, or nil when no comparison is on show."
  def base, do: child_state(:base_pane)

  @doc "The line at the top of a pane, whatever filler and wrapping lie above it."
  def top_line(pane) do
    row = trunc(pane.scroll.offset_y / pane.font.size) + 1
    {line, _col} = ScenicWidgets.TextField.Renderer.display_to_source_cursor(pane, {row, 1})
    line
  end

  @doc "The row a line of a pane is drawn on, counted from the top of the document."
  def display_row(pane, line) do
    {row, _col} = ScenicWidgets.TextField.Renderer.source_to_display_cursor(pane, {line, 1})
    row
  end

  @doc "How far below the top of a pane its caret is, in pixels."
  def caret_height(pane) do
    {line, _col} = pane.cursor
    (display_row(pane, line) - 1) * pane.font.size - pane.scroll.offset_y
  end

  def rows_of(pane), do: ScenicWidgets.TextField.Renderer.display_row_count(pane)
  def offsets(pane), do: Map.take(pane.scroll, [:offset_x, :offset_y])

  @doc "Both panes are as tall as each other and scrolled to the same place."
  def level? do
    {left, right} = {base(), working()}
    rows_of(left) == rows_of(right) and offsets(left) == offsets(right)
  end

  @doc "The centre of a pane, on the screen, moved by `{dx, dy}`."
  def point_in(id, {dx, dy} \\ {0, 0}) do
    frame = Map.fetch!(Renderizer.editor_layout(root_state()), id)
    {x, y} = frame.pin.point
    {x + frame.size.width / 2 + dx, y + frame.size.height / 2 + dy}
  end

  @doc "What a comparison's header says: `:base_header` or `:working_header`."
  def says(header), do: child_state(header).text

  def root_scene, do: :sys.get_state(Process.whereis(Quillex.RootScene))

  def changes_open?, do: child_state(:changes_pane) != nil

  @doc "The rows of the list, top to bottom."
  def rows, do: Tuple.to_list(child_state(:changes_pane).rows)

  @doc "Those, without the bars over the parts of the list."
  def files, do: Enum.reject(rows(), &(&1.kind == :section))

  @doc "What is listed. Of branches without the one bar there is, over all of it."
  def row_ids, do: for(%{id: id} <- rows(), id != {:section, :changes}, do: id)
  def row(id), do: Enum.find(rows(), &(&1.id == id))
  @doc "What is out of the ordinary, in words over the list. Mostly nothing."
  def header, do: Enum.map(child_state(:changes_pane).header.lines, & &1.text)

  @doc "What is compared, and how much of it there is: what the switch says of itself."
  def compared do
    %{options: options} =
      Enum.find(child_state(:changes_pane).header.controls, &(&1.kind == :segmented))

    Enum.find(options, & &1.active?).tooltip
  end

  @doc "How many files there are of a part of the list, as its bar has it."
  def count(section), do: hd(said_on_bar(section))

  @doc "That, and with the review checklist on how far one is: a text each."
  def said_on_bar(section), do: Enum.map(row({:section, section}).trailing, & &1.text)

  @doc "The words on the button of the box to commit from, or nil without one."
  def commit_label do
    with %{} = box <- child_state(:commit_box), do: box.label
  end

  @doc "The button of the list's header for one side of the branches: `:base` or `:target`."
  def side(id), do: Enum.find(child_state(:changes_pane).header.controls, &(&1[:id] == id))

  def menu_items(menu) do
    child_state(:icon_menu).menus |> Enum.find(&(&1.id == menu)) |> Map.fetch!(:items)
  end

  def menu_item(menu, id), do: Enum.find(menu_items(menu), &(&1.id == id))

  @doc """
  What the root scene is sent while `fun` runs, less the input it asked the
  driver for and what asks for its state, as this module does all the time.
  """
  def root_hears(fun) do
    root = Process.whereis(Quillex.RootScene)
    :erlang.trace(root, true, [:receive])
    fun.()
    settle()
    :erlang.trace(root, false, [:receive])
    :erlang.trace_delivered(root)

    receive do
      {:trace_delivered, ^root, _ref} -> :ok
    end

    Enum.reject(heard([]), fn
      {:"$gen_cast", {:user_input, _}} -> true
      {:"$gen_cast", input} when elem(input, 0) == :_input -> true
      input when elem(input, 0) == :_input -> true
      {:"$gen_call", _from, _request} -> true
      {:system, _from, _request} -> true
      {reference, _answer} when is_reference(reference) -> true
      {[:alias | _], _answer} -> true
      _other -> false
    end)
  end

  defp heard(messages) do
    receive do
      {:trace, _pid, :receive, message} -> heard([message | messages])
    after
      0 -> Enum.reverse(messages)
    end
  end

  @doc "Wait for a condition; true, or false when the time is up."
  def wait_until(fun, timeout \\ 5_000),
    do: poll(fun, System.monotonic_time(:millisecond) + timeout)

  defp poll(fun, deadline) do
    cond do
      fun.() ->
        true

      System.monotonic_time(:millisecond) > deadline ->
        false

      true ->
        Process.sleep(20)
        poll(fun, deadline)
    end
  end
end
