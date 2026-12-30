defmodule Yabet.Discord.Announcer do
  @moduledoc """
  Posts an event's announcements into its Discord channel, and those of its teams.

  Every failure here is classified as either worth retrying or not, because the
  callers are Oban workers, and a job that keeps
  retrying something structurally impossible -- an event with no channel
  configured, a bot with no token -- is just noise in the queue.
  """

  alias Yabet.Bingo.Event
  alias Yabet.Bingo.Team
  alias Yabet.Discord.Announcement
  alias Yabet.Discord.Api

  @type error ::
          :discord_disabled | {:missing_channel, Ash.UUID.t() | integer()} | {:discord, term()}

  @doc """
  Announces that registration is open for `event`.

  Returns `{:error, :discord_disabled}` when no bot token is configured, which is
  the normal state in dev and test rather than a fault.
  """
  @spec registration_open(Event.t()) :: {:ok, term()} | {:error, error()}
  def registration_open(%Event{} = event) do
    with {:ok, channel_id} <- channel_id(event) do
      Announcement.registration_open(event)
      |> post(channel_id)
    end
  end

  @doc "Posts an update made by `Yabet.Discord.BoardUpdate`. Fails like `registration_open/1`."
  @spec board_update(Event.t(), map()) :: {:ok, term()} | {:error, error()}
  def board_update(%Event{} = event, message) do
    with {:ok, channel_id} <- channel_id(event), do: post(message, channel_id)
  end

  @doc "Posts to a team's own channel. Fails like `registration_open/1`."
  @spec team_message(Team.t(), map()) :: {:ok, term()} | {:error, error()}
  def team_message(%Team{} = team, message) do
    with {:ok, channel_id} <- channel_id(team), do: post(message, channel_id)
  end

  defp channel_id(%{discord_channel_id: id}) when is_binary(id) and id != "" do
    case Integer.parse(id) do
      {channel_id, ""} -> {:ok, channel_id}
      _not_a_snowflake -> {:error, {:missing_channel, id}}
    end
  end

  defp channel_id(%{id: id}), do: {:error, {:missing_channel, id}}

  # Named `post` rather than `send`, which would clash with the auto-imported
  # `Kernel.send/2`.
  defp post(payload, channel_id) do
    case Api.create_message(channel_id, payload) do
      {:ok, message} -> {:ok, message}
      # Passed through rather than wrapped: "there is no bot" is not a Discord
      # failure and the worker cancels on it instead of retrying.
      {:error, :discord_disabled} -> {:error, :discord_disabled}
      {:error, reason} -> {:error, {:discord, reason}}
    end
  end
end
