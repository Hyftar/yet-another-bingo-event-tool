defmodule Yabet.Bingo.Roster do
  @moduledoc """
  Who is on which team of an event, with their stats and how the teams compare.

  Worked out each time from the participants and the newest snapshots of their
  accounts. Withdrawn participants are left out, though they keep their team in
  case they come back, and so is anybody without an account to play on.

  ## Comparing boss kills

  Kill counts of different bosses do not add up to anything: a thousand Barrows
  chests are an afternoon, and one Zuk is a career. So a player's `boss_score`
  compares them with everybody else boss by boss, and averages that. 100 is the
  average player, and every boss weighs the same.
  """

  alias Yabet.Bingo.BoardBosses
  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.PlayerActivity
  alias Yabet.Bingo.PlayerStats
  alias Yabet.Osrs.Metric

  require Ash.Query

  @measures [
    :total_level,
    :overall_experience,
    :combat_level,
    :boss_kills,
    :boss_score,
    :active_days
  ]

  @enforce_keys [:teams, :unplaced, :averages, :bosses, :board_bosses]
  defstruct [:teams, :unplaced, :averages, :bosses, :board_bosses]

  @type measures :: %{atom() => number() | nil}

  @type player :: %{
          participant: Participant.t(),
          stats: PlayerStats.t(),
          measures: measures()
        }

  @type entry :: %{team: Yabet.Bingo.Team.t(), players: [player()], averages: measures()}

  @type t :: %__MODULE__{
          teams: [entry()],
          unplaced: [player()],
          averages: measures(),
          bosses: [String.t()],
          board_bosses: [String.t()]
        }

  @doc "Builds the roster of an event, counting the bosses its settings ask for."
  @spec build(Yabet.Bingo.Event.t(), keyword()) :: t()
  def build(event, opts \\ []) do
    board_bosses = BoardBosses.list(event.id, opts)
    bosses = counted(board_bosses, event.balance_board_bosses_only)
    players = event.id |> participants(opts) |> measure(bosses)
    by_team = Enum.group_by(players, & &1.participant.team_id)

    teams =
      for team <- Yabet.Bingo.list_teams_for_event!(event.id, opts) do
        members = Map.get(by_team, team.id, [])
        %{team: team, players: members, averages: averages(members)}
      end

    %__MODULE__{
      teams: teams,
      unplaced: Map.get(by_team, nil, []),
      averages: averages(players),
      bosses: bosses,
      board_bosses: board_bosses
    }
  end

  @doc "Everybody taking part, on a team or not."
  @spec players(t()) :: [player()]
  def players(%__MODULE__{} = roster) do
    Enum.flat_map(roster.teams, & &1.players) ++ roster.unplaced
  end

  # A board without bosses has nothing to narrow it down to.
  defp counted([_ | _] = board_bosses, true), do: board_bosses
  defp counted(_board_bosses, _only?), do: Metric.of_kind(:boss)

  defp participants(event_id, opts) do
    Participant
    |> Ash.Query.filter(event_id == ^event_id and status == :active)
    |> Ash.Query.filter(exists(participant_accounts, true))
    |> Ash.Query.sort(joined_at: :asc, id: :asc)
    |> Ash.Query.load(accounts: [:current_snapshot])
    |> Ash.read!(opts)
  end

  defp measure(participants, bosses) do
    # The snapshots are only needed for this, and are far too big to hold on to.
    players =
      Enum.map(participants, fn participant ->
        stats = PlayerStats.from_accounts(participant.accounts)
        accounts = Enum.map(participant.accounts, &%{&1 | current_snapshot: nil})

        %{
          participant: %{participant | accounts: accounts},
          stats: stats,
          active_days: PlayerActivity.active_days(accounts)
        }
      end)

    typical = typical_kills(players, bosses)

    Enum.map(players, fn %{stats: stats, active_days: active_days} = player ->
      player
      |> Map.delete(:active_days)
      |> Map.put(:measures, %{
        total_level: stats.total_level,
        overall_experience: stats.overall_experience,
        combat_level: stats.combat_level,
        boss_kills: PlayerStats.total_kills(stats, bosses),
        boss_score: boss_score(stats.kills, typical),
        active_days: active_days
      })
    end)
  end

  # Without the bosses nobody has killed, which cannot tell players apart.
  defp typical_kills(players, bosses) do
    known = for %{stats: %{kills: kills}} when is_map(kills) <- players, do: kills

    for boss <- bosses, average = mean(Enum.map(known, & &1[boss])), average > 0, into: %{} do
      {boss, average}
    end
  end

  defp boss_score(nil, _typical), do: nil

  defp boss_score(kills, typical) do
    case mean(Enum.map(typical, fn {boss, average} -> kills[boss] / average end)) do
      nil -> nil
      share -> share * 100
    end
  end

  defp averages(players) do
    Map.new(@measures, fn measure ->
      {measure, players |> Enum.map(& &1.measures[measure]) |> Enum.reject(&is_nil/1) |> mean()}
    end)
  end

  defp mean([]), do: nil
  defp mean(values), do: Enum.sum(values) / length(values)
end
