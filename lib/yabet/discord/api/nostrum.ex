defmodule Yabet.Discord.Api.Nostrum do
  @moduledoc """
  The real `Yabet.Discord.Api`, talking to Discord through nostrum.

  This is the only module in the application that names `Nostrum.*`, apart from
  `Yabet.Discord.Invocation`, which has to understand the gateway struct in order
  to flatten it.

  Every call is guarded by `Yabet.Discord.enabled?/0`. With no bot token nostrum
  is never started, and calling into a supervision tree that does not exist gives
  an exit rather than an error -- so the guard turns "there is no bot" into
  `{:error, :discord_disabled}`, which callers can decide what to do about.
  """

  @behaviour Yabet.Discord.Api

  alias Nostrum.Api.ApplicationCommand
  alias Nostrum.Api.Channel
  alias Nostrum.Api.Interaction, as: InteractionApi
  alias Nostrum.Api.Message
  alias Nostrum.Cache.GuildCache
  alias Nostrum.Cache.Me
  alias Nostrum.Struct.Guild.Member
  alias Nostrum.Struct.Interaction

  @impl Yabet.Discord.Api
  def create_message(channel_id, payload) do
    connected(fn -> Message.create(channel_id, payload) end)
  end

  @impl Yabet.Discord.Api
  def create_channel(guild_id, channel) do
    connected(fn -> Channel.create(guild_id, channel) end)
  end

  @impl Yabet.Discord.Api
  def get_channel(channel_id) do
    connected(fn -> Channel.get(channel_id) end)
  end

  @impl Yabet.Discord.Api
  def delete_channel(channel_id) do
    connected(fn -> done(Channel.delete(channel_id)) end)
  end

  @impl Yabet.Discord.Api
  def put_channel_permission(channel_id, target_id, permission) do
    connected(fn -> done(Channel.edit_permissions(channel_id, target_id, permission)) end)
  end

  @impl Yabet.Discord.Api
  def delete_channel_permission(channel_id, target_id) do
    connected(fn -> done(Channel.delete_permissions(channel_id, target_id)) end)
  end

  @impl Yabet.Discord.Api
  def bot_user_id do
    connected(fn ->
      case Me.get() do
        %{id: id} -> {:ok, id}
        nil -> {:error, :not_ready}
      end
    end)
  end

  @impl Yabet.Discord.Api
  def create_interaction_response(%Interaction{} = interaction, response) do
    connected(fn -> done(InteractionApi.create_response(interaction, response)) end)
  end

  @impl Yabet.Discord.Api
  def edit_interaction_response(%Interaction{} = interaction, response) do
    connected(fn -> InteractionApi.edit_response(interaction, response) end)
  end

  @impl Yabet.Discord.Api
  def bulk_overwrite_guild_commands(guild_id, commands) do
    connected(fn -> ApplicationCommand.bulk_overwrite_guild_commands(guild_id, commands) end)
  end

  @impl Yabet.Discord.Api
  def member_permissions(%Interaction{guild_id: nil}), do: {:error, :not_in_guild}

  def member_permissions(%Interaction{guild_id: guild_id, member: %Member{} = member}) do
    # Read from the cache rather than the REST API: the `:guilds` intent keeps
    # roles and their permission bitsets current, and a slash command has three
    # seconds to be acknowledged.
    connected(fn ->
      case GuildCache.get(guild_id) do
        {:ok, guild} -> {:ok, Member.guild_permissions(member, guild)}
        _uncached -> {:error, {:guild_not_cached, guild_id}}
      end
    end)
  end

  def member_permissions(%Interaction{}), do: {:error, :no_member}

  # Nostrum answers calls that return nothing with a bare `{:ok}`, which is not a shape
  # anything else in the codebase returns.
  defp done({:ok}), do: :ok
  defp done({:ok, _body}), do: :ok
  defp done({:error, reason}), do: {:error, reason}

  defp connected(call) do
    if Yabet.Discord.enabled?(), do: call.(), else: {:error, :discord_disabled}
  end
end
