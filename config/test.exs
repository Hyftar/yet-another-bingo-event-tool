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

config :logger, level: :warning
