defmodule Yabet.Workers.PostBoardUpdateWorker do
  @moduledoc """
  Posts an event's boards to its Discord channel, as they are right now.

  Queued by `Yabet.Workers.BoardUpdateDispatchWorker`, one job per message. `day` and
  `key` say which update it is, as `Yabet.Bingo.BoardUpdateSchedule` has it. It stops at whatever a retry would not change.

  Unique for most of a day rather than for good: changing the start by minutes must not
  repeat today's update, but moving the event to next week starts the count over.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [
      period: {23, :hours},
      keys: [:event_id, :key, :page],
      states: :all
    ]

  alias Yabet.Bingo
  alias Yabet.Bingo.BoardImage
  alias Yabet.Bingo.Scoreboard
  alias Yabet.Discord.Announcer
  alias Yabet.Discord.BoardUpdate

  # Well before Lifeline takes the job for abandoned and starts it a second time.
  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(10)

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event_id" => event_id, "day" => day, "page" => page}}) do
    with {:ok, event} <- event(event_id),
         {:ok, scoreboard} <- scoreboard(event),
         [_ | _] = teams <- teams(scoreboard, page) do
      post(event, day(day), scoreboard, teams)
    else
      [] -> {:cancel, :no_teams}
      {:error, reason} -> {:cancel, reason}
    end
  end

  defp day("final"), do: :final
  defp day(day), do: day

  defp event(id) do
    case Bingo.get_event(id) do
      {:ok, %{board_updates: false}} -> {:error, :turned_off}
      {:ok, %{status: status}} when status in [:draft, :finished] -> {:error, :not_running}
      {:ok, event} -> {:ok, event}
      {:error, _not_found} -> {:error, :event_not_found}
    end
  end

  defp scoreboard(event) do
    case Scoreboard.build(event.id) do
      nil -> {:error, :no_board}
      scoreboard -> {:ok, scoreboard}
    end
  end

  # Split up by name, because the ranking can change between one page and the next.
  defp teams(scoreboard, page) do
    scoreboard.teams
    |> Enum.chunk_every(BoardUpdate.teams_per_message())
    |> Enum.at(page, [])
    |> Enum.map(& &1.id)
  end

  defp post(event, day, scoreboard, teams) do
    squares = BoardImage.squares(scoreboard)

    entries =
      for standing <- Scoreboard.standings(scoreboard), standing.team.id in teams do
        %{standing: standing, image: BoardImage.render(scoreboard, standing.team.id, squares)}
      end

    message = BoardUpdate.build(event, day, length(scoreboard.board.tiles), entries)

    case Announcer.board_update(event, message) do
      {:ok, _message} -> :ok
      {:error, :discord_disabled} -> {:cancel, :discord_disabled}
      {:error, {:missing_channel, _id} = reason} -> {:cancel, reason}
      {:error, reason} -> {:error, reason}
    end
  end
end
