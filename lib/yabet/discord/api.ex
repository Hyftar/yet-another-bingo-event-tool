defmodule Yabet.Discord.Api do
  @moduledoc """
  Every call the bot makes to Discord, behind one behaviour.

  Nostrum only exists as a running system when a bot token is configured, which
  is never the case in test and rarely the case in dev. Routing calls through
  here is what lets the command handlers be driven end to end against
  `Yabet.Discord.Api.Stub`, and it keeps `Nostrum.*` confined to a single
  adapter module instead of spreading through the handlers.

  The adapter is chosen at runtime:

      config :yabet, Yabet.Discord.Api, adapter: Yabet.Discord.Api.Stub

  """

  @typedoc "A Discord snowflake, as the gateway hands them over."
  @type snowflake :: integer()

  @typedoc """
  The raw gateway interaction.

  Opaque to everything but the adapter: `Yabet.Discord.Invocation` carries it
  along purely so a response can be addressed back to the right interaction.
  """
  @type source :: term()

  @callback create_message(snowflake(), map()) :: {:ok, term()} | {:error, term()}
  @callback create_channel(snowflake(), map()) ::
              {:ok, %{:id => snowflake(), optional(any()) => any()}} | {:error, term()}
  @callback get_channel(snowflake()) ::
              {:ok, %{:last_message_id => snowflake() | nil, optional(any()) => any()}}
              | {:error, term()}
  @callback delete_channel(snowflake()) :: :ok | {:error, term()}
  @callback put_channel_permission(snowflake(), snowflake(), map()) :: :ok | {:error, term()}
  @callback delete_channel_permission(snowflake(), snowflake()) :: :ok | {:error, term()}
  @callback bot_user_id() :: {:ok, snowflake()} | {:error, term()}
  @callback create_interaction_response(source(), map()) :: :ok | {:error, term()}
  @callback edit_interaction_response(source(), map()) :: {:ok, term()} | {:error, term()}
  @callback bulk_overwrite_guild_commands(snowflake(), [map()]) ::
              {:ok, term()} | {:error, term()}
  @callback member_permissions(source()) :: {:ok, [atom()]} | {:error, term()}

  @spec create_message(snowflake(), map()) :: {:ok, term()} | {:error, term()}
  def create_message(channel_id, payload), do: adapter().create_message(channel_id, payload)

  @doc "Creates a channel in a server. Takes what Discord's own endpoint does."
  @spec create_channel(snowflake(), map()) :: {:ok, map()} | {:error, term()}
  def create_channel(guild_id, channel), do: adapter().create_channel(guild_id, channel)

  @spec get_channel(snowflake()) :: {:ok, map()} | {:error, term()}
  def get_channel(channel_id), do: adapter().get_channel(channel_id)

  @spec delete_channel(snowflake()) :: :ok | {:error, term()}
  def delete_channel(channel_id), do: adapter().delete_channel(channel_id)

  @doc "Sets what one member or role may do in a channel, replacing what was set for them."
  @spec put_channel_permission(snowflake(), snowflake(), map()) :: :ok | {:error, term()}
  def put_channel_permission(channel_id, target_id, permission),
    do: adapter().put_channel_permission(channel_id, target_id, permission)

  @spec delete_channel_permission(snowflake(), snowflake()) :: :ok | {:error, term()}
  def delete_channel_permission(channel_id, target_id),
    do: adapter().delete_channel_permission(channel_id, target_id)

  @doc "The bot's own user, which has to let itself into a private channel."
  @spec bot_user_id() :: {:ok, snowflake()} | {:error, term()}
  def bot_user_id, do: adapter().bot_user_id()

  @spec create_interaction_response(source(), map()) :: :ok | {:error, term()}
  def create_interaction_response(source, response),
    do: adapter().create_interaction_response(source, response)

  @spec edit_interaction_response(source(), map()) :: {:ok, term()} | {:error, term()}
  def edit_interaction_response(source, response),
    do: adapter().edit_interaction_response(source, response)

  @spec bulk_overwrite_guild_commands(snowflake(), [map()]) :: {:ok, term()} | {:error, term()}
  def bulk_overwrite_guild_commands(guild_id, commands),
    do: adapter().bulk_overwrite_guild_commands(guild_id, commands)

  @doc """
  The permissions the invoking member holds in the guild the command came from.

  Returns the resolved list, so `:administrator` and guild ownership already
  count as holding everything; see `Nostrum.Struct.Guild.Member.guild_permissions/2`.
  """
  @spec member_permissions(source()) :: {:ok, [atom()]} | {:error, term()}
  def member_permissions(source), do: adapter().member_permissions(source)

  defp adapter do
    :yabet
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:adapter, Yabet.Discord.Api.Nostrum)
  end
end
