import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.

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

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/yabet start
#
if System.get_env("PHX_SERVER") do
  config :yabet, YabetWeb.Endpoint, server: true
end

config :yabet, YabetWeb.Endpoint, http: [port: String.to_integer(System.get_env("PORT", "4000"))]

# The Discord bot. Without a token nostrum is never started at all, which is
# what makes a tokenless dev shell work; see `Yabet.Discord`.
#
# Never in test, whatever the shell or `.env` holds. A suite that connected would
# be a live bot: it would overwrite the real server's slash commands on connect
# and answer real players' interactions from a test run.
#
# `:guilds` is the only intent needed and is not privileged. It keeps the guild
# and role cache current, which is how `Yabet.Discord.Permissions` decides who
# counts as an organiser; interactions arrive regardless of intents.
discord_token = if config_env() != :test, do: System.get_env("DISCORD_BOT_TOKEN")

# A stack file cannot leave a variable out, only blank.
if discord_token not in [nil, ""] do
  config :nostrum,
    token: discord_token,
    gateway_intents: [:guilds]
end

# Optional: raises the WOM rate limit from 20 to 100 requests per 60 seconds.
api_key = System.get_env("WOM_API_KEY")

if api_key not in [nil, ""] do
  config :yabet, Yabet.WOM, api_key: api_key
end

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :yabet, YabetWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$",
        # Gettext translations
        ~r"priv/gettext/.*\.po$",
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/yabet_web/router\.ex$",
        ~r"lib/yabet_web/(controllers|live|components)/.*\.(ex|heex)$"
      ]
    ]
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

  config :yabet,
    token_signing_secret:
      System.get_env("TOKEN_SIGNING_SECRET") ||
        raise("""
        environment variable TOKEN_SIGNING_SECRET is missing.
        It signs admin session tokens, so changing it signs every admin out.
        You can generate one by calling: mix phx.gen.secret
        """)

  cloak_key =
    with encoded when is_binary(encoded) <- System.get_env("CLOAK_KEY"),
         {:ok, <<key::binary-size(32)>>} <- encoded |> String.trim() |> Base.decode64() do
      key
    else
      _missing_or_malformed ->
        raise """
        environment variable CLOAK_KEY is missing, or is not 32 bytes in base64.
        It encrypts the secrets in the database, which cannot be read without it.
        You can generate one by calling: head -c 32 /dev/urandom | base64
        """
    end

  config :yabet, Yabet.Vault,
    ciphers: [
      default: {Cloak.Ciphers.AES.GCM, tag: "AES.GCM.V1", key: cloak_key, iv_length: 12}
    ]

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  config :yabet, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  url_scheme = System.get_env("PHX_SCHEME") || "https"

  url_port =
    String.to_integer(
      System.get_env("PHX_PORT") || if(url_scheme == "https", do: "443", else: "80")
    )

  check_origin =
    case System.get_env("PHX_CHECK_ORIGIN") do
      empty when empty in [nil, ""] ->
        true

      origins ->
        origins
        |> String.split(",", trim: true)
        |> Enum.map(fn origin ->
          origin = String.trim(origin)

          if is_nil(URI.parse(origin).host) do
            raise "invalid PHX_CHECK_ORIGIN entry: #{inspect(origin)} " <>
                    "(expected a URI with a host, e.g. https://example.com or //example.com)"
          end

          origin
        end)
    end

  config :yabet, YabetWeb.Endpoint,
    url: [
      host: System.get_env("PHX_HOST") || "example.com",
      port: url_port,
      scheme: url_scheme
    ],
    check_origin: check_origin,
    http: [
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base
end
