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
        {"0 0 * * *", Yabet.Workers.DaySummaryDispatchWorker},
      ]
    }
  ]

config :yabet, Yabet.WOM,
  base_url: "https://api.wiseoldman.net/v2",
  # WOM asks that every consumer identifies itself; they use this to reach out
  # before rate limiting or banning a misbehaving client.
  user_agent: "yabet (https://github.com/rumandcode/yet-another-bingo-event-tool)",
  # Without an API key WOM allows 20 requests per 60s, 100 with one. Every read
  # is memoized for this long to stay well under either ceiling.
  cache_ttl: :timer.minutes(5),
  receive_timeout: :timer.seconds(15)

# Eviction keeps the cache bounded on its own: once the cached payloads exceed
# max_threshold, the least recently used entries are dropped until the total
# falls back under min_threshold. No periodic garbage collection needed.
config :memoize, cache_strategy: Memoize.CacheStrategy.Eviction

config :memoize, Memoize.CacheStrategy.Eviction,
  min_threshold: 5_000_000,
  max_threshold: 10_000_000

import_config "#{config_env()}.exs"
