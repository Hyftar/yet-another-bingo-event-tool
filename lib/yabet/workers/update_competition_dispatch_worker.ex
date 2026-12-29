defmodule Yabet.Workers.UpdateCompetitionDispatchWorker do
  @moduledoc """
  Queues a refresh of the Wise Old Man competition of every event being played.

  One job per event, so that one being refused or retried does not hold up the others.
  Not once an event is over: Wise Old Man refuses to refresh a competition that ended.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Bingo
  alias Yabet.Workers.UpdateCompetitionWorker

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    Bingo.list_running_events!()
    |> Enum.filter(& &1.wom_competition_id)
    |> Enum.each(&Oban.insert!(UpdateCompetitionWorker.new(%{event_id: &1.id})))
  end
end
