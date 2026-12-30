defmodule Yabet.Workers.PostTeamWelcomeWorker do
  @moduledoc """
  Posts the first message in a channel created for a team, which explains how to play.

  Notes the message down, so that it is only posted once however often the channel is set
  up, and so that `Yabet.Bingo.TeamChannel.delete/2` can tell nobody has written since.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [period: :infinity, keys: [:team_id], states: :incomplete]

  alias Yabet.Bingo
  alias Yabet.Bingo.TeamChannel
  alias Yabet.Discord.Announcement
  alias Yabet.Discord.Announcer
  alias Yabet.Workers.ChannelJob

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"team_id" => team_id}} = job) do
    with {:ok, %{discord_welcome_message_id: nil} = team} <-
           Bingo.get_team(team_id, load: [:event]),
         true <- TeamChannel.managed?(team) do
      post(job, team)
    else
      _posted_or_gone -> {:cancel, :nothing_to_post}
    end
  end

  defp post(job, team) do
    case Announcer.team_message(team, Announcement.team_welcome(team.event, team)) do
      {:ok, message} ->
        # Not worth failing over: posting it a second time would be worse.
        Bingo.note_team_welcome(team, to_string(message.id))
        :ok

      {:error, reason} ->
        ChannelJob.failed(job, team, reason)
    end
  end
end
