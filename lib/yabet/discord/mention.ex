defmodule Yabet.Discord.Mention do
  @moduledoc """
  Builds Discord mention markup out of raw snowflakes.

  Ids reach us as integers from the gateway and as strings from the database
  (`Yabet.Bingo.Participant.discord_user_id`), and both render the same way, so
  this takes either rather than making every caller convert.
  """

  @spec user(String.t() | integer()) :: String.t()
  def user(id), do: "<@#{id}>"

  @spec channel(String.t() | integer()) :: String.t()
  def channel(id), do: "<##{id}>"
end
