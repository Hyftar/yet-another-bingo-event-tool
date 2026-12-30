defmodule Yabet.Workers.SyncCompetitionsDispatchWorker do
  @moduledoc """
  Queues a sync of every Wise Old Man competition the app created, until its event is over.

  For what no change to the event announces: that it has started, which is when the
  metrics on its board may be shown, and players who turn out to have been renamed.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Bingo
  alias Yabet.Workers.SyncCompetitionWorker

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    Enum.each(Bingo.list_events_with_own_competition!(), &SyncCompetitionWorker.enqueue(&1.id))
  end
end
