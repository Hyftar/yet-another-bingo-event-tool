defmodule Yabet.Workers.RefreshUpcomingPlayersWorker do
  @moduledoc """
  Refreshes the players of events about to be played, once a day.

  Somebody can register weeks before the teams are made, and how much they had been
  playing by then says little about now. Only for events that balance on activity: the
  other measures hardly move in that time.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Bingo
  alias Yabet.Workers.RefreshAccountWorker

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    Bingo.list_events_balancing_on_activity!()
    |> Enum.map(& &1.id)
    |> RefreshAccountWorker.enqueue_events()

    :ok
  end
end
