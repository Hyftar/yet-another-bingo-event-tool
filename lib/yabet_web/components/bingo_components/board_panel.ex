defmodule YabetWeb.BingoComponents.BoardPanel do
  @moduledoc """
  The board tab of an event: a size to pick when there is no board yet, and the
  board with its standings beside it once there is.

  Sends `create-board`, `resize-board` and `view-team`, and what
  `YabetWeb.BingoComponents.BoardGrid` sends.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.BoardGrid, only: [board_grid: 1]
  import YabetWeb.CoreComponents, only: [icon: 1]

  alias Yabet.Bingo.Board
  alias Yabet.Bingo.Scoreboard

  attr :scoreboard, Scoreboard, default: nil
  attr :team_id, :integer, default: nil
  attr :refused_resizes, :integer, default: 0, doc: "bump it to put the size picker back"
  attr :arranging?, :boolean, default: false, doc: "whether the tiles can be moved around"
  attr :layout_undoable?, :boolean, default: false
  slot :inner_block, doc: "shown beside the board, under the standings"

  def board_panel(%{scoreboard: nil} = assigns) do
    ~H"""
    <div class="card border border-dashed border-base-300 bg-base-100">
      <div class="card-body items-center gap-4 text-center">
        <.icon name="hero-squares-2x2" class="size-8 text-base-content/30" />
        <div>
          <h3 class="font-medium">{dgettext("board", "How big is the board?")}</h3>
          <p class="text-sm text-base-content/60">
            {dgettext("board", "It can be resized later.")}
          </p>
        </div>
        <div class="flex flex-wrap justify-center gap-2">
          <button
            :for={size <- Board.sizes()}
            type="button"
            id={"create-board-#{size}"}
            phx-click="create-board"
            phx-value-size={size}
            class="btn btn-lg"
          >
            {size}&times;{size}
          </button>
        </div>
      </div>
    </div>
    """
  end

  def board_panel(assigns) do
    ~H"""
    <div class="grid items-start gap-4 lg:grid-cols-[minmax(0,1fr)_16rem]">
      <.board_grid
        scoreboard={@scoreboard}
        team_id={@team_id}
        arranging?={@arranging?}
        layout_undoable?={@layout_undoable?}
      />

      <aside class="space-y-4">
        <div class="flex flex-wrap items-end gap-4">
          <form id="view-team" phx-change="view-team">
            <label class="fieldset">
              <span class="label">{dgettext("board", "Show progress for")}</span>
              <select name="team_id" class="select select-sm">
                {Phoenix.HTML.Form.options_for_select(
                  [
                    {dgettext("board", "All teams"), ""}
                    | Enum.map(@scoreboard.teams, &{&1.team_name, &1.id})
                  ],
                  @team_id
                )}
              </select>
            </label>
          </form>

          <form id="resize-board" phx-change="resize-board">
            <label class="fieldset">
              <span class="label">{dgettext("board", "Size")}</span>
              <select id={"board-size-#{@refused_resizes}"} name="size" class="select select-sm">
                {Phoenix.HTML.Form.options_for_select(
                  Enum.map(Board.sizes(), &{"#{&1}×#{&1}", &1}),
                  @scoreboard.board.size
                )}
              </select>
            </label>
          </form>
        </div>

        <div :if={@scoreboard.teams != []} class="overflow-x-auto rounded-box border border-base-300">
          <table id="standings" class="table table-sm">
            <thead>
              <tr>
                <th>{dgettext("bingo", "Team")}</th>
                <th class="text-right">{dgettext("board", "Tiles")}</th>
                <th class="text-right">{dgettext("board", "Points")}</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={standing <- Scoreboard.standings(@scoreboard)}>
                <td class="font-medium">{standing.team.team_name}</td>
                <td class="text-right tabular-nums">{standing.tiles}</td>
                <td class="text-right tabular-nums">{standing.points}</td>
              </tr>
            </tbody>
          </table>
        </div>

        {render_slot(@inner_block)}
      </aside>
    </div>
    """
  end
end
