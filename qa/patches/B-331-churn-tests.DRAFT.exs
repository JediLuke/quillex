# ---- appended to test/files/file_tree_test.exs (before the final `end`)

  # B-331: `File.dir?` and then `File.stat!` on each folder: one deleted
  # between the two calls (a build or test run churning `tmp/`, a branch
  # switch) raised File.Error in the root scene, which renders the tree, and
  # in the navigator's 500 ms poll.
  @tag :tmp_dir
  test "folders created and deleted while the tree is walked never crash it", %{tmp_dir: root} do
    File.write!(Path.join(root, "kept.txt"), "kept")
    dirs = for n <- 1..20, do: Path.join(root, "churn_#{n}")
    test = self()

    churner =
      spawn_link(fn ->
        send(test, :churning)
        churn(dirs)
      end)

    assert_receive :churning
    deadline = System.monotonic_time(:millisecond) + 1500

    walks =
      Stream.repeatedly(fn ->
        assert [_ | _] = FileTree.build(root)
        assert is_integer(FileTree.signature(root))
      end)
      |> Stream.take_while(fn _ -> System.monotonic_time(:millisecond) < deadline end)
      |> Enum.count()

    Process.unlink(churner)
    Process.exit(churner, :kill)
    assert walks > 0
  end

  defp churn(dirs) do
    Enum.each(dirs, fn dir ->
      File.mkdir(dir)
      File.rmdir(dir)
    end)

    churn(dirs)
  end

# ---- appended to test/search/filename_test.exs (before the final `end`)

  # B-331: `File.dir?` and then `File.stat!` on each folder: one deleted
  # between the two calls (a build or test run churning `tmp/`) raised
  # File.Error inside the root scene, which lists the files for Ctrl+P.
  @tag :tmp_dir
  test "folders created and deleted during the walk never crash it", %{tmp_dir: root} do
    File.write!(Path.join(root, "kept.txt"), "kept")
    dirs = for n <- 1..20, do: Path.join(root, "churn_#{n}")
    test = self()

    churner =
      spawn_link(fn ->
        send(test, :churning)
        churn(dirs)
      end)

    assert_receive :churning
    deadline = System.monotonic_time(:millisecond) + 1500

    walks =
      Stream.repeatedly(fn -> assert Path.join(root, "kept.txt") in Filename.list_files(root) end)
      |> Stream.take_while(fn _ -> System.monotonic_time(:millisecond) < deadline end)
      |> Enum.count()

    Process.unlink(churner)
    Process.exit(churner, :kill)
    assert walks > 0
  end

  defp churn(dirs) do
    Enum.each(dirs, fn dir ->
      File.mkdir(dir)
      File.rmdir(dir)
    end)

    churn(dirs)
  end

# ---- appended to test/search/project_search_test.exs (before the final `end`)

  # B-331: `File.dir?` and then `File.stat!` on each folder: one deleted
  # between the two calls (a build or test run churning `tmp/`) raised in the
  # search task, so the pane showed an error instead of the results.
  @tag :tmp_dir
  test "folders created and deleted during the walk never fail the search", %{tmp_dir: root} do
    File.write!(Path.join(root, "kept.txt"), "needle\n")
    dirs = for n <- 1..20, do: Path.join(root, "churn_#{n}")
    test = self()

    churner =
      spawn_link(fn ->
        send(test, :churning)
        churn(dirs)
      end)

    assert_receive :churning
    deadline = System.monotonic_time(:millisecond) + 1500

    walks =
      Stream.repeatedly(fn -> assert {:ok, [_]} = Backend.Elixir.search(root, "needle", []) end)
      |> Stream.take_while(fn _ -> System.monotonic_time(:millisecond) < deadline end)
      |> Enum.count()

    Process.unlink(churner)
    Process.exit(churner, :kill)
    assert walks > 0
  end

  defp churn(dirs) do
    Enum.each(dirs, fn dir ->
      File.mkdir(dir)
      File.rmdir(dir)
    end)

    churn(dirs)
  end
