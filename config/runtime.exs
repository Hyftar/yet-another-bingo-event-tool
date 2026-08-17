import Config

# Loads `.env` before anything else reads the environment, so `mix run`,
# `iex -S mix` and `mix test` pick it up without having to `source .env` first.
#
# `System.get_env()` is listed last and therefore wins: a variable exported in
# the shell (or injected by docker compose, or by a release host) always
# overrides the file. A missing `.env` is not an error, which is what makes this
# safe to run in every environment.
#
# The side effect is overridden so values land in the real system environment
# rather than Dotenvy's process dictionary, which keeps `System.get_env/1`
# working everywhere at runtime. Reading them back with `Dotenvy.env!/2` does
# not work as a result; use `System.get_env/1` / `System.fetch_env!/1`.
env_dir = System.get_env("RELEASE_ROOT") || File.cwd!()

Dotenvy.source!([Path.absname(".env", env_dir), System.get_env()],
  side_effect: &System.put_env/1
)

# Optional: raises the WOM rate limit from 20 to 100 requests per 60 seconds.
if api_key = System.get_env("WOM_API_KEY") do
  config :yabet, Yabet.WOM, api_key: api_key
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: postgres://USER:PASS@HOST/DATABASE
      """

  config :yabet, Yabet.Repo,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10")
end
