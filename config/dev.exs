import Config

config :logger, level: :debug

# scenic_mcp port for Quillex. 9997 is the default (Flamelex uses 9999, so the
# two can run side by side); SCENIC_MCP_PORT overrides it so several checkouts
# — e.g. fast-worktree worktrees, each of which exports a unique port in its
# .env.worktree — can run at once without fighting over the socket.
config :scenic_mcp,
  port: String.to_integer(System.get_env("SCENIC_MCP_PORT") || "9997"),
  app_name: "Quillex"
