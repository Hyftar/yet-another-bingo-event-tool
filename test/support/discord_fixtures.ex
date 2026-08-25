defmodule Yabet.DiscordFixtures do
  @moduledoc """
  Fixtures for the Discord bot.

  Two shapes, for two different jobs. `invocation/1` builds the flattened struct
  the command handlers take, which is what most tests want. `gateway_payload/1`
  builds the raw map Discord actually sends, so `Yabet.Discord.Invocation` can be
  tested against the real thing rather than against our idea of it.
  """

  alias Nostrum.Struct.Interaction
  alias Yabet.Discord.Invocation

  @guild_id "600000000000000000"
  @channel_id "700000000000000000"
  @caller_id "800000000000000000"

  def guild_id, do: @guild_id
  def channel_id, do: @channel_id
  def caller_id, do: @caller_id

  @doc "A flattened invocation. `source` is opaque, so a bare atom will do."
  def invocation(attrs \\ %{}) do
    struct!(
      %Invocation{
        name: "register",
        guild_id: @guild_id,
        channel_id: @channel_id,
        caller_id: @caller_id,
        caller_name: "player",
        locale: "en-US",
        source: :interaction,
        options: %{},
        resolved_users: %{}
      },
      attrs
    )
  end

  @doc "The raw gateway payload for a slash command, cast into nostrum's struct."
  def gateway_interaction(attrs \\ %{}) do
    attrs
    |> gateway_payload()
    |> Interaction.to_struct()
  end

  @doc """
  The raw gateway payload, with atom keys.

  Nostrum decodes gateway frames into atom-keyed maps before casting them, and
  its `to_struct/1` functions read those keys directly -- a string-keyed map
  raises rather than being coerced. So the fixture has to be atom-keyed too, or
  it would be testing a shape that never actually arrives.
  """
  def gateway_payload(attrs \\ %{}) do
    Map.merge(
      %{
        id: "900000000000000000",
        application_id: "100000000000000000",
        type: 2,
        token: "interaction-token",
        version: 1,
        locale: "en-US",
        guild_id: @guild_id,
        channel_id: @channel_id,
        member: %{
          roles: [],
          user: %{
            id: @caller_id,
            username: "player",
            global_name: "Player One",
            discriminator: "0"
          }
        },
        data: %{
          id: "110000000000000000",
          name: "register",
          type: 1,
          options: [%{name: "osrs_username", type: 3, value: "Zezima"}]
        }
      },
      attrs
    )
  end
end
