import Config

config :yabet, Yabet.Repo,
  username: System.get_env("DB_USER", "postgres"),
  password: System.get_env("DB_PASSWORD", "postgres"),
  hostname: System.get_env("DB_HOST", "localhost"),
  port: String.to_integer(System.get_env("DB_PORT", "5432")),
  database: "#{System.get_env("DB_NAME", "yabet")}_test#{System.get_env("MIX_TEST_PARTITION")}",
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# Jobs are never executed in tests; use Oban.Testing helpers to assert on them
# or drain queues explicitly with Oban.drain_queue/2.
config :yabet, Oban, testing: :manual

# Caching is disabled in tests so a response stubbed by one test can never leak
# into another. Set `cache_ttl` explicitly in a test to exercise the caching.
config :yabet, Yabet.WOM,
  cache_ttl: 0,
  max_retries: 0,
  plug: {Req.Test, Yabet.WOM.Client}

# Keeps the day summary from ever posting to a real Discord webhook in tests.
config :yabet, Yabet.Workers.DaySummaryWorker, plug: {Req.Test, Yabet.Workers.DaySummaryWorker}

config :logger, level: :warning
