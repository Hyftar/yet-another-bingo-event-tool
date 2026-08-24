import Config

config :yabet, Yabet.Repo,
  username: System.get_env("DB_USER", "postgres"),
  password: System.get_env("DB_PASSWORD", "postgres"),
  hostname: System.get_env("DB_HOST", "localhost"),
  port: String.to_integer(System.get_env("DB_PORT", "5432")),
  database: System.get_env("DB_NAME", "yabet"),
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  pool_size: 10

# For development, we disable any cache and enable
# debugging and code reloading.
#
# The watchers configuration can be used to run external
# watchers to your application. For example, we can use it
# to bundle .js and .css sources.
config :yabet, YabetWeb.Endpoint,
  # Binding to loopback ipv4 address prevents access from other machines.
  # Change to `ip: {0, 0, 0, 0}` to allow access from other machines.
  http: [ip: {127, 0, 0, 1}],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "h/53mpAcBDmKszsDV7tUIZPB7iQa5E3p89pOSWKJ+LeAAgx5yEL0WNhiGeX7vwjw",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:yabet, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:yabet, ~w(--watch)]}
  ]

# Enable dev routes for the LiveDashboard
config :yabet, dev_routes: true

# Lets the admin-only pages render without a real login. See `YabetWeb.AdminAuth`.
# This must never be enabled outside of dev/test.
config :yabet, :placeholder_admin_auth, true

# Do not include metadata nor timestamps in development logs
config :logger, :default_formatter, format: "[$level] $message\n"

# Set a higher stacktrace during development. Avoid configuring such
# in production as building large stacktraces may be expensive.
config :phoenix, :stacktrace_depth, 20

# Initialize plugs at runtime for faster development compilation
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  # Include debug annotations and locations in rendered markup.
  # Changing this configuration will require mix clean and a full recompile.
  debug_heex_annotations: true,
  debug_attributes: true,
  # Enable helpful, but potentially expensive runtime checks
  enable_expensive_runtime_checks: true
