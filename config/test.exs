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

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :yabet, YabetWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "8jWBgXsLwsLzWg5+0yrrJRs4tKKMcHaJVJBx5msbXIv8N4jQvmb7TUu3b54OJ/Br",
  server: false

config :yabet, token_signing_secret: "test_only_token_signing_secret"

config :yabet, Yabet.Vault,
  ciphers: [
    default:
      {Cloak.Ciphers.AES.GCM,
       tag: "AES.GCM.V1",
       key: Base.decode64!("4Wpe4PuwW56fazSb0zItWikqq8UzDwTmklib+9FdhUg="),
       iv_length: 12}
  ]

# The lowest cost bcrypt accepts. Auth tests hash and verify constantly, and at
# the production work factor that alone would dominate the suite.
config :bcrypt_elixir, log_rounds: 4

# Jobs are never executed in tests; use Oban.Testing helpers to assert on them
# or drain queues explicitly with Oban.drain_queue/2.
config :yabet, Oban, testing: :manual

config :yabet, Yabet.WOM,
  max_retries: 0,
  plug: {Req.Test, Yabet.WOM.Client}

config :yabet, Yabet.Osrs.Wiki, max_retries: 0, plug: {Req.Test, Yabet.Osrs.Wiki}

config :yabet, Yabet.Discord.Screenshot,
  max_retries: 0,
  plug: {Req.Test, Yabet.Discord.Screenshot}

# No bot token is configured in test, so nostrum never starts and there is no
# gateway. The stub answers for it and records what the bot tried to send, which
# is what the command tests assert on.
config :yabet, Yabet.Discord.Api, adapter: Yabet.Discord.Api.Stub

# Keeps the day summary from ever posting to a real Discord webhook in tests.
config :yabet, Yabet.Workers.DaySummaryWorker, plug: {Req.Test, Yabet.Workers.DaySummaryWorker}

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view, enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix, sort_verified_routes_query_params: true

config :logger, level: :warning
