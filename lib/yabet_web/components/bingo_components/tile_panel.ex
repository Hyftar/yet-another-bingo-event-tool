defmodule YabetWeb.BingoComponents.TilePanel do
  @moduledoc """
  The sidebar of the public board: what a tile asks for, and how the team on screen is
  doing on it.

  Sits over the page without blocking it, so that another tile can be picked while it
  is open. Sends `close-tile`.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.GoalProgress, only: [goal_progress: 1]
  import YabetWeb.BingoComponents.ItemImage, only: [item_image: 1]
  import YabetWeb.CoreComponents, only: [icon: 1]

  alias Phoenix.LiveView.JS
  alias Yabet.Bingo.Scoreboard
  alias Yabet.Bingo.TileImage

  attr :scoreboard, Scoreboard, required: true
  attr :tile, :map, required: true
  attr :team_id, :integer, default: nil, doc: "nil without any teams"

  def tile_panel(assigns) do
    %{scoreboard: scoreboard, tile: tile, team_id: team_id} = assigns

    assigns =
      assign(assigns,
        tree: scoreboard.trees[tile.id],
        team: Enum.find(scoreboard.teams, &(&1.id == team_id)),
        result: team_id && Scoreboard.result(scoreboard, team_id, tile.id),
        progress: team_id && Scoreboard.progress(scoreboard, team_id, tile.id)
      )

    ~H"""
    <aside
      id="tile-panel"
      aria-labelledby="tile-panel-title"
      phx-window-keydown={close()}
      phx-key="Escape"
      class="fixed inset-y-0 right-0 z-40 flex w-full flex-col border-l border-base-300 bg-base-100 shadow-xl transition-transform duration-200 ease-out motion-reduce:transition-none sm:max-w-md starting:translate-x-full"
    >
      <header class="flex items-start gap-3 border-b border-base-300 p-4">
        <.item_image
          :if={file = TileImage.file(@tile)}
          file={file}
          class="size-12 shrink-0 object-contain [image-rendering:pixelated]"
        />
        <div class="min-w-0 flex-1">
          <h2 id="tile-panel-title" class="text-lg leading-tight font-semibold break-words">
            {@tile.name || dgettext("boards", "Untitled tile")}
          </h2>
          <p class="text-sm text-base-content/60">
            {dngettext("bingo", "%{count} pt", "%{count} pts", @tile.points)}
          </p>
        </div>
        <button
          type="button"
          id="close-tile"
          phx-click={close()}
          phx-mounted={JS.focus()}
          class="btn btn-ghost btn-sm btn-square"
          aria-label={dgettext("boards", "Close")}
        >
          <.icon name="hero-x-mark" class="size-5" />
        </button>
      </header>

      <div class="flex-1 space-y-4 overflow-y-auto overscroll-contain p-4">
        <%!-- Its line breaks are kept, so the formatter must not add any. --%>
        <p :if={@tile.description} class="text-sm break-words whitespace-pre-line" phx-no-format>{@tile.description}</p>

        <div id="team-progress" class="space-y-4">
          <div :if={@team} class="flex items-baseline justify-between gap-3">
            <h3 class="min-w-0 truncate font-medium" title={@team.team_name}>{@team.team_name}</h3>
            <p id="tile-status" class="flex shrink-0 items-center gap-2 text-sm">
              <span class={["size-2 rounded-full", dot(@progress)]}></span>
              {status(@result, @progress)}
            </p>
          </div>
          <p :if={@tree.children == []} class="text-sm text-base-content/60">
            {dgettext("boards", "This tile has no goals yet.")}
          </p>
          <.goal_progress
            :if={@tree.children != []}
            node={@tree}
            statuses={@result && @result.requirements}
          />
        </div>
      </div>
    </aside>
    """
  end

  # Back to the tile it was opened from, which `SlimBoard` remembered.
  defp close, do: JS.push("close-tile") |> JS.pop_focus()

  defp status(%{forced?: true}, _progress),
    do: dgettext("boards", "Marked as completed by an admin")

  defp status(_result, :done), do: dgettext("boards", "Completed")
  defp status(_result, :started), do: dgettext("boards", "In progress")
  defp status(_result, :none), do: dgettext("boards", "No progress yet")

  # The same colours as the borders on the board.
  defp dot(:none), do: "bg-red-500"
  defp dot(:started), do: "bg-orange-500"
  defp dot(:done), do: "bg-green-500"
end
