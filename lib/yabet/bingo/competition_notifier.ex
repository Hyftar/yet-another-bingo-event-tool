defmodule Yabet.Bingo.CompetitionNotifier do
  @moduledoc """
  Has the Wise Old Man competition of an event follow its settings, its teams and the
  accounts on them, if it is one the app created.

  Only queues `Yabet.Workers.SyncCompetitionWorker`, which waits a moment and is unique
  meanwhile, so balancing a whole event comes down to one job. One that gets lost is made
  up for by the cron.
  """

  use Ash.Notifier

  alias Yabet.Bingo.Event
  alias Yabet.Bingo.Team
  alias Yabet.Workers.SyncCompetitionWorker

  require Ash.Query

  # The others are about Discord, or are what the sync itself writes.
  @event_actions [:update, :update_settings, :reopen]
  @team_actions [:create, :update, :rename, :restore, :remove]

  @impl Ash.Notifier
  def notify(%Ash.Notifier.Notification{resource: Event, action: action, data: event}) do
    if action.name in @event_actions, do: follow(event.id), else: :ok
  end

  def notify(%Ash.Notifier.Notification{resource: Team, action: action, data: team}) do
    if action.name in @team_actions, do: follow(team.event_id), else: :ok
  end

  def notify(%Ash.Notifier.Notification{data: %{event_id: event_id}}), do: follow(event_id)

  defp follow(event_id) do
    if Event |> Ash.Query.filter(id == ^event_id and own_competition?) |> Ash.exists?() do
      SyncCompetitionWorker.enqueue(event_id)
    end

    :ok
  end
end
