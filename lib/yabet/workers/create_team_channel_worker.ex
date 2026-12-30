defmodule Yabet.Workers.CreateTeamChannelWorker do
  @moduledoc """
  Creates the Discord channel of one team. See `Yabet.Bingo.TeamChannel`.

  Unique while it is on its way, so that asking twice does not make two.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [period: :infinity, keys: [:team_id], states: :incomplete]

  alias Yabet.Bingo
  alias Yabet.Bingo.TeamChannel
  alias Yabet.Workers.ChannelJob

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"team_id" => team_id}} = job) do
    case Bingo.get_team(team_id, load: [:event]) do
      {:ok, team} -> create(job, team)
      {:error, _not_found} -> {:cancel, :team_not_found}
    end
  end

  defp create(job, team) do
    case TeamChannel.create(team) do
      {:ok, _team} -> :ok
      {:error, reason} when reason in [:has_channel, :missing_server] -> {:cancel, reason}
      {:error, reason} -> ChannelJob.failed(job, team, reason)
    end
  end
end
