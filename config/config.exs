import Config

config :yabet, ecto_repos: [Yabet.Repo]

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
        {"15,35 * * * *", Yabet.Workers.UpdateCompetitionWorker},
        {"0 0 * * *", Yabet.Workers.DaySummaryDispatchWorker}
      ]
    }
  ]

config :yabet, Yabet.WOM,
  base_url: "https://api.wiseoldman.net/v2",
  # WOM asks that every consumer identifies itself; they use this to reach out
  # before rate limiting or banning a misbehaving client.
  user_agent: "yabet (https://github.com/rumandcode/yet-another-bingo-event-tool)",
  receive_timeout: :timer.seconds(15)

import_config "#{config_env()}.exs"
