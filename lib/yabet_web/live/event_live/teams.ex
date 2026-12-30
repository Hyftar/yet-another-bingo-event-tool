defmodule YabetWeb.EventLive.Teams do
  @moduledoc """
  The behaviour of the teams tab on `YabetWeb.EventLive.Show`.

  Part of that LiveView rather than one of its own: `attach/1` hooks into its events,
  and `load/1` reads the teams again, which only happens while the tab is open. The
  settings of a single team are in `YabetWeb.EventLive.TeamSettings`.
  """

  use Gettext, backend: YabetWeb.Gettext

  import Phoenix.Component, only: [assign: 2, assign: 3, update: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, put_flash: 3]

  alias Yabet.Bingo
  alias Yabet.Bingo.BalanceTeams
  alias Yabet.Bingo.ConfiguredTeam
  alias Yabet.Bingo.RemovedTeam
  alias Yabet.Bingo.Roster
  alias Yabet.Bingo.RosterNotifier
  alias Yabet.Workers.RefreshAccountWorker
  alias YabetWeb.EventLive.TeamSettings

  @settings [
    :balance_level_weight,
    :balance_combat_weight,
    :balance_boss_weight,
    :balance_activity_weight,
    :balance_board_bosses_only
  ]
  @setting_params Enum.map(@settings, &to_string/1)

  @doc "Sets the tab up. To be called from `mount/3`, once the event is assigned."
  def attach(socket) do
    # Somebody joining halfway through should not have everybody else moved around.
    players = if socket.assigns.event.phase == :running, do: :unplaced, else: :everyone

    socket
    |> assign(roster: nil, renaming: nil, teams_undo: [])
    |> assign(balance: %{team_count: nil, players: players})
    |> attach_hook(:teams, :handle_event, &handle_event/3)
    |> TeamSettings.attach()
  end

  @doc "Reads the teams again, if they are on screen."
  def load(%{assigns: %{tab: :teams}} = socket) do
    socket
    |> assign(:roster, Roster.build(socket.assigns.event, opts(socket)))
    |> TeamSettings.refresh()
  end

  def load(socket), do: socket

  defp handle_event("add-team", %{"team_name" => name}, socket) do
    %{event_id: socket.assigns.event.id, team_name: name}
    |> Bingo.create_team(opts(socket))
    |> changed(socket, dgettext("teams", "A team needs a name."))
  end

  defp handle_event("edit-team", %{"team" => id}, socket) do
    team = find_team(socket, id)
    halt(assign(socket, :renaming, team && team.id))
  end

  defp handle_event("cancel-rename", _params, socket), do: halt(assign(socket, :renaming, nil))

  defp handle_event("rename-team", %{"team_id" => id, "team_name" => name}, socket) do
    case find_team(socket, id) do
      nil -> {:ok, :gone}
      team -> Bingo.rename_team(team, name, opts(socket))
    end
    |> case do
      {:ok, _team} ->
        socket |> assign(:renaming, nil) |> load() |> halt()

      {:error, _reason} = error ->
        changed(error, socket, dgettext("teams", "A team needs a name."))
    end
  end

  defp handle_event("remove-team", %{"team" => id}, socket) do
    with %{} = team <- find_team(socket, id),
         {:ok, removed} <- RemovedTeam.remove(team, opts(socket)) do
      socket |> update(:teams_undo, &[removed | &1]) |> load() |> halt()
    else
      nil ->
        socket |> load() |> halt()

      {:error, _reason} = error ->
        changed(
          error,
          socket,
          dgettext(
            "teams",
            "This team already has submissions or progress, so it cannot be deleted."
          )
        )
    end
  end

  defp handle_event("move-player", %{"participant_id" => id, "team_id" => team_id}, socket) do
    player = Enum.find(Roster.players(socket.assigns.roster), &(&1.participant.id == id))
    team = find_team(socket, team_id)

    if player && (team || team_id == "") do
      player.participant
      |> Bingo.assign_team(team && team.id, opts(socket))
      |> changed(socket, dgettext("teams", "That player could not be moved."))
    else
      socket |> load() |> halt()
    end
  end

  # Only what was touched, since the rest of the form may be older than what another
  # admin has saved in the meantime.
  defp handle_event("configure-balancing", %{"balance" => params} = event, socket) do
    touched =
      case event["_target"] do
        ["balance", field] -> Map.take(params, [field])
        _unknown -> params
      end

    {_result, socket} = socket |> assign_balance(touched) |> configure(touched)
    halt(socket)
  end

  # The settings come along with the button, in case the last change to them has not.
  defp handle_event("balance-teams", %{"balance" => params}, socket) do
    socket = assign_balance(socket, params)
    phase = Bingo.get_event!(socket.assigns.event.id, [load: [:phase]] ++ opts(socket)).phase
    started? = phase == :running and socket.assigns.event.phase != :running
    socket = update(socket, :event, &%{&1 | phase: phase})

    cond do
      # The button asks for confirmation in an event being played, and this one was
      # pressed before the page knew.
      started? and socket.assigns.balance.players == :everyone ->
        socket
        |> put_flash(
          :error,
          dgettext(
            "teams",
            "The event has started since this page was opened, so nobody was moved. Balance again if everybody should be."
          )
        )
        |> halt()

      team_count(params["team_count"]) == nil ->
        socket
        |> put_flash(:error, dgettext("teams", "Say how many teams there should be."))
        |> halt()

      true ->
        balance(socket, params)
    end
  end

  defp handle_event("undo-teams", _params, %{assigns: %{teams_undo: [latest | rest]}} = socket) do
    case undo(latest, opts(socket)) do
      :ok ->
        socket |> assign(:teams_undo, rest) |> load() |> halt()

      {:error, _reason} = error ->
        changed(error, socket, dgettext("teams", "That could not be undone."))
    end
  end

  defp handle_event("undo-teams", _params, socket), do: halt(socket)

  defp handle_event("refresh-stats", _params, socket) do
    count = RefreshAccountWorker.enqueue_event(socket.assigns.event.id, opts(socket))

    socket
    |> put_flash(
      :info,
      dngettext(
        "teams",
        "Asking Wise Old Man for %{count} account. The numbers here follow as it answers.",
        "Asking Wise Old Man for %{count} accounts, one at a time. The numbers here follow as it answers.",
        count
      )
    )
    |> halt()
  end

  defp handle_event(_other, _params, socket), do: {:cont, socket}

  defp balance(socket, params) do
    with {:ok, socket} <- configure(socket, params) do
      options = [
        players: socket.assigns.balance.players,
        team_count: team_count(params["team_count"])
      ]

      socket.assigns.event
      |> BalanceTeams.run(options ++ opts(socket))
      |> balanced(load(socket))
      |> halt()
    else
      {:error, socket} -> halt(socket)
    end
  end

  defp undo(%RemovedTeam{} = removed, opts), do: RemovedTeam.restore(removed, opts)
  defp undo(%BalanceTeams{} = balanced, opts), do: BalanceTeams.undo(balanced, opts)
  defp undo(%ConfiguredTeam{} = configured, opts), do: ConfiguredTeam.undo(configured, opts)

  defp balanced({:ok, %{moves: moves, created: []}}, socket) when moves == %{} do
    put_flash(socket, :info, dgettext("teams", "The teams are already as balanced as they get."))
  end

  # The teams are there now, so the number goes back to following them.
  defp balanced({:ok, balanced}, socket) do
    socket
    |> update(:teams_undo, &[balanced | &1])
    |> update(:balance, &%{&1 | team_count: nil})
  end

  defp balanced({:error, reason}, socket), do: put_flash(socket, :error, explain(reason))

  defp explain(:finished), do: dgettext("teams", "This event is over.")
  defp explain(:no_weights), do: dgettext("teams", "Give at least one of them a weight.")

  defp explain(:nobody_to_place) do
    dgettext("teams", "Everybody has a team already. Pick everybody to start over.")
  end

  defp explain(:too_few_teams), do: dgettext("teams", "Balancing takes at least two teams.")

  defp explain(:more_teams_than_players) do
    dgettext("teams", "There are not enough players for that many teams.")
  end

  defp explain(_reason), do: dgettext("teams", "The teams could not be balanced.")

  defp assign_balance(socket, params) do
    update(socket, :balance, fn balance ->
      %{
        team_count: team_count(params["team_count"]) || balance.team_count,
        players: players(params["players"]) || balance.players
      }
    end)
  end

  defp players("everyone"), do: :everyone
  defp players("unplaced"), do: :unplaced
  defp players(_untouched), do: nil

  defp team_count(text) do
    case Integer.parse(text || "") do
      {count, ""} when count > 0 -> count
      _halfway_through_typing -> nil
    end
  end

  # Only its own settings are replaced on the event, which has calculations loaded
  # that the updated one does not.
  defp configure(socket, params) do
    event = socket.assigns.event

    case Bingo.configure_balancing(event, Map.take(params, @setting_params), opts(socket)) do
      {:ok, updated} ->
        if Map.take(updated, @settings) != Map.take(event, @settings) do
          RosterNotifier.broadcast(event.id)
        end

        socket = assign(socket, :event, Map.merge(event, Map.take(updated, @settings)))
        socket = look_up_activity(socket, event, updated)
        recount? = updated.balance_board_bosses_only != event.balance_board_bosses_only
        {:ok, if(recount?, do: load(socket), else: socket)}

      {:error, _reason} ->
        {:error,
         put_flash(socket, :error, dgettext("teams", "Those settings could not be saved."))}
    end
  end

  # Nobody has kept it up to date while it did not matter.
  defp look_up_activity(socket, %{balance_activity_weight: 0}, %{balance_activity_weight: weight})
       when weight > 0 do
    RefreshAccountWorker.enqueue_event(socket.assigns.event.id, opts(socket))

    put_flash(
      socket,
      :info,
      dgettext(
        "teams",
        "Asking Wise Old Man how active the players are. Wait for the numbers here before balancing."
      )
    )
  end

  defp look_up_activity(socket, _before, _updated), do: socket

  defp changed({:ok, _record}, socket, _error), do: socket |> load() |> halt()

  defp changed({:error, _reason}, socket, error) do
    socket |> load() |> put_flash(:error, error) |> halt()
  end

  @doc "Ids come from the browser, and only teams on screen are its to change."
  def find_team(socket, id) do
    Enum.find_value(socket.assigns.roster.teams, fn %{team: team} ->
      if to_string(team.id) == id, do: team
    end)
  end

  defp opts(socket), do: [actor: socket.assigns.current_user]
  defp halt(socket), do: {:halt, socket}
end
