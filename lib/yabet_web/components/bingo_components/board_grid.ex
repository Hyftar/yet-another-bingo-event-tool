defmodule YabetWeb.BingoComponents.BoardGrid do
  @moduledoc """
  An event's board, each square linking to its editor.

  While `arranging?`, the squares are dragged onto each other instead, which the
  `TileArranger` hook sends as `swap-tiles`.

  With a `team_id` it shows that team's board. Without one it shows how many
  teams have completed each tile.

  The whole board fits in the window without scrolling. How much room that leaves
  depends on what is above it, so the `.FitWindow` hook measures it into
  `--board-room` and the CSS sizes the grid from there. Each tile is a size
  container, and drops its secondary details when it gets too small for them.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  use Phoenix.VerifiedRoutes,
    endpoint: YabetWeb.Endpoint,
    router: YabetWeb.Router,
    statics: YabetWeb.static_paths()

  import YabetWeb.BingoComponents.ItemImage, only: [item_image: 1]
  import YabetWeb.BingoComponents.LayoutToolbar, only: [layout_toolbar: 1]
  import YabetWeb.CoreComponents, only: [icon: 1]

  alias Yabet.Bingo.Scoreboard

  attr :scoreboard, Scoreboard, required: true
  attr :team_id, :integer, default: nil
  attr :arranging?, :boolean, default: false
  attr :layout_undoable?, :boolean, default: false

  def board_grid(assigns) do
    ~H"""
    <div id="board-fit" phx-hook=".FitWindow" class="@container">
      <div class="mx-auto w-[min(100cqw,calc(var(--board-room,60dvh)*1.6))] space-y-2">
        <.layout_toolbar arranging?={@arranging?} undoable?={@layout_undoable?} />

        <div
          id="board-grid"
          phx-hook="TileArranger"
          class={[
            "grid h-[min(var(--board-room,60dvh),100cqw)] gap-1 sm:gap-2",
            tracks(@scoreboard.board.size)
          ]}
        >
          <%= for tile <- @scoreboard.board.tiles do %>
            <div
              :if={@arranging?}
              id={"tile-#{tile.id}"}
              data-tile-id={tile.id}
              title={tile.name}
              class={[
                "cursor-grab touch-none select-none transition-shadow hover:shadow-md",
                square_class(tile, done?(@scoreboard, @team_id, tile))
              ]}
            >
              <.face scoreboard={@scoreboard} team_id={@team_id} tile={tile} />
            </div>
            <.link
              :if={not @arranging?}
              id={"tile-#{tile.id}"}
              navigate={~p"/app/events/#{@scoreboard.board.event_id}/tiles/#{tile.id}"}
              title={tile.name}
              class={[
                "transition hover:-translate-y-0.5 hover:shadow-md",
                square_class(tile, done?(@scoreboard, @team_id, tile))
              ]}
            >
              <.face scoreboard={@scoreboard} team_id={@team_id} tile={tile} />
            </.link>
          <% end %>
        </div>
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".FitWindow">
        // Below this a board stops being readable, and scrolling is the lesser evil.
        const SMALLEST = 240
        // The padding under the page, so that it does not scroll either.
        const MARGIN = 32

        export default {
          mounted() {
            this.fit = () => {
              const grid = this.el.querySelector("#board-grid")
              const top = grid.getBoundingClientRect().top + window.scrollY
              const room = Math.max(SMALLEST, Math.floor(window.innerHeight - top - MARGIN))
              if (room !== this.room) {
                this.room = room
                this.el.style.setProperty("--board-room", `${room}px`)
              }
            }
            // The server knows nothing of the size, and a patch would take it off.
            this.js().ignoreAttributes(this.el, "style")
            // The body changes height whenever something above the board does.
            this.observer = new ResizeObserver(this.fit)
            this.observer.observe(document.body)
            window.addEventListener("resize", this.fit)
            this.fit()
          },
          updated() {
            this.fit()
          },
          destroyed() {
            this.observer.disconnect()
            window.removeEventListener("resize", this.fit)
          }
        }
      </script>
    </div>
    """
  end

  attr :scoreboard, Scoreboard, required: true
  attr :team_id, :integer, required: true
  attr :tile, :map, required: true

  defp face(assigns) do
    ~H"""
    <span class="flex h-full flex-col gap-0.5">
      <.item_image
        :if={@tile.image_item && @tile.image_item.image}
        file={@tile.image_item.image}
        draggable="false"
        class="min-h-0 w-full flex-1 object-contain [image-rendering:pixelated]"
      />
      <span class={[
        "shrink-0 text-center text-[clamp(0.5625rem,13cqmin,0.875rem)] leading-tight font-medium break-words",
        if(@tile.image_item,
          do: "line-clamp-1 [@container(min-height:7rem)]:line-clamp-2",
          else: "my-auto line-clamp-3"
        ),
        is_nil(@tile.name) && "text-base-content/40 dark:text-base-content/60"
      ]}>
        {@tile.name || dgettext("board", "Untitled")}
      </span>

      <span class="hidden shrink-0 items-end justify-between gap-1 text-xs text-base-content/60 dark:text-base-content/75 [@container(min-height:5rem)_and_(min-width:6rem)]:flex">
        <span :if={goals(@tile) > 0} class="truncate">
          {dngettext("bingo", "%{count} pt", "%{count} pts", @tile.points)}
        </span>
        <span :if={goals(@tile) == 0} class="truncate text-warning">
          {dgettext("board", "No goals")}
        </span>
        <span :if={@team_id && done?(@scoreboard, @team_id, @tile)} class="text-success">
          <.icon name="hero-check-circle-solid" class="size-4" />
        </span>
        <span :if={is_nil(@team_id) and @scoreboard.teams != []} class="shrink-0 tabular-nums">
          {dgettext("board", "%{done}/%{total} teams",
            done: length(Scoreboard.teams_done(@scoreboard, @tile.id)),
            total: length(@scoreboard.teams)
          )}
        </span>
      </span>
    </span>
    """
  end

  defp done?(_scoreboard, nil, _tile), do: false
  defp done?(scoreboard, team_id, tile), do: Scoreboard.result(scoreboard, team_id, tile.id).done?

  defp goals(tile), do: Enum.count(tile.requirements, &(&1.kind != :group))

  defp square_class(tile, done?) do
    [
      "min-h-0 min-w-0 overflow-hidden rounded-field border p-1 [container-type:size] sm:p-1.5",
      colours(tile, done?)
    ]
  end

  defp colours(_tile, true), do: "border-success bg-success/10 dark:bg-success/25"
  defp colours(%{name: nil}, false), do: "border-dashed border-base-300 bg-base-100 " <> dark()
  defp colours(_tile, false), do: "border-base-300 bg-base-100 " <> dark()

  # The page is the same colour as a tile, and most item icons are dark.
  defp dark, do: "dark:border-base-content/25 dark:bg-base-content/12"

  # Spelled out, because Tailwind only ships classes it can find in the source.
  defp tracks(3), do: "grid-cols-3 grid-rows-3"
  defp tracks(4), do: "grid-cols-4 grid-rows-4"
  defp tracks(5), do: "grid-cols-5 grid-rows-5"
  defp tracks(6), do: "grid-cols-6 grid-rows-6"
end
