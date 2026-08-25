defmodule Yabet.Discord.Timestamp do
  @moduledoc """
  Renders a `DateTime` as a Discord dynamic timestamp.

  `<t:1755304200:F>` is displayed by every client in the reader's own timezone
  and language. That matters here: a clan is spread across timezones, and any
  date we format ourselves would have to pick one of them and be wrong for
  everybody else.

  The styles mirror Discord's own.
  """

  @styles %{
    short_time: "t",
    long_time: "T",
    short_date: "d",
    long_date: "D",
    short: "f",
    long: "F",
    relative: "R"
  }

  @doc """
  ## Examples

      iex> Yabet.Discord.Timestamp.format(~U[2026-08-16 00:30:00Z])
      "<t:1786926600:F>"

      iex> Yabet.Discord.Timestamp.format(~U[2026-08-16 00:30:00Z], :relative)
      "<t:1786926600:R>"

  """
  @spec format(DateTime.t(), atom()) :: String.t()
  def format(at, style \\ :long)

  def format(%DateTime{} = at, style) when is_map_key(@styles, style) do
    "<t:#{DateTime.to_unix(at)}:#{Map.fetch!(@styles, style)}>"
  end
end
