defmodule Yabet.Workers.SyncChannelAccessWorker do
  @moduledoc """
  Lets one Discord user into a team's channel, or out of it.

  Which of the two is decided when it runs, by the team they are on by then. So several of
  these for the same player can run in any order, or twice.
  """

  use Oban.Worker, queue: :default, max_attempts: 5

  alias Yabet.Bingo
  alias Yabet.Bingo.TeamChannel
  alias Yabet.Discord.Api
  alias Yabet.Discord.ChannelAccess
  alias Yabet.Discord.Failure
  alias Yabet.Workers.ChannelJob

  @impl Oban.Worker
  def perform(%Oban.Job{args: args} = job) do
    %{"team_id" => team_id, "event_id" => event_id, "discord_user_id" => user_id} = args

    case Bingo.get_team(team_id) do
      {:ok, %{discord_created_channel_id: channel} = team} when is_binary(channel) ->
        participant = Bingo.find_participant!(event_id, user_id)
        member? = match?(%{status: :active, team_id: ^team_id}, participant)

        channel
        |> String.to_integer()
        |> sync(String.to_integer(user_id), member?)
        |> finish(job, team)

      _team_or_channel_gone ->
        {:cancel, :no_channel}
    end
  end

  defp sync(channel_id, user_id, true) do
    Api.put_channel_permission(channel_id, user_id, ChannelAccess.member())
  end

  defp sync(channel_id, user_id, false) do
    with {:error, reason} <- Api.delete_channel_permission(channel_id, user_id) do
      if Failure.gone?(reason), do: :ok, else: {:error, reason}
    end
  end

  defp finish(:ok, _job, _team), do: :ok

  # Nobody has to hear that a channel the team stopped using is gone.
  defp finish({:error, reason}, job, team) do
    if Failure.gone?(reason) and not TeamChannel.managed?(team) do
      {:cancel, :channel_gone}
    else
      ChannelJob.failed(job, team, reason)
    end
  end
end
