defmodule Yabet.Workers.SyncMetricGainsWorker do
  @moduledoc """
  Records what each team has gained in every metric on an event's board, from the event's
  WOM competition.

  One request reads all of the metrics, and nothing is recorded unless all of them are in
  the answer.

  Players are matched on their WOM id, never their name, so a rename halfway
  through the event does not lose anybody's gains. Every team gets a row, zero
  included, so a player leaving a team lowers its total instead of leaving the
  old one standing.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [period: 600, states: :incomplete]

  alias Yabet.Bingo
  alias Yabet.Bingo.BoardMetrics
  alias Yabet.WOM.Competitions
  alias Yabet.WOM.Participation

  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event_id" => event_id}}) do
    case Bingo.get_event(event_id) do
      {:ok, %{wom_competition_id: nil}} -> {:cancel, :no_competition}
      {:ok, event} -> sync(event, BoardMetrics.list(event.id))
      {:error, _not_found} -> {:cancel, {:event_not_found, event_id}}
    end
  end

  # The goals were removed since this was queued.
  defp sync(_event, []), do: :ok

  defp sync(event, metrics) do
    case Competitions.details(event.wom_competition_id, metrics: metrics) do
      {:ok, %{"participations" => participations}} ->
        with {:ok, totals} <- totals(participations, teams_by_player(event), metrics),
             do: record(event, metrics, totals)

      # WOM has no such competition, or will not serve it for one of these metrics.
      {:error, {reason, message}} when reason in [:bad_request, :not_found] ->
        Logger.warning(
          "SyncMetricGainsWorker: WOM refused competition #{event.wom_competition_id} of " <>
            "event #{event.id} for #{Enum.join(metrics, ", ")}: #{message}"
        )

        {:cancel, {reason, event.wom_competition_id}}

      {:error, reason} ->
        {:error, reason}

      {:ok, _unexpected} ->
        {:error, :unexpected_body}
    end
  end

  # By team and metric. Only the players on a team matter, whatever WOM says of others.
  defp totals(participations, teams, metrics) do
    gains =
      for %{"player" => %{"id" => player_id}} = participation <- participations,
          team_id = teams[player_id],
          metric <- metrics,
          do: {{team_id, metric}, Participation.gained(participation, metric)}

    Enum.reduce_while(gains, {:ok, %{}}, fn
      {key, {:ok, gained}}, {:ok, totals} ->
        {:cont, {:ok, Map.update(totals, key, gained, &(&1 + gained))}}

      {_key, {:error, reason}}, _totals ->
        {:halt, {:error, reason}}
    end)
  end

  defp record(event, metrics, totals) do
    for team <- Bingo.list_teams_for_event!(event.id), metric <- metrics do
      Bingo.record_metric_gain!(%{
        event_id: event.id,
        team_id: team.id,
        metric: metric,
        gained: Map.get(totals, {team.id, metric}, 0)
      })
    end

    :ok
  end

  defp teams_by_player(event) do
    for registration <- Bingo.list_accounts_for_event!(event.id, load: [:account, :participant]),
        team_id = registration.participant.team_id,
        into: %{} do
      {registration.account.wom_player_id, team_id}
    end
  end
end
