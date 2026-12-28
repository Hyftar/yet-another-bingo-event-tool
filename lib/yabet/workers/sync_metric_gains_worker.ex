defmodule Yabet.Workers.SyncMetricGainsWorker do
  @moduledoc """
  Records what each team has gained in one metric, from the event's WOM competition.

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
  alias Yabet.WOM.Competitions

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event_id" => event_id, "metric" => metric}}) do
    case Bingo.get_event(event_id) do
      {:ok, %{wom_competition_id: nil}} -> {:cancel, :no_competition}
      {:ok, event} -> sync(event, metric)
      {:error, _not_found} -> {:cancel, {:event_not_found, event_id}}
    end
  end

  defp sync(event, metric) do
    case Competitions.details(event.wom_competition_id, metric: metric) do
      {:ok, %{"participations" => participations}} ->
        record(event, metric, gains_by_player(participations))

      # WOM has no such competition, or will not serve it for this metric.
      {:error, {reason, _message}} when reason in [:bad_request, :not_found] ->
        {:cancel, {reason, metric}}

      {:error, reason} ->
        {:error, reason}

      {:ok, _unexpected} ->
        {:error, :unexpected_body}
    end
  end

  defp gains_by_player(participations) do
    Map.new(participations, fn participation ->
      {participation["player"]["id"], participation["progress"]["gained"] || 0}
    end)
  end

  defp record(event, metric, gains) do
    teams = teams_by_player(event)

    totals =
      Enum.reduce(gains, %{}, fn {player_id, gained}, totals ->
        case teams do
          %{^player_id => team_id} -> Map.update(totals, team_id, gained, &(&1 + gained))
          _not_on_a_team -> totals
        end
      end)

    event.id
    |> Bingo.list_teams_for_event!()
    |> Enum.each(fn team ->
      Bingo.record_metric_gain!(%{
        event_id: event.id,
        team_id: team.id,
        metric: metric,
        gained: Map.get(totals, team.id, 0)
      })
    end)
  end

  defp teams_by_player(event) do
    for registration <- Bingo.list_accounts_for_event!(event.id, load: [:account, :participant]),
        team_id = registration.participant.team_id,
        into: %{} do
      {registration.account.wom_player_id, team_id}
    end
  end
end
