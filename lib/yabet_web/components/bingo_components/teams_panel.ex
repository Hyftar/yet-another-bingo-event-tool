defmodule YabetWeb.BingoComponents.TeamsPanel do
  @moduledoc """
  The teams tab of an event: balancing, the comparison, and every team's players.

  `YabetWeb.EventLive.Teams` and `YabetWeb.EventLive.TeamSettings` handle what it sends.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.BalanceForm, only: [balance_form: 1]
  import YabetWeb.BingoComponents.EmptyState, only: [empty_state: 1]
  import YabetWeb.BingoComponents.PlayerList, only: [player_list: 1]
  import YabetWeb.BingoComponents.TeamComparison, only: [team_comparison: 1]
  import YabetWeb.BingoComponents.TeamSettingsForm, only: [team_settings_form: 1]
  import Yabet.Utils.Form, only: [blank?: 1]
  import YabetWeb.CoreComponents, only: [button: 1, icon: 1]

  alias Yabet.Bingo.BalanceTeams
  alias Yabet.Bingo.ConfiguredTeam
  alias Yabet.Bingo.RemovedTeam
  alias Yabet.Bingo.Roster

  attr :event, :map, required: true
  attr :roster, Roster, required: true
  attr :balance, :map, required: true, doc: "`:players`, and `:team_count` if the admin typed one"
  attr :renaming, :integer, default: nil, doc: "the id of the team whose name is being edited"
  attr :undo, :list, default: [], doc: "what can be taken back, latest first"

  attr :settings_form, :any, default: nil, doc: "of the team whose settings are open"
  attr :timezone, :string, required: true, doc: "the browser's"

  def teams_panel(assigns) do
    players = Roster.players(assigns.roster)

    assigns =
      assign(assigns,
        teams: Enum.map(assigns.roster.teams, & &1.team),
        player_count: length(players),
        channels_missing?: Enum.any?(assigns.roster.teams, &is_nil(&1.team.discord_channel_id)),
        without_stats: Enum.count(players, &is_nil(&1.stats.captured_at)),
        activity_unknown: activity_unknown(assigns.event, players)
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

        <div class="flex flex-wrap gap-2">
          <button
            :if={@channels_missing? and @event.phase != :finished}
            type="button"
            id="create-channels"
            phx-click="create-channels"
            disabled={blank?(@event.discord_guild_id)}
            class="btn btn-sm"
          >
            <.icon name="hero-hashtag" class="size-4" /> {dgettext("teams", "Create Discord channels")}
          </button>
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
      </div>

      <p
        :if={@channels_missing? and @event.phase != :finished}
        id="channels-hint"
        class="text-sm text-base-content/70"
      >
        <%= if blank?(@event.discord_guild_id) do %>
          {dgettext(
            "teams",
            "Set the Discord server ID under Settings to create a private channel for each team."
          )}
        <% else %>
          {dgettext(
            "teams",
            "Every team without a channel gets a private one, with its players in it and a message on how to play."
          )}
        <% end %>
      </p>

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

      <p :if={@activity_unknown > 0} id="activity-unknown" class="text-sm text-base-content/70">
        {dngettext(
          "teams",
          "There is no telling yet how active %{count} player is, who counts as average. Refresh stats asks Wise Old Man again.",
          "There is no telling yet how active %{count} players are, who count as average. Refresh stats asks Wise Old Man again.",
          @activity_unknown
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
              guild_id={@event.discord_guild_id}
            />
            <.team_settings_form
              :if={@settings_form && @settings_form.data.id == entry.team.id}
              form={@settings_form}
              team={entry.team}
              event={@event}
              timezone={@timezone}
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

  # Only worth mentioning while it makes a difference.
  defp activity_unknown(%{balance_activity_weight: 0}, _players), do: 0

  defp activity_unknown(_event, players) do
    Enum.count(players, &is_nil(&1.measures.active_days))
  end

  attr :team, :map, required: true
  attr :size, :integer, required: true
  attr :renaming?, :boolean, required: true
  attr :guild_id, :string, required: true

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
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h3 class="card-title min-w-0 text-base">
        <span class="truncate">{@team.team_name}</span>
        <span class="badge badge-sm">{@size}</span>
      </h3>
      <div class="ml-auto flex shrink-0 gap-1">
        <a
          :if={@team.discord_channel_id && not blank?(@guild_id)}
          id={"team-channel-#{@team.id}"}
          href={"https://discord.com/channels/#{@guild_id}/#{@team.discord_channel_id}"}
          target="_blank"
          rel="noopener noreferrer"
          class="btn btn-ghost btn-xs"
        >
          <.icon name="hero-hashtag" class="size-3" /> {dgettext("teams", "Channel")}
        </a>
        <button
          type="button"
          id={"configure-team-#{@team.id}"}
          phx-click="configure-team"
          phx-value-team={@team.id}
          class="btn btn-ghost btn-xs"
        >
          {dgettext("teams", "Settings")}
        </button>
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

  defp undo_message(%RemovedTeam{team: %{discord_channel_id: id} = team}) when is_binary(id) do
    dgettext("teams", "Deleted %{team}. Its channel is still on Discord.", team: team.team_name)
  end

  defp undo_message(%ConfiguredTeam{team: team}) do
    dgettext("teams", "Changed the settings of %{team}.", team: team.team_name)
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
