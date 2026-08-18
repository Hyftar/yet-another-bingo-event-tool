defmodule Yabet.Workers.DaySummaryWorker do
  @moduledoc """
  Posts the day's bingo standings for a single team to Discord.

  The message is the team name followed by that team's summary for every metric
  on the board, split across several messages if it does not fit in one. It is
  posted to the team's own `webhook_url` so each team is notified in its own
  channel; a team without one is skipped.

  Jobs take the team to summarize as `%{team_id: id}` and are normally enqueued
  by `Yabet.Workers.DaySummaryDispatchWorker`, which inserts one per team.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.BingoTools.MetricSummarizer
  alias Yabet.Repo
  alias Yabet.Schemas.Metric
  alias Yabet.Schemas.Team

  # Discord rejects any message whose content is longer than 2000 characters, so
  # a team with enough metrics is split over several messages.
  @content_limit 2000

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"team_id" => team_id}}) do
    with {:ok, team} <- fetch_team(team_id),
         {:ok, webhook_url} <- webhook_url(team) do
      send_summary(webhook_url, team.team_name, summaries(team))
    end
  end

  # Fanning out used to live here, so a job enqueued the old way would otherwise
  # crash with a confusing FunctionClauseError.
  def perform(%Oban.Job{}) do
    {:cancel, {:missing_arg, "team_id"}}
  end

  defp fetch_team(team_id) do
    case Repo.get(Team, team_id) do
      # The team was removed between the fan-out and this job running. Retrying
      # will never succeed, so cancel instead of burning the attempts.
      nil -> {:cancel, {:team_not_found, team_id}}
      team -> {:ok, Repo.preload(team, :players)}
    end
  end

  defp summaries(team) do
    Metric
    |> Repo.all()
    |> Enum.map(fn metric ->
      {:ok, text} = MetricSummarizer.summarize(team, metric.metric_name, metric.target)

      text
    end)
  end

  # A team with no webhook has nowhere to be notified, and no number of retries
  # will give it one, so the job is cancelled rather than failed. The dispatcher
  # already filters these out; this is the guard for a job enqueued by hand or
  # for a webhook cleared after the fan-out.
  defp webhook_url(%Team{webhook_url: url}) when is_binary(url) and url != "" do
    {:ok, url}
  end

  defp webhook_url(%Team{id: id}) do
    {:cancel, {:missing_webhook_url, id}}
  end

  defp send_summary(webhook_url, team_name, summaries) do
    summaries
    |> messages("# **#{team_name}**")
    |> Enum.each(&post(webhook_url, &1))
  end

  # Packs as many summaries into each message as will fit, so a team is usually
  # a single message and only spills into another once it has many metrics.
  defp messages(summaries, header) do
    summaries
    |> Enum.reduce([header], fn summary, [current | full] ->
      candidate = current <> "\n\n" <> summary

      if String.length(candidate) <= @content_limit do
        [candidate | full]
      else
        [summary, current | full]
      end
    end)
    |> Enum.reverse()
  end

  defp post(webhook_url, content) do
    # `:transient` also retries POSTs, and honours the Retry-After header Discord
    # sends when the webhook is being called too quickly.
    options = [
      json: %{content: truncate(content)},
      retry: :transient,
      max_retries: 3
    ]

    options =
      case Application.get_env(:yabet, __MODULE__, [])[:plug] do
        nil -> options
        plug -> Keyword.put(options, :plug, plug)
      end

    case Req.post(webhook_url, options) do
      {:ok, %Req.Response{status: status}} when status in 200..299 ->
        :ok

      # The URL is a secret, so it is deliberately kept out of the error.
      {:ok, %Req.Response{status: status, body: body}} ->
        raise "Discord webhook rejected the summary with HTTP #{status}: #{inspect(body)}"

      {:error, exception} ->
        raise exception
    end
  end

  # Only reachable for a single summary longer than a whole message, which the
  # packing above cannot split. Better a clipped summary than a rejected one.
  defp truncate(content) do
    if String.length(content) > @content_limit do
      String.slice(content, 0, @content_limit)
    else
      content
    end
  end
end
