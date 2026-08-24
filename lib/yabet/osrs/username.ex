defmodule Yabet.Osrs.Username do
  @moduledoc """
  Normalizes RuneScape names to the one form everything compares against.

  WOM stores usernames lowercased and space separated, while the game, Discord
  and screenshots all use underscores and arbitrary casing interchangeably.
  Comparing normalized forms is what makes "Lynx_Titan", "lynx titan" and
  "Lynx Titan" the same account.

  This also makes WOM's capitalization-only renames harmless: they are real name
  changes and do produce a new interval in `Yabet.Osrs.AccountName`, but both
  intervals normalize to the same username, so matching never cares which one a
  submission fell in.
  """

  @doc """
  Lowercases, collapses underscores to spaces and trims.

      iex> Yabet.Osrs.Username.normalize("Lynx_Titan")
      "lynx titan"

      iex> Yabet.Osrs.Username.normalize("  ZEZIMA ")
      "zezima"
  """
  @spec normalize(String.t()) :: String.t()
  def normalize(username) when is_binary(username) do
    username
    |> String.replace("_", " ")
    |> String.trim()
    |> String.downcase()
  end
end
