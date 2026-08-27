defmodule Yabet.MixProject do
  use Mix.Project

  def project do
    [
      app: :yabet,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader],
      # Ash builds a lot of protocol implementations at compile time; skipping
      # consolidation in dev keeps incremental recompiles fast.
      consolidate_protocols: Mix.env() != :dev
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      # `:nostrum` is an included application: it is loaded but not started by
      # OTP, so `Yabet.Application` can decide at boot whether to bring the
      # Discord bot up at all. Its own runtime applications have to be named
      # here, because a `runtime: false` dependency contributes none of its own.
      extra_applications: [:logger, :runtime_tools, :gun, :certifi, :mime],
      included_applications: [:nostrum],
      mod: {Yabet.Application, []}
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      # Web
      {:phoenix, "~> 1.8.12"},
      {:phoenix_ecto, "~> 4.5"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2"},
      {:phoenix_live_dashboard, "~> 0.8.3"},
      {:bandit, "~> 1.5"},
      {:lazy_html, ">= 0.1.0", only: :test},

      # Assets: Tailwind v4 + daisyUI 5 + heroicons, all vendored through mix.
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5", runtime: Mix.env() == :dev},
      {:heroicons,
       github: "tailwindlabs/heroicons",
       tag: "v2.2.0",
       sparse: "optimized",
       app: false,
       compile: false,
       depth: 1},
      {:daisyui,
       github: "saadeghi/daisyui",
       tag: "v5.5.20",
       sparse: "packages/bundle",
       app: false,
       compile: false,
       depth: 1},

      # Ash: the resource/domain layer the bingo model will be built on.
      {:ash, "~> 3.32"},
      {:ash_phoenix, "~> 2.3"},
      {:ash_postgres, "~> 2.12"},
      # Admin accounts. Username and password only: the app sends no email, so
      # there is no confirmation or password-reset strategy to configure.
      {:ash_authentication, "~> 4.14"},
      {:ash_authentication_phoenix, "~> 2.17"},
      {:bcrypt_elixir, "~> 3.3"},
      # Ash policies compile to a boolean formula and need a solver to decide
      # them. A NIF, but the image already builds one for bcrypt.
      {:picosat_elixir, "~> 0.2"},
      # `Spark.Formatter` (see .formatter.exs) needs sourceror to sort the DSL
      # sections of a resource; without it `mix format` raises.
      {:sourceror, "~> 1.7", only: [:dev, :test]},

      # Persistence and background jobs
      {:ecto_sql, "~> 3.14"},
      {:postgrex, "~> 0.22"},
      {:oban, "~> 2.23"},

      # Discord. The bot holds a gateway websocket, so nothing new has to be
      # publicly reachable; `Yabet.Application` only starts it when a token is
      # configured, which keeps dev and test off Discord entirely.
      # `runtime: false` because nostrum raises at application start when no bot
      # token is configured, which would take dev and test down with it. See
      # `Yabet.Discord` for how it is started instead.
      {:nostrum, "~> 0.10.4", runtime: false},

      # Misc
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      # `override: true` because Timex still requires `gettext ~> 0.26`, one major
      # behind. Gettext 1.0 is 0.26 with the deprecations removed, and Timex only
      # uses it for its own month and day names, which nothing here calls.
      {:gettext, "~> 1.0", override: true},
      # CLDR, for dates that localise. `Calendar.strftime/2` hardcodes English
      # month names, so anything it formats stays English in every locale.
      {:ex_cldr_dates_times, "~> 2.23"},
      # Timezone conversion, and the IANA database behind it (`:tzdata`, which
      # Timex depends on). CLDR formats a `DateTime`; it does not move one
      # between zones.
      {:timex, "~> 3.7"},
      {:dns_cluster, "~> 0.2.0"},
      {:jason, "~> 1.4"},
      {:req, "~> 0.7"},
      {:dotenvy, "~> 1.1"}
      # `:plug` used to be declared here for `Req.Test`; it now comes in through
      # Phoenix in every environment, so declaring it again would only conflict.
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  defp aliases do
    [
      setup: ["deps.get", "ecto.setup", "assets.setup", "assets.build"],
      # TODO: swap `ecto.migrate` for `ash.setup`/`ash.codegen` once the first Ash
      # resource with a Postgres data layer lands, so snapshots drive migrations.
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      # The Tailwind CLI is an npm package (see `assets/package.json`), so it is
      # installed with npm rather than `tailwind.install`.
      "assets.setup": ["cmd --cd assets npm install", "esbuild.install --if-missing"],
      "assets.build": ["compile", "tailwind yabet", "esbuild yabet"],
      "assets.deploy": [
        "tailwind yabet --minify",
        "esbuild yabet --minify",
        "phx.digest"
      ],
      precommit: ["compile --warnings-as-errors", "deps.unlock --unused", "format", "test"]
    ]
  end
end
