# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.
import Config

config :yabet,
  ecto_repos: [Yabet.Repo],
  # Every Ash domain has to be listed here or its resources are invisible to
  # `mix ash.codegen`, the formatter and the compile-time validations.
  # TODO: register new domains here as they are introduced.
  ash_domains: [Yabet.Accounts, Yabet.Bingo, Yabet.Osrs],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :yabet, YabetWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: YabetWeb.ErrorHTML, json: YabetWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Yabet.PubSub,
  live_view: [signing_salt: "jwGiTt4I"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  yabet: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required).
#
# The CLI comes from `assets/node_modules` instead of the standalone binary
# `mix tailwind.install` would download: that binary is compiled with Bun, which
# needs AVX2, and the deploy host's CPU predates it -- the build died with
# SIGILL. `version_check: false` because the version is pinned in
# `assets/package.json` and npm, not this app, manages the executable.
config :tailwind,
  version: "4.3.0",
  version_check: false,
  path: Path.expand("../assets/node_modules/.bin/tailwindcss", __DIR__),
  yabet: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Bcrypt's work factor. The default of 12 is right for production; `config/test.exs`
# drops it, because hashing at full cost in every auth test would be most of the
# suite's runtime for no added confidence.
config :bcrypt_elixir, log_rounds: 12

# Opt into the current (rather than legacy) Ash behaviours. These are the
# defaults new Ash projects get; changing them later is a breaking change.
config :ash,
  allow_forbidden_field_for_relationships_by_default?: true,
  include_embedded_source_by_default?: false,
  show_keysets_for_all_actions?: false,
  default_page_type: :keyset,
  policies: [no_filter_static_forbidden_reads?: false],
  keep_read_action_loads_when_loading?: false,
  default_actions_require_atomic?: true,
  read_action_after_action_hooks_in_order?: true,
  bulk_actions_default_to_errors?: true

# Keeps `mix format` from rewriting Ash/Spark DSL sections into something the
# DSL no longer accepts.
config :spark,
  formatter: [remove_parens?: true]

config :yabet, Oban,
  repo: Yabet.Repo,
  queues: [default: 10],
  plugins: [
    # Delete jobs that finished more than a week ago.
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 7},
    # Rescue orphaned jobs left behind by a crashed or restarted node.
    {Oban.Plugins.Lifeline, rescue_after: :timer.minutes(30)},
    {
      Oban.Plugins.Cron,
      crontab: [
        {"15,35 * * * *", Yabet.Workers.UpdateCompetitionDispatchWorker},
        {"0 0 * * *", Yabet.Workers.DaySummaryDispatchWorker},
        # Snapshots only back the review page, not scoring, so half-hourly is
        # plenty and it stays clear of the competition update above.
        {"5,35 * * * *", Yabet.Workers.SyncAccountsDispatchWorker},
        # Metric goals. Ten minutes behind the competition update above, which
        # is roughly how long WOM takes to work through the players.
        {"25,45 * * * *", Yabet.Workers.SyncMetricGainsDispatchWorker},
        # Each event has a schedule of its own, which can name any minute.
        {"* * * * *", Yabet.Workers.BoardUpdateDispatchWorker},
        # Moves the competitions on Wise Old Man along with their events. Changes to the
        # teams do not wait for it, but an event starting does.
        {"10,40 * * * *", Yabet.Workers.SyncCompetitionsDispatchWorker},
        # Renames are rare, and this only looks at accounts WOM says have
        # changed, so daily is enough. Runs after the nightly summary.
        {"30 0 * * *", Yabet.Workers.SyncNameChangesWorker},
        # For balancing teams, in the quiet hours after the above.
        {"0 2 * * *", Yabet.Workers.RefreshUpcomingPlayersWorker}
      ]
    }
  ]

# The bot never joins a voice channel, so nostrum should not look for the
# executables it would need to and warn about each one it cannot find.
config :nostrum,
  ffmpeg: nil,
  youtubedl: nil,
  streamlink: nil

config :yabet, Yabet.WOM,
  base_url: "https://api.wiseoldman.net/v2",
  # WOM asks that every consumer identifies itself; they use this to reach out
  # before rate limiting or banning a misbehaving client.
  user_agent: "yabet (https://github.com/hyftar/yet-another-bingo-event-tool)",
  receive_timeout: :timer.seconds(15)

# The OSRS Wiki, where `mix yabet.import_items` reads items from. It refuses the
# default agents of HTTP libraries; set this to something with a contact in it if
# the import ever runs often enough for the wiki to want one.
config :yabet, Yabet.Osrs.Wiki,
  base_url: "https://oldschool.runescape.wiki",
  user_agent: "osrs-item-importer/1.0",
  receive_timeout: :timer.seconds(60)

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Left out of the logged params, by any name that contains one of these. The first two are
# Phoenix's own default, which this replaces. A LiveView form arrives as one URL-encoded
# string, where a name ends in "%5D", and is what a crash report shows.
config :phoenix, :filter_parameters, [
  "password",
  "token",
  "verification_code",
  "password%5D",
  "verification_code%5D"
]

# Gettext. Every user-facing string goes through a domain (`dgettext/3`) so the
# .pot files stay split per page instead of piling up in default.pot.
# TODO: nothing selects the locale per request yet. Add a plug that reads it from
# the admin's account (once `Yabet.Accounts` exists) falling back to the
# Accept-Language header, and wrap LiveViews with an `on_mount` that restores it
# from the session.
config :yabet, YabetWeb.Gettext,
  default_locale: "en",
  locales: ~w(en fr)

# CLDR, which is what formats dates (see `YabetWeb.BingoFormat`). Locales, the
# data directory and the Gettext link are all configured on the backend itself,
# `Yabet.Cldr`; naming it here is what lets the `Cldr.*` functions that take no
# backend argument work.
config :ex_cldr, default_backend: Yabet.Cldr

# Timezones. `Yabet.Timezone` goes through Timex, but the stdlib needs telling
# where the IANA database is as well, or `DateTime.shift_zone/2` and anything
# built on it raises `:utc_only_time_zone_database`.
config :elixir, :time_zone_database, Tzdata.TimeZoneDatabase

# Left alone, tzdata downloads newer IANA releases at runtime into its own priv
# directory. In the release image that directory is root-owned while the app runs
# as `yabet`, so every attempt fails and logs; the data that ships with the
# package is what gets used, and updates come with `mix deps.update tzdata`.
config :tzdata, :autoupdate, :disabled

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
