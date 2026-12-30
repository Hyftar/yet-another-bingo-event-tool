defmodule Yabet.Bingo.BalanceTeams do
  @moduledoc """
  Fills an event's teams so that they are about equally strong.

  What counts is on the event: a weight for levels, one for combat, one for boss
  kills and one for how many of the last days they played, and whether only the bosses on
  the board matter. Total level and overall experience share the first weight between them.

  Each is measured in how far a player is from the average, relative to how much
  players differ, or the billions of experience would drown out the hundred or so
  combat levels. A player without stats counts as average, and so does one whose activity
  is unknown.

  `run/2` returns what it did, which is what `undo/2` needs to take it back.
  Nothing is stored, so that lasts as long as whoever is holding it.
  """

  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Bingo
  alias Yabet.Bingo.Event
  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.RemovedTeam
  alias Yabet.Bingo.Roster
  alias Yabet.Bingo.RosterLock
  alias Yabet.Bingo.Team
  alias Yabet.Bingo.TeamBalancer

  require Ash.Query

  @enforce_keys [:event_id, :created, :moves]
  defstruct [:event_id, :created, :moves]

  @typedoc "The teams it created, and who went from which team to which."
  @type t :: %__MODULE__{
          event_id: Ash.UUID.t(),
          created: [integer()],
          moves: %{Ash.UUID.t() => {integer() | nil, integer()}}
        }

  @type error ::
          :finished | :no_weights | :nobody_to_place | :too_few_teams | :more_teams_than_players

  @doc """
  Places the event's players.

  ## Options

    * `:players` - `:everyone` starts over, `:unplaced` leaves those who have a team
      where they are. Defaults to `:everyone`.
    * `:team_count` - how many teams there should be. Missing ones are created, and
      none is ever removed. Defaults to the teams there are.

  """
  @spec run(Event.t(), keyword()) :: {:ok, t()} | {:error, error() | term()}
  def run(event, opts \\ []) do
    {scope, opts} = Keyword.pop(opts, :players, :everyone)
    {team_count, opts} = Keyword.pop(opts, :team_count)

    # A refusal comes back as a value: `Ash.transact/3` would wrap an error in one of
    # its own, and nothing has been written yet that needs rolling back.
    [Event, Participant, Team]
    |> Ash.transact(fn ->
      event = event.id |> RosterLock.event(opts) |> Ash.load!(:phase, opts)
      roster = Roster.build(event, opts)

      case check(event, roster, scope, team_count) do
        :ok -> balance(event, roster, scope, team_count, opts)
        {:error, reason} -> {:refused, reason}
      end
    end)
    |> case do
      {:ok, {:refused, reason}} -> {:error, reason}
      result -> result
    end
  end

  @doc """
  Puts everybody back on the team they were on, and removes the teams it created.

  Whoever has been moved since stays where they are, and so does a team that has
  been given something to lose.
  """
  @spec undo(t(), keyword()) :: :ok | {:error, term()}
  def undo(%__MODULE__{} = balanced, opts \\ []) do
    [Event, Participant, Team]
    |> Ash.transact(fn ->
      RosterLock.event(balanced.event_id, opts)
      teams = existing_teams(balanced, opts)

      returning =
        for participant <- moved(balanced, opts),
            {from, to} = balanced.moves[participant.id],
            participant.team_id == to,
            is_nil(from) or MapSet.member?(teams, from),
            do: {participant, from}

      with :ok <- assign(returning, opts),
           :ok <- each(balanced.created, &remove_if_empty(&1, opts)) do
        :undone
      end
    end)
    |> case do
      {:ok, :undone} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp check(event, roster, scope, team_count) do
    existing = length(roster.teams)
    wanted = max(team_count || existing, existing)

    cond do
      event.phase == :finished ->
        {:error, :finished}

      Enum.all?(weights(event), &(&1 == 0)) ->
        {:error, :no_weights}

      to_place(roster, scope) == [] ->
        {:error, :nobody_to_place}

      wanted < 2 ->
        {:error, :too_few_teams}

      wanted > existing and wanted > length(Roster.players(roster)) ->
        {:error, :more_teams_than_players}

      true ->
        :ok
    end
  end

  defp balance(event, roster, scope, team_count, opts) do
    created = create_missing(event, roster, team_count, opts)
    vectors = vectors(roster, event)
    # By id, not by team as the roster has them: players with the same numbers would
    # otherwise trade places every time.
    placing = roster |> to_place(scope) |> Enum.sort_by(& &1.participant.id)

    teams =
      for %{team: team, players: players} <- roster.teams do
        staying = if scope == :unplaced, do: players, else: []
        {team.id, Enum.map(staying, &vectors[&1.participant.id])}
      end

    placement =
      placing
      |> Enum.map(&{&1.participant.id, vectors[&1.participant.id]})
      |> TeamBalancer.assign(teams ++ Enum.map(created, &{&1, []}))

    moving =
      for %{participant: participant} <- placing,
          to = placement[participant.id],
          to != participant.team_id,
          do: {participant, to}

    with :ok <- assign(moving, opts) do
      %__MODULE__{
        event_id: event.id,
        created: created,
        moves: Map.new(moving, fn {player, to} -> {player.id, {player.team_id, to}} end)
      }
    end
  end

  defp assign(moves, opts) do
    each(moves, fn {participant, team_id} -> Bingo.assign_team(participant, team_id, opts) end)
  end

  defp each(entries, fun) do
    Enum.reduce_while(entries, :ok, fn entry, :ok ->
      case fun.(entry) do
        {:error, reason} -> {:halt, {:error, reason}}
        _done -> {:cont, :ok}
      end
    end)
  end

  defp moved(balanced, opts) do
    Participant
    |> Ash.Query.filter(id in ^Map.keys(balanced.moves))
    |> Ash.Query.lock(:for_update)
    |> Ash.read!(opts)
  end

  defp to_place(roster, :everyone), do: Roster.players(roster)
  defp to_place(roster, :unplaced), do: roster.unplaced

  defp create_missing(_event, _roster, nil, _opts), do: []

  defp create_missing(event, roster, team_count, opts) do
    taken = MapSet.new(roster.teams, & &1.team.team_name)

    1
    |> Stream.iterate(&(&1 + 1))
    |> Stream.map(&dgettext("bingo", "Team %{number}", number: &1))
    |> Stream.reject(&MapSet.member?(taken, &1))
    |> Enum.take(max(team_count - length(roster.teams), 0))
    |> Enum.map(&Bingo.create_team!(%{event_id: event.id, team_name: &1}, opts).id)
  end

  # One number per measure for every player. The square root is because the balancer
  # squares them, and the weight is meant to apply to the result.
  defp vectors(roster, event) do
    [levels, combat, bosses, activity] = weights(event)
    players = roster |> Roster.players() |> Enum.sort_by(& &1.participant.id)

    columns =
      for {measure, weight} <- [
            total_level: levels / 2,
            overall_experience: levels / 2,
            combat_level: combat,
            boss_score: bosses,
            active_days: activity
          ] do
        players
        |> Enum.map(& &1.measures[measure])
        |> standardise()
        |> Enum.map(&(&1 * :math.sqrt(weight)))
      end

    players
    |> Enum.map(& &1.participant.id)
    |> Enum.zip(Enum.zip_with(columns, & &1))
    |> Map.new()
  end

  defp weights(event) do
    [
      event.balance_level_weight,
      event.balance_combat_weight,
      event.balance_boss_weight,
      event.balance_activity_weight
    ]
  end

  defp standardise(values) do
    known = Enum.reject(values, &is_nil/1)
    count = max(length(known), 1)
    mean = Enum.sum(known) / count
    spread = :math.sqrt(Enum.sum(Enum.map(known, &((&1 - mean) * (&1 - mean)))) / count)

    Enum.map(values, fn
      nil -> 0.0
      _value when spread < 1.0e-9 -> 0.0
      value -> (value - mean) / spread
    end)
  end

  defp existing_teams(balanced, opts) do
    ids = for({from, _to} <- Map.values(balanced.moves), from, do: from) ++ balanced.created

    Team
    |> Ash.Query.filter(id in ^ids)
    |> Ash.read!(opts)
    |> MapSet.new(& &1.id)
  end

  defp remove_if_empty(id, opts) do
    # One with a channel stays, or that would be left on Discord with nothing to it.
    with %{discord_channel_id: nil} = team <- RosterLock.team(id, opts),
         %{member_count: 0} <- Ash.load!(team, :member_count, opts),
         false <- RemovedTeam.has_results?(team, opts) do
      Bingo.remove_team(team, opts)
    else
      _gone_or_in_use -> :ok
    end
  end
end
