defmodule Yabet.Workers.BoardUpdateDispatchWorker do
  @moduledoc """
  Queues the board updates that have come due, for the events that want them.

  Runs every minute, since a schedule can name any of them, and finds the same update due for an hour. That
  `Yabet.Workers.PostBoardUpdateWorker` is unique is what makes it go out once.
  """

  use Oban.Worker, queue: :default, max_attempts: 1

  alias Yabet.Bingo
  alias Yabet.Bingo.BoardUpdateSchedule
  alias Yabet.Discord.BoardUpdate
  alias Yabet.Workers.PostBoardUpdateWorker

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    now = DateTime.utc_now()

    for event <- Bingo.list_events_with_board_updates!(load: [:team_count]),
        update = BoardUpdateSchedule.due(event, now),
        page <- pages(event) do
      %{event_id: event.id, day: update.day, key: update.key, page: page}
      |> PostBoardUpdateWorker.new()
      |> Oban.insert!()
    end

    :ok
  end

  defp pages(%{team_count: 0}), do: []
  defp pages(%{team_count: count}), do: 0..div(count - 1, BoardUpdate.teams_per_message())
end
