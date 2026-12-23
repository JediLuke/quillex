defmodule Quillex.Search.ProjectTest do
  use ExUnit.Case, async: false

  alias Quillex.Search.{Backend, Match, Project}
  alias Quillex.RadixCache.ProjectSearchStore

  setup do
    root =
      Path.join(System.tmp_dir!(), "qlx_project_search_#{System.unique_integer([:positive])}")

    File.mkdir_p!(Path.join(root, "lib/deep"))
    File.mkdir_p!(Path.join(root, "vendor"))
    File.mkdir_p!(Path.join(root, "_build"))
    File.write!(Path.join(root, "lib/a.ex"), "the cat\nno match here\nTHE end — the\n")
    File.write!(Path.join(root, "lib/deep/b.txt"), "and yet the")
    File.write!(Path.join(root, "vendor/c.txt"), "the vendor")
    File.write!(Path.join(root, "_build/d.txt"), "the build")
    File.write!(Path.join(root, "bin.dat"), <<0, 1, 2, "the", 0>>)
    # Latin-1: no NUL bytes, but not UTF-8 — must be skipped, not crash the scan
    File.write!(Path.join(root, "latin1.txt"), <<"caf", 0xE9, " the">>)
    on_exit(fn -> File.rm_rf!(root) end)
    {:ok, root: root}
  end

  # `if @backend.available?()` inside each test means an absent backend reports
  # PASS while asserting nothing — the ripgrep half of this file is invisible
  # unless `rg` is installed. Say so once, out loud, so a green run cannot be
  # mistaken for coverage it does not have.
  test "ripgrep backend coverage is real on this machine" do
    if Backend.Ripgrep.available?() do
      assert true
    else
      IO.warn(
        "ripgrep is not installed: every Backend.Ripgrep test in this file " <>
          "passed without asserting anything. Install rg to cover that backend."
      )
    end
  end

  # Through a variable, so the type checker cannot see that the Elixir
  # backend's answer is always true and warn on every `if` in the loop.
  defp available?(backend), do: backend.available?()

  for backend <- [Backend.Elixir, Backend.Ripgrep] do
    @backend backend

    describe "#{inspect(backend)}" do
      test "finds every match with grapheme columns, in path order", %{root: root} do
        if available?(@backend) do
          {:ok, matches} = @backend.search(root, "the", [])

          assert Enum.map(
                   matches,
                   &{Path.relative_to(&1.path, root), &1.line, &1.col, &1.matched}
                 ) ==
                   [
                     {"lib/a.ex", 1, 1, "the"},
                     {"lib/a.ex", 3, 1, "THE"},
                     {"lib/a.ex", 3, 11, "the"},
                     {"lib/deep/b.txt", 1, 9, "the"},
                     {"vendor/c.txt", 1, 1, "the"}
                   ]

          assert %Match{text: "THE end — the"} = Enum.at(matches, 1)
        end
      end

      test "honours scope excludes and the max_results cap", %{root: root} do
        if available?(@backend) do
          {:ok, matches} = @backend.search(root, "the", excludes: [Path.join(root, "vendor")])
          refute Enum.any?(matches, &String.contains?(&1.path, "vendor"))

          {:ok, matches} = @backend.search(root, "the", excludes: ["lib/deep"])
          refute Enum.any?(matches, &String.contains?(&1.path, "deep"))

          {:ok, matches} = @backend.search(root, "the", max_results: 2)
          assert length(matches) == 2
        end
      end

      test "skips files that are not valid UTF-8", %{root: root} do
        if available?(@backend) do
          {:ok, matches} = @backend.search(root, "the", [])
          refute Enum.any?(matches, &String.ends_with?(&1.path, "latin1.txt"))
        end
      end

      test "an empty query matches nothing", %{root: root} do
        assert {:ok, []} = @backend.search(root, "", [])
      end

      # The two backends reach the same answers by completely different routes —
      # ripgrep flags versus a compiled Elixir regex — so the options are worth
      # asserting on both. A pane that means one thing under ripgrep and another
      # without it would be worse than having no toggles at all.
      test "case_sensitive matches only the exact casing", %{root: root} do
        if available?(@backend) do
          {:ok, matches} = @backend.search(root, "THE", case_sensitive: true)

          assert Enum.map(matches, &{Path.relative_to(&1.path, root), &1.line, &1.col}) ==
                   [{"lib/a.ex", 3, 1}]
        end
      end

      test "regex treats the query as a pattern, and does not by default", %{root: root} do
        if available?(@backend) do
          {:ok, literal} = @backend.search(root, "th.", [])
          assert literal == []

          {:ok, matches} = @backend.search(root, "th.", regex: true)
          assert Enum.map(matches, & &1.matched) |> Enum.uniq() |> Enum.sort() == ["THE", "the"]
        end
      end

      test "a pattern that will not compile is reported, not raised", %{root: root} do
        if available?(@backend) do
          assert {:error, {:bad_pattern, message}} = @backend.search(root, "foo(", regex: true)
          assert is_binary(message)
        end
      end
    end
  end

  test "a file matching on every line is scanned in one quick pass", %{root: root} do
    # Each match looked its line up with Enum.at/2: a walk down the line list
    # per match, quadratic in a file (or a dirty buffer) that matches on every
    # line (QA B-248).
    File.write!(Path.join(root, "many.txt"), Enum.map_join(1..60_000, &"needle #{&1}\n"))

    {micros, {:ok, matches}} =
      :timer.tc(fn -> Backend.Elixir.search(root, "needle", max_results: 100_000) end)

    assert div(micros, 1000) < 1_500, "the scan took #{div(micros, 1000)} ms"
    assert length(matches) == 60_000
    assert %Match{line: 60_000, text: "needle 60000"} = List.last(matches)
  end

  test "a replace over a match on every line checks each one in one quick pass", %{root: root} do
    # Each match was re-checked against the file with Enum.at/2 before the
    # splice: quadratic, 1.7 s of a 50,000-line Replace All (QA B-249).
    path = Path.join(root, "many.txt")
    File.write!(path, Enum.map_join(1..60_000, &"needle #{&1}\n"))
    {:ok, matches} = Backend.Elixir.search(root, "needle", max_results: 100_000)

    {micros, result} = :timer.tc(fn -> Project.replace_matches([{path, matches}], "pin") end)

    assert div(micros, 1000) < 1_500, "the replace took #{div(micros, 1000)} ms"
    assert {:ok, %{files: 1, matches: 60_000}} = result
    assert File.read!(path) |> String.split("\n") |> Enum.at(59_999) == "pin 60000"
  end

  test "Project.search groups by file", %{root: root} do
    {:ok, files} = Project.search(root, "the")

    assert Enum.map(files, fn {p, ms} -> {Path.basename(p), length(ms)} end) ==
             [{"a.ex", 3}, {"b.txt", 1}, {"c.txt", 1}]
  end

  test "Project.replace_all rewrites files on disk by grapheme column", %{root: root} do
    {:ok, files} = Project.search(root, "the")
    paths = Enum.map(files, &elem(&1, 0))

    assert {:ok, %{files: 3, matches: 5}} = Project.replace_all(paths, "the", "a")
    assert File.read!(Path.join(root, "lib/a.ex")) == "a cat\nno match here\na end — a\n"
    assert File.read!(Path.join(root, "vendor/c.txt")) == "a vendor"
    assert {:ok, []} = Project.search(root, "the")
  end

  test "Project.replace_matches touches exactly the matches it is given", %{root: root} do
    {:ok, files} = Project.search(root, "the")
    {a_path, [first | _rest]} = Enum.find(files, fn {p, _} -> Path.basename(p) == "a.ex" end)

    # One match out of the file's three: dismissal is the reason this exists,
    # and a replace that reached the other two would defeat it.
    assert {:ok, %{files: 1, matches: 1}} = Project.replace_matches([{a_path, [first]}], "a")
    assert File.read!(a_path) == "a cat\nno match here\nTHE end — the\n"
  end

  # QA B-103: a symlink (or a symlinked folder, walked as a second path) is a
  # second result for the SAME file. Its matches were spliced again at the
  # old columns into the already-rewritten text: "the foxglove order" with
  # foxglove → FOX was saved as "the FOX", " order" gone.
  test "Project.replace_matches rewrites a file reached by two paths once", %{root: root} do
    dir = Path.join(root, "alias")
    File.mkdir_p!(dir)
    real = Path.join(dir, "notes.txt")
    File.write!(real, "the foxglove order\n")
    File.ln_s!("notes.txt", Path.join(dir, "link.txt"))

    {:ok, files} = Project.search(dir, "foxglove")
    assert length(files) == 2

    assert {:ok, %{files: 1, matches: 1}} = Project.replace_matches(files, "FOX")
    assert File.read!(real) == "the FOX order\n"
  end

  # QA B-104: a file another program changed after the search was spliced at
  # the old columns: "about the foxglove order", with "URGENT " put in front
  # of it, was saved as "aboFOXoxglove order". A match no longer where it was
  # found is left alone (the pane re-runs the search after a replace).
  test "Project.replace_matches leaves a match the disk has moved alone", %{root: root} do
    path = Path.join(root, "moved.txt")
    File.write!(path, "about the foxglove order\nfoxglove again\n")
    {:ok, files} = Project.search(root, "foxglove")
    {_, [_, _] = matches} = Enum.find(files, fn {p, _} -> p == path end)

    File.write!(path, "URGENT about the foxglove order\nfoxglove again\n")

    assert {:ok, %{files: 1, matches: 1, skipped: 1}} =
             Project.replace_matches([{path, matches}], "FOX")

    assert File.read!(path) == "URGENT about the foxglove order\nFOX again\n"

    # With Regex on the stale match must not crash the template expansion.
    File.write!(path, "about the foxglove order\n")
    search = {"fox(glove)", [regex: true]}
    {:ok, files} = Project.search(root, "fox(glove)", regex: true)
    {_, [_] = matches} = Enum.find(files, fn {p, _} -> p == path end)
    File.write!(path, "URGENT about the foxglove order\n")

    assert {:ok, %{files: 0, matches: 0, skipped: 1}} =
             Project.replace_matches([{path, matches}], "$1", search)

    assert File.read!(path) == "URGENT about the foxglove order\n"
  end

  # Waits for `fun` in a task; a FIFO left blocking it is opened by a raw
  # writer (no file server) so the rest of the suite isn't wedged behind it.
  defp unless_stuck_on(fifo, fun) do
    task = Task.async(fun)

    case Task.yield(task, 2_000) do
      {:ok, result} ->
        result

      nil ->
        {:ok, writer} = :file.open(String.to_charlist(fifo), [:write, :raw])
        :ok = :file.close(writer)
        Task.await(task)
        :stuck
    end
  end

  # QA B-242: Replace All read and wrote each result file with a bare
  # File.read / File.write. One that another program swapped for a FIFO since
  # the search waited forever, and the editor with it (the class of B-105 and
  # B-236). It is reported instead, as an unreadable file is.
  test "Project.replace_matches reports a result file swapped for a FIFO", %{root: root} do
    path = Path.join(root, "swapped.txt")
    File.write!(path, "the foxglove order\n")
    {:ok, files} = Project.search(root, "foxglove")
    {_, [_] = matches} = Enum.find(files, fn {p, _} -> p == path end)

    File.rm!(path)
    {_, 0} = System.cmd("mkfifo", [path])

    assert {:ok, %{files: 0, matches: 0, failed: [{^path, :not_regular_file}]}} =
             unless_stuck_on(path, fn -> Project.replace_matches([{path, matches}], "FOX") end)
  end

  # QA B-242: a result file rewritten in Latin-1 since the search is no longer
  # the text that was searched. It was spliced and joined back as editor
  # lines anyway: the replacement in UTF-8 beside the Latin-1, and its line
  # endings made uniform. Like the editor's own open, it is refused untouched.
  test "Project.replace_matches leaves a result file that stopped being UTF-8 alone",
       %{root: root} do
    path = Path.join(root, "recoded.txt")
    File.write!(path, "foxglove café\nmore\n")
    {:ok, files} = Project.search(root, "foxglove")
    {_, [_] = matches} = Enum.find(files, fn {p, _} -> p == path end)

    latin1 = <<"foxglove caf", 0xE9, "\r\nmore\n">>
    File.write!(path, latin1)

    assert {:ok, %{files: 0, matches: 0, failed: [{^path, :binary_file}]}} =
             Project.replace_matches([{path, matches}], "FOX")

    assert File.read!(path) == latin1
  end

  # QA B-242: the project's .gitignore is read before every search; a FIFO in
  # its place was waited on forever, so no search ever finished.
  test "the ignore rules skip a .gitignore that is a FIFO", %{root: root} do
    fifo = Path.join(root, ".gitignore")
    {_, 0} = System.cmd("mkfifo", [fifo])

    assert unless_stuck_on(fifo, fn -> Quillex.Search.IgnoreFile.rules(root) end) ==
             %{ignore: [], unignore: []}
  end

  # QA B-101: a link back to an ancestor was walked until Linux's 40-link
  # limit, so one file came back as 40 results (and 40 Replace All targets).
  test "Project.search does not walk a link back to an ancestor", %{root: root} do
    dir = Path.join(root, "cycle")
    File.mkdir_p!(Path.join(dir, "inner"))
    File.write!(Path.join(dir, "notes.txt"), "the foxglove order\n")
    File.ln_s!("..", Path.join(dir, "inner/up"))

    assert {:ok, [{path, [_match]}]} = Project.search(dir, "foxglove")
    assert path == Path.join(dir, "notes.txt")
  end

  # QA B-128: a result file that can't be written (mode 444) or was deleted
  # after the search raised inside the search store, after the files before
  # it were already rewritten. It is reported, and the rest are replaced.
  test "Project.replace_matches reports a file it can't write", %{root: root} do
    ro = Path.join(root, "ro.txt")
    gone = Path.join(root, "gone.txt")
    File.write!(ro, "the locked\n")
    File.write!(gone, "the vanished\n")
    {:ok, files} = Project.search(root, "locked|vanished|cat", regex: true)
    File.chmod!(ro, 0o444)
    File.rm!(gone)
    on_exit(fn -> File.chmod(ro, 0o644) end)

    assert {:ok, %{files: 1, matches: 1, failed: failed}} =
             Project.replace_matches(files, "X", {"locked|vanished|cat", [regex: true]})

    assert Enum.sort(failed) == [{gone, :enoent}, {ro, :eacces}]
    assert File.read!(ro) == "the locked\n"
    assert File.read!(Path.join(root, "lib/a.ex")) =~ "the X\n"
  end

  test "Project.replace_matches skips files with nothing selected", %{root: root} do
    path = Path.join(root, "vendor/c.txt")
    assert {:ok, %{files: 0, matches: 0}} = Project.replace_matches([{path, []}], "a")
    assert File.read!(path) == "the vendor"
  end

  # Q-009: with Regex on, project replace expands $n / \n / $0 / $$ per match.
  test "Project.replace_matches expands a regex template per match", %{root: root} do
    search = {"(t)(he)", [regex: true, case_sensitive: true]}
    {:ok, files} = Project.search(root, elem(search, 0), elem(search, 1))
    {a_path, matches} = Enum.find(files, fn {p, _} -> Path.basename(p) == "a.ex" end)

    assert {:ok, %{files: 1, matches: 2}} =
             Project.replace_matches([{a_path, matches}], "$2\\1$$", search)

    assert File.read!(a_path) == "het$ cat\nno match here\nTHE end — het$\n"
  end

  # QA B-206: a file that is not open was matched with each line's "\r" still
  # on it: `.*` took the CRLF's "\r" (that line was saved LF) and `$` never
  # matched before one.
  test "Project.replace_matches keeps a CRLF file's line endings", %{root: root} do
    path = Path.join(root, "crlf.txt")
    File.write!(path, "TODO one\r\nkeep\r\nTODO two\r\n")
    search = {"TODO.*", [regex: true]}
    {:ok, files} = Project.search(root, "TODO.*", regex: true)
    {_, matches} = Enum.find(files, fn {p, _} -> p == path end)

    assert Enum.map(matches, & &1.matched) == ["TODO one", "TODO two"]

    assert {:ok, %{files: 1, matches: 2}} =
             Project.replace_matches([{path, matches}], "DONE", search)

    assert File.read!(path) == "DONE\r\nkeep\r\nDONE\r\n"
  end

  test "trailing spaces stripped by Project.replace_all leave the CRLFs", %{root: root} do
    path = Path.join(root, "crlf.txt")
    File.write!(path, "trail  \r\nnone\r\n")

    assert {:ok, [{^path, [%Match{line: 1, col: 6, matched: "  "}]}]} =
             Project.search(root, " +$", regex: true)

    assert {:ok, %{files: 1, matches: 1}} = Project.replace_all([path], " +$", "", regex: true)
    assert File.read!(path) == "trail\r\nnone\r\n"
  end

  test "Project.replace_all expands a regex template on disk", %{root: root} do
    path = Path.join(root, "vendor/c.txt")

    assert {:ok, %{files: 1, matches: 1}} =
             Project.replace_all([path], "(\\w+) (\\w+)", "$2 $1 [$0]", regex: true)

    assert File.read!(path) == "vendor the [the vendor]"
  end

  test "an exclude glob narrows the search the same way for every backend", %{root: root} do
    {:ok, files} = Project.search(root, "the", exclude_globs: ["**/deep/**"])

    assert Enum.map(files, fn {p, _ms} -> Path.basename(p) end) == ["a.ex", "c.txt"]
  end

  # ── Files matching by NAME ────────────────────────────────────────────────
  #
  # They ride the same task and the same ref as the text search, so they
  # honour the same scope and a superseded search takes its filename answer
  # down with it. They are published apart from `files` on purpose: `files` is
  # what every replace path acts on, and a filename is not a thing a text
  # replacement can touch.

  defp filename_labels(snapshot), do: Enum.map(snapshot.filename_matches, & &1.label)

  defp wait_for_closed(ref, attempts \\ 100) do
    cond do
      not Enum.any?(Quillex.Buffer.list(), &(&1.uuid == ref.uuid)) ->
        :ok

      attempts == 0 ->
        :ok

      true ->
        Process.sleep(10)
        wait_for_closed(ref, attempts - 1)
    end
  end

  test "a filename match is published even when nothing in the project contains the query",
       %{root: root} do
    # "latin" is in no file's TEXT — latin1.txt holds "café the" — so this is
    # the whole answer, and it comes from the walk alone.
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("latin")
    :ok = ProjectSearchStore.await_idle()

    snapshot = eventually(&match?(%{status: {:done, 0, 0, _}}, &1))
    assert snapshot.files == []
    assert filename_labels(snapshot) == ["latin1.txt"]
  end

  test "filename matches never enter the results a replace acts on", %{root: root} do
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("latin")
    :ok = ProjectSearchStore.await_idle()
    snapshot = eventually(&(&1.filename_matches != []))

    refute Enum.any?(snapshot.files, fn {path, _} -> Path.basename(path) == "latin1.txt" end),
           "a filename match must not appear in `files`, which is what Replace All acts on"
  end

  test "emptying the query takes the filename answer down with it", %{root: root} do
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("latin")
    :ok = ProjectSearchStore.await_idle()
    assert eventually(&(&1.filename_matches != [])).filename_matches != []

    # Nothing is being searched any more, so nothing may still be answering.
    ProjectSearchStore.set_query("")
    :ok = ProjectSearchStore.await_idle()
    assert eventually(&(&1.status == :idle)).filename_matches == []
  end

  test "a new query's filename answer replaces the last one's", %{root: root} do
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("latin")
    :ok = ProjectSearchStore.await_idle()
    assert eventually(&(&1.filename_matches != [])).filename_matches != []

    # "the" is in every file's text and in no file's name.
    ProjectSearchStore.set_query("the")
    :ok = ProjectSearchStore.await_idle()
    snapshot = eventually(&match?(%{status: {:done, 5, _, _}}, &1))
    assert snapshot.filename_matches == []
  end

  test "filename matches honour the scope tree, exactly as the text search does", %{root: root} do
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("b")
    :ok = ProjectSearchStore.await_idle()

    assert eventually(&(length(&1.filename_matches) == 2)) |> filename_labels() |> Enum.sort() ==
             ["bin.dat", "lib/deep/b.txt"]

    ProjectSearchStore.toggle_scope(Path.join(root, "lib"))
    :ok = ProjectSearchStore.await_idle()

    assert eventually(&(length(&1.filename_matches) == 1)) |> filename_labels() == ["bin.dat"],
           "unticking lib must take lib/deep/b.txt out of the names as well as the text"
  end

  test "scoped to open buffers, only the open buffers are named", %{root: root} do
    open_path = Path.join(root, "lib/deep/b.txt")
    {:ok, %{buffer_ref: ref}} = Quillex.API.FileAPI.open(open_path)

    # The store is a singleton and this option is sticky: put it back even if
    # the assertion below never runs, or every later test in this file
    # searches nothing but the open buffers.
    on_exit(fn ->
      if ProjectSearchStore.get_state().open_buffers_only,
        do: ProjectSearchStore.toggle_option(:open_buffers_only)

      ProjectSearchStore.sync()

      # And wait for the buffer to be GONE, not merely told to go. Anything
      # that walks `Quillex.Buffer.list()` and then calls the processes it
      # names — the external-file watcher does — falls over a ref whose
      # process died between the two, and it does it in whichever test file
      # happens to run next.
      Quillex.Buffer.close(ref, :discard)
      wait_for_closed(ref)
    end)

    ProjectSearchStore.set_root(root)
    ProjectSearchStore.toggle_option(:open_buffers_only)
    ProjectSearchStore.set_query("b")
    :ok = ProjectSearchStore.await_idle()

    assert eventually(&(&1.filename_matches != [])) |> filename_labels() == ["lib/deep/b.txt"],
           "bin.dat is not open, so its name is not in scope either"
  end

  test "the section is a signpost, not a directory listing: it is capped", %{root: root} do
    Enum.each(1..150, &File.write!(Path.join(root, "capped_#{&1}.txt"), ""))

    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("capped_")
    :ok = ProjectSearchStore.await_idle()

    # A one-letter query names most of a project; the store takes the first
    # hundred and stops.
    assert length(eventually(&(length(&1.filename_matches) == 100)).filename_matches) == 100
  end

  test "the store keeps skipped matches visible and excludes them from replace", %{root: root} do
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("the")
    :ok = ProjectSearchStore.await_idle()
    assert {:done, 5, 3, _} = eventually(&match?(%{status: {:done, 5, _, _}}, &1)).status

    a_path = Path.join(root, "lib/a.ex")
    ProjectSearchStore.dismiss_match(a_path, 1, 1)
    ProjectSearchStore.sync()

    snapshot = eventually(&(MapSet.size(&1.dismissed) == 1))
    assert {:done, 5, 3, _} = snapshot.status

    assert Enum.any?(snapshot.files, fn {_path, matches} ->
             Enum.any?(matches, &({&1.path, &1.line, &1.col} == {a_path, 1, 1}))
           end)

    ProjectSearchStore.replace_all("a")
    :ok = ProjectSearchStore.await_idle()

    # The dismissed occurrence is the only "the" left in the file.
    assert File.read!(a_path) == "the cat\nno match here\na end — a\n"
  end

  test "project navigation selects exact matches and wraps", %{root: root} do
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("the")
    :ok = ProjectSearchStore.await_idle()
    snapshot = eventually(&match?(%{status: {:done, 5, _, _}}, &1))
    all = for {_path, matches} <- snapshot.files, match <- matches, do: match

    assert ProjectSearchStore.select_match(
             List.last(all).path,
             List.last(all).line,
             List.last(all).col
           ) ==
             List.last(all)

    assert ProjectSearchStore.select_next() == List.first(all)
    assert ProjectSearchStore.select_previous() == List.last(all)
  end

  test "a descendant can be re-enabled beneath an excluded root", %{root: root} do
    wanted = Path.join(root, "lib/a.ex")
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("the")
    ProjectSearchStore.toggle_scope(root)
    :ok = ProjectSearchStore.await_idle()
    assert {:done, 0, 0, _} = eventually(&match?(%{status: {:done, 0, 0, _}}, &1)).status

    ProjectSearchStore.toggle_scope(wanted)
    :ok = ProjectSearchStore.await_idle()
    snapshot = eventually(&match?(%{status: {:done, 2, 1, _}}, &1))
    assert Enum.map(snapshot.files, &elem(&1, 0)) == [wanted]
  end

  test "re-enabling a directly excluded directory clears every exclusion below it", %{root: root} do
    child = Path.join(root, "lib/a.ex")
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("the")

    ProjectSearchStore.toggle_scope(child)
    ProjectSearchStore.toggle_scope(root)
    :ok = ProjectSearchStore.await_idle()
    assert MapSet.member?(ProjectSearchStore.get_state().excluded, child)

    ProjectSearchStore.toggle_scope(root)
    :ok = ProjectSearchStore.await_idle()

    snapshot = eventually(&match?(%{status: {:done, 5, _, _}}, &1))
    assert snapshot.excluded == MapSet.new()
  end

  test "dismissals are cleared when the query changes, not when a replace re-runs",
       %{root: root} do
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("the")
    :ok = ProjectSearchStore.await_idle()
    eventually(&match?(%{status: {:done, 5, _, _}}, &1))

    ProjectSearchStore.dismiss_file(Path.join(root, "vendor/c.txt"))
    ProjectSearchStore.sync()

    assert eventually(&(MapSet.size(&1.dismissed_files) == 1)).dismissed_files |> MapSet.size() ==
             1

    ProjectSearchStore.set_query("cat")
    :ok = ProjectSearchStore.await_idle()
    assert eventually(&(MapSet.size(&1.dismissed_files) == 0)).dismissed_files == MapSet.new()
  end

  test "the store searches asynchronously and publishes grouped results", %{root: root} do
    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("the")
    :ok = ProjectSearchStore.await_idle()

    snapshot = eventually(&match?(%{status: {:done, _, _, _}}, &1))
    assert snapshot.root == root
    assert snapshot.query == "the"
    assert {:done, 5, 3, _ms} = snapshot.status

    ProjectSearchStore.toggle_scope(Path.join(root, "vendor"))
    :ok = ProjectSearchStore.await_idle()
    assert {:done, 4, 2, _ms} = eventually(&match?(%{status: {:done, 4, _, _}}, &1)).status

    ProjectSearchStore.set_query("")
    :ok = ProjectSearchStore.await_idle()
    assert eventually(&match?(%{status: :idle}, &1)).status == :idle
  end

  # QA B-138: for 150 ms after a keystroke, and until the new search reports,
  # the rows on screen answer the PREVIOUS query. A Replace then ran the query
  # in the box over them: an unfinished regex crashed the store.
  test "a replace right after the query changes rewrites the rows on screen", %{root: root} do
    on_exit(fn ->
      ProjectSearchStore.set_option(:regex, false)
      ProjectSearchStore.sync()
    end)

    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_option(:regex, true)
    ProjectSearchStore.set_query("th(e)")
    :ok = ProjectSearchStore.await_idle()
    store = Process.whereis(ProjectSearchStore)

    ProjectSearchStore.set_query("th(e")
    ProjectSearchStore.replace_all("[$1]")
    ProjectSearchStore.sync()

    assert Process.whereis(ProjectSearchStore) == store, "the search store crashed"
    assert File.read!(Path.join(root, "lib/a.ex")) == "[e] cat\nno match here\n[E] end — [e]\n"
  end

  # QA B-138: the same race on an OPEN buffer crashed the buffer process, and
  # it came back as the file on disk: the unsaved edit was gone.
  test "a replace right after the query changes keeps an open buffer's edits", %{root: root} do
    open_path = Path.join(root, "lib/deep/b.txt")
    {:ok, %{buffer_ref: ref}} = Quillex.API.FileAPI.open(open_path)

    on_exit(fn ->
      ProjectSearchStore.set_option(:regex, false)
      ProjectSearchStore.sync()
      Quillex.Buffer.close(ref, :discard)
      wait_for_closed(ref)
    end)

    {:ok, _} = Quillex.Buffer.dispatch(ref, [{:insert, "unsaved ", :at_cursor}])

    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_option(:regex, true)
    ProjectSearchStore.set_query("th(e)")
    :ok = ProjectSearchStore.await_idle()

    ProjectSearchStore.set_query("th(e)x")
    ProjectSearchStore.replace_all("[$1]")
    ProjectSearchStore.sync()

    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    assert snapshot.lines == ["unsaved and yet [e]"]
  end

  # QA B-142: an open buffer's matches were spliced blind. The rows refresh
  # 400 ms after an edit, so a Replace inside that cut into the moved text.
  test "a replace after an edit moved an open buffer's match leaves it alone", %{root: root} do
    open_path = Path.join(root, "lib/deep/b.txt")
    {:ok, %{buffer_ref: ref}} = Quillex.API.FileAPI.open(open_path)

    on_exit(fn ->
      Quillex.Buffer.close(ref, :discard)
      wait_for_closed(ref)
    end)

    ProjectSearchStore.set_root(root)
    ProjectSearchStore.set_query("the")
    :ok = ProjectSearchStore.await_idle()
    eventually(&Enum.any?(&1.files, fn {path, _matches} -> path == open_path end))

    {:ok, _} = Quillex.Buffer.dispatch(ref, [{:insert, "X", :at_cursor}])
    ProjectSearchStore.replace_file(open_path, "a")
    ProjectSearchStore.sync()

    {:ok, snapshot} = Quillex.Buffer.fetch(ref)
    assert snapshot.lines == ["Xand yet the"]
  end

  # QA B-269: the unsaved-buffer pass dropped the ignore file's negations, so
  # a rescued file (`*.log` + `!keep.log`) was searched from DISK while it had
  # unsaved edits, by a fresh search and by the live refresh alike.
  test "an unsaved negation-rescued file is searched as the editor holds it", %{root: root} do
    keep = Path.join(root, "keep.log")
    File.write!(keep, "disk only\n")
    {:ok, %{buffer_ref: ref}} = Quillex.API.FileAPI.open(keep)

    on_exit(fn ->
      Quillex.Buffer.close(ref, :discard)
      wait_for_closed(ref)
    end)

    {:ok, _} = Quillex.Buffer.dispatch(ref, [{:insert, "the unsaved ", :at_cursor}])
    opts = [exclude_globs: ["*.log"], unignore_globs: ["keep.log"]]

    {:ok, files} = Project.search(root, "the", opts)

    assert {^keep, [%Match{text: "the unsaved disk only"}]} = List.keyfind(files, keep, 0),
           "keep.log's unsaved text is not in the results: #{inspect(Enum.map(files, &elem(&1, 0)))}"

    refreshed = Project.refresh_dirty(files, root, "unsaved", opts)
    assert {^keep, [%Match{matched: "unsaved"}]} = List.keyfind(refreshed, keep, 0)
  end

  # Scenic.PubSub.publish is a send; the retained ETS value lands a moment
  # after the store's reply. Poll for the snapshot we expect.
  defp eventually(predicate, attempts \\ 100) do
    snapshot = ProjectSearchStore.get_state()

    cond do
      predicate.(snapshot) ->
        snapshot

      attempts == 0 ->
        snapshot

      true ->
        Process.sleep(10)
        eventually(predicate, attempts - 1)
    end
  end

  # B-331: `File.dir?` and then `File.stat!` on each folder: one deleted
  # between the two calls (a build or test run churning `tmp/`) raised in the
  # search task, so the pane showed an error instead of the results.
  @tag :tmp_dir
  test "folders created and deleted during the walk never fail the search", %{tmp_dir: root} do
    File.write!(Path.join(root, "kept.txt"), "needle\n")
    churners = start_churners(root)

    walks =
      walk_for(2000, fn ->
        assert {:ok, [_]} = Backend.Elixir.search(root, "needle", [])
      end)

    stop_churners(churners)
    assert walks > 0
  end

  # Each churner makes all of its folders, then removes them all, so a folder
  # exists half the time and a removal can land inside a walker's
  # `File.dir?` → stat gap. (mkdir-then-rmdir of ONE folder at a time left it
  # alive for microseconds: the walk never met it, QA shift 20261018-160501.)
  defp start_churners(root) do
    test = self()

    for c <- 1..3 do
      dirs = for n <- 1..20, do: Path.join(root, "churn_#{c}_#{n}")

      spawn_link(fn ->
        send(test, :churning)
        churn(dirs)
      end)
    end
    |> tap(fn _ -> for _ <- 1..3, do: assert_receive(:churning) end)
  end

  defp stop_churners(churners) do
    Enum.each(churners, fn pid ->
      Process.unlink(pid)
      Process.exit(pid, :kill)
    end)
  end

  defp walk_for(ms, fun) do
    deadline = System.monotonic_time(:millisecond) + ms

    Stream.repeatedly(fun)
    |> Stream.take_while(fn _ -> System.monotonic_time(:millisecond) < deadline end)
    |> Enum.count()
  end

  defp churn(dirs) do
    Enum.each(dirs, &File.mkdir/1)
    Enum.each(dirs, &File.rmdir/1)
    churn(dirs)
  end
end
