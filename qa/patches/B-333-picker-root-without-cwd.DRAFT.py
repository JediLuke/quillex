# B-333 DRAFT (shift 20261018-164501, NOT applied, NOT compiled): the Open and
# Save As pickers ask the OS for the cwd, which raises once the project folder is
# deleted. Run from the quillex worktree root: python3 -I qa/patches/B-333-picker-root-without-cwd.DRAFT.py
# Still to decide/do: State.new/1 (`qlx_root_scene_state.ex:167`) and view_store.ex:255 also call File.cwd!();
# after this fix nothing crashes first, so init no longer loops, but check a root-scene restart with the cwd gone.
def sub(p, old, new, count=1):
    s = open(p).read()
    assert s.count(old) == count, (p, s.count(old))
    open(p, 'w').write(s.replace(old, new))

p = 'lib/gui/scenes/root/qlx_root_scene.ex'
sub(p,
'''    new_state = %{scene.assigns.state | show_file_picker: true}
    project_root = File.cwd!()
''',
'''    new_state = %{scene.assigns.state | show_file_picker: true}
    project_root = picker_root(new_state)
''')
sub(p,
'''    project_root = File.cwd!()

    # Get the saved buffer's name as default filename
''',
'''    project_root = picker_root(new_state)

    # Get the saved buffer's name as default filename
''')
sub(p,
'''  # Shows the file picker modal (for opening files).
''',
'''  # The folder the pickers open in: the working directory, as before. Once the
  # project folder is deleted under the editor (a removed worktree) the OS has
  # no working directory to give, and `File.cwd!()` raised in Save As, the very
  # gesture that rescues the unsaved work: the root scene crash-looped and the
  # window went with every buffer (QA B-333). The nearest folder that still
  # exists above the project stands in.
  defp picker_root(state) do
    case File.cwd() do
      {:ok, cwd} -> cwd
      {:error, _reason} -> nearest_existing_dir(state.file_nav_path)
    end
  end

  defp nearest_existing_dir(path) do
    parent = Path.dirname(path)

    if File.dir?(path) or parent == path,
      do: path,
      else: nearest_existing_dir(parent)
  end

  # Shows the file picker modal (for opening files).
''')
print("applied B-333 draft")
