import sys
def sub(p, old, new):
    s = open(p).read()
    assert s.count(old) == 1, (p, s.count(old))
    open(p, 'w').write(s.replace(old, new))

sub('lib/utils/file_tree.ex',
'''  defp dir_identity(path) do
    %File.Stat{major_device: device, inode: inode} = File.stat!(path)
    {device, inode}
  end
''',
'''  # File.stat, not File.stat!: the folder was there when `File.dir?` looked,
  # but another program may delete it before this call (a build or a test run
  # churning `tmp/`, a branch switch). Raising here crashed the root scene,
  # which renders the tree, and the navigator's poll (QA B-331). A folder that
  # is gone gets an identity of its own; listing it then finds nothing.
  defp dir_identity(path) do
    case File.stat(path) do
      {:ok, %File.Stat{major_device: device, inode: inode}} -> {device, inode}
      {:error, reason} -> {:gone, path, reason}
    end
  end
''')

sub('lib/utils/search/filename.ex',
'''  defp children(path, ancestors) do
    %File.Stat{major_device: device, inode: inode} = File.stat!(path)

    if MapSet.member?(ancestors, {device, inode}) do
''',
'''  # File.stat, not File.stat!: a folder deleted since `File.dir?` saw it (a
  # build or a test run churning `tmp/`) raised in the root scene, which walks
  # the project for Ctrl+P (QA B-331). Gone, it has nothing to list.
  defp children(path, ancestors) do
    case File.stat(path) do
      {:ok, %File.Stat{major_device: device, inode: inode}} ->
        list_unless_ancestor(path, {device, inode}, ancestors)

      {:error, _reason} ->
        []
    end
  end

  defp list_unless_ancestor(path, {device, inode}, ancestors) do
    if MapSet.member?(ancestors, {device, inode}) do
''')
print("applied")

sub('lib/utils/search/backend/elixir.ex',
'''  defp children(path, ancestors) do
    %File.Stat{major_device: device, inode: inode} = File.stat!(path)

    if MapSet.member?(ancestors, {device, inode}) do
''',
'''  # File.stat, not File.stat!: a folder deleted since `File.dir?` saw it (a
  # build or a test run churning `tmp/`) raised in the search task, and the
  # pane showed an error instead of the results (QA B-331). Gone, it has
  # nothing to list.
  defp children(path, ancestors) do
    case File.stat(path) do
      {:ok, %File.Stat{major_device: device, inode: inode}} ->
        list_unless_ancestor(path, {device, inode}, ancestors)

      {:error, _reason} ->
        []
    end
  end

  defp list_unless_ancestor(path, {device, inode}, ancestors) do
    if MapSet.member?(ancestors, {device, inode}) do
''')
print("applied elixir")
