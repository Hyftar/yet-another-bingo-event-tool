defmodule Yabet.Discord.BoardUpdate do
  @moduledoc """
  Builds a board update: an embed per team with a picture of its board.

  Pure, like `Yabet.Discord.Announcement`. `Yabet.Discord.Announcer` sends it.
  """

  use Gettext, backend: YabetWeb.Gettext

  use Phoenix.VerifiedRoutes,
    endpoint: YabetWeb.Endpoint,
    router: YabetWeb.Router,
    statics: YabetWeb.static_paths()

  @colour 0xFF6900

  @typedoc "A standing from `Yabet.Bingo.Scoreboard`, along with the board as a PNG."
  @type entry :: %{standing: Yabet.Bingo.Scoreboard.standing(), image: binary()}

  @doc "How many teams fit in a message, which is how many embeds Discord allows."
  @spec teams_per_message() :: pos_integer()
  def teams_per_message, do: 10

  @spec build(Yabet.Bingo.Event.t(), pos_integer() | :final, pos_integer(), [entry()]) :: map()
  def build(event, day, tile_count, entries) do
    page = url(~p"/boards/#{event.id}")

    %{
      content: headline(event, day) <> "\n<" <> page <> ">",
      allowed_mentions: :none,
      embeds: Enum.map(entries, &embed(&1, tile_count, page)),
      files: Enum.map(entries, &%{name: file(&1), body: &1.image})
    }
  end

  defp headline(event, :final) do
    dgettext("discord", "**%{event}** is over. This is how the boards ended up:",
      event: event.name
    )
  end

  defp headline(event, day) do
    dgettext("discord", "**%{event}**, day %{day}:", event: event.name, day: day)
  end

  # Each needs a link of its own: Discord folds embeds that share one together.
  defp embed(%{standing: standing} = entry, tile_count, page) do
    %{
      title: standing.team.team_name,
      url: "#{page}#board-#{standing.team.id}",
      description: score(standing, tile_count),
      color: @colour,
      image: %{url: "attachment://" <> file(entry)}
    }
  end

  defp score(standing, tile_count) do
    dngettext(
      "discord",
      "%{done} of %{total} tiles, %{count} point",
      "%{done} of %{total} tiles, %{count} points",
      standing.points,
      done: standing.tiles,
      total: tile_count
    )
  end

  defp file(%{standing: %{team: team}}), do: "board-#{team.id}.png"
end
