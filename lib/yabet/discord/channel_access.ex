defmodule Yabet.Discord.ChannelAccess do
  @moduledoc """
  Who can see a private channel, as the permission overwrites Discord takes.

  The bot can only hand out permissions it holds itself, so these are kept to what it
  needs anyway. See the README for the list.
  """

  import Bitwise

  @view_channel 1 <<< 10
  @send_messages 1 <<< 11
  @embed_links 1 <<< 14
  @attach_files 1 <<< 15
  @read_message_history 1 <<< 16

  @member @view_channel ||| @send_messages ||| @attach_files ||| @read_message_history

  @role_target 0
  @member_target 1

  @doc "Keeps everybody out but the bot. The role everybody has goes by the server's own id."
  @spec private(integer(), integer()) :: [map()]
  def private(guild_id, bot_id) do
    [
      %{id: guild_id, type: @role_target, allow: "0", deny: to_string(@view_channel)},
      Map.put(allow(@member ||| @embed_links), :id, bot_id)
    ]
  end

  @doc "Lets a member in."
  @spec member() :: map()
  def member, do: allow(@member)

  defp allow(permissions) do
    %{type: @member_target, allow: to_string(permissions), deny: "0"}
  end
end
