defmodule Yabet.Workers.PostTeamBoardUpdateWorker do
  @moduledoc """
  Posts one team's board to its own Discord channel, as it is right now.

  The counterpart of `Yabet.Workers.PostBoardUpdateWorker`, which has the reasons for how
  long it is unique.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [
      period: {23, :hours},
      keys: [:team_id, :key],
      states: :all
    ]

  alias Yabet.Bingo
  alias Yabet.Bingo.BoardImage
  alias Yabet.Bingo.Scoreboard
  alias Yabet.Discord.Announcer
  alias Yabet.Discord.BoardUpdate
  alias Yabet.Discord.Failure

  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(10)

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"team_id" => team_id, "day" => day}}) do
    with {:ok, team} <- team(team_id),
         {:ok, scoreboard} <- scoreboard(team.event) do
      post(team, day(day), scoreboard)
    else
      {:error, reason} -> {:cancel, reason}
    end
  end

  defp day("final"), do: :final
  defp day(day), do: day

  defp team(id) do
    case Bingo.get_team(id, load: [:event]) do
      {:ok, %{board_updates: false}} ->
        {:error, :turned_off}

      {:ok, %{event: %{status: status}}} when status in [:draft, :finished] ->
        {:error, :not_running}

      {:ok, team} ->
        {:ok, team}

      {:error, _not_found} ->
        {:error, :team_not_found}
    end
  end

  defp scoreboard(event) do
    case Scoreboard.build(event.id) do
      nil -> {:error, :no_board}
      scoreboard -> {:ok, scoreboard}
    end
  end

  defp post(team, day, scoreboard) do
    squares = BoardImage.squares(scoreboard)
    standing = scoreboard |> Scoreboard.standings() |> Enum.find(&(&1.team.id == team.id))
    entry = %{standing: standing, image: BoardImage.render(scoreboard, team.id, squares)}
    message = BoardUpdate.build_for_team(team.event, day, length(scoreboard.board.tiles), entry)

    case Announcer.team_message(team, message) do
      {:ok, _message} ->
        :ok

      {:error, {:missing_channel, _id} = reason} ->
        {:cancel, reason}

      {:error, reason} ->
        if Failure.temporary?(reason), do: {:error, reason}, else: {:cancel, reason}
    end
  end
end
