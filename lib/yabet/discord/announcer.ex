defmodule Yabet.Discord.Announcer do
  @moduledoc """
  Posts an event's announcements into its Discord channel.

  Every failure here is classified as either worth retrying or not, because the
  caller is `Yabet.Workers.AnnounceRegistrationWorker` and an Oban job that keeps
  retrying something structurally impossible -- an event with no channel
  configured, a bot with no token -- is just noise in the queue.
  """

  alias Yabet.Bingo.Event
  alias Yabet.Discord.Announcement
  alias Yabet.Discord.Api

  @type error :: :discord_disabled | {:missing_channel, Ash.UUID.t()} | {:discord, term()}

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

  defp channel_id(%Event{discord_channel_id: id}) when is_binary(id) and id != "" do
    case Integer.parse(id) do
      {channel_id, ""} -> {:ok, channel_id}
      _not_a_snowflake -> {:error, {:missing_channel, id}}
    end
  end

  defp channel_id(%Event{id: id}), do: {:error, {:missing_channel, id}}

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
