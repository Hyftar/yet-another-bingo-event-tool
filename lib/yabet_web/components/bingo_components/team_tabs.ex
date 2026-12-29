defmodule YabetWeb.BingoComponents.TeamTabs do
  @moduledoc """
  A tab per team, best first, each a link to the public board of that team.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  use Phoenix.VerifiedRoutes,
    endpoint: YabetWeb.Endpoint,
    router: YabetWeb.Router,
    statics: YabetWeb.static_paths()

  alias Yabet.Bingo.Scoreboard

  attr :scoreboard, Scoreboard, required: true
  attr :team_id, :integer, required: true
  attr :controls, :string, required: true, doc: "the id of what the tabs switch"

  def team_tabs(assigns) do
    ~H"""
    <div
      id="team-tabs"
      role="tablist"
      aria-label={dgettext("bingo", "Teams")}
      class="tabs tabs-border max-w-2xl"
    >
      <.link
        :for={%{team: team, tiles: tiles} <- Scoreboard.standings(@scoreboard)}
        :key={team.id}
        id={"team-tab-#{team.id}"}
        role="tab"
        patch={~p"/boards/#{@scoreboard.board.event_id}?#{[team: team.id]}"}
        aria-selected={to_string(team.id == @team_id)}
        aria-controls={@controls}
        title={team.team_name}
        class={["tab max-w-full flex-nowrap gap-2", team.id == @team_id && "tab-active"]}
      >
        <span class="truncate">{team.team_name}</span>
        <span class="shrink-0 text-xs tabular-nums opacity-70">
          {tiles}/{length(@scoreboard.board.tiles)}
        </span>
      </.link>
    </div>
    """
  end
end
