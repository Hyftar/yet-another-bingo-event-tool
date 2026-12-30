defmodule Yabet.Workers.SyncCompetitionWorker do
  @moduledoc """
  Brings the Wise Old Man competition of one event in line with it. See
  `Yabet.Bingo.EventCompetition.sync/2`.

  Waits a moment, and is unique until it starts: whatever changes in that time is one
  request, and whatever changes after that gets a job of its own.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [period: :infinity, keys: [:event_id], states: :scheduled]

  alias Yabet.Bingo.EventCompetition
  alias Yabet.Workers.CompetitionJob

  @settles_after 15

  @spec enqueue(Ash.UUID.t()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(event_id) do
    %{event_id: event_id} |> new(schedule_in: @settles_after) |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event_id" => event_id}} = job) do
    case EventCompetition.sync(%{id: event_id}) do
      :ok -> CompetitionJob.succeeded(event_id)
      {:error, reason} when reason in [:not_ours, :over, :event_not_found] -> {:cancel, reason}
      {:error, reason} -> CompetitionJob.failed(job, reason, :gone)
    end
  end
end
