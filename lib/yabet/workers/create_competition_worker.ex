defmodule Yabet.Workers.CreateCompetitionWorker do
  @moduledoc """
  Creates the Wise Old Man competition of one event. See `Yabet.Bingo.EventCompetition`.

  Unique while it is on its way, so that asking twice does not make two.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [period: :infinity, keys: [:event_id], states: :incomplete]

  alias Yabet.Bingo.EventCompetition
  alias Yabet.Workers.CompetitionJob
  alias Yabet.Workers.SyncCompetitionWorker

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event_id" => event_id}} = job) do
    case EventCompetition.create(%{id: event_id}, retry?: job.attempt > 1) do
      {:ok, _event} ->
        # For what WOM only takes once it is there, such as a start in the past.
        SyncCompetitionWorker.enqueue(event_id)
        CompetitionJob.succeeded(event_id)

      {:error, reason} when reason in [:has_competition, :event_not_found] ->
        {:cancel, reason}

      {:error, reason} ->
        CompetitionJob.failed(job, reason, :no_group)
    end
  end
end
