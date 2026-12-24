import Config

config :logger, level: :warning

config :quillex, :clipboard_commands,
  unix: [
    copy: {"tee", ["/tmp/quillex_test_clipboard"]},
    paste: {"cat", ["/tmp/quillex_test_clipboard"]}
  ]

# Use a wider window for tests to prevent text wrapping
# Use :edit mode (notepad-style) for comprehensive text editing tests
config :quillex,
  test_window_size: {2000, 1200},
  default_buffer_mode: :edit

# No test may write to a real repository. Quillex.VCS.Git.Exec refuses to, for
# any folder but the ones Quillex.TestHelpers.ScratchRepo makes.
config :quillex, vcs_writes_only_in: "quillex-scratch-"

# Nor keep its copies for bisecting where the user's are. A folder for each run,
# which test_helper.exs and the Version Control spex clear away.
config :quillex,
  bisect_folder: Path.join(System.tmp_dir!(), "quillex-scratch-bisect-#{System.pid()}")

# scenic_mcp port for the test environment. 9987 is the default, so spex can
# run beside a dev instance (Quillex=9997, Flamelex=9999). SCENIC_MCP_TEST_PORT
# overrides it so several checkouts (fast-worktree worktrees) can run spex at
# the same time. A separate variable from SCENIC_MCP_PORT, since one checkout
# commonly has a dev app running while its spex suite runs.
config :scenic_mcp,
  port: String.to_integer(System.get_env("SCENIC_MCP_TEST_PORT") || "9987"),
  app_name: "Quillex"

# The spex reporter is quiet unless `mix spex --verbose` asks for the
# given/when/then narration. The task only ever SETS quiet (to true, when
# --verbose is absent) and reads it with a default of true, so without this
# line --verbose changes nothing. `scripts/run_demo --short` relies on it: the
# short demo's narration is the reporter.
config :sexy_spex, quiet: false
