defmodule Yabet.Discord.BoardUpdate do
  @moduledoc """
  Builds a board update: an embed per team with a picture of its board, or only that of
  one team for its own channel.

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

  @doc "The update a team gets in its own channel, which shows its board alone."
  @spec build_for_team(Yabet.Bingo.Event.t(), pos_integer() | :final, pos_integer(), entry()) ::
          map()
  def build_for_team(event, day, tile_count, entry) do
    page = url(~p"/boards/#{event.id}?#{[team: entry.standing.team.id]}")

    %{
      content: team_headline(event, day),
      allowed_mentions: :none,
      embeds: [%{embed(entry, tile_count, page) | url: page}],
      files: [%{name: file(entry), body: entry.image}]
    }
  end

  defp team_headline(event, :final) do
    dgettext("discord", "**%{event}** is over. This is how your board ended up:",
      event: event.name
    )
  end

  defp team_headline(event, day), do: headline(event, day)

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
