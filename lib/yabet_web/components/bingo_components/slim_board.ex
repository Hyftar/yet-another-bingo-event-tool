defmodule YabetWeb.BingoComponents.SlimBoard do
  @moduledoc """
  A team's board as nothing but a small picture per tile.

  The border says how far along the tile is: red for nothing yet, orange for some
  progress and green for done. What does not fit is in each tile's tooltip, which is
  also what a screen reader gets instead of the colours.

  Red, orange and green rather than the theme's error, warning and success: those are
  only what they are called, and success is teal. `Yabet.Bingo.BoardImage` draws the
  same board for Discord.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Bingo.Scoreboard
  alias Yabet.Bingo.TileImage
  alias Yabet.Osrs.Wiki

  attr :scoreboard, Scoreboard, required: true
  attr :team_id, :integer, default: nil, doc: "without one, nothing is done yet"
  attr :rest, :global

  def slim_board(assigns) do
    ~H"""
    <ul class={["grid w-fit gap-1", columns(@scoreboard.board.size)]} {@rest}>
      <li
        :for={tile <- @scoreboard.board.tiles}
        :key={tile.id}
        data-progress={progress(@scoreboard, @team_id, tile)}
        title={describe(tile, progress(@scoreboard, @team_id, tile))}
        class={[
          "aspect-square rounded-field border-2 bg-base-200 p-1 dark:bg-base-content/12",
          border(progress(@scoreboard, @team_id, tile))
        ]}
      >
        <img
          :if={file = TileImage.file(tile)}
          src={Wiki.image_url(file)}
          alt=""
          class="size-full object-contain [image-rendering:pixelated]"
        />
        <span class="sr-only">{describe(tile, progress(@scoreboard, @team_id, tile))}</span>
      </li>
    </ul>
    """
  end

  defp progress(_scoreboard, nil, _tile), do: :none
  defp progress(scoreboard, team_id, tile), do: Scoreboard.progress(scoreboard, team_id, tile.id)

  defp describe(tile, :none), do: dgettext("boards", "%{tile}: no progress", tile: name(tile))
  defp describe(tile, :started), do: dgettext("boards", "%{tile}: in progress", tile: name(tile))
  defp describe(tile, :done), do: dgettext("boards", "%{tile}: completed", tile: name(tile))

  defp name(%{name: nil}), do: dgettext("boards", "Untitled tile")
  defp name(%{name: name}), do: name

  defp border(:none), do: "border-red-500"
  defp border(:started), do: "border-orange-500"
  defp border(:done), do: "border-green-500"

  # Spelled out, because Tailwind only ships classes it can find in the source. The
  # widths are fixed so that nothing around a board can squeeze its tiles together,
  # and the largest board gets smaller ones to fit a narrow phone.
  defp columns(3), do: "grid-cols-[repeat(3,3rem)]"
  defp columns(4), do: "grid-cols-[repeat(4,3rem)]"
  defp columns(5), do: "grid-cols-[repeat(5,3rem)]"
  defp columns(6), do: "grid-cols-[repeat(6,2.75rem)]"
end
