defmodule Yabet.Workers.BoardUpdateDispatchWorker do
  @moduledoc """
  Queues the board updates that have come due, for the events that want them.

  Those for all teams go to the event's announcement channel, and those for one team to
  the channel it has to itself, each on a schedule of its own.

  Runs every minute, since a schedule can name any of them, and finds the same update due
  for an hour. That `Yabet.Workers.PostBoardUpdateWorker` and
  `Yabet.Workers.PostTeamBoardUpdateWorker` are unique is what makes it go out once.
  """

  use Oban.Worker, queue: :default, max_attempts: 1

  alias Yabet.Bingo
  alias Yabet.Bingo.BoardUpdateSchedule
  alias Yabet.Discord.BoardUpdate
  alias Yabet.Workers.PostBoardUpdateWorker
  alias Yabet.Workers.PostTeamBoardUpdateWorker

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    now = DateTime.utc_now()
    dispatch_events(now)
    dispatch_teams(now)
    :ok
  end

  defp dispatch_events(now) do
    for event <- Bingo.list_events_with_board_updates!(load: [:team_count]),
        update = BoardUpdateSchedule.due(event, now),
        page <- pages(event) do
      %{event_id: event.id, day: update.day, key: update.key, page: page}
      |> PostBoardUpdateWorker.new()
      |> Oban.insert!()
    end
  end

  defp dispatch_teams(now) do
    for event <- Bingo.list_events_with_team_board_updates!(load: [:teams]),
        %{board_updates: true, discord_channel_id: channel} = team when is_binary(channel) <-
          event.teams,
        update = event |> BoardUpdateSchedule.for_team(team) |> BoardUpdateSchedule.due(now) do
      %{team_id: team.id, day: update.day, key: update.key}
      |> PostTeamBoardUpdateWorker.new()
      |> Oban.insert!()
    end
  end

  defp pages(%{team_count: 0}), do: []
  defp pages(%{team_count: count}), do: 0..div(count - 1, BoardUpdate.teams_per_message())
end
