defmodule YabetWeb.BingoComponents.TeamsPanel do
  @moduledoc """
  The teams tab of an event: balancing, the comparison, and every team's players.

  `YabetWeb.EventLive.Teams` handles what it sends.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.BalanceForm, only: [balance_form: 1]
  import YabetWeb.BingoComponents.EmptyState, only: [empty_state: 1]
  import YabetWeb.BingoComponents.PlayerList, only: [player_list: 1]
  import YabetWeb.BingoComponents.TeamComparison, only: [team_comparison: 1]
  import YabetWeb.CoreComponents, only: [button: 1, icon: 1]

  alias Yabet.Bingo.BalanceTeams
  alias Yabet.Bingo.RemovedTeam
  alias Yabet.Bingo.Roster

  attr :event, :map, required: true
  attr :roster, Roster, required: true
  attr :balance, :map, required: true, doc: "`:players`, and `:team_count` if the admin typed one"
  attr :renaming, :integer, default: nil, doc: "the id of the team whose name is being edited"
  attr :undo, :list, default: [], doc: "what can be taken back, latest first"

  def teams_panel(assigns) do
    players = Roster.players(assigns.roster)

    assigns =
      assign(assigns,
        teams: Enum.map(assigns.roster.teams, & &1.team),
        player_count: length(players),
        without_stats: Enum.count(players, &is_nil(&1.stats.captured_at))
      )

    ~H"""
    <div id="teams" class="space-y-4">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <form id="add-team" phx-submit="add-team" class="flex gap-2">
          <input
            id={"new-team-name-#{length(@teams)}"}
            name="team_name"
            required
            maxlength="255"
            autocomplete="off"
            class="input input-sm w-56"
            placeholder={dgettext("teams", "Name of a new team")}
            aria-label={dgettext("teams", "Name of a new team")}
          />
          <button class="btn btn-sm">{dgettext("teams", "Add team")}</button>
        </form>

        <button
          :if={@player_count > 0}
          type="button"
          id="refresh-stats"
          phx-click="refresh-stats"
          class="btn btn-sm"
        >
          <.icon name="hero-arrow-path" class="size-4" /> {dgettext("teams", "Refresh stats")}
        </button>
      </div>

      <div
        :if={@undo != []}
        id="teams-undo"
        role="status"
        class="flex items-center justify-between gap-3 rounded-box border border-base-300 px-3 py-2 text-sm"
      >
        <span class="min-w-0 truncate">{undo_message(hd(@undo))}</span>
        <button type="button" id="undo-teams" phx-click="undo-teams" class="btn btn-xs">
          <.icon name="hero-arrow-uturn-left" class="size-3" /> {dgettext("teams", "Undo")}
        </button>
      </div>

      <.balance_form
        :if={@event.phase != :finished and @player_count > 0}
        event={@event}
        roster={@roster}
        team_count={max(@balance.team_count || 2, length(@teams))}
        players={@balance.players}
      />

      <p :if={@without_stats > 0} id="without-stats" class="text-sm text-base-content/70">
        {dngettext(
          "teams",
          "%{count} player has no stats from Wise Old Man, and counts as average.",
          "%{count} players have no stats from Wise Old Man, and count as average.",
          @without_stats
        )}
      </p>

      <.team_comparison :if={@teams != [] and @player_count > 0} roster={@roster} />

      <.empty_state
        :if={@teams == [] and @player_count == 0}
        icon="hero-user-group"
        title={dgettext("teams", "No teams and no players yet")}
      >
        {dgettext(
          "teams",
          "Players appear here once they use /register in Discord. Teams can be added now, or created when balancing."
        )}
      </.empty_state>

      <section
        :if={@roster.unplaced != []}
        id="unplaced"
        class="card border border-warning bg-base-100"
      >
        <div class="card-body gap-2 p-4">
          <h3 class="card-title text-base">
            {dgettext("teams", "Without a team")}
            <span class="badge badge-sm">{length(@roster.unplaced)}</span>
          </h3>
          <.player_list players={@roster.unplaced} teams={@teams} />
        </div>
      </section>

      <div class="grid items-start gap-4 xl:grid-cols-2">
        <section
          :for={entry <- @roster.teams}
          id={"team-#{entry.team.id}"}
          class="card min-w-0 border border-base-300 bg-base-100"
        >
          <div class="card-body gap-2 p-4">
            <.team_heading
              team={entry.team}
              size={length(entry.players)}
              renaming?={@renaming == entry.team.id}
            />
            <.player_list :if={entry.players != []} players={entry.players} teams={@teams} />
            <p :if={entry.players == []} class="py-4 text-center text-sm text-base-content/60">
              {dgettext("teams", "Nobody is on this team yet.")}
            </p>
          </div>
        </section>
      </div>
    </div>
    """
  end

  attr :team, :map, required: true
  attr :size, :integer, required: true
  attr :renaming?, :boolean, required: true

  defp team_heading(%{renaming?: true} = assigns) do
    ~H"""
    <form id={"rename-#{@team.id}"} phx-submit="rename-team" class="flex gap-2">
      <input type="hidden" name="team_id" value={@team.id} />
      <input
        id={"rename-#{@team.id}-name"}
        name="team_name"
        value={@team.team_name}
        required
        maxlength="255"
        autocomplete="off"
        class="input input-sm min-w-0 flex-1"
        aria-label={dgettext("teams", "Team name")}
        phx-mounted={Phoenix.LiveView.JS.focus()}
      />
      <.button variant="primary" class="btn btn-primary btn-sm">
        {dgettext("teams", "Save")}
      </.button>
      <button type="button" phx-click="cancel-rename" class="btn btn-sm">
        {dgettext("teams", "Cancel")}
      </button>
    </form>
    """
  end

  defp team_heading(assigns) do
    ~H"""
    <div class="flex items-center justify-between gap-2">
      <h3 class="card-title min-w-0 text-base">
        <span class="truncate">{@team.team_name}</span>
        <span class="badge badge-sm">{@size}</span>
      </h3>
      <div class="flex shrink-0 gap-1">
        <button
          type="button"
          id={"edit-team-#{@team.id}"}
          phx-click="edit-team"
          phx-value-team={@team.id}
          class="btn btn-ghost btn-xs"
        >
          {dgettext("teams", "Rename")}
        </button>
        <button
          type="button"
          id={"remove-team-#{@team.id}"}
          phx-click="remove-team"
          phx-value-team={@team.id}
          class="btn btn-ghost btn-xs"
        >
          {dgettext("teams", "Delete")}
        </button>
      </div>
    </div>
    """
  end

  defp undo_message(%RemovedTeam{team: team}) do
    dgettext("teams", "Deleted %{team}.", team: team.team_name)
  end

  defp undo_message(%BalanceTeams{moves: moves}) do
    dngettext(
      "teams",
      "Teams balanced: %{count} player changed team.",
      "Teams balanced: %{count} players changed team.",
      map_size(moves)
    )
  end
end
