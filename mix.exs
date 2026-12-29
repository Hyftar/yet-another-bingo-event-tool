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
      # Where a string is used moves with every edit, which buries the real changes to
      # the translations in noise.
      gettext: [write_reference_comments: false],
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
      extra_applications: [:logger, :runtime_tools, :gun, :certifi, :mime, :os_mon],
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
      # Encrypts what the database must not hold in the clear. See `Yabet.Vault`.
      {:ash_cloak, "~> 0.5"},
      {:cloak, "~> 1.1"},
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
      {:nostrum, "~> 0.10.4", runtime: false},

      # Misc
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:gettext, "~> 1.0", override: true},
      {:ex_cldr_dates_times, "~> 2.23"},
      {:timex, "~> 3.7"},
      {:dns_cluster, "~> 0.2.0"},
      {:jason, "~> 1.4"},
      {:req, "~> 0.7"},
      {:dotenvy, "~> 1.1"}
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
