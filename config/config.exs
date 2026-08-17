import Config

config :yabet, ecto_repos: [Yabet.Repo]

config :yabet, Oban,
  repo: Yabet.Repo,
  queues: [default: 10],
  plugins: [
    # Delete jobs that finished more than a week ago.
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 7},
    # Rescue orphaned jobs left behind by a crashed or restarted node.
    {Oban.Plugins.Lifeline, rescue_after: :timer.minutes(30)}
  ]

import_config "#{config_env()}.exs"
