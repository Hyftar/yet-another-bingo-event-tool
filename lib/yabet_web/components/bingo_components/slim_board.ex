defmodule YabetWeb.BingoComponents.SlimBoard do
  @moduledoc """
  A team's board as nothing but a small picture per tile.

  The border says how far along the tile is: red for nothing yet, orange for some
  progress and green for done. What does not fit is in each tile's tooltip, which is
  also what a screen reader gets instead of the colours.

  Picking a tile sends `open-tile`.

  Red, orange and green rather than the theme's error, warning and success: those are
  only what they are called, and success is teal. `Yabet.Bingo.BoardImage` draws the
  same board for Discord.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.ItemImage, only: [item_image: 1]

  alias Phoenix.LiveView.JS
  alias Yabet.Bingo.Scoreboard
  alias Yabet.Bingo.TileImage

  attr :scoreboard, Scoreboard, required: true
  attr :team_id, :integer, default: nil, doc: "without one, nothing is done yet"
  attr :open_tile_id, :string, default: nil, doc: "the tile whose details are on screen"
  attr :rest, :global

  def slim_board(assigns) do
    ~H"""
    <ul class={["grid gap-1 sm:gap-1.5", columns(@scoreboard.board.size)]} {@rest}>
      <li
        :for={tile <- @scoreboard.board.tiles}
        :key={tile.id}
        data-progress={progress(@scoreboard, @team_id, tile)}
        title={describe(tile, progress(@scoreboard, @team_id, tile))}
        class={[
          "aspect-square rounded-field border-2 bg-base-200 transition-shadow dark:bg-base-content/12",
          border(progress(@scoreboard, @team_id, tile)),
          if(tile.id == @open_tile_id,
            do: "ring-2 ring-base-content",
            else: "hover:ring-2 hover:ring-base-content/30"
          )
        ]}
      >
        <button
          type="button"
          phx-click={open(tile.id)}
          class="block size-full cursor-pointer p-1 sm:p-2"
        >
          <.item_image
            :if={file = TileImage.file(tile)}
            file={file}
            class="size-full object-contain [image-rendering:pixelated]"
          />
          <span class="sr-only">{describe(tile, progress(@scoreboard, @team_id, tile))}</span>
        </button>
      </li>
    </ul>
    """
  end

  # Closing the details brings the focus back here.
  defp open(tile_id) do
    JS.push_focus() |> JS.push("open-tile", value: %{tile: tile_id})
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
  # tiles shrink to fit a phone, and stop growing where the icons would turn to mush.
  defp columns(3), do: "max-w-72 grid-cols-3"
  defp columns(4), do: "max-w-96 grid-cols-4"
  defp columns(5), do: "max-w-120 grid-cols-5"
  defp columns(6), do: "max-w-144 grid-cols-6"
end
