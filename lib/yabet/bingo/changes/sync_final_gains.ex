defmodule Yabet.Bingo.Changes.SyncFinalGains do
  @moduledoc """
  Reads an event's metric gains one last time after it is finished by hand.

  The regular sync leaves a finished event alone, because its WOM competition may
  well still be running and would go on adding gains made after the bingo. Without
  this, whatever was gained since the last sync would be lost.

  WOM only knows what it saw the last time it looked, so it is asked to refresh the
  players first and read once it has had time to. Gains made in those few minutes
  count too, which is the price of not missing the ones before them.
  """

  use Ash.Resource.Change

  alias Yabet.Workers.SyncMetricGainsDispatchWorker
  alias Yabet.Workers.UpdateCompetitionWorker

  # The same head start the cron gives it.
  @seconds_for_wom 600

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, event ->
      sync =
        SyncMetricGainsDispatchWorker.new(%{event_id: event.id}, schedule_in: @seconds_for_wom)

      with {:ok, _job} <- Oban.insert(UpdateCompetitionWorker.new(%{event_id: event.id})),
           {:ok, _job} <- Oban.insert(sync) do
        {:ok, event}
      end
    end)
  end
end
