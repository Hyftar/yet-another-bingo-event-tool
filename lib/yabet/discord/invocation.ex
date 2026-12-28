defmodule Yabet.Discord.Invocation do
  @moduledoc """
  One slash command, flattened into the few things a handler actually needs.

  The gateway struct is awkward to work with directly: options arrive as a
  positional list, the invoking user is split across `member` and `user`, and the
  users named by a `USER` option live in a separate `resolved` map keyed by id.
  Reducing all of that once, here, is what lets `Yabet.Discord.Commands.Register`
  be a function of plain data, and lets a test build an invocation by hand
  instead of assembling a gateway payload.

  Snowflakes come out as strings, matching how they are stored
  (`Yabet.Bingo.Participant.discord_user_id`) and avoiding the precision loss a
  64-bit id suffers anywhere near JSON. `source` keeps the original struct so a
  response can be addressed back to the right interaction; nothing but
  `Yabet.Discord.Api` should look at it.
  """

  alias Nostrum.Struct.ApplicationCommandInteractionData, as: Data
  alias Nostrum.Struct.ApplicationCommandInteractionDataOption, as: Option
  alias Nostrum.Struct.Interaction
  alias Nostrum.Struct.User

  import Yabet.Utils.Wrap

  @enforce_keys [:name]
  defstruct [
    :name,
    :guild_id,
    :channel_id,
    :caller_id,
    :caller_name,
    :locale,
    :source,
    options: %{},
    resolved_users: %{},
    resolved_attachments: %{}
  ]

  @type attachment :: %{url: String.t(), size: non_neg_integer() | nil}

  @type t :: %__MODULE__{
          name: String.t(),
          guild_id: String.t() | nil,
          channel_id: String.t() | nil,
          caller_id: String.t() | nil,
          caller_name: String.t() | nil,
          locale: String.t() | nil,
          source: term(),
          options: %{optional(String.t()) => term()},
          resolved_users: %{optional(String.t()) => String.t()},
          resolved_attachments: %{optional(String.t()) => attachment()}
        }

  @doc "Flattens a gateway interaction. Returns `:error` for anything that is not a slash command."
  @spec from_gateway(Interaction.t()) :: {:ok, t()} | :error
  def from_gateway(%Interaction{data: %Data{name: name}} = interaction) when is_binary(name) do
    %__MODULE__{
      name: name,
      guild_id: snowflake(interaction.guild_id),
      channel_id: snowflake(interaction.channel_id),
      caller_id: snowflake(caller(interaction, :id)),
      caller_name: caller_name(interaction),
      locale: interaction.locale,
      source: interaction,
      options: options(interaction.data.options),
      resolved_users: resolved_users(interaction.data.resolved),
      resolved_attachments: resolved_attachments(interaction.data.resolved)
    }
    |> wrap(:ok)
  end

  def from_gateway(%Interaction{}), do: :error

  @doc "The raw value of an option, or `nil` when it was not supplied."
  @spec option(t(), String.t()) :: term()
  def option(%__MODULE__{options: options}, name), do: Map.get(options, name)

  @doc """
  A `USER` option as `{id, display_name}`, or `nil` when it was not supplied.

  The name is whatever Discord resolved alongside the id and is only ever used
  for display; the id is what identifies the participant.
  """
  @spec user_option(t(), String.t()) :: {String.t(), String.t() | nil} | nil
  def user_option(%__MODULE__{} = invocation, name) do
    case option(invocation, name) do
      nil -> nil
      value -> {snowflake(value), Map.get(invocation.resolved_users, snowflake(value))}
    end
  end

  @doc "An `ATTACHMENT` option's file, or `nil` when it was not supplied."
  @spec attachment_option(t(), String.t()) :: attachment() | nil
  def attachment_option(%__MODULE__{} = invocation, name) do
    Map.get(invocation.resolved_attachments, snowflake(option(invocation, name)))
  end

  defp caller(%Interaction{user: %User{} = user}, field), do: Map.get(user, field)
  defp caller(%Interaction{}, _field), do: nil

  # `global_name` is the display name Discord has been moving everyone to;
  # `username` is the older handle and is still what bots without it see.
  defp caller_name(%Interaction{user: %User{global_name: name}}) when is_binary(name), do: name
  defp caller_name(%Interaction{user: %User{username: name}}) when is_binary(name), do: name
  defp caller_name(%Interaction{}), do: nil

  defp options(nil), do: %{}

  defp options(options) when is_list(options) do
    Map.new(options, fn %Option{name: name, value: value} -> {name, value} end)
  end

  defp resolved_users(%{users: users}) when is_map(users) do
    Map.new(users, fn {id, user} -> {snowflake(id), user.global_name || user.username} end)
  end

  defp resolved_users(_none), do: %{}

  defp resolved_attachments(%{attachments: attachments}) when is_map(attachments) do
    Map.new(attachments, fn {id, attachment} ->
      {snowflake(id), %{url: attachment.url, size: attachment.size}}
    end)
  end

  defp resolved_attachments(_none), do: %{}

  defp snowflake(nil), do: nil
  defp snowflake(id), do: to_string(id)
end
