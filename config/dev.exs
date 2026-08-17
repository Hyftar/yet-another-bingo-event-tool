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
